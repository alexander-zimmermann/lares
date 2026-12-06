package system.authz_test

import rego.v1

import data.system.authz

test_health_is_read if {
	authz.allow with input as {"method": "GET", "path": ["health"], "params": {"plugins": [""]}}
}

test_metrics_are_read if {
	authz.allow with input as {"method": "GET", "path": ["metrics"]}
}

test_the_hidden_list_is_read if {
	authz.allow with input as {"method": "GET", "path": ["v1", "data", "lares", "policy", "hidden"]}
}

test_a_policy_write_is_refused if {
	not authz.allow with input as {"method": "PUT", "path": ["v1", "policies", "policy"]}
}

test_a_policy_delete_is_refused if {
	not authz.allow with input as {"method": "DELETE", "path": ["v1", "policies", "policy"]}
}

test_a_data_write_is_refused if {
	not authz.allow with input as {"method": "PUT", "path": ["v1", "data", "lares", "policy", "hidden"]}
	not authz.allow with input as {"method": "PATCH", "path": ["v1", "data"]}
}

test_any_other_read_is_refused if {
	not authz.allow with input as {"method": "GET", "path": ["v1", "data"]}
	not authz.allow with input as {"method": "GET", "path": ["v1", "policies"]}
	not authz.allow with input as {"method": "POST", "path": ["v1", "data", "lares", "policy", "decision"]}
}
