# The hidden list: the group addresses of the GA catalog hidden from a model, each with its reason.
package lares.policy

import rego.v1

# The functions hidden as a whole; the model reads the reason. The messenger's AGENTS.md lists the functions that stay
hidden_functions := {"Sicherheitstechnik": "alarm system and video analytics are not a topic for a model"}

# Published only while the catalog is loaded: without one there is no list, not an empty one
hidden := {address: reason |
	some address, entry in data.ga_catalog
	reason := hidden_functions[entry.function]
} if {
	count(data.ga_catalog) > 0
}
