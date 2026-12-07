package lares.policy.knx_test

import rego.v1

import data.lares.policy

# A call of write_knx as the agent gateway hands it over; a machine key names no person.
call(metadata, arguments) := {
	"attributes": {
		"metadataContext": {"filterMetadata": metadata},
		"request": {"http": {"headers": {"content-type": "application/json"}}},
	},
	"parsed_body": {
		"jsonrpc": "2.0",
		"id": 7,
		"method": "tools/call",
		"params": {"name": "write_knx", "arguments": arguments},
	},
}

route := {"route": "lares-knx-write", "kind": "request"}

write(name, value) := call({"call": route, "person": {"handle": "az1003"}}, {"name": name, "value": value})

# What the client of a refused call reads.
answer(decision) := json.unmarshal(decision.body).result.structuredContent if {
	decision.allowed == false
}

# Seven group addresses as the GA catalog holds them.
catalog := {
	"0/0/110": {"dpt": "17.001", "function": "Allgemein", "name": "Allgemein.Zentral.EG.Szenen", "writable": true},
	"3/0/16": {"dpt": "1.001", "function": "Beleuchtung", "name": "Beleuchtung.Gebäude.Zentral.EG.Wohnzimmer.Ein/Aus", "writable": true},
	"3/2/4": {"dpt": "5.001", "function": "Beleuchtung", "name": "Beleuchtung.Gebäude.EG.Flur.Downlight.Diele.Dimmen-Absolut", "writable": true},
	"6/2/102": {"dpt": "9.001", "function": "Raumklima", "name": "Raumklima.EG.Küche.FBH.Soll-Temperatur", "writable": true},
	"10/1/11": {"dpt": "1.019", "function": "Sicherheit", "name": "Sicherheit.KG.Garage.Garagentor.Geöffnet-Status", "writable": false},
	"14/1/25": {"dpt": "1.001", "function": "Sicherheitstechnik", "name": "Sicherheitstechnik.EMA.Sicherungsbereich.Haus.Extern-Scharf", "writable": true},
	"4/2/60": {"dpt": "232.600", "function": "Beleuchtung", "name": "Beleuchtung.Einrichtung.EG.Wohnzimmer.Stripe.Farbsteuerung", "writable": true},
}

light := "Beleuchtung.Gebäude.Zentral.EG.Wohnzimmer.Ein/Aus"

dimmer := "Beleuchtung.Gebäude.EG.Flur.Downlight.Diele.Dimmen-Absolut"

setpoint := "Raumklima.EG.Küche.FBH.Soll-Temperatur"

test_a_write_that_passes_every_stage_is_allowed if {
	policy.decision == {"allowed": true} with input as write(light, false) with data.ga_catalog as catalog
	policy.decision == {"allowed": true} with input as write(dimmer, 40) with data.ga_catalog as catalog
	policy.decision == {"allowed": true} with input as write(setpoint, 21.5) with data.ga_catalog as catalog
}

# Stage 1
test_a_machine_key_writes_nothing if {
	decision := policy.decision with input as call({"call": route}, {"name": light, "value": false})
		with data.ga_catalog as catalog
	answer(decision) == {"refused": "a KNX write needs a person, and this key names none", "stage": "person"}
}

# Stage 2
test_a_name_the_catalog_does_not_know_is_refused if {
	decision := policy.decision with input as write("Beleuchtung.EG.Wohnzimmer.Licht", false)
		with data.ga_catalog as catalog
	answer(decision) == {
		"refused": "the catalog knows no group address named \"Beleuchtung.EG.Wohnzimmer.Licht\"",
		"stage": "catalog",
	}
}

test_a_call_without_a_name_is_refused_at_the_catalog if {
	decision := policy.decision with input as call({"call": route, "person": {"handle": "az1003"}}, {"value": true})
		with data.ga_catalog as catalog
	answer(decision) == {"refused": "the catalog knows no group address named null", "stage": "catalog"}
}

test_without_a_catalog_every_name_is_refused if {
	decision := policy.decision with input as write(light, false) with data.ga_catalog as {}
	answer(decision).stage == "catalog"
}

