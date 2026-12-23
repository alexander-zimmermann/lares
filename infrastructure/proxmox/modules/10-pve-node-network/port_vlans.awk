# Puts bridge-pvid and bridge-vids right under each port's iface line and drops their old copies; an empty pvid or vids leaves that line alone.
# A stanza ends at the first blank line, as Proxmox writes it; Proxmox writes bridge-vids back as bridge_vids, so both spellings go.
BEGIN { n = split(ports, p, " "); for (i = 1; i <= n; i++) want[p[i]] = 1 }
/^iface[ \t]/ {
  inport = ($2 in want) && $3 == "inet"; print
  if (inport && pvid != "") print "\tbridge-pvid " pvid
  if (inport && vids != "") print "\tbridge-vids " vids
  next
}
/^[^ \t]/ || /^[ \t]*$/ { inport = 0 }
inport && pvid != "" && /^[ \t]+bridge-pvid[ \t]/ { next }
inport && vids != "" && /^[ \t]+bridge[-_]vids[ \t]/ { next }
{ print }
