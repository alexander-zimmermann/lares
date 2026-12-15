# Infrastructure — everything below the cluster

[![OpenTofu](https://img.shields.io/badge/OpenTofu-1.11+-844FBA?style=flat-square&logo=opentofu&logoColor=white)](https://opentofu.org/)

> **Layer 1 of [the Lares stack](../README.md).** Everything the cluster stands on, as [OpenTofu](https://opentofu.org/). It has zero dependency on Kubernetes.

## One root per product

Each folder here is one OpenTofu root, named after the product it manages. A root has its own providers and its own state, so an apply in one never touches another.

| Root                            | Manages                                                                                                                       |
| ------------------------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| [`proxmox/`](proxmox/README.md) | Proxmox VE and the Proxmox Backup Server: cluster settings, nodes, images, templates, the VM/LXC fleet, the PBS configuration |

## Inputs

A root keeps its inputs, the credentials and keys it cannot work without, in `secrets.tfvars.sops`: in git, encrypted as a whole with SOPS ([Secrets in git](../README.md#secrets-in-git)). The tasks hand tofu the decrypted file for one command at a time.

## Usage

The `task infra:*` tasks work on `proxmox/`; its README lists them.

## Adding a root

Create a folder named after the product. CI runs `tofu fmt`, `tofu init` and `tofu validate` on every folder here, so a new root needs no workflow change.

## License

See [../LICENSE](../LICENSE).