# Stage 3: the answer a read of the address gets, with the name the call gave
test_a_write_on_a_hidden_address_is_answered_like_a_read_of_it if {
	decision := policy.decision with input as write("Sicherheitstechnik.EMA.Sicherungsbereich.Haus.Extern-Scharf", true)
		with data.ga_catalog as catalog
	answer(decision) == {
		"status": "hidden",
		"ga": "14/1/25",
		"name": "Sicherheitstechnik.EMA.Sicherungsbereich.Haus.Extern-Scharf",
		"reason": "alarm system and video analytics are not a topic for a model",
	}
}

# Stage 4
test_an_address_the_catalog_marks_not_writable_is_refused if {
	decision := policy.decision with input as write("Sicherheit.KG.Garage.Garagentor.Geöffnet-Status", true)
		with data.ga_catalog as catalog
	answer(decision) == {
		"refused": "the catalog marks it not writable: no device acts on this address",
		"stage": "writable",
	}
}

# Stage 5
test_a_number_outside_the_datapoint_types_range_is_refused if {
	decision := policy.decision with input as write(dimmer, 150) with data.ga_catalog as catalog
	answer(decision) == {
		"refused": "datapoint type 5.001 takes a number from 0 to 100, not 150",
		"stage": "datapoint_type",
	}
}

test_a_one_bit_type_takes_a_boolean_only if {
	decision := policy.decision with input as write(light, 1) with data.ga_catalog as catalog
	answer(decision) == {"refused": "datapoint type 1.001 takes true or false, not 1", "stage": "datapoint_type"}
}

test_a_numeric_type_takes_no_boolean_and_no_text if {
	refused_as_text := policy.decision with input as write(dimmer, "40") with data.ga_catalog as catalog
	answer(refused_as_text).refused == "datapoint type 5.001 takes a number from 0 to 100, not \"40\""
	refused_as_boolean := policy.decision with input as write(dimmer, true) with data.ga_catalog as catalog
	answer(refused_as_boolean).stage == "datapoint_type"
}

# xknx would cut the fraction off, and the bus would get another value than the person approved
test_a_type_that_counts_takes_whole_numbers_only if {
	policy.decision == {"allowed": true} with input as write("Allgemein.Zentral.EG.Szenen", 3) with data.ga_catalog as catalog
	decision := policy.decision with input as write("Allgemein.Zentral.EG.Szenen", 3.7) with data.ga_catalog as catalog
	answer(decision) == {
		"refused": "datapoint type 17.001 takes a whole number from 1 to 64, not 3.7",
		"stage": "datapoint_type",
	}
}

test_a_type_that_measures_takes_a_fraction if {
	policy.decision == {"allowed": true} with input as write(dimmer, 40.5) with data.ga_catalog as catalog
}

test_a_call_without_a_value_is_refused_at_the_datapoint_type if {
	decision := policy.decision with input as call({"call": route, "person": {"handle": "az1003"}}, {"name": light})
		with data.ga_catalog as catalog
	answer(decision) == {"refused": "datapoint type 1.001 takes true or false, not null", "stage": "datapoint_type"}
}

test_a_datapoint_type_without_a_range_takes_nothing if {
	decision := policy.decision with input as write("Beleuchtung.Einrichtung.EG.Wohnzimmer.Stripe.Farbsteuerung", 5)
		with data.ga_catalog as catalog
	answer(decision) == {
		"refused": "datapoint type 232.600 takes no value the policy gateway can check, not 5",
		"stage": "datapoint_type",
	}
}

# Stage 6
test_a_value_outside_the_write_rules_range_is_refused if {
	decision := policy.decision with input as write(setpoint, 30) with data.ga_catalog as catalog
	answer(decision) == {"refused": "this address takes 16 to 24, not 30", "stage": "rule"}
}

test_an_address_a_write_rule_refuses_answers_the_rules_reason if {
	decision := policy.decision with input as write("Schalten.KG.Garage.K3-L1.Garagentor.Ein/Aus", true)
		with data.ga_catalog as {"2/1/41": {
			"dpt": "1.001", "function": "Schalten",
			"name": "Schalten.KG.Garage.K3-L1.Garagentor.Ein/Aus", "writable": true,
		}}
	answer(decision) == {"refused": "appliances are never switched at the socket", "stage": "rule"}
}

# A device at a socket is switched by its name: a new one is refused until a write rule names it
test_a_socket_device_no_write_rule_names_is_refused if {
	decision := policy.decision with input as write("Schalten.KG.Technikraum.K1-L1.Pumpe.Ein/Aus", true)
		with data.ga_catalog as {"2/1/200": {
			"dpt": "1.001", "function": "Schalten",
			"name": "Schalten.KG.Technikraum.K1-L1.Pumpe.Ein/Aus", "writable": true,
		}}
	answer(decision) == {"refused": "no write rule names this address", "stage": "rule"}
}

