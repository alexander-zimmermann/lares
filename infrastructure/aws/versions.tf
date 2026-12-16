terraform {
  required_version = ">= 1.11.0" # OpenTofu

  required_providers {
    aws = {
      ## https://search.opentofu.org/provider/hashicorp/aws/latest
      source  = "hashicorp/aws"
      version = "6.75.0"
    }
  }
}
