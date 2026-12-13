"""Find Helm charts that upstream deprecated or stopped releasing, one issue per finding.

    uv run --no-project --with pyyaml python .github/scripts/chart_health.py [--sync-issues [--dry-run]]

Renovate only looks for new versions at the registry a `helmCharts` entry names.
When a chart moves to another registry or is given up there, Renovate finds
nothing and reports nothing: `grafana` sat at chart 10.5.15 for ten months
after it moved to grafana-community (lares#3376). Renovate's
`abandonmentThreshold` cannot see it either, because the docker datasource has
release dates only for Docker Hub, not for ghcr.io.

For every `helmCharts` entry under kubernetes/ this reads the pinned and the
newest stable version from the registry, OCI or a classic `index.yaml`:

- deprecated: `deprecated: true` in the Chart.yaml of either version
- stale: the newest version is older than STALE_DAYS (OCI annotation
  `org.opencontainers.image.created`, or `created` in index.yaml); a chart
  without a release date is listed but not judged

With --sync-issues each finding gets one GitHub issue, found again by a hidden
marker in its body, so repeated runs open no duplicates. An open issue whose
finding is gone is closed with a comment. A chart whose lookup failed keeps its
issue, and the run exits non-zero so the failure shows.
"""

from __future__ import annotations

import argparse
import datetime as dt
import http.client
import json
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import NamedTuple

import yaml

REPO = Path(__file__).resolve().parents[2]
MANIFESTS = REPO / "kubernetes"
STALE_DAYS = 180
# Network errors and 429/5xx are retried; other HTTP errors fail at once
ATTEMPTS = 3
LABELS = ("type/chore", "topic/gitops")
HEADERS = {"User-Agent": "lares-chart-health"}
OCI_MANIFEST = "application/vnd.oci.image.manifest.v1+json"
STABLE = re.compile(r"v?(\d+)\.(\d+)\.(\d+)")
# Only a marker that opens the body counts, so an issue quoting the pattern is never matched
MARKER = re.compile(r"<!-- chart-health:([\w./-]+:(?:deprecated|stale)) -->")
NOW = dt.datetime.now(dt.UTC)


class Chart(NamedTuple):
    name: str
    repo: str
    version: str
    paths: tuple[str, ...]

    @property
    def key(self) -> str:
        # Without the scheme, so oci:// and https:// repos both fit MARKER
        return f"{re.sub(r'^[a-z]+://', '', self.repo).rstrip('/')}/{self.name}"


class Release(NamedTuple):
    version: str
    deprecated: bool
    created: dt.datetime | None


class Finding(NamedTuple):
    chart: Chart
    kind: str
    pinned: Release
    newest: Release

    @property
    def marker(self) -> str:
        return f"{self.chart.key}:{self.kind}"


def charts() -> list[Chart]:
    """Every distinct (name, repo, version) of a helmCharts entry, with the files using it."""
    used: dict[tuple[str, str, str], list[str]] = {}
    for path in sorted(MANIFESTS.rglob("kustomization.yaml")):
        if "charts" in path.relative_to(MANIFESTS).parts:
            continue
        for entry in (yaml.safe_load(path.read_text()) or {}).get("helmCharts") or []:
            key = (entry["name"], entry["repo"], str(entry["version"]))
            used.setdefault(key, []).append(path.relative_to(REPO).as_posix())
    return [Chart(*key, tuple(paths)) for key, paths in used.items()]


def fetch(url: str, accept: str | None = None, token: str | None = None) -> tuple[bytes, dict[str, str]]:
    headers = dict(HEADERS)
    if accept:
        headers["Accept"] = accept
    if token:
        headers["Authorization"] = f"Bearer {token}"
    for attempt in range(1, ATTEMPTS + 1):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=30) as response:
                return response.read(), dict(response.headers)
        except urllib.error.HTTPError as err:
            if err.code != 429 and err.code < 500 or attempt == ATTEMPTS:
                raise
        except (OSError, http.client.HTTPException):
            if attempt == ATTEMPTS:
                raise
        time.sleep(5 * attempt)
    raise AssertionError("unreachable")


def parse_time(value: object) -> dt.datetime | None:
    if not value:
        return None
    if isinstance(value, dt.datetime):
        return value if value.tzinfo else value.replace(tzinfo=dt.UTC)
    return dt.datetime.fromisoformat(str(value))


def newest_stable(versions: list[str]) -> str | None:
    stable = [v for v in versions if STABLE.fullmatch(v)]
    return max(stable, key=lambda v: tuple(int(n) for n in STABLE.fullmatch(v).groups()), default=None)


def registry_token(host: str, path: str) -> str | None:
    """Anonymous pull token from the registry's own Bearer challenge."""
    try:
        fetch(f"https://{host}/v2/{path}/tags/list")
        return None
    except urllib.error.HTTPError as err:
        if err.code != 401:
            raise
        challenge = err.headers.get("WWW-Authenticate", "")
    params = dict(re.findall(r'(\w+)="([^"]*)"', challenge))
    realm = params.pop("realm")
    params.setdefault("scope", f"repository:{path}:pull")
    body, _ = fetch(f"{realm}?{urllib.parse.urlencode(params)}")
    answer = json.loads(body)
    return answer.get("token") or answer.get("access_token")