test_an_address_no_write_rule_names_is_refused if {
	decision := policy.decision with input as write("Zutritt.KG.Garage.Garagentor.Aktivieren", true)
		with data.ga_catalog as {"11/1/16": {
			"dpt": "1.017", "function": "Zutritt",
			"name": "Zutritt.KG.Garage.Garagentor.Aktivieren", "writable": true,
		}}
	answer(decision) == {"refused": "no write rule names this address", "stage": "rule"}
}

# Stage 7. The clock is Europe/Berlin's: 03:00 there is 02:00 UTC in winter, 06:30 is 04:30 UTC in summer
night := time.parse_rfc3339_ns("2026-12-07T02:00:00Z")

noon := time.parse_rfc3339_ns("2026-12-07T11:00:00Z")

summer_morning := time.parse_rfc3339_ns("2026-07-01T04:30:00Z")

test_a_write_outside_the_hours_is_refused if {
	decision := policy.decision with input as write(light, true)
		with data.ga_catalog as catalog
		with data.lares.policy.knx.hours as ["06:00", "22:00"]
		with time.now_ns as night
	answer(decision) == {
		"refused": "writes are accepted from 06:00 to 22:00, Europe/Berlin",
		"stage": "hours",
	}
}

test_a_write_inside_the_hours_is_allowed_on_berlins_clock if {
	policy.decision == {"allowed": true} with input as write(light, true)
		with data.ga_catalog as catalog
		with data.lares.policy.knx.hours as ["06:00", "22:00"]
		with time.now_ns as summer_morning
}

test_hours_that_start_after_they_end_run_past_midnight if {
	policy.decision == {"allowed": true} with input as write(light, true)
		with data.ga_catalog as catalog
		with data.lares.policy.knx.hours as ["22:00", "06:00"]
		with time.now_ns as night
	decision := policy.decision with input as write(light, true)
		with data.ga_catalog as catalog
		with data.lares.policy.knx.hours as ["22:00", "06:00"]
		with time.now_ns as noon
	answer(decision).stage == "hours"
}

test_the_hours_are_open_all_day if {
	policy.decision == {"allowed": true} with input as write(light, true)
		with data.ga_catalog as catalog
		with time.now_ns as night
	policy.decision == {"allowed": true} with input as write(light, true)
		with data.ga_catalog as catalog
		with time.now_ns as time.parse_rfc3339_ns("2026-12-07T22:59:59Z")
}

# The stages hold in their order: the first that fails answers
test_an_earlier_stage_answers_before_a_later_one if {
	# Unknown name and no person: the person
	nobody := policy.decision with input as call({"call": route}, {"name": "x", "value": 150})
		with data.ga_catalog as catalog
	answer(nobody).stage == "person"

	# Hidden and a value its type does not take: hidden
	hidden := policy.decision with input as write("Sicherheitstechnik.EMA.Sicherungsbereich.Haus.Extern-Scharf", 150)
		with data.ga_catalog as catalog
	answer(hidden).status == "hidden"

	# Outside the type's range and outside the hours: the type
	out_of_range := policy.decision with input as write(dimmer, 150)
		with data.ga_catalog as catalog
		with data.lares.policy.knx.hours as ["06:00", "22:00"]
		with time.now_ns as night
	answer(out_of_range).stage == "datapoint_type"
}

# A connector that declared the tool a read would pass the entry rule's allow of reads
test_the_stages_hold_on_a_route_that_calls_the_tool_a_read if {
	decision := policy.decision with input as call(
		{"call": {"route": "claude-ai-lares-read", "kind": "read"}, "person": {"handle": "az1003"}},
		{"name": dimmer, "value": 150},
	)
		with data.ga_catalog as catalog
	answer(decision).stage == "datapoint_type"
}

test_a_refused_write_gets_a_tool_result_under_its_id if {
	decision := policy.decision with input as write(dimmer, 150) with data.ga_catalog as catalog
	decision.http_status == 200
	body := json.unmarshal(decision.body)
	body.id == 7
	body.result.content == [{"type": "text", "text": json.marshal(body.result.structuredContent)}]
}
