# Proxmox — PVE and PBS IaC

[![OpenTofu](https://img.shields.io/badge/OpenTofu-1.11+-844FBA?style=flat-square&logo=opentofu&logoColor=white)](https://opentofu.org/)
[![Proxmox](https://img.shields.io/badge/Proxmox%20VE-9.0-E57000?style=flat-square&logo=proxmox&logoColor=white)](https://www.proxmox.com/)
[![Provider](https://img.shields.io/badge/Provider-bpg%2Fproxmox-blue?style=flat-square)](https://github.com/bpg/terraform-provider-proxmox)

> **One root of [Layer 1](../README.md) of [the Lares stack](../../README.md).** Pure Proxmox IaC — manages cluster-wide settings, nodes, images, templates, and the VM/LXC fleet. It has zero dependency on Kubernetes. I could rip out everything above this root and still have a perfectly usable "IaC for Proxmox" setup.

## What this does

I describe my Proxmox setup in YAML manifests, `locals.tf` stitches them together, and [OpenTofu](https://opentofu.org/) plus the [`bpg/proxmox`](https://github.com/bpg/terraform-provider-proxmox) provider make it happen (the Backup Server side uses [`rfdrew/pbs`](https://github.com/rfdrew/terraform-provider-pbs)). That covers:

- **Cluster-wide config** — ACME for PVE UI certs, backup jobs to PBS, hardware mappings (USB), users, OIDC realms (the default login goes through Layer-3 Authentik; the `pve` realm stays as break-glass).
- **Per-node config** — repositories, network, optional subscription keys, the subscription nag, and the SMART exporter for Prometheus (Debian backports); the last three over SSH.
- **OS images** — declarative download + SHA-256/SHA-512 checksum verification (Debian Trixie, Ubuntu Noble/Plucky, Windows 11 25H2 + virtio).
- **Cloud-init modules** — reusable blocks for users, vendor bootstrap, network.
- **Templates** — VM and LXC templates (hardware shapes, OS type).
- **Fleet** — actual VMs and containers instantiated from templates.
- **Backup Server** — configuration of the running PBS (one of the fleet VMs): OIDC realm, datastores, users, tokens, ACLs, verify, prune and sync jobs, ACME and the APT repositories through its API; the subscription nag over SSH. Cloud-init only installs the package, sets up disks and mounts, and sets the root password.

Specials worth calling out:

- **Deterministic MAC addresses** — `02:01:00:XX:XX:XX` for VMs, `02:02:00:XX:XX:XX` for LXCs (derived from their IDs). Stable DHCP leases across rebuilds.
- **Windows 11 support** — UEFI, TPM 2.0, Secure Boot with pre-enrolled keys, Q35, VirtIO driver ISO.
- **Omni host VM** — one of the VMs (`cluster_mgmt_01`) runs [Omni](https://omni.siderolabs.com/) in Docker Compose via cloud-init. Talos VMs themselves are **not** provisioned here — Omni creates and manages them through its own Proxmox infra provider ([Layer 2](../../cluster/README.md)).

## Directory layout

```
infrastructure/proxmox/
├── main.tf                 # Module wiring
├── locals.tf               # Manifest merging + computed defaults
├── variables.tf            # Input variables (credentials, secrets)
├── outputs.tf
├── providers.tf            # Provider configuration (PVE API endpoints)
├── state.tf                # State in the bucket of the aws root, encrypted
├── versions.tf             # OpenTofu + provider versions
├── secrets.tfvars.sops     # Inputs, SOPS-encrypted
├── terraform.tfvars.example
├── manifest/               # YAML — the source of truth
│   ├── 00-cluster/         #   PVE connection, ACME, backup jobs, PBS storage, users, OIDC realms
│   ├── 10-pve-node/        #   Node core settings, repos, network
│   ├── 20-image/           #   OS images with checksums
│   ├── 30-cloud-init/      #   Reusable cloud-init modules
│   ├── 40-template/        #   VM / LXC templates
│   ├── 50-fleet/           #   Actual VM / container instances
│   └── 60-pbs/             #   PBS connection, OIDC realms, host settings, datastores, users, jobs, ACME
├── modules/                # Reusable OpenTofu modules
│   ├── 00-pve-cluster-*    #   cluster-scope
│   ├── 10-pve-node-*       #   node-scope
│   ├── 20-image
│   ├── 30-cloud-init
│   ├── 40-template-{vm,lxc}
│   ├── 50-fleet-{vm,lxc}
│   └── 60-pbs-*            #   Backup Server scope (rfdrew/pbs, SSH)
└── templates/              # .tftpl files rendered into cloud-init (env files, scripts)
```

The numeric prefixes (`00-` through `60-`) match between `manifest/` and `modules/` so the data flow is obvious — a `50-fleet` YAML references a `40-template` which references a `20-image`, etc. `60-pbs` sits above the fleet because it configures software *inside* one of the VMs.

## Example: declaring an OS image

```yaml
# manifest/20-image/image.yaml
image:
  vm_debian_trixie:
    image_type: import
    image_url: https://cloud.debian.org/images/cloud/trixie/20260327-2429/debian-13-genericcloud-amd64-20260327-2429.qcow2
    image_filename: debian-13-genericcloud-amd64.qcow2
    image_checksum: 09559ec27d263997827dd8cddf76e97ea8e0f1803380aa501ea7eaa4b4968cd76ffef4ec7eb07ef1a9ccbeb0925a5020492ea9ed53eb167d62f3a2285039912c
    image_checksum_algorithm: sha512
```

`locals.tf` pulls every `manifest/20-image/*.yaml` in, merges them, and passes the map to the `20-image` module which handles the actual download + verification. Images only matter for a rebuild (running VMs update through apt), so `image_url` and `image_checksum` are bumped by hand before one — see [`image.yaml`](manifest/20-image/image.yaml) for the live catalog.

## Usage

From the repo root (uses [go-task](https://taskfile.dev)):

| Task                           | What it does                                                                                                                     |
| ------------------------------ | -------------------------------------------------------------------------------------------------------------------------------- |
| `task infra:init -- proxmox`   | `tofu init` — download providers. Run once or after provider updates.                                                            |
| `task infra:status -- proxmox` | `tofu plan` — dry-run, drift check.                                                                                              |
| `task infra:create -- proxmox` | `tofu apply` — zero-to-hero. Builds everything declared in the manifests.                                                        |
| `task infra:delete -- proxmox` | `tofu destroy` — tears everything down.                                                                                          |
| `task infra:show -- proxmox`   | Print OpenTofu outputs.                                                                                                          |
| `task infra:sync-pbs-tokens`   | Copy the PBS tokens from the state into the secrets of the apps that use them and seal those. Run after PBS issued a token anew. |

## Prerequisites

- **Proxmox VE 9.0+**, API reachable on port 8006.
- **DHCP** on the VM network (MAC addresses are deterministic, IPs come from your router).
- **OpenTofu** ≥ 1.11 on your workstation (`omnictl`/`talosctl` are only needed from [Layer 2](../../cluster/README.md) on).
- **[SOPS](https://github.com/getsops/sops) and the age key** ([Secrets in git](../../README.md#secrets-in-git)): the tasks decrypt the inputs with it.
- **An AWS session** (`aws sso login --profile lares`): the state lies in the bucket of [`aws/`](../aws/README.md), encrypted with its key ([State](../README.md#state)).
- **`secrets.tfvars.sops`**, the inputs, encrypted as a whole. Decrypted, it is a tfvars file:

  ```hcl
  pve_cluster_token_id     = "…"
  pve_cluster_token_secret = "…"
  pve_cluster_password     = "…"  # optional, for console access
  pve_node_core_subscription_keys = {  # only for nodes with a subscription
    pve-1 = "…"
  }
  ```

  See [`terraform.tfvars.example`](terraform.tfvars.example) for the full shape. `sops edit secrets.tfvars.sops` changes a value.

- **SSH user `opentofu` on each PVE node**, with the public half of `~/.ssh/proxmox_opentofu` in its `authorized_keys` and these sudo rules in `/etc/sudoers.d/opentofu` (edit with `visudo -f`). Each rule names one exact command, so a step whose command is not listed fails at `sudo -n` instead of waiting for a password. The `trixie-backports` line follows the Debian release; change it when PVE moves to the next release.

  ```
  opentofu ALL=(root) NOPASSWD: /usr/sbin/pvesm
  opentofu ALL=(root) NOPASSWD: /usr/sbin/qm
  opentofu ALL=(root) NOPASSWD: /usr/bin/pvenode
  opentofu ALL=(root) NOPASSWD: /usr/bin/pvesubscription
  opentofu ALL=(root) NOPASSWD: /usr/bin/tee /var/lib/vz/*
  opentofu ALL=(root) NOPASSWD: /usr/bin/tee /usr/local/bin/pve-remove-nag.sh
  opentofu ALL=(root) NOPASSWD: /usr/bin/tee /etc/apt/apt.conf.d/no-nag-script
  opentofu ALL=(root) NOPASSWD: /usr/bin/rm -f /etc/apt/apt.conf.d/no-nag-script /usr/local/bin/pve-remove-nag.sh
  opentofu ALL=(root) NOPASSWD: /usr/bin/apt-get install -y -qq --reinstall proxmox-widget-toolkit pve-yew-mobile-gui
  opentofu ALL=(root) NOPASSWD: /usr/bin/tee /etc/apt/sources.list.d/debian-backports.sources
  opentofu ALL=(root) NOPASSWD: /usr/bin/apt-get update -qq
  opentofu ALL=(root) NOPASSWD: /usr/bin/apt-get install -y -qq -t trixie-backports prometheus-smartctl-exporter
  opentofu ALL=(root) NOPASSWD: /usr/bin/systemctl enable --now smartctl_exporter.service
  opentofu ALL=(root) NOPASSWD: /usr/bin/tee /etc/network/interfaces.new
  ```

## Swapping the hypervisor

The Proxmox-specific bits are confined to the `bpg/proxmox` provider and the `pve_*` module namespaces. Everything else (cloud-init generation, image catalog, manifest merging, the `60-pbs` layer — PBS is a guest, not the hypervisor) is generic Terraform/OpenTofu. Swapping to another hypervisor means:

1. Replace `bpg/proxmox` in [`versions.tf`](versions.tf) with your provider of choice (libvirt, vsphere, …).
2. Rewrite the `10-pve-node-*`, `40-template-{vm,lxc}`, `50-fleet-{vm,lxc}` modules against the new provider's resources.
3. Keep `20-image`, `30-cloud-init`, `locals.tf`, and the manifest structure — they're portable.

Is it a weekend project? Yes. Is it doable? Also yes.

## Troubleshooting

**Talos nodes show up as `NotReady`.**
Check the [Omni dashboard](https://omni.siderolabs.com/). Probably machine classes aren't registered yet — run `task cluster:init`.

**`tofu taint` doesn't trigger a rebuild.**
`task infra:status -- proxmox` generates a plan file (`tfplan`). `task infra:create -- proxmox` applies that file. If you ran `taint` after generating the plan, rerun `task infra:status -- proxmox` first.

**A secret in cloud-init needs to change without rebuilding the VM.**
Cloud-init values are embedded at VM creation time. For post-boot secret rotation, use a real config-management path (Ansible, SSM, etc.) — this layer isn't the right tool.

**The Backup Server VM needs a rebuild.**
Its only datastore lives on the UNAS share, so a rebuild loses no backups. From `infrastructure/proxmox/`, replace the VM on its own, then apply the rest, each time with the inputs from SOPS (`SOPS_AGE_KEY_CMD` set as in [Secrets in git](../../README.md#secrets-in-git)) and an AWS session; the second apply finds the PBS objects gone and creates them again, adopts the chunk store on the share and reruns the subscription-nag patch:

```sh
sops exec-file secrets.tfvars.sops 'tofu apply -var-file={} -replace=module.fleet_vm[\"backup_server_01\"].proxmox_virtual_environment_vm.vm -target=module.fleet_vm[\"backup_server_01\"]'
sops exec-file secrets.tfvars.sops 'tofu apply -var-file={} -replace=module.pbs_core.terraform_data.pbs_core'
task infra:sync-pbs-tokens
```

PBS issues new API tokens on a rebuild; the task copies them into the sealed secrets of the apps that use them.

## License

See [../../LICENSE](../../LICENSE).