def oci_releases(chart: Chart) -> tuple[Release, Release]:
    location = urllib.parse.urlparse(chart.repo.replace("oci://", "https://", 1))
    host, path = location.netloc, f"{location.path.strip('/')}/{chart.name}".lstrip("/")
    token = registry_token(host, path)
    tags: list[str] = []
    url: str | None = f"https://{host}/v2/{path}/tags/list?n=1000"
    while url:
        body, headers = fetch(url, token=token)
        tags += json.loads(body).get("tags") or []
        link = re.search(r"<([^>]+)>", headers.get("Link", ""))
        url = urllib.parse.urljoin(url, link.group(1)) if link else None

    def release(version: str) -> Release:
        body, _ = fetch(f"https://{host}/v2/{path}/manifests/{version}", accept=OCI_MANIFEST, token=token)
        manifest = json.loads(body)
        config, _ = fetch(f"https://{host}/v2/{path}/blobs/{manifest['config']['digest']}", token=token)
        created = (manifest.get("annotations") or {}).get("org.opencontainers.image.created")
        return Release(version, bool(json.loads(config).get("deprecated")), parse_time(created))

    newest = newest_stable(tags) or chart.version
    return release(chart.version), release(newest)


def index_releases(chart: Chart) -> tuple[Release, Release]:
    body, _ = fetch(f"{chart.repo.rstrip('/')}/index.yaml")
    entries = {str(e["version"]): e for e in (yaml.safe_load(body).get("entries") or {}).get(chart.name) or []}
    if chart.version not in entries:
        raise LookupError(f"{chart.version} is not in {chart.repo}/index.yaml")

    def release(version: str) -> Release:
        entry = entries[version]
        return Release(version, bool(entry.get("deprecated")), parse_time(entry.get("created")))

    return release(chart.version), release(newest_stable(list(entries)) or chart.version)


def check(chart: Chart) -> list[Finding]:
    pinned, newest = (oci_releases if chart.repo.startswith("oci://") else index_releases)(chart)
    findings = []
    if pinned.deprecated or newest.deprecated:
        findings.append(Finding(chart, "deprecated", pinned, newest))
    if newest.created and (NOW - newest.created).days > STALE_DAYS:
        findings.append(Finding(chart, "stale", pinned, newest))
    age = f"{(NOW - newest.created).days} d" if newest.created else "no date"
    kinds = " ".join(f.kind.upper() for f in findings)
    print(f"{chart.name:32} {chart.version:>12} → {newest.version:<12} {age:>8}  {kinds}")
    return findings


def title(finding: Finding) -> str:
    if finding.kind == "deprecated":
        return f"{finding.chart.name}: Helm chart is deprecated upstream"
    return f"{finding.chart.name}: no Helm chart release in over {STALE_DAYS} days"


def body(finding: Finding) -> str:
    chart, pinned, newest = finding.chart, finding.pinned, finding.newest
    released = newest.created.date().isoformat() if newest.created else "unknown"
    if finding.kind == "deprecated":
        what = (
            "The chart's `Chart.yaml` says `deprecated: true`. Renovate does not report this. "
            "Find out where the chart is maintained now (another registry, a successor chart) and move there, "
            "or replace it."
        )
    else:
        what = (
            f"The newest version is {(NOW - newest.created).days} days old. "
            "Check whether the chart moved to another registry or is no longer maintained."
        )
    used = "\n".join(f"- `{path}`" for path in chart.paths)
    return f"""<!-- chart-health:{finding.marker} -->
Found by the weekly chart health check (`.github/scripts/chart_health.py`, lares#3387).

{what}

| | |
|---|---|
| Chart | `{chart.name}` |
| Registry | `{chart.repo}` |
| Pinned | `{pinned.version}`, deprecated: {"yes" if pinned.deprecated else "no"} |
| Newest | `{newest.version}`, released {released}, deprecated: {"yes" if newest.deprecated else "no"} |

Used in:
{used}

The check closes this issue once the finding is gone.
"""


def gh(*args: str, stdin: str | None = None) -> str:
    return subprocess.run(["gh", *args], check=True, capture_output=True, text=True, input=stdin).stdout


def sync_issues(findings: list[Finding], failed: set[str], dry_run: bool) -> None:
    listed = json.loads(gh("issue", "list", "--state", "open", "--limit", "1000", "--json", "number,body"))
    open_issues = {m.group(1): i["number"] for i in listed if (m := MARKER.match(i["body"] or ""))}
    current = {f.marker: f for f in findings}
    for marker, finding in current.items():
        if marker in open_issues:
            print(f"keep  #{open_issues[marker]} {marker}")
            continue
        print(f"open  {marker}: {title(finding)}")
        if not MARKER.match(body(finding)):
            raise ValueError(f"the marker of {marker} would not be found again")
        if not dry_run:
            labels = [arg for label in LABELS for arg in ("--label", label)]
            print(gh("issue", "create", "--title", title(finding), "--body-file", "-", *labels, stdin=body(finding)).strip())
    for marker, number in open_issues.items():
        if marker in current or marker.rsplit(":", 1)[0] in failed:
            continue
        print(f"close #{number} {marker}")
        if not dry_run:
            gh("issue", "close", str(number), "--comment", "The chart health check no longer finds this; closing.")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--sync-issues", action="store_true", help="open and close GitHub issues for the findings")
    parser.add_argument("--dry-run", action="store_true", help="with --sync-issues: only print what would change")
    args = parser.parse_args()

    findings: list[Finding] = []
    failed: set[str] = set()
    for chart in sorted(charts(), key=lambda c: c.name):
        try:
            findings += check(chart)
        except (OSError, http.client.HTTPException, LookupError, KeyError, ValueError) as err:
            failed.add(chart.key)
            print(f"{chart.name:32} lookup failed: {err}", file=sys.stderr)
    if args.sync_issues:
        sync_issues(findings, failed, args.dry_run)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
