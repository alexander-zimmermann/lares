###############################################################################
## Runs ../../port_vlans.awk on a fixture, for port_vlans.tftest.hcl
###############################################################################
terraform {
  required_providers {
    external = {
      source = "hashicorp/external"
    }
  }
}

variable "fixture" {
  description = "File under tests/fixtures/ that stands in for /etc/network/interfaces"
  type        = string
}

variable "ports" {
  description = "Bridge ports, space-separated, as the module passes them"
  type        = string
}

variable "pvid" {
  description = "Native VLAN of the ports; empty leaves the line alone"
  type        = string
  default     = ""
}

variable "vids" {
  description = "VLAN ids of the ports; empty leaves the line alone"
  type        = string
  default     = ""
}

data "external" "awk" {
  ## The values come in as the JSON query on stdin; empty arguments would get lost in program
  program = ["bash", "-c", <<-BASH
    eval "$(jq -r '@sh "ports=\(.ports) pvid=\(.pvid) vids=\(.vids) prog=\(.prog) file=\(.file)"')"
    awk -v ports="$ports" -v pvid="$pvid" -v vids="$vids" -f "$prog" "$file" | jq -Rs '{out: .}'
  BASH
  ]
  query = {
    ports = var.ports
    pvid  = var.pvid
    vids  = var.vids
    prog  = abspath("${path.module}/../../port_vlans.awk")
    file  = abspath("${path.module}/../fixtures/${var.fixture}")
  }
}

output "out" {
  description = "The file as the SSH step would stage it"
  value       = data.external.awk.result.out
}
