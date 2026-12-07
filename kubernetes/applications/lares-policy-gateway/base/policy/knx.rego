# The KNX write: a call of write_knx passes seven stages, and the first that fails answers with its name and reason.
package lares.policy.knx

import rego.v1

import data.lares.policy

stages := ["person", "catalog", "hidden", "writable", "datapoint_type", "rule", "hours"]

failed := [stage | some stage in stages; not stage in passed]

default allowed := false

allowed if count(failed) == 0

# What the client of a refused call reads
refusal := answers[failed[0]]

stage_refusal(stage, reason) := {"refused": reason, "stage": stage}

arguments := input.parsed_body.params.arguments

default name := null

name := arguments.name

default value := null

value := arguments.value

# 1. A person asks: the agent gateway names none for a machine key
passed contains "person" if input.attributes.metadataContext.filterMetadata.person.handle

answers["person"] := stage_refusal("person", "a KNX write needs a person, and this key names none")

# 2. The catalog knows the name, each name once. It yields the address, the datapoint type and the fields
address := found if {
	some found, candidate in data.ga_catalog
	candidate.name == name
}

entry := data.ga_catalog[address]

passed contains "catalog" if address

answers["catalog"] := stage_refusal("catalog", sprintf("the catalog knows no group address named %s", [json.marshal(name)]))

# 3. The address is not on the hidden list. A write is answered as a read of it is, with the name the call gave
passed contains "hidden" if not policy.hidden[address]

answers["hidden"] := {"status": "hidden", "ga": address, "name": name, "reason": policy.hidden[address]}

# 4. The catalog marks it writable
passed contains "writable" if entry.writable == true

answers["writable"] := stage_refusal("writable", "the catalog marks it not writable: no device acts on this address")

# 5. The value fits the datapoint type: a boolean for main number 1, else a number in the range xknx encodes
ranges := {
	"5.001": [0, 100],
	"5.005": [0, 255],
	"5.010": [0, 255],
	"7.001": [0, 65535],
	"7.600": [0, 65535],
	"9.001": [-273, 670433.28],
	"9.002": [-671088.64, 670433.28],
	"9.004": [0, 670433.28],
	"13.013": [-2147483648, 2147483647],
	"17.001": [1, 64],
	"20.102": [0, 4],
}

# The types that count: xknx would cut a fraction off
counting := {"5.005", "5.010", "7.001", "7.600", "13.013", "17.001", "20.102"}

one_bit if startswith(entry.dpt, "1.")

range := ranges[entry.dpt]

passed contains "datapoint_type" if {
	one_bit
	is_boolean(value)
}

passed contains "datapoint_type" if {
	is_number(value)
	value >= range[0]
	value <= range[1]
	not fraction_on_a_counting_type
}

fraction_on_a_counting_type if {
	entry.dpt in counting
	value != round(value)
}

kind_of_number := "a whole number" if {
	entry.dpt in counting
} else := "a number"

type_takes := "true or false" if {
	one_bit
} else := sprintf("%s from %v to %v", [kind_of_number, range[0], range[1]]) if {
	range
} else := "no value the policy gateway can check"

answers["datapoint_type"] := stage_refusal(
	"datapoint_type",
	sprintf("datapoint type %s takes %s, not %s", [entry.dpt, type_takes, json.marshal(value)]),
)

# 6. A write rule (knx_writes.rego) names the address and takes the value
passed contains "rule" if write_rule.takes.any

passed contains "rule" if {
	value >= write_rule.takes.from
	value <= write_rule.takes.to
}

passed contains "rule" if value in write_rule.takes.one_of

rule_takes := sprintf("%v to %v", [write_rule.takes.from, write_rule.takes.to]) if {
	write_rule.takes.to
} else := concat(" or ", [json.marshal(one) | some one in write_rule.takes.one_of])

rule_reason := write_rule.refuses if {
	write_rule.refuses
} else := sprintf("this address takes %s, not %s", [rule_takes, json.marshal(value)]) if {
	write_rule.takes
} else := "no write rule names this address"

answers["rule"] := stage_refusal("rule", rule_reason)

# 7. The hours a write is accepted in, on Europe/Berlin's clock, all day for now; a start after the end runs past midnight
hours := ["00:00", "24:00"]

minutes(clock) := (to_number(parts[0]) * 60) + to_number(parts[1]) if parts := split(clock, ":")

now := (clock[0] * 60) + clock[1] if clock := time.clock([time.now_ns(), "Europe/Berlin"])

passed contains "hours" if {
	minutes(hours[0]) <= minutes(hours[1])
	now >= minutes(hours[0])
	now < minutes(hours[1])
}

passed contains "hours" if {
	minutes(hours[0]) > minutes(hours[1])
	now >= minutes(hours[0])
}

passed contains "hours" if {
	minutes(hours[0]) > minutes(hours[1])
	now < minutes(hours[1])
}

answers["hours"] := stage_refusal("hours", sprintf("writes are accepted from %s to %s, Europe/Berlin", hours))
