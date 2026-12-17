<div align="center">

<img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/kubernetes.png" height="40" alt="Kubernetes" />
&nbsp;
<img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/talos.png" height="40" alt="Talos" />
&nbsp;
<img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/argo-cd.png" height="40" alt="Argo CD" />
&nbsp;
<img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/proxmox.png" height="40" alt="Proxmox" />
&nbsp;
<img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/opentofu.png" height="40" alt="OpenTofu" />

# Lares — A Declarative, Agentic Homelab

_Roman household guardians — a homelab stack across three independent layers: infrastructure, cluster, apps._

</div>

<div align="center">

[![Talos](https://img.shields.io/endpoint?url=https%3A%2F%2Fkromgo.zimmermann.sh%2Ftalos_version&style=flat-square&logo=talos&logoColor=white&color=blue&label=Talos)](https://talos.dev)
[![Kubernetes](https://img.shields.io/endpoint?url=https%3A%2F%2Fkromgo.zimmermann.sh%2Fkubernetes_version&style=flat-square&logo=kubernetes&logoColor=white&color=blue&label=Kubernetes)](https://kubernetes.io)
[![Age](https://img.shields.io/endpoint?url=https%3A%2F%2Fkromgo.zimmermann.sh%2Fcluster_age_days&style=flat-square&logo=kubernetes&logoColor=white&label=Age)](https://github.com/kashalls/kromgo)
[![Uptime](https://img.shields.io/endpoint?url=https%3A%2F%2Fkromgo.zimmermann.sh%2Fcluster_uptime_days&style=flat-square&logo=kubernetes&logoColor=white&label=Uptime)](https://github.com/kashalls/kromgo)<br>
[![Nodes](https://img.shields.io/endpoint?url=https%3A%2F%2Fkromgo.zimmermann.sh%2Fcluster_node_count&style=flat-square&logo=kubernetes&logoColor=white&label=Nodes)](https://github.com/kashalls/kromgo)
[![Pods](https://img.shields.io/endpoint?url=https%3A%2F%2Fkromgo.zimmermann.sh%2Fcluster_pod_count&style=flat-square&logo=kubernetes&logoColor=white&label=Pods)](https://github.com/kashalls/kromgo)
[![CPU](https://img.shields.io/endpoint?url=https%3A%2F%2Fkromgo.zimmermann.sh%2Fcluster_cpu_usage&style=flat-square&logo=kubernetes&logoColor=white&label=CPU)](https://github.com/kashalls/kromgo)
[![Memory](https://img.shields.io/endpoint?url=https%3A%2F%2Fkromgo.zimmermann.sh%2Fcluster_memory_usage&style=flat-square&logo=kubernetes&logoColor=white&label=Memory)](https://github.com/kashalls/kromgo)
[![Alerts](https://img.shields.io/endpoint?url=https%3A%2F%2Fkromgo.zimmermann.sh%2Fcluster_alert_count&style=flat-square&logo=prometheus&logoColor=white&label=Alerts)](https://github.com/kashalls/kromgo)<br>
[![License](https://img.shields.io/github/license/alexander-zimmermann/lares?style=flat-square&color=blue)](./LICENSE)
[![Last Commit](https://img.shields.io/github/last-commit/alexander-zimmermann/lares?style=flat-square&logo=github&logoColor=white)](https://github.com/alexander-zimmermann/lares/commits/main)
[![Renovate](https://img.shields.io/badge/Renovate-enabled-brightgreen?style=flat-square&logo=renovatebot&logoColor=white)](https://docs.renovatebot.com/)
[![GitOps](https://img.shields.io/badge/GitOps-Argo%20CD-EF7B4D?style=flat-square&logo=argo&logoColor=white)](https://argo-cd.readthedocs.io/)
[![Provisioned by Omni](https://img.shields.io/badge/Provisioned%20by-Omni-ff7300?style=flat-square&logo=sidero&logoColor=white)](https://omni.siderolabs.com/)

</div>

---

## About

This is **Lares** — my personal homelab. In Roman religion, the _Lares_ were the guardian spirits of the home: of the threshold, the hearth, the household. The name fits, because what runs here isn't just infrastructure — it's a single [Proxmox VE](https://www.proxmox.com/) box tucked under the desk, running a [Talos Linux](https://www.talos.dev/) Kubernetes cluster that hosts everything from Grafana and Authentik down to the service that scrapes my solar inverter, the bridge that publishes KNX events to NATS, and the AI agents that explain what the house just did and propose fixes as pull requests. It's my playground, my production, and the place where I try things before I recommend them to colleagues.

What I care about most is that **everything is declarative end-to-end.** A git push is the only way state reaches the cluster. There is no `kubectl apply`, no `tofu apply` at 2 a.m. from my laptop, no snowflake tweaks. [Renovate](https://docs.renovatebot.com/) opens PRs when new versions drop, I merge them, [Argo CD](https://argo-cd.readthedocs.io/) rolls them out. It's boring. Boring is the point.

The part I'm most proud of is how the repo is **split into three independent layers** — `infrastructure/`, `cluster/`, `kubernetes/`. Each one solves a single problem, speaks a single tool's language, and could be lifted out and reused in isolation. Together they form the stack; apart they're still useful on their own.

## The three layers

### 🧱 Layer 1 — `infrastructure/` · Everything below the cluster

[![OpenTofu](https://img.shields.io/badge/OpenTofu-1.11+-844FBA?style=flat-square&logo=opentofu&logoColor=white)](https://opentofu.org/)
[![Proxmox](https://img.shields.io/badge/Proxmox%20VE-9.0-E57000?style=flat-square&logo=proxmox&logoColor=white)](https://www.proxmox.com/)

[OpenTofu](https://opentofu.org/), one root per product, each with its own state. [`aws/`](infrastructure/aws/README.md) holds the bucket for the state of the roots and the key that encrypts it. [`proxmox/`](infrastructure/proxmox/README.md) is the big one: the [`bpg/proxmox`](https://github.com/bpg/terraform-provider-proxmox) provider, driven by split YAML manifests. It manages the Proxmox cluster settings, node config including VLANs, OS images, templates, and the entire VM/LXC fleet — including Windows 11 VMs with TPM/Secure Boot, a dedicated management VM that hosts Omni, and a [Proxmox Backup Server](https://www.proxmox.com/en/products/proxmox-backup-server/overview) VM that a second provider, [`rfdrew/pbs`](https://github.com/rfdrew/terraform-provider-pbs), configures through its API.

**This layer has nothing to do with Kubernetes.** Each root stands on its own: an apply in one never touches another.

**Swap-out**: any IaC for any hypervisor. In `proxmox/`, replace `bpg/proxmox` with `libvirt`, `vsphere`, or a cloud provider and rewrite the `pve_*` and `pbs_*` modules. The manifest structure and cloud-init plumbing stay.

→ [Full docs](infrastructure/README.md)

### 🚀 Layer 2 — `cluster/` · Omni + Talos

[![Talos](https://img.shields.io/endpoint?url=https%3A%2F%2Fkromgo.zimmermann.sh%2Ftalos_version&style=flat-square&logo=talos&logoColor=white&color=blue&label=Talos)](https://www.talos.dev/)
[![Omni](https://img.shields.io/badge/Managed%20by-Omni-ff7300?style=flat-square&logo=sidero&logoColor=white)](https://omni.siderolabs.com/)

A cluster template and a machine-class file describe the cluster: versions, machine shapes, system extensions; a smaller `dev` template shares the same shape. [Omni](https://omni.siderolabs.com/) does the rest — hands out Talos configs, bootstraps etcd, rotates certificates, tunnels the API server past my dynamic IP.

Machine classes ([`homelab-machine-classes.yaml`](cluster/homelab-machine-classes.yaml)) are auto-provisioned: **3× control plane** (4 vCPU, 5 GB) and **3× worker** (6 vCPU, 10 GB, extra storage disk). Omni picks fresh VMs, assigns roles, done.

**Swap-out**: Omni supports [many infrastructure providers](https://docs.siderolabs.com/omni/infrastructure-and-extensions/infrastructure-providers) — libvirt, vSphere, AWS, Hetzner, bare-metal PXE. Only two fields (`providerid`, `providerdata`) are Proxmox-specific.

→ [Full docs](cluster/README.md)

### ☸️ Layer 3 — `kubernetes/` · Argo CD + Manifests

[![Argo CD](https://img.shields.io/badge/Argo%20CD-GitOps-EF7B4D?style=flat-square&logo=argo&logoColor=white)](https://argo-cd.readthedocs.io/)
[![Kustomize](https://img.shields.io/badge/Kustomize-1A73E8?style=flat-square&logo=kubernetes&logoColor=white)](https://kustomize.io/)

Standard CNCF Kubernetes manifests, grouped into `bootstrap/` (day-zero), `components/` (shared infra — ingress, cert-manager, CSI, sealed-secrets, …), and `applications/` (35+ apps). Two Argo CD `ApplicationSet`s auto-discover new folders by convention; I never hand-write an `Application` resource.

**Swap-out**: this tree is vanilla Kubernetes. Strip the `talos-ccm` bootstrap folder and it runs on k3s, kind, EKS, whatever. No Talos lock-in above the control-plane layer.

→ [Full docs](kubernetes/README.md)

> **Why I like this split:** each layer has exactly one job, exactly one tool, and a clean escape hatch. If tomorrow I fall out of love with Proxmox, I rewrite one layer. If I want to move off Omni, I rewrite another. Nothing cascades.

## Architecture

Each diagram links to its interactive version, where every node explains itself and cites the config lines it was drawn from. The sources live in [`docs/diagrams/`](docs/diagrams/).

### Stack layers

Three independent layers, top to bottom — Proxmox provisions VMs, Omni shapes them into a Talos cluster, Argo CD reconciles every app from `main`.

<p>
<a href="https://alexander-zimmermann.github.io/lares/stack-layers.html">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://alexander-zimmermann.github.io/lares/stack-layers-dark.svg" />
    <img alt="Stack layers: OpenTofu configures Proxmox, Omni shapes VMs into a Talos cluster, Argo CD reconciles every app from main" src="https://alexander-zimmermann.github.io/lares/stack-layers-light.svg" />
  </picture>
</a>
</p>

### Smart-Home data flow

NATS is the event bus. Five kinds of sources publish there: the KNX bus through knx-nats-bridge, the MQTT devices (heating, wallbox, PV) through the NATS MQTT gateway, the device bridges for Dyson, Midea and Miele, UniFi Protect through a webhook pipeline, and the diagnostics engine with what it fetches and computes (forecasts, the satellite's irradiance, the expected PV yield). redpanda-connect reads every stream and writes each message twice: as a typed row into TimescaleDB and raw as parquet into the `nats-archive` bucket on rustfs, where a nightly compactor folds the hour files into daily and monthly ones. JetStream keeps seven days as a buffer; TimescaleDB keeps raw data for a year and the hourly aggregates beyond that.

Three consumers read from there. Grafana and the MCP bridge query TimescaleDB read-only. For "what's happening right now?" the MCP bridge reads the last message per subject straight from JetStream, so live answers don't wait on the ingest cycle. The diagnostics engine measures on the hourly aggregates, writes its fault episodes back into TimescaleDB, and publishes everything else on `fault.>`, `energy.>`, `forecast.>`, `pv.>` and `episode.>`.

<p>
<a href="https://alexander-zimmermann.github.io/lares/smart-home-data-flow.html">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://alexander-zimmermann.github.io/lares/smart-home-data-flow-dark.svg" />
    <img alt="Smart-home data flow: sources publish on NATS, redpanda-connect writes to TimescaleDB and the parquet archive, Grafana, the MCP bridge and the diagnostics engine read" src="https://alexander-zimmermann.github.io/lares/smart-home-data-flow-light.svg" />
  </picture>
</a>
</p>

The KNX bus loops back into the data pipeline: every telegram the writer puts on the bus is seen by the reader on the same tunnel, republished on `knx.<ga>`, and ingested by redpanda-connect into the `knx` hypertable — so TSDB always reflects the live bus state regardless of who originated the write.

### Agent access

lares-agent-trigger picks up the `episode.>` events, has the [Hermes](https://github.com/NousResearch/hermes-agent) agent explain them, and delivers the answer to Discord and mail. Hermes and the Claude.ai connectors reach every tool server (the MCP bridge, GitHub, Grafana, UniFi, Cloudflare) only through agentgateway: one route per server, a key per Hermes profile, an Authentik login for the connectors. The model itself Hermes calls directly. The vendor servers run on read-only accounts; the only writer to GitHub is the trigger, which opens the pull requests and issues an agent run proposes, such as the scheduled changes to the fault list.

<p>
<a href="https://alexander-zimmermann.github.io/lares/agent-access.html">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://alexander-zimmermann.github.io/lares/agent-access-dark.svg" />
    <img alt="Agent access: Hermes and the Claude.ai connectors reach every tool server through agentgateway; only lares-agent-trigger writes to GitHub" src="https://alexander-zimmermann.github.io/lares/agent-access-light.svg" />
  </picture>
</a>
</p>

How a single fault episode becomes a Discord message, call by call: [From fault to message](https://alexander-zimmermann.github.io/lares/fault-to-message.html).

## Hardware

### Compute

| Component  | Spec                                                           |
| ---------- | -------------------------------------------------------------- |
| Chassis    | Lenovo ThinkStation P3 Tiny Gen 2                              |
| CPU        | Intel® Core™ Ultra 5 235T vPro® (14 cores, Arrow Lake-S, 35 W) |
| Memory     | 64 GB DDR5-6400 (2× Kingston ValueRAM 32 GB)                   |
| Storage    | 1 TB Micron 7450 PRO NVMe (ZFS, `local-zfs`)                   |
| Hypervisor | Proxmox VE 9                                                   |

### Talos VMs

Six VMs on the one Proxmox host, auto-provisioned by Omni — see [`cluster/homelab-machine-classes.yaml`](cluster/homelab-machine-classes.yaml).

| Role          | Count | vCPU | RAM   | Root  | Extra disks                    |
| ------------- | ----- | ---- | ----- | ----- | ------------------------------ |
| Control plane | 3     | 4    | 5 GB  | 32 GB | —                              |
| Worker        | 3     | 6    | 10 GB | 64 GB | 128 GB (storage) + 4 GB (swap) |

### Network

All-Ubiquiti stack — one uplink per tier, 10 GbE between switches, PoE on the edge. Six VLANs split the house by device class — Internal, Infrastructure, IoT LAN, IoT Cloud, Outdoor, Kubernetes — and the UDM firewalls between them; pods reach a zone only through Cilium's egress gateway, keyed by pod label ([ADR 0004](docs/adr/0004-network-zones-on-the-udm-egress-keys-per-pod-label.md)).

| Device                                                    | Role                                                 |
| --------------------------------------------------------- | ---------------------------------------------------- |
| EDPNET Belgium                                            | ISP (WAN)                                            |
| [UDM-Pro](https://ui.com/cloud-gateways/udm-pro)          | Gateway / firewall / Network controller              |
| [USW Pro HD 24](https://ui.com/switching/usw-pro-hd-24)   | Core switch (10 GbE uplink to UDM-Pro)               |
| [USW Pro Max 48](https://ui.com/switching/usw-pro-max-48) | Aggregation switch (10 GbE uplink to USW Pro HD 24)  |
| [USW Pro 48 PoE](https://ui.com/switching/usw-pro-48-poe) | Access switch (10 GbE uplink, PoE for APs & cameras) |
| [USP-RPS](https://ui.com/power-backup/usp-rps)            | Redundant power supply for the rack                  |
| [U7 Pro](https://ui.com/wifi/flagship/u7-pro) (5x)        | Wi-Fi 7 APs                                          |

### Storage (shared)

| Device                                      | Role                                                                  |
| ------------------------------------------- | --------------------------------------------------------------------- |
| [UNAS Pro](https://ui.com/storage/unas-pro) | 4-bay NAS — bulk storage, backups, S3 targets for PITR/object storage |

## Highlights

A quick taste of what's running — full catalog in [`kubernetes/README.md`](kubernetes/README.md#catalog):

- **GitOps everywhere** — [Argo CD](https://argo-cd.readthedocs.io/) reconciles the cluster, [Renovate](https://docs.renovatebot.com/) opens PRs for every dependency bump.
- **Immutable OS** — [Talos Linux](https://www.talos.dev/) with disk encryption, managed by [Omni](https://omni.siderolabs.com/).
- **Identity & edge** — [Authentik](https://goauthentik.io/) SSO/forward-auth, [Traefik](https://traefik.io/) with pre/post-auth middleware chains, [CrowdSec](https://www.crowdsec.net/) behavior-based IPS, [Cloudflare](https://www.cloudflare.com/) WAF.
- **Data plane** — [CloudNativePG](https://cloudnative-pg.io/) with Barman S3 PITR backups, [TimescaleDB](https://www.timescale.com/) for sensor time-series, [Redis](https://redis.io/), [RustFS](https://github.com/rustfs/rustfs) for S3-compatible object storage, [Longhorn](https://longhorn.io/) for replicated block storage, [Proxmox Backup Server](https://www.proxmox.com/en/products/proxmox-backup-server/overview) for the VMs.
- **Streaming** — [NATS](https://nats.io/) JetStream as the message bus, [Redpanda Connect](https://docs.redpanda.com/redpanda-connect/about/) fanning streams into TimescaleDB and Parquet on S3, plus bridges for KNX, Dyson, Midea and Miele.
- **Diagnostics & agents** — `lares-diagnostics-engine` turns the time series into fault episodes and PV forecasts, `lares-mcp-bridge` exposes the data to AI clients over MCP, and `lares-agent-trigger` runs the [Hermes](https://github.com/NousResearch/hermes-agent) agent that explains episodes on Discord and proposes fault-list changes as pull requests.
- **Observability** — [Prometheus](https://prometheus.io/), [Grafana](https://grafana.com/), [Loki](https://grafana.com/oss/loki/), [Tempo](https://grafana.com/oss/tempo/), [Alloy](https://grafana.com/docs/alloy/), [Gatus](https://gatus.io/), plus [kromgo](https://github.com/kashalls/kromgo) powering the badges above.

## Repository structure

```
lares/
├── infrastructure/   # Layer 1 — everything below the cluster, one OpenTofu root per product
├── cluster/          # Layer 2 — Omni cluster templates + machine classes
├── kubernetes/       # Layer 3 — Argo CD-reconciled manifests
│
├── docs/             # ADRs, agent docs, diagram sources (rendered to GitHub Pages)
├── scripts/          # What the tasks run, one folder per task file; shared modules in scripts/lib/
├── tasks/            # Taskfile includes (ai, basalte, cluster, diagnostics, infra, k8s, knx)
└── Taskfile.yaml     # Top-level entry point — `task --list`
```

First-time setup: `task initialize` installs the whole toolchain via Homebrew (kubectl, kustomize, helm, opentofu, the AWS CLI, omnictl, kubeseal, sops, age, GNU sed/coreutils, OrbStack, …) and registers the pre-commit hooks. The validate hooks install the sidecar loaders from GitHub at the deployed tags, so they need network and a uv recent enough for the Python version the bridge requires (`brew upgrade uv`). The hooks on the policy gateway's rules and on Vector's pipeline run Open Policy Agent and Vector from the images the apps deploy, so a commit of the rules, of the GA catalog or of the Vector config needs OrbStack running.

### Secrets in git

What a public repo must not show and what cannot be a SealedSecret is encrypted with [SOPS](https://github.com/getsops/sops) and [age](https://github.com/FiloSottile/age):

- the inputs of an OpenTofu root that needs credentials, `infrastructure/<root>/secrets.tfvars.sops`: the whole file, so not even a variable name shows
- the Sealed Secrets master key, `kubernetes/components/sealed-secrets-controller/base/master-key.sops.yaml`: only the key and the certificate, the file stays YAML

The tasks decrypt a file for the one command that reads it, so neither file lies decrypted in the repo. Plaintext that still reaches the disk, git-ignored: the `secret.yaml` files that `task k8s:seal` seals. The state and the saved plan of an OpenTofu root are encrypted with a key from AWS KMS ([State](infrastructure/README.md#state)). [`.sops.yaml`](.sops.yaml) names the age key every new file is encrypted for.

That leaves one secret, the age key. Whoever holds it can read everything encrypted here.

- **Working copy** in the login keychain, where the Taskfile reads it (`SOPS_AGE_KEY_CMD`), so no key file sits on disk. On a new machine, put the key from the second copy there:

  ```sh
  security add-generic-password -s sops-age -a lares -w '<key>'
  ```

- **Second copy** as an entry in the Passwords app: the login keychain does not sync through iCloud, the Passwords app does.

A new key comes from `age-keygen`, straight into the keychain without showing on screen:

```sh
security add-generic-password -s sops-age -a lares -w "$(age-keygen 2>/dev/null | grep '^AGE-SECRET-KEY-')"
```

To change an encrypted file outside a task, give `sops` the same command:

```sh
export SOPS_AGE_KEY_CMD='security find-generic-password -s sops-age -a lares -w'
sops edit infrastructure/proxmox/secrets.tfvars.sops
```

### Tasks and hooks

`task` lists what you run yourself: tasks that turn an export from outside (ETS, Basalte Studio) into files, and tasks that work on the cluster, checks of its live state included. Every check of the repo or of an export is a pre-commit hook; without the export it skips. A hook's task has no `desc`, so `task` leaves it out (`task --list-all` shows it).

### Rendered files

Two pre-commit hooks write files from a declaration. Edit the declaration, never the rendered file: each opens with a `generated by …, do not edit` line, and a commit whose rendered files a hook changed stops once, to be added. Paths are below `kubernetes/applications/`.

- **`ai:create-harness-config`**: the trigger's generator, at the tag the trigger deploys
  - Reads `lares-agent-trigger/base/config/use-cases.yaml` and `persons.yaml`, and `hermes/base/config/settings.yaml`
  - Writes Hermes's `config/config.yaml`, `profiles/` and `env-template.yaml`, the agent gateway's `config/routes.values.yaml`, Authentik's `blueprints/persons.yaml` and Open WebUI's `config/connections.values.yaml`
- **`knx:create-ga-mappings`**: `scripts/knx/generate_ga_mappings.py`
  - Reads `knx-nats-bridge/base/config/ga-catalog.yaml`, the device bridges' configs and the engine's `faults.yaml` with the `site.yaml` beside it
  - Writes `knx-nats-bridge/base/ga-mappings/*.yaml`

Each of the three layer directories has its own detailed README:

- [**infrastructure/README.md**](infrastructure/README.md)
- [**cluster/README.md**](cluster/README.md)
- [**kubernetes/README.md**](kubernetes/README.md)

## Acknowledgements

Standing on the shoulders of giants. This setup borrows patterns and inspiration from:

- [buroa/home-ops](https://github.com/buroa/home-ops) — the kromgo badge idea, the dependency checks in the Renovate review prompt and a lot of stylistic cues.
- [billimek/k8s-gitops](https://github.com/billimek/k8s-gitops) — the Renovate review prompt in `.claude/skills/review-renovate/`.
- The [home-operations](https://github.com/home-operations) community.

## License

See [LICENSE](LICENSE).
