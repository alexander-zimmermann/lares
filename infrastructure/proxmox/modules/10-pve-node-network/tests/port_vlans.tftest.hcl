## port_vlans.awk rewrites the uplink's stanza of the host network: a wrong line cuts the host or its guests off once the change is applied

run "stages_vids_under_pvid_and_leaves_other_stanzas" {
  command = plan
  module {
    source = "./tests/port_vlans"
  }
  variables {
    fixture = "pve-1.interfaces"
    ports   = "enp128s31f6"
    pvid    = "5"
    vids    = "1-4094"
  }
  assert {
    condition     = output.out == file("tests/fixtures/pve-1.staged.interfaces")
    error_message = "bridge-vids must go under bridge-pvid in the uplink's stanza only; eno2 and vmbr0 keep their own bridge-vids"
  }
}

run "replaces_the_spelling_proxmox_writes_back" {
  command = plan
  module {
    source = "./tests/port_vlans"
  }
  variables {
    fixture = "pve-1.writeback.interfaces"
    ports   = "enp128s31f6"
    pvid    = "5"
    vids    = "1-4094"
  }
  assert {
    condition     = output.out == file("tests/fixtures/pve-1.staged.interfaces")
    error_message = "bridge_vids written back by Proxmox must be replaced, not kept beside the new line"
  }
}

run "changes_nothing_on_a_staged_file" {
  command = plan
  module {
    source = "./tests/port_vlans"
  }
  variables {
    fixture = "pve-1.staged.interfaces"
    ports   = "enp128s31f6"
    pvid    = "5"
    vids    = "1-4094"
  }
  assert {
    condition     = output.out == file("tests/fixtures/pve-1.staged.interfaces")
    error_message = "a second run must leave the file as it is, or every apply stages a change"
  }
}

run "pvid_alone_keeps_the_vids_line" {
  command = plan
  module {
    source = "./tests/port_vlans"
  }
  variables {
    fixture = "pve-1.writeback.interfaces"
    ports   = "enp128s31f6"
    pvid    = "5"
  }
  assert {
    condition     = strcontains(output.out, "iface enp128s31f6 inet manual\n\tbridge-pvid 5\n\tbridge_vids 1-4094\n\tpost-up")
    error_message = "without port_vids the existing bridge_vids line must stay"
  }
}

run "vids_alone_keeps_the_pvid_line" {
  command = plan
  module {
    source = "./tests/port_vlans"
  }
  variables {
    fixture = "pve-1.interfaces"
    ports   = "enp128s31f6"
    vids    = "1-4094"
  }
  assert {
    condition     = strcontains(output.out, "iface enp128s31f6 inet manual\n\tbridge-vids 1-4094\n\tbridge-pvid 5\n\tpost-up")
    error_message = "without pvid the existing bridge-pvid line must stay"
  }
}
