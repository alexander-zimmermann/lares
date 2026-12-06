# The entry rule: `decision` is the answer to the agent gateway's question about one tool call.
# METADATA
# scope: subpackages
# schemas:
#   - input: schema.input
package lares.policy

import rego.v1

# The route and the kind, as the agent gateway names the call
call := input.attributes.metadataContext.filterMetadata.call

default kind := "none"

kind := call.kind

default tool := "none"

tool := input.parsed_body.params.name

default id := null

id := input.parsed_body.id

# The kinds whose tools are decided by a rule of their own
kinds_with_rules := {"write", "request", "memory"}

# The rule of the called tool: a tool is decided under its name, whatever route serves it
tool_rule := data.lares.policy.tools[tool]

# What the rule of the called tool denies the call for
denials contains denial if some denial in tool_rule.deny

# A read passes without a rule
allow if kind == "read"

# Any other kind needs the tool's rule to allow the call
allow if {
	kind in kinds_with_rules
	tool_rule.allow
}

default allowed := false

# A deny beats every allow
allowed if {
	allow
	count(denials) == 0
}

reason := sprintf("unknown kind %s", [kind]) if {
	kind != "read"
	not kind in kinds_with_rules
} else := concat("; ", sort(denials)) if {
	count(denials) > 0
} else := sprintf("no rule allows %s", [tool])

decision := {"allowed": true} if allowed

# A denied call gets the tool's answer, not an error: HTTP 200 and a result under the call's id
decision := {
	"allowed": false,
	"http_status": 200,
	"headers": {"content-type": "application/json"},
	"body": json.marshal({
		"jsonrpc": "2.0",
		"id": id,
		"result": {
			"content": [{"type": "text", "text": json.marshal({"refused": reason})}],
			"structuredContent": {"refused": reason},
		},
	}),
} if {
	not allowed
}
