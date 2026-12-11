package lares.policy_test

import rego.v1

import data.lares.policy

# A tool call as the agent gateway hands it over.
tool_call(kind, tool, arguments) := {
	"attributes": {
		"metadataContext": {"filterMetadata": {
			"call": {"route": "lares-read", "kind": kind},
			"person": {"handle": "az1003"},
		}},
		"request": {"http": {"headers": {"content-type": "application/json"}}},
	},
	"parsed_body": {
		"jsonrpc": "2.0",
		"id": 7,
		"method": "tools/call",
		"params": {"name": tool, "arguments": arguments},
	},
}

test_a_read_is_allowed if {
	policy.decision == {"allowed": true} with input as tool_call("read", "query_timeseries", {"ga": "3/2/174"})
}

# The reason a refused call's client reads.
refused(decision) := json.unmarshal(decision.body).result.structuredContent.refused if {
	decision.allowed == false
}

test_a_tool_without_a_rule_is_denied if {
	refused(policy.decision) == "no rule allows open_door" with input as tool_call("request", "open_door", {"door": "garage"})
}

test_a_denied_call_gets_a_tool_result_under_its_id if {
	decision := policy.decision with input as tool_call("request", "open_door", {})
	decision.http_status == 200
	decision.headers == {"content-type": "application/json"}
	json.unmarshal(decision.body) == {
		"jsonrpc": "2.0",
		"id": 7,
		"result": {
			"content": [{"type": "text", "text": "{\"refused\":\"no rule allows open_door\"}"}],
			"structuredContent": {"refused": "no rule allows open_door"},
		},
	}
}

test_an_unknown_kind_is_denied if {
	refused(policy.decision) == "unknown kind delete" with input as tool_call("delete", "start_run", {})
}

# One test per tool that is no read today, each on the kind its route declares.
test_start_run_is_allowed if {
	policy.decision == {"allowed": true} with input as tool_call("request", "start_run", {"use_case": "explain"})
}

test_get_memory_is_allowed if {
	policy.decision == {"allowed": true} with input as tool_call("memory", "get_memory", {})
}

test_append_memory_is_allowed if {
	policy.decision == {"allowed": true} with input as tool_call("memory", "append_memory", {"text": "note"})
}

test_set_verdict_is_allowed if {
	policy.decision == {"allowed": true} with input as tool_call("write", "set_verdict", {"episode_id": 1, "verdict": "real"})
}

test_create_page_is_allowed if {
	policy.decision == {"allowed": true} with input as tool_call("write", "create_page", {"path": "haus/kwl", "title": "KWL", "content": "# KWL", "reason": "new device"})
}

test_update_page_is_allowed if {
	policy.decision == {"allowed": true} with input as tool_call("write", "update_page", {"path": "haus/kwl", "baseVersionId": "v1", "content": "# KWL", "reason": "filter changed"})
}

# A tool's rule that refuses a call, as a rule with stages does.
door_rule := {"open_door": {"refusal": {"refused": "the garage door stays shut", "stage": "door"}}}

test_a_tools_refusal_is_what_the_client_reads if {
	decision := policy.decision with input as tool_call("request", "open_door", {})
		with data.lares.policy.tools as door_rule
	json.unmarshal(decision.body).result.structuredContent == {"refused": "the garage door stays shut", "stage": "door"}
}

test_a_refusal_beats_the_tools_allow if {
	refused(policy.decision) == "the garage door stays shut" with input as tool_call("request", "open_door", {})
		with data.lares.policy.tools as {"open_door": {"allow": true, "refusal": {"refused": "the garage door stays shut"}}}
}

test_a_refusal_beats_the_allow_of_a_read if {
	refused(policy.decision) == "the garage door stays shut" with input as tool_call("read", "open_door", {})
		with data.lares.policy.tools as door_rule
}

test_an_unknown_kind_answers_before_the_tools_refusal if {
	refused(policy.decision) == "unknown kind delete" with input as tool_call("delete", "open_door", {})
		with data.lares.policy.tools as door_rule
}

test_a_call_that_names_nothing_is_denied_under_a_null_id if {
	decision := policy.decision with input as {}
	decision.allowed == false
	json.unmarshal(decision.body).id == null
}
