###############################################################################
## Where this root keeps its state
###############################################################################

terraform {
  ## The state lies in the bucket of the aws root, locked by a lock file beside it
  backend "s3" {
    bucket       = "lares-tofu-state"
    key          = "proxmox/terraform.tfstate"
    region       = "eu-central-1"
    profile      = "lares"
    use_lockfile = true
  }

  ## State and plan are encrypted with a data key from KMS before they are written anywhere
  encryption {
    key_provider "aws_kms" "state" {
      kms_key_id = "alias/lares-tofu-state"
      region     = "eu-central-1"
      profile    = "lares"
      key_spec   = "AES_256"
    }

    method "aes_gcm" "state" {
      keys = key_provider.aws_kms.state
    }

    state {
      method   = method.aes_gcm.state
      enforced = true
    }

    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }
}
