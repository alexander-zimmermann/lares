package system.log_test

import rego.v1

import data.system.log

test_a_read_of_the_hidden_list_is_dropped if {
	log.drop with input as {"decision_id": "d-2", "path": "lares/policy/hidden"}
}

test_a_decision_on_a_tool_call_is_kept if {
	not log.drop with input as {"decision_id": "d-3", "path": "lares/policy/decision"}
}
