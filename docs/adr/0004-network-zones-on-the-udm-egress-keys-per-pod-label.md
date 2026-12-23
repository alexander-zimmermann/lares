# Network zones live on the UDM; the cluster hands out egress keys per pod label

The house is segmented by device class into VLANs on the UDM, and the
UDM firewalls between them: Internal (clients and media), Infrastructure
(UniFi gear, Proxmox, PBS, Omni, the UNAS management port), Storage (the
UNAS and the storage NICs of its clients, NFS and SMB inside the VLAN
only), IoT LAN (devices that control the house and cannot defend
themselves), IoT Cloud (appliances that talk to a vendor cloud), Outdoor
(cameras and door station on ports anyone can unplug from the house
wall), CobraNet (Basalte audio, Layer 2 only), Kubernetes (Talos nodes,
egress IPs, LoadBalancer pool). VLAN id equals the third octet of the
subnet, and every VLAN follows one address convention: `.1` gateway,
`.2`–`.49` fixed addresses, `.50`–`.199` DHCP, `.200`–`.254` special
purpose (in VLAN 10 the LoadBalancer pool).

The UDM sees the cluster only as node IPs and cannot tell pods apart, so
it is given exactly two exceptions: the egress IPs `.2` and `.3`, one
secondary address per egress gateway worker. Cilium's egress gateway
decides, from pod label and destination CIDR, which traffic leaves with
one of them: `lares.egress-infra`, `lares.egress-iot`,
`lares.egress-outdoor`, `lares.egress-internal`. A pod without the label
leaves with the node IP and is dropped at the zone border; a pod with
one label still reaches the other zones with the node IP and is dropped
there. Of the other zones, the nodes themselves reach only Omni, and on
the UDM its BGP and API. The UDM therefore holds rules for the pair that
each name a device and its ports, and no knowledge of pods; towards
Internal, which holds the clients, the egress policy names single
devices as well, instead of the zone. Traefik is the one pod that
reaches a zone without a label: the DALI gateways bind a web session to
its source address, so both Traefik replicas reach the IoT LAN through
`.2` alone, without a second gateway to fail over to.

A Cilium network policy exists only where the UDM is blind: the pods
that run agents or act for them (`lares.agent-cage`) are caged inside
the cluster and towards the internet by FQDN. Two policies sit beside
the cage: the harness's API server takes only the trigger and the web
chat, and the web chat, Open WebUI, is fenced on its own towards the
harness, Authentik and the trace receiver. No other namespace carries a
network policy.

The LoadBalancer pool stays a BGP-routed prefix and every LAN client
reaches every LB IP directly; `*.zimmermann.sh` keeps going through
Cloudflare and Traefik. Dual-homing is a feature, not an artefact.

An LB IP passes neither Cloudflare nor the Authentik door at Traefik, so
each LoadBalancer Service answers for itself. A Service whose every
listener asks for a sign-in of its own keeps its LB IP. One without
keeps it only for a named client on the LAN, a device that cannot sign
in or a person who needs it while the uplink is down, and says so in one
comment line at the Service: `open on purpose: <reason>`, the reason
naming that client. With no such client it is a ClusterIP Service. A
listener that writes, onto the bus, into storage or out as mail, is
never open on purpose without a narrower check of who sends; the UDM
makes that check, as it does at every zone border.

## Considered options

- **Second Traefik in a DMZ VLAN, one IngressRoute per domain** (#683):
  a VLAN sits on the node, not on the pod; a LoadBalancer IP in a DMZ
  subnet is only the door in, the pod behind it still leaves with the
  node IP. Doubles every route and certificate for no isolation.
- **Default-deny Cilium policies in every namespace** (#685 as written):
  every app needs ingress and egress rules, every chart bump can break a
  scrape silently (drop, not refuse), and the UDM would still see one
  flat cluster. Isolation the firewall can enforce belongs on the
  firewall.
- **Announce the PodCIDR via BGP and drop masquerading** so the UDM sees
  pod IPs: pod IPs are allocated per node, not per app, so the UDM still
  could not tell an exporter from an agent; only multi-pool IPAM would,
  and that rebuilds addressing on a running cluster.
- **One IoT VLAN for everything**: puts a cloud-connected appliance with
  foreign firmware on the same L2 segment as the KNX IP interface, which
  accepts telegrams without authentication.
- **Alarm system next to the cameras**: the camera ports are the ones
  anyone can unplug from the house wall; that zone is the least trusted,
  not the most.
