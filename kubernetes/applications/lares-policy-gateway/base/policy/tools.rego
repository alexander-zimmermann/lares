# The rule of each tool that is no read, under the tool's name. None waits for an approval.
package lares.policy.tools

import rego.v1

# Starting a run is no write of its own
start_run := {"allow": true}

# A use case's memory is edited on the dashboard
get_memory := {"allow": true}

append_memory := {"allow": true}

# A verdict is set again
set_verdict := {"allow": true}

# A wiki page keeps its history
update_wiki_page := {"allow": true}
