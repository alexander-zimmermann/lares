# A model writes through a tool call the policy gateway decides, or as a delivery of the trigger

A write is a change outside the conversation whose content a model chose.
The rule holds whoever drives it: an agent in an event or cron run, or a
person in chat or through a connector. Every write takes one of two ways.

- **A tool call.** The model calls a write tool through the tool server's
  route on the agent gateway
  ([ADR 0006](0006-every-tool-server-is-an-http-endpoint-behind-one-gateway.md)).
  Before every call to every tool server, the agent gateway asks the policy
  gateway
  ([ADR 0012](0012-the-policy-gateway-is-open-policy-agent-and-its-rules-are-rego.md)),
  which allows or denies with a reason and records the decision in the same
  step. The policy also says which calls wait for a person's approval: a
  call that makes a device in the house act, and a call whose change the
  target does not let a person take back. A wiki page keeps its history, a
  use case's memory is edited on the dashboard, a verdict is set again:
  none of them waits.
- **A delivery.** The run ends, and the trigger checks its output and
  carries it to the targets its use case declares, under a credential only
  the trigger holds
  ([ADR 0005](0005-github-reads-through-the-official-server-writes-as-deliveries.md)
  for GitHub).

The server's own write tool comes first. A write is a delivery only where
nobody can judge its content before it lands, neither the server nor the
policy gateway, but a deterministic check can: a diff that has to apply to
the default branch's head, a label that has to exist. A write to anything
this repository declares is a pull request. A run's output to the ledger,
the home channel or mail is a delivery in any case. Starting a run is no
write of its own: the trigger decides it as it decides an event, and the
run's writes take their own ways.

Three rules hold for every write tool:

- **It reaches only who names it**: a person's tool list, a connector's
  declaration, or a use case's list for its own cron job or event run;
  never a list the harness hands to every run on a surface, and never a
  glob.
- **Reading and writing are two identities.** A write tool sits on a route
  of its own, never beside read tools, and where the server tells callers
  apart, the write route carries a credential of its own.
- **A server whose write arguments nobody can judge gets a read credential
  only.** Cloudflare's `execute` runs code the model writes against the
  API, so its token reads; the edge's DNS records, which this repository
  declares, change by pull request, and what the repository does not
  declare, no model writes.

Three reasons carry this:

- **The server's check before our own.** A server that checks its own
  writes (Wiki.js: the page's version, a required reason, page rules, token
  scopes) does with its code what a delivery would do with ours.
- **Approval is a line in the policy, not a kind of server.** A call that
  waits for a person and one that does not pass the same route and the same
  decision; a new tool, an argument such as a wiki path or a group address,
  or a person changes a line, not a route.
- **The policy gateway sees the route and the person, not the use case.**
  Only the harness can keep a write tool from the runs that do not name it,
  so the list it hands a run is the boundary, and a shared list is none.

## Considered options

- **Three ways, approval as a kind of tool server**: the same path and the
  same decision as a tool call without approval, but a write that needs
  approval for some arguments only, such as wiki pages under one path,
  would need a second route and a second credential.
- **Deliveries first, tool calls in chat only**: a delivery of our own code
  for every server that already checks its writes, and a second check
  beside the server's.
- **Tool calls only, deliveries for channels alone**: GitHub's own write
  tools would open pull requests themselves, so the check before them would
  be the model's, and nobody can judge the content of a file they push.
- **Approval for every write**: every memory line and every verdict would
  wait for a person.
