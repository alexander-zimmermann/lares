package lares.policy_test

import rego.v1

import data.lares.policy

# Three group addresses as the GA catalog holds them.
catalog := {
	"14/1/20": {"function": "Sicherheitstechnik", "name": "Sicherheitstechnik.EMA.Sicherungsbereich.Haus.Unscharf"},
	"14/0/250": {"function": "Diagnose", "name": "Sicherheitstechnik.Zentral.Diagnose.Telegrammstille-Anomalie"},
	"1/1/1": {"function": "Beleuchtung", "name": "Beleuchtung.EG.Küche.Decke.Ein/Aus"},
}

test_an_address_of_the_alarm_system_is_hidden_with_its_reason if {
	hidden := policy.hidden with data.ga_catalog as catalog
	hidden["14/1/20"] == "alarm system and video analytics are not a topic for a model"
}

test_an_address_of_another_function_stays_visible_whatever_its_name_and_main_group if {
	hidden := policy.hidden with data.ga_catalog as catalog
	object.keys(hidden) == {"14/1/20"}
}

test_a_catalog_without_a_hidden_function_gives_an_empty_list if {
	hidden := policy.hidden with data.ga_catalog as {"1/1/1": {"function": "Beleuchtung"}}
	hidden == {}
}

# A reader takes an empty list as "nothing is hidden", so a lost catalog must not look like one.
test_without_a_catalog_there_is_no_list if {
	not policy.hidden with data.ga_catalog as {}
}

# The catalog the app loads: a function the catalog names differently would hide nothing.
test_the_catalog_names_addresses_under_every_hidden_function if {
	every function, _ in policy.hidden_functions {
		some entry in data.ga_catalog
		entry.function == function
	}
}
