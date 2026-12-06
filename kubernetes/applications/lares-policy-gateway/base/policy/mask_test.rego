package system.log_test

import rego.v1

import data.system.log

# A decision as OPA is about to log it.
event(arguments) := {
	"decision_id": "d-1",
	"path": "lares/policy/decision",
	"input": {
		"attributes": {"request": {"http": {"body": json.marshal({"params": {"arguments": arguments}})}}},
		"parsed_body": {"id": 7, "params": {"name": "update_wiki_page", "arguments": arguments}},
	},
	"result": {"allowed": true},
}

page := concat("", [x | some _ in numbers.range(1, 300); x := "KWL "])

test_a_large_argument_is_erased if {
	"/input/parsed_body/params/arguments/content" in log.mask with input as event({"path": "haus/kwl", "content": page})
}

test_a_small_argument_stays if {
	erased := log.mask with input as event({"path": "haus/kwl", "content": "# KWL"})
	not "/input/parsed_body/params/arguments/content" in erased
	not "/input/parsed_body/params/arguments/path" in erased
}

test_the_calls_second_copy_is_erased if {
	"/input/attributes/request/http/body" in log.mask with input as event({"path": "haus/kwl"})
}

test_a_large_argument_under_a_name_with_a_slash_takes_all_arguments_along if {
	erased := log.mask with input as event({"path": "haus/kwl", "a/b c": page})
	"/input/parsed_body/params/arguments" in erased
	not "/input/parsed_body/params/arguments/a/b c" in erased
}
