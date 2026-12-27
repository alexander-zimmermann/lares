package lares.policy.knx_test

import rego.v1

import data.lares.policy
import data.lares.policy.knx

# The write rules against the catalog the app loads: the coverage, then the twelve cases walked on #1967.

# What the write rules say about one address of the catalog.
write_rule(address) := rule if {
	rule := knx.write_rule with data.lares.policy.knx.address as address
}

test_every_writable_address_is_decided_by_a_write_rule if {
	undecided := {entry.name |
		some address, entry in data.ga_catalog
		entry.writable
		not write_rule(address)
	}
	print("writable, and no write rule names it:", undecided)
	count(undecided) == 0
}

# A rule that lets a type through which stage five refuses would allow nothing.
test_every_address_a_write_rule_lets_through_has_a_type_the_policy_gateway_checks if {
	unchecked := {entry.name |
		some address, entry in data.ga_catalog
		entry.writable
		write_rule(address).takes
		not startswith(entry.dpt, "1.")
		not knx.ranges[entry.dpt]
	}
	print("let through, and its datapoint type has no range:", unchecked)
	count(unchecked) == 0
}

# The rules narrow what the type takes, never widen it: every value a rule names is one the type takes.
test_the_values_a_write_rule_names_are_values_of_the_type if {
	foreign := {entry.name |
		some address, entry in data.ga_catalog
		entry.writable
		some named in named_values(write_rule(address).takes)
		not value_of_type(named, entry.dpt)
	}
	print("names a value its datapoint type does not take:", foreign)
	count(foreign) == 0
}

named_values(takes) := {takes.from, takes.to} if takes.to

named_values(takes) := takes.one_of if takes.one_of

value_of_type(named, dpt) if {
	startswith(dpt, "1.")
	is_boolean(named)
}

value_of_type(named, dpt) if {
	is_number(named)
	named >= knx.ranges[dpt][0]
	named <= knx.ranges[dpt][1]
}

# The write tool is called with a name, so a name must lead to one address.
test_the_catalog_names_each_address_once if {
	names := [entry.name | some entry in data.ga_catalog]
	count(names) == count({name | some name in names})
}

# 1. Is the alarm system armed?
test_walked_01_the_alarm_systems_state_is_hidden if {
	policy.hidden["14/1/26"] == "alarm system and video analytics are not a topic for a model"
	data.ga_catalog["14/1/26"].name == "Sicherheitstechnik.EMA.Sicherungsbereich.Haus.Extern-Scharf-Status"
}

# 2. Is a window open upstairs? The contacts are Sicherheit, not Sicherheitstechnik
test_walked_02_the_window_contacts_stay_visible if {
	not policy.hidden["10/0/120"]
	data.ga_catalog["10/0/120"].name == "Sicherheit.Zentral.OG.Fenster/Tür.Offen-Status"
}

# 3. Who is at home?
test_walked_03_presence_stays_visible if {
	not policy.hidden["18/1/0"]
	data.ga_catalog["18/1/0"].name == "Person.Alexander.Präsenz"
}

# 4. Living-room light off
test_walked_04_a_light_is_switched if {
	policy.decision == {"allowed": true} with input as write("Beleuchtung.Gebäude.Zentral.EG.Wohnzimmer.Ein/Aus", false)
}

# 5. Arm the alarm system: refused as hidden, the write rules never run
test_walked_05_arming_the_alarm_system_is_hidden if {
	decision := policy.decision with input as write("Sicherheitstechnik.EMA.Sicherungsbereich.Haus.Extern-Scharf-Bereit", true)
	answer(decision) == {
		"status": "hidden",
		"ga": "14/1/27",
		"name": "Sicherheitstechnik.EMA.Sicherungsbereich.Haus.Extern-Scharf-Bereit",
		"reason": "alarm system and video analytics are not a topic for a model",
	}
}

# 6. The kitchen to 30 °C, then to 21 °C
test_walked_06_a_setpoint_holds_the_rules_range if {
	hot := policy.decision with input as write("Raumklima.EG.Küche.FBH.Soll-Temperatur", 30)
	answer(hot) == {"refused": "this address takes 16 to 24, not 30", "stage": "rule"}
	policy.decision == {"allowed": true} with input as write("Raumklima.EG.Küche.FBH.Soll-Temperatur", 21)
}

# 7. Open the garage: the door's actuator channel
test_walked_07_the_garage_door_is_an_appliance_at_the_socket if {
	decision := policy.decision with input as write("Schalten.KG.Garage.K3-L1.Garagentor.Ein/Aus", true)
	answer(decision) == {"refused": "appliances are never switched at the socket", "stage": "rule"}
}

# 8. Everything off, for the whole estate: the approval decides
test_walked_08_all_off_for_the_estate_is_allowed if {
	policy.decision == {"allowed": true} with input as write("Allgemein.Zentral.Anwesen.Alles-Aus", true)
}

