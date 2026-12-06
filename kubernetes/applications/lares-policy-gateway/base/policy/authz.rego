# Who may use OPA's REST API (--authorization=basic): reads of three paths, from any pod.
package system.authz

import rego.v1

default allow := false

allow if {
	input.method == "GET"
	input.path in readable
}

readable := {
	["health"],
	["metrics"],
	# The hidden list
	["v1", "data", "lares", "policy", "hidden"],
}
