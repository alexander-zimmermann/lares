###############################################################################
## Provider packages
###############################################################################
terraform {
  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.127.0"
    }
  }
}


###############################################################################
## Basic settings
###############################################################################
resource "proxmox_virtual_environment_time" "this" {
  node_name = var.node
  time_zone = var.timezone
}

resource "proxmox_virtual_environment_dns" "this" {
  node_name = var.node
  domain    = var.dns_search_domain
  servers   = var.dns_servers
}


###############################################################################
## APT repositories
###############################################################################
## Enable no subscription repository
resource "proxmox_apt_standard_repository" "no_subscription" {
  node   = var.node
  handle = "no-subscription"
}

resource "proxmox_apt_repository" "enable_no_subscription" {
  node      = proxmox_apt_standard_repository.no_subscription.node
  file_path = proxmox_apt_standard_repository.no_subscription.file_path
  index     = proxmox_apt_standard_repository.no_subscription.index
  enabled   = var.enable_no_subscription_repository
}


## Disable enterprise repository
data "proxmox_apt_standard_repository" "enterprise" {
  handle = "enterprise"
  node   = var.node
}

resource "proxmox_apt_repository" "enable_enterprise" {
  node      = data.proxmox_apt_standard_repository.enterprise.node
  file_path = data.proxmox_apt_standard_repository.enterprise.file_path
  index     = data.proxmox_apt_standard_repository.enterprise.index
  enabled   = var.enable_enterprise_repository
}

## Disable ceph repository
data "proxmox_apt_standard_repository" "ceph" {
  handle = "ceph-squid-enterprise"
  node   = var.node
}

resource "proxmox_apt_repository" "enable_ceph" {
  node      = data.proxmox_apt_standard_repository.ceph.node
  file_path = data.proxmox_apt_standard_repository.ceph.file_path
  index     = data.proxmox_apt_standard_repository.ceph.index
  enabled   = var.enable_ceph_repository
}


###############################################################################
## Subscription Key
###############################################################################
## Without a key, the one on the node is deleted
resource "terraform_data" "subscription" {
  triggers_replace = [
    var.proxmox_subscription_key
  ]

  connection {
    type        = "ssh"
    host        = var.ssh_hostname
    user        = var.ssh_username
    port        = var.ssh_port
    private_key = file(pathexpand(var.ssh_private_key))
    timeout     = "60s"
  }

  provisioner "remote-exec" {
    inline = [
      var.proxmox_subscription_key != "" ? "sudo -n /usr/bin/pvesubscription set ${var.proxmox_subscription_key}" : "sudo -n /usr/bin/pvesubscription delete"
    ]
  }
}


###############################################################################
## Subscription nag
###############################################################################
## PVE has no API for it, so it is applied over SSH: an APT hook patches the nag out of the desktop and the
## mobile UI after every package install or upgrade. pve-remove-nag.sh is taken over unchanged from
## https://community-scripts.org/scripts/post-pve-install
## Each sudo call must match a line in /etc/sudoers.d/opentofu word for word (see the README); -n fails instead of prompting.
locals {
  nag_script_path = "/tmp/subscription_nag.sh"
  nag_hook        = "/etc/apt/apt.conf.d/no-nag-script"
  nag_patch       = "/usr/local/bin/pve-remove-nag.sh"
  toolkit_js      = "/usr/share/javascript/proxmox-widget-toolkit/proxmoxlib.js"
  mobile_tpl      = "/usr/share/pve-yew-mobile-gui/index.html.tpl"

  ## The mobile UI is WebAssembly, which sed cannot patch, so a script in its page gives every node without
  ## a support level one. The reinstall runs the hook right away, or restores the originals. apt only warns
  ## when it cannot reinstall, and a sed may stop matching one day, so the last lines check the result.
  nag_script = <<-BASH
    #!/usr/bin/env bash
    set -euo pipefail
    %{if var.disable_subscription_nag}
    sudo -n tee ${local.nag_patch} >/dev/null <<'PATCH'
    #!/bin/sh
    WEB_JS=${local.toolkit_js}
    if [ -s "$WEB_JS" ] && ! grep -q NoMoreNagging "$WEB_JS"; then
        echo "Patching Web UI nag..."
        sed -i -e "/data\.status/ s/!//" -e "/data\.status/ s/active/NoMoreNagging/" "$WEB_JS"
    fi

    MOBILE_TPL=${local.mobile_tpl}
    if [ -s "$MOBILE_TPL" ] && ! grep -q NoMoreNagging "$MOBILE_TPL"; then
        echo "Patching Mobile UI nag..."
        sed -i '/<head>/r /dev/stdin' "$MOBILE_TPL" <<'HTML'
      <script>
        // NoMoreNagging
        const nativeFetch = window.fetch.bind(window);
        window.fetch = async (...args) => {
          const res = await nativeFetch(...args);
          const path = new URL(String(args[0]?.url ?? args[0]), location.href).pathname;
          if (!['/api2/json/nodes', '/api2/extjs/nodes'].includes(path)) return res;
          const body = await res.clone().json().catch(() => null);
          if (!Array.isArray(body?.data)) return res;
          body.data.forEach((node) => { if (!node.level) node.level = 'NoMoreNagging'; });
          return new Response(JSON.stringify(body), { status: res.status, headers: res.headers });
        };
      </script>
    HTML
    fi
    PATCH
    sudo -n tee ${local.nag_hook} >/dev/null <<'HOOK'
    DPkg::Post-Invoke { "sh ${local.nag_patch}"; };
    HOOK
    %{else}
    sudo -n rm -f ${local.nag_hook} ${local.nag_patch}
    %{endif}
    sudo -n apt-get update -qq
    sudo -n apt-get install -y -qq --reinstall proxmox-widget-toolkit pve-yew-mobile-gui
    %{if var.disable_subscription_nag}
    for file in ${local.toolkit_js} ${local.mobile_tpl}; do
      grep -q NoMoreNagging "$file" || { echo "the subscription nag is still in $file" >&2; exit 1; }
    done
    %{endif}
  BASH
}