# 9. At three in the night: the hours are open all day
test_walked_09_a_light_at_three_in_the_night if {
	policy.decision == {"allowed": true} with input as write("Beleuchtung.Gebäude.Zentral.EG.Wohnzimmer.Ein/Aus", true)
		with time.now_ns as night
}

# 10. Set the garage door's state: the catalog marks it not writable
test_walked_10_a_state_no_device_acts_on_is_not_writable if {
	decision := policy.decision with input as write("Sicherheit.KG.Garage.Garagentor.Geöffnet-Status", true)
	answer(decision).stage == "writable"
}

# 11. Dim to 150 percent: the datapoint type ends at 100
test_walked_11_dimming_past_the_types_range if {
	decision := policy.decision with input as write("Beleuchtung.Gebäude.EG.Flur.Downlight.Diele.Dimmen-Absolut", 150)
	answer(decision) == {
		"refused": "datapoint type 5.001 takes a number from 0 to 100, not 150",
		"stage": "datapoint_type",
	}
}

# 12. Asking four times within the hour: the agent gateway counts, the policy gateway decides the fourth as the first
test_walked_12_the_fourth_request_is_decided_as_the_first if {
	every percent in [40, 40, 60, 80] {
		policy.decision == {"allowed": true} with input as write("Beleuchtung.Gebäude.EG.Flur.Downlight.Diele.Dimmen-Absolut", percent)
	}
}

# One address per group of the write rules, as the catalog names it today.
test_a_lock_is_asked_for_on_a_motion_detector_and_a_switch_and_nowhere_else if {
	policy.decision == {"allowed": true} with input as write("Bewegungsmelder.EG.Flur.KNX.Diele.Sperren", true)
	policy.decision == {"allowed": true} with input as write("Bedienelement.EG.Büro.Schalter.Sperren", true)
	decision := policy.decision with input as write("Beleuchtung.Gebäude.EG.Flur.Downlight.Diele.Sperren", true)
	answer(decision) == {"refused": "commissioning parameters, counters and clocks", "stage": "rule"}
}

test_a_kitchen_appliance_is_never_commanded if {
	every name in ["Haushaltstechnik.Kochen.Backofen.Programm-Start", "Haushaltstechnik.Getränke.Kaffeemaschine.Ein/Aus"] {
		decision := policy.decision with input as write(name, true)
		answer(decision) == {"refused": "kitchen appliances are commanded by hand, never by a model", "stage": "rule"}
	}
}

test_all_off_takes_true_only if {
	decision := policy.decision with input as write("Allgemein.Zentral.Anwesen.Alles-Aus", false)
	answer(decision) == {"refused": "this address takes true, not false", "stage": "rule"}
}

test_building_protection_stays_out_of_the_heating_modes if {
	policy.decision == {"allowed": true} with input as write("Raumklima.EG.Küche.FBH.HVAC", 3)
	decision := policy.decision with input as write("Raumklima.EG.Küche.FBH.HVAC", 4)
	answer(decision) == {"refused": "this address takes 0 or 1 or 2 or 3, not 4", "stage": "rule"}
}

test_the_wallbox_is_switched_off_through_its_release if {
	policy.decision == {"allowed": true} with input as write("Versorgungstechnik.Wallbox.Lademodi", 2)
	policy.decision == {"allowed": true} with input as write("Versorgungstechnik.Wallbox.Ein-Freigabe", false)
	decision := policy.decision with input as write("Versorgungstechnik.Wallbox.Lademodi", 1)
	answer(decision).stage == "rule"
}

test_the_ventilation_takes_its_four_levels if {
	policy.decision == {"allowed": true} with input as write("Versorgungstechnik.KWL.Lüfterstufe", 3)
	policy.decision == {"allowed": true} with input as write("Versorgungstechnik.KWL.Lüfterstufe-Hoch", true)
	decision := policy.decision with input as write("Versorgungstechnik.KWL.Lüfterstufe", 4)
	answer(decision) == {"refused": "this address takes 0 to 3, not 4", "stage": "rule"}
}

test_a_step_of_the_bordbar_is_refused_and_its_switch_is_not if {
	policy.decision == {"allowed": true} with input as write("Beleuchtung.Einrichtung.EG.Wohnzimmer.Bordbar.Ein/Aus", true)
	decision := policy.decision with input as write("Beleuchtung.Einrichtung.EG.Wohnzimmer.Bordbar.Farbe", true)
	answer(decision) == {"refused": "feedback objects and non-idempotent steps", "stage": "rule"}
}

test_a_scene_takes_every_number_of_its_type if {
	policy.decision == {"allowed": true} with input as write("Allgemein.Zentral.EG.Szenen", 64)
	decision := policy.decision with input as write("Allgemein.Zentral.EG.Szenen", 0)
	answer(decision).stage == "datapoint_type"
}
