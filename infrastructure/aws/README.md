# AWS — the account off-site

[![OpenTofu](https://img.shields.io/badge/OpenTofu-1.11+-844FBA?style=flat-square&logo=opentofu&logoColor=white)](https://opentofu.org/)
[![Provider](https://img.shields.io/badge/Provider-hashicorp%2Faws-blue?style=flat-square)](https://github.com/hashicorp/terraform-provider-aws)

> **One root of [Layer 1](../README.md) of [the Lares stack](../../README.md).** The AWS account, everything in `eu-central-1` (Frankfurt). It holds what must not sit in the house: first of all the state of the OpenTofu roots.

## What this does

- **The state bucket** `lares-tofu-state`: versioned, closed to the public, old versions gone after 90 days. A root keeps its state there under `<root>/terraform.tfstate`.
- **The state key** `alias/lares-tofu-state` in KMS: a root encrypts its state and its plan with it before they leave the laptop. AWS rotates it once a year.

Today this root is the only one that does; `proxmox/` still keeps its state on the laptop.

Bucket and key cannot be destroyed from here (`prevent_destroy`), so `task infra:delete -- aws` stops with an error.

The root is a handful of resources, so it is plain HCL without the YAML manifests of `proxmox/`.

## Directory layout

```
infrastructure/aws/
├── main.tf         # The state bucket and the state key
├── providers.tf    # Region and profile
├── state.tf        # Where this root keeps its state; the pattern for a new root
└── versions.tf     # OpenTofu + provider versions
```

## The account, by hand

OpenTofu needs a login before it can create anything, so the account and the way in are set up once in the console:

| What                | Setting                                                                              |
| ------------------- | ------------------------------------------------------------------------------------ |
| Account             | `lares`; the root user has MFA and no access keys                                    |
| IAM Identity Center | organization instance in `eu-central-1`; AWS creates the organization for it         |
| Group               | `admins`, with the owner in it                                                       |
| Permission set      | `AdministratorAccess` (the predefined one), session 8 hours, assigned to the account |

The root user is for emergencies. Daily work goes through Identity Center, which hands out credentials that expire.

## Login

Once per laptop, `aws configure sso` writes the profile the roots name:

| Prompt                    | Answer                                                  |
| ------------------------- | ------------------------------------------------------- |
| SSO session name          | `lares`                                                 |
| SSO start URL             | the access portal URL from the Identity Center settings |
| SSO region                | `eu-central-1`                                          |
| Role                      | `AdministratorAccess`                                   |
| Default client Region     | `eu-central-1`                                          |
| CLI default output format | `json`                                                  |
| Profile name              | `lares`                                                 |

When the session has expired:

```sh
aws sso login --profile lares
```

Provider, backend and key provider all name `profile = "lares"`, so a bare `tofu` in this folder never works on another account of the laptop's AWS config.

## Usage

From the repo root:

| Task                       | What it does                             |
| -------------------------- | ---------------------------------------- |
| `task infra:init -- aws`   | `tofu init`: download the provider.      |
| `task infra:status -- aws` | `tofu plan`: dry-run, drift check.       |
| `task infra:create -- aws` | `tofu apply` of the plan `status` wrote. |

The root has no secret inputs, so there is no `secrets.tfvars.sops`.

## From zero

With the account and the login in place but no bucket yet, the root first creates bucket and key with its state on the laptop, then moves the state into the bucket. From `infrastructure/aws/`:

```sh
mv state.tf state.tf.later
tofu init && tofu apply
mv state.tf.later state.tf
```

The state on the laptop is not encrypted, and `state.tf` refuses to read such a state. For this one move, add a method `unencrypted` and name it as the fallback of `state` and `plan` in place of `enforced = true`:

```hcl
    method "unencrypted" "migrate" {}

    state {
      method = method.aes_gcm.state

      fallback {
        method = method.unencrypted.migrate
      }
    }

    plan {
      method = method.aes_gcm.state

      fallback {
        method = method.unencrypted.migrate
      }
    }
```

```sh
tofu init -migrate-state
git checkout state.tf
tofu plan
rm terraform.tfstate terraform.tfstate.backup
```

`tofu plan` shows no changes, and the state lies encrypted in the bucket.

## Cost

About $1 a month for the KMS key. The bucket holds a few kilobytes and costs cents.

## License

See [../../LICENSE](../../LICENSE).