resource "terraform_data" "subscription_nag" {
  triggers_replace = [sha256(local.nag_script)]

  ## apt-get update reads every source, so the repositories and the subscription must be settled first
  depends_on = [
    proxmox_apt_repository.enable_no_subscription,
    proxmox_apt_repository.enable_enterprise,
    proxmox_apt_repository.enable_ceph,
    terraform_data.subscription,
  ]

  connection {
    type        = "ssh"
    host        = var.ssh_hostname
    user        = var.ssh_username
    port        = var.ssh_port
    private_key = file(pathexpand(var.ssh_private_key))
    timeout     = "60s"
  }

  provisioner "file" {
    content     = local.nag_script
    destination = local.nag_script_path
  }

  provisioner "remote-exec" {
    inline = ["/usr/bin/env bash ${local.nag_script_path}"]
  }
}


###############################################################################
## Local storage content types
###############################################################################
locals {
  content_types = join(",", sort(tolist(var.local_content_types)))
  script_path   = "/tmp/local_content_types.sh"
  log_output    = "/tmp/local_content_types.log"

  local_content_types_script = <<-BASH
    #!/usr/bin/env bash
    set -euo pipefail

    # Send everything to the log file
    exec > ${local.log_output} 2>&1

    # Log every command executed, with timestamp and source info
    trap 'printf "+ [%(%F %T)T] %s:%d: %s\n" -1 "$(basename -- "$BASH_SOURCE")" "$LINENO" "$BASH_COMMAND" >&2' DEBUG

    sudo /usr/sbin/pvesm set local --content ${local.content_types}
  BASH
}

resource "terraform_data" "local_content_types" {
  ## Re-execute if any attribute changes
  triggers_replace = [
    ## only re-runs when the membership changes (not the order)
    local.content_types
  ]

  connection {
    type        = "ssh"
    host        = var.ssh_hostname
    user        = var.ssh_username
    port        = var.ssh_port
    private_key = file(pathexpand(var.ssh_private_key))
    timeout     = "60s"
  }

  provisioner "file" {
    content     = local.local_content_types_script
    destination = local.script_path
  }

  provisioner "remote-exec" {
    inline = [
      "chmod +x ${local.script_path}",
      "/usr/bin/env bash ${local.script_path}"
    ]
  }

  provisioner "local-exec" {
    command = "scp -o StrictHostKeyChecking=no -i ${var.ssh_private_key} -P ${var.ssh_port} ${var.ssh_username}@${var.ssh_hostname}:${local.log_output} ${local.log_output}"
  }
}

data "external" "local_content_type_output" {
  depends_on = [terraform_data.local_content_types]
  program    = ["bash", "-c", "cat ${local.log_output}| jq -R -s '{output: .}'"]
}


###############################################################################
## SMART exporter
###############################################################################
## Disk health for Prometheus: the Talos VMs see no physical disks, so the exporter runs on the host.
## Debian ships it in backports only; apt takes nothing else from there unless asked with -t.
## Each sudo call must match a line in /etc/sudoers.d/opentofu word for word (see the README); -n fails instead of prompting.
locals {
  smartctl_exporter_script_path = "/tmp/smartctl_exporter.sh"
  smartctl_exporter_script      = <<-BASH
    #!/usr/bin/env bash
    set -euo pipefail
    codename="$(awk -F= '$1 == "VERSION_CODENAME" { print $2 }' /etc/os-release)"
    printf 'Types: deb\nURIs: http://deb.debian.org/debian\nSuites: %s-backports\nComponents: main\nSigned-By: /usr/share/keyrings/debian-archive-keyring.gpg\n' "$codename" \
      | sudo -n tee /etc/apt/sources.list.d/debian-backports.sources >/dev/null
    sudo -n apt-get update -qq
    sudo -n apt-get install -y -qq -t "$codename-backports" prometheus-smartctl-exporter
    sudo -n systemctl enable --now smartctl_exporter.service
  BASH
}

resource "terraform_data" "smartctl_exporter" {
  triggers_replace = [sha256(local.smartctl_exporter_script)]

  ## apt-get update reads every source, so the repositories and the subscription must be settled first
  depends_on = [
    proxmox_apt_repository.enable_no_subscription,
    proxmox_apt_repository.enable_enterprise,
    proxmox_apt_repository.enable_ceph,
    terraform_data.subscription,
    ## Both take the dpkg lock
    terraform_data.subscription_nag,
  ]

  connection {
    type        = "ssh"
    host        = var.ssh_hostname
    user        = var.ssh_username
    port        = var.ssh_port
    private_key = file(pathexpand(var.ssh_private_key))
    timeout     = "60s"
  }

  provisioner "file" {
    content     = local.smartctl_exporter_script
    destination = local.smartctl_exporter_script_path
  }

  provisioner "remote-exec" {
    inline = ["/usr/bin/env bash ${local.smartctl_exporter_script_path}"]
  }
}
