# lares

GitOps repository for the homelab Kubernetes cluster.

## Agent skills

### Issue tracker

Issues live in this repo's GitHub Issues, driven through the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five canonical triage roles map onto this repo's `status/` label prefix. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `CONTEXT.md` and one `docs/adr/` at the repo root. See `docs/agents/domain.md`.

## Tests

A test is worth writing when both hold: the code is our own logic (branches, parsers, arithmetic), not declarative configuration, and its failure is silent (wrong or missing data, nothing crashes) or dangerous (it writes to the bus or switches something). Where a failure is loud at once (a pod that does not start, a sync Argo CD reports) or the code is someone else's chart, rendering and the schema check in CI are the test.

Tests run with the tool's own runner (`pytest`, `opa test`, `vector test`, `connect test`), from the image the app deploys where the tool is not installed locally. They sit beside what they test, or under `tests/` in a Python repo. A test starts a database or NATS in a container only for a path whose failure would be silent.

A Connect pipeline's test is `<pipeline>_benthos_test.yaml` in the pipeline's own folder, the only place the runner looks. `task k8s:validate-pipelines` runs them all.

Test inputs keep the real message's format (field names, nesting, types, spelling) and make up the content: ids, names, times. The repo is public, and real content tells who was home when.

The rule covers the sidecar repos as well.

## Connect pipelines

Each pipeline in `kubernetes/applications/redpanda-connect/base/streams/` opens with the same header:

```yaml
# <source> -> <destination>.
#
#   <input subject, or knx.<ga> <GA name> (<DPT>)> -> <table, subject or topic>
#
# <notes: what the code does not show, as it stands today>
```

GA names stay as ETS spells them; the rest of a comment is English.
