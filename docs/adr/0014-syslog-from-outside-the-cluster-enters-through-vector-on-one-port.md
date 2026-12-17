# Syslog from outside the cluster enters through Vector on one port; Alloy keeps the cluster's signals and OTLP

Every device outside the cluster sends its syslog to Vector, on UDP 514 at
`syslog.zimmermann.eu.com`, whatever format it speaks. There is no second
syslog port. Vector tries its parsers on each line in turn: CEF first, then
the format of a single device that speaks no standard (the 2N Verso), then
RFC 5424 and RFC 3164, read leniently. The line decides which parser
applies, never the sender's address, which does not survive the
LoadBalancer. A line no parser reads reaches Loki whole, labelled
`format="unknown"`. Vector drops only the lines a filter names. A device
with a new format adds a branch to Vector's program and a test beside it,
and no port and no UDM rule beyond the one its zone needs to reach 514.
Vector's Service is open on purpose: the senders cannot sign in, and the
UDM decides which zones reach it.

Vector does nothing else. Alloy takes everything that comes from inside the
cluster (pod logs, the nodes' journal, cluster events and metrics) and the
OTLP that comes from outside it. Neither takes the other's input.

Each line shape a sender uses has a test beside Vector's configuration. A
pre-commit hook runs `vector validate` and `vector test` in the image the
cluster deploys, so a change to the program is checked against every
shape before it is committed.

Four reasons carry this:

- **A syslog listener in Alloy knows one format.** It parses with the
  format it is set to and cannot fall back to another, and a line that
  fits no format is dropped before it is parsed. Each format is a port of
  its own, and each port a rule in every zone that sends. The UDM alone
  sends two formats to its one destination: firewall hits as RFC 3164 and
  its system log as CEF without a PRI.
- **Alloy has no CEF parser.** For any format outside the two RFCs it
  offers the raw format and regular expressions in `loki.process`; on a
  port that takes RFC 3164 as well, the RFC header would be rebuilt by
  hand.
- **Vector reads the formats we meet without code of ours.** `parse_syslog`
  reads RFC 3164 and 5424, lines without a PRI included; `parse_cef` reads
  CEF wherever it starts in the line; its own Loki sink writes the result.
  Only the Verso needs a regular expression, and it needs one in any tool.
- **An unknown line is a finding, not a loss.** A device that changes its
  format shows up in Loki under `format="unknown"`, not as a count of
  dropped lines in the collector's own log.

## Considered options

- **Alloy with one raw port per format**: no second collector, but four
  syslog ports, a UDM rule per port and zone, and the RFC 3164 header
  rebuilt in regular expressions.
- **One raw port in Alloy for every sender**: one port, but both RFC
  formats rebuilt in regular expressions.
- **AxoSyslog, the maintained fork of syslog-ng**: reads every format we
  meet as well, with a CEF parser and a Loki destination; its routing and
  its parsers sit in two languages, the syslog-ng configuration and
  FilterX, where Vector has one.
- **Fluent Bit, Fluentd, the OpenTelemetry Collector**: one parser per
  input, or the two RFCs only; CEF by regular expression or through a
  third party's plugin.
- **unpoller for the UniFi system log**: takes the UDM's events through
  its API, but only those, and every other device keeps a port of its own.
- **Vector for every log, the cluster's included**: one tool for logs, but
  a move without a gain; metrics, cluster events and OTLP stay with Alloy
  all the same.

## Consequences

- Two collectors run, and the cluster's border is the line between them
  for logs.
- The syslog streams carry Vector's labels: `job="syslog"`, `protocol`,
  `host`, `hostname`, `level`, `facility`, `application`, and `category`
  for a CEF event. A UniFi device's `application` is its MAC and firmware,
  as the device writes them into the syslog tag.
- `VectorSyslogSilent` fires when no device has sent for 30 minutes. One
  device that falls silent while the others send goes unnoticed: no
  alert watches a single sender.
