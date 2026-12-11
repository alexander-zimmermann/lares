# The rule of each tool that is no read, under the tool's name: an allow, or the refusal the client reads.
package lares.policy.tools

import rego.v1

import data.lares.policy.knx

# Starting a run is no write of its own
start_run := {"allow": true}

# A use case's memory is edited on the dashboard
get_memory := {"allow": true}

append_memory := {"allow": true}

# A verdict is set again
set_verdict := {"allow": true}

# A wiki page keeps its history
create_page := {"allow": true}

update_page := {"allow": true}

# A KNX write passes seven stages (knx.rego); the person approves it on the harness's card
write_knx := {"allow": true} if knx.allowed

write_knx := {"refusal": knx.refusal} if not knx.allowed
