# What OPA keeps out of its decision log: the log holds decisions on tool calls only.
package system.log

import rego.v1

# A read of the hidden list over the REST API
drop if input.path == "lares/policy/hidden"
