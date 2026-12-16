###############################################################################
## AWS provider
###############################################################################

## The profile is named here, so tofu never works on another account of the laptop's AWS config
provider "aws" {
  region  = "eu-central-1"
  profile = "lares"
}
