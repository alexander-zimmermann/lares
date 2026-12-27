# The write rules of the house, for every person alike: they narrow what `writable` and the datapoint type leave.
package lares.policy.knx

import rego.v1

# A name ends in `<device>.<datapoint>`
segments := split(entry.name, ".")

datapoint := segments[count(segments) - 1]

device := segments[count(segments) - 2]

refuses(reason) := {"refuses": reason}

any_value := {"takes": {"any": true}}

between(from, to) := {"takes": {"from": from, "to": to}}

one_of(values) := {"takes": {"one_of": values}}

# Never switched at the socket; the dehumidifiers have their own control under Raumklima
appliance_at_the_socket if {
	entry.function == "Schalten"
	device in {
		"Kühlschrank", "Gefrierschrank", "Netzwerkschrank", "Heizung", "Wasserstop", "Regen", "Garagentor",
		"Lüftung", "Waschmaschine", "Trockner", "Geschirrspüler", "Backofen", "Dampfgarer", "Mikrowelle",
		"Ofen", "Kaffeemaschine", "Tellerwärmer", "Haubenlüfter", "Entfeuchter",
	}
}

# A feedback object that happens to be writable
feedback_or_step if endswith(datapoint, "-Status")

# One write is one step, and a repeat doubles the effect
feedback_or_step if datapoint == "Dimmen-Relativ"

feedback_or_step if {
	device == "Bordbar"
	datapoint in {"Helligkeit", "Farbe", "Modus", "Geschwindigkeit"}
}

# Commissioning values, counters and clocks
parameter if datapoint in {"Sperren", "Reset", "Fahrzeit", "Uhrzeit", "Datum", "Datum-Uhrzeit", "Sommer/Winter"}

parameter if endswith(datapoint, "-Löschen")

# Read top-down: the first rule that matches refuses the address or says what it takes
write_rule := any_value if {
	# Locks: the one `Sperren` a person may ask for, on motion detectors and on the switches
	entry.function in {"Bewegungsmelder", "Bedienelement"}
	datapoint == "Sperren"
} else := refuses("alarm system and infrastructure status") if {
	# Sicherheitstechnik is hidden before this is read; named here, a change of the hidden list opens no write
	entry.function in {"Sicherheit", "Sicherheitstechnik", "Diagnose"}
} else := refuses("kitchen appliances are commanded by hand, never by a model") if {
	# The oven heats and nobody has to be in the room
	entry.function == "Haushaltstechnik"
} else := refuses("sensor values, switch internals and status feedback are not controls") if {
	entry.function in {"Sensorik", "Bedienelement", "Entertainment"}
} else := refuses("meter alarms, reading dates and resets") if {
	entry.function == "Versorgungstechnik"
	"Energiezähler" in segments
} else := refuses("shading automation parameters") if {
	entry.function == "Beschattung"
	"Automatik" in segments
} else := refuses("appliances are never switched at the socket") if {
	appliance_at_the_socket
} else := refuses("feedback objects and non-idempotent steps") if {
	feedback_or_step
} else := refuses("detector outputs and modes; switch the light itself") if {
	entry.function == "Bewegungsmelder"
} else := refuses("commissioning parameters, counters and clocks") if {
	parameter
} else := lighting if {
	entry.function == "Beleuchtung"
} else := any_value if {
	# The sockets a person may switch, by their device; Fehrnseh is how the catalog spells one
	entry.function == "Schalten"
	datapoint == "Ein/Aus"
	device in {"Steckdose", "Schreibtisch", "Bett", "Fernseh", "Fehrnseh", "Schrank", "Heizkörper", "Kücheninsel"}
} else := shading if {
	entry.function == "Beschattung"
} else := room_climate if {
	entry.function == "Raumklima"
} else := scenes_and_all_off if {
	entry.function == "Allgemein"
} else := ventilation if {
	entry.function == "Versorgungstechnik"
	"KWL" in segments
} else := wallbox if {
	entry.function == "Versorgungstechnik"
	"Wallbox" in segments
}

lighting := any_value if {
	# On and off, percent, percent
	datapoint in {"Ein/Aus", "Dimmen-Absolut", "Farbwert"}
} else := between(2700, 6500) if {
	# Kelvin
	datapoint == "Farbtemperatur"
} else := refuses("RGB triple, no range to check yet") if {
	datapoint == "Farbsteuerung"
}

shading := any_value if {
	# Fahren: false is up, true is down. Position and Rotation in percent
	datapoint in {"Fahren", "Stoppen", "Position", "Rotation"}
}

room_climate := between(16, 24) if {
	# °C
	datapoint == "Soll-Temperatur"
} else := between(-3, 3) if {
	# Kelvin
	datapoint in {"Sollwertverschiebung", "Sollwertveränderung"}
} else := one_of({0, 1, 2, 3}) if {
	# Auto, comfort, standby, economy; building protection (4) stays out
	datapoint == "HVAC"
} else := between(40, 70) if {
	# Percent
	datapoint == "Soll-Luftfeuchtigkeit"
} else := any_value if {
	datapoint in {"Ein/Aus", "Nachtmodus"}
} else := dehumidifier if {
	device == "Entfeuchter"
} else := air_purifier if {
	device == "Luftreiniger"
}

# The appliance's own numbers, as midea-nats-bridge's README lists them
dehumidifier := one_of({1, 2, 3, 4}) if {
	# No mode, dry clothes, continuous, smart
	datapoint == "Modus"
} else := one_of({40, 60, 80}) if {
	# Low, medium, high
	datapoint == "Lüfterstufe"
}

# The ranges dyson-nats-bridge accepts
air_purifier := between(0, 10) if {
	# 0 is auto
	datapoint == "Lüfterstufe"
} else := between(0, 4) if {
	# Off, 45, 90, 180, 350 degrees
	datapoint == "Drehmodus"
}

# Per room and house-wide alike; the approval decides
scenes_and_all_off := one_of({true}) if {
	datapoint == "Alles-Aus"
} else := any_value if {
	datapoint == "Szenen"
}

ventilation := between(0, 3) if {
	# Away, low, medium, high
	datapoint == "Lüfterstufe"
} else := any_value if {
	# One trigger per level
	startswith(datapoint, "Lüfterstufe-")
} else := any_value if {
	datapoint == "Automatikmodus"
}

wallbox := one_of({0, 2, 3}) if {
	# Fast, PV, PV with a minimum; off (1) goes through Ein-Freigabe
	datapoint == "Lademodi"
} else := any_value if {
	datapoint == "Ein-Freigabe"
} else := any_value if {
	# One trigger per mode
	startswith(datapoint, "Lademodus-")
}
