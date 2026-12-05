# The policy gateway is Open Policy Agent, and its rules are Rego

Before every tool call to every tool server, the agent gateway asks the
policy gateway
([ADR 0011](0011-a-model-writes-through-a-tool-call-the-policy-gateway-decides-or-as-a-delivery.md)).
The policy gateway is Open Policy Agent. The agent gateway asks it through
`extAuthz`, which OPA speaks as Envoy's external authorization. Its rules are
Rego files in this repository, and the GA catalog reaches it as data,
unchanged. A read route passes without a rule of its own. A route with a
write tool is refused until it has rules. Every decision, with its input and
its reason, is a line in OPA's decision log.

What OPA cannot hold stays outside it. The agent gateway counts the calls on
a write route. Whatever has to hold a call for a person's approval sits
after `extAuthz`, so OPA decides first, and an upstream feature comes before
code of our own.

## Considered options

- **An own service with OPA inside**: its counts would survive a restart and
  the record would be ours, but one person would write and keep a service
  before anything needs it.
- **An own service with an evaluator for our own YAML format**: the format
  reads well, but the evaluator, its schema and its test runner are code of
  our own, and Rego over that YAML would only interpret it.
- **Cedar, Cerbos or an AuthZEN PDP**: none speaks the agent gateway's
  protocols natively. Cedar and Cerbos have no rule order either, and in the
  AuthZEN example the reason is lost on the way to the client.
