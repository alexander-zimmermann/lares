# The hidden list: the group addresses of the GA catalog hidden from a model, each with its reason.
package lares.policy

import rego.v1

# The functions hidden as a whole; the model reads the reason
hidden_functions := {"Sicherheitstechnik": "alarm system and video analytics are not a topic for a model"}

hidden[address] := reason if {
	some address, entry in data.ga_catalog
	reason := hidden_functions[entry.function]
}
