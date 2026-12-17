# Infrastructure — everything below the cluster

[![OpenTofu](https://img.shields.io/badge/OpenTofu-1.11+-844FBA?style=flat-square&logo=opentofu&logoColor=white)](https://opentofu.org/)

> **Layer 1 of [the Lares stack](../README.md).** Everything the cluster stands on, as [OpenTofu](https://opentofu.org/). It has zero dependency on Kubernetes.

## One root per product

Each folder here is one OpenTofu root, named after the product it manages. A root has its own providers and its own state, so an apply in one never touches another.

| Root                            | Manages                                                                                                                       |
| ------------------------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| [`aws/`](aws/README.md)         | The AWS account: the bucket for the state of the roots and the key that encrypts it                                           |
| [`proxmox/`](proxmox/README.md) | Proxmox VE and the Proxmox Backup Server: cluster settings, nodes, images, templates, the VM/LXC fleet, the PBS configuration |

## Inputs

A root that needs credentials or keys keeps them in `secrets.tfvars.sops`: in git, encrypted as a whole with SOPS ([Secrets in git](../README.md#secrets-in-git)). The tasks hand tofu the decrypted file for one command at a time. A root without such inputs, like `aws/`, has no such file.

## State

Every root keeps its state in the S3 bucket `lares-tofu-state` under `<root>/terraform.tfstate`, as its `state.tf` says. A root encrypts state and plan with a key from AWS KMS before it writes them, and a lock file in the bucket keeps two runs apart. Bucket and key belong to [`aws/`](aws/README.md).

Reading or writing a state needs the AWS session: `aws sso login --profile lares` ([Login](aws/README.md#login)). No state lies on the laptop; the saved plan `tfplan` does, encrypted.

## Usage

A task that works on a root takes it as its argument, with no default:

```sh
task infra:status -- aws
task infra:create -- proxmox
```

Each root's README lists the tasks that apply to it. `task infra:sync-pbs-tokens` is about the Backup Server only and takes no argument.

## Adding a root

Create a folder named after the product. Copy [`aws/state.tf`](aws/state.tf) into it and change `key` to `<root>/terraform.tfstate`, so the root starts with its state in the bucket, encrypted. A pre-commit hook (`infra:validate-state-keys`) stops a commit in which a root has no `state.tf` or a `key` that does not name its folder. CI runs `tofu fmt`, `tofu init` and `tofu validate` on every folder here, so a new root needs no workflow change, and the tasks take the new folder as their argument.

## License

See [../LICENSE](../LICENSE).
