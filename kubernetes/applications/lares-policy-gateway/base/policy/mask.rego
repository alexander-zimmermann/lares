# What OPA erases from a decision before it logs it; the line names each erased path.
package system.log

import rego.v1

# The agent gateway hands the call over a second time as one string
mask contains "/input/attributes/request/http/body"

# An argument over 1 KiB, a wiki page's content for one
large contains name if {
	some name, value in input.input.parsed_body.params.arguments
	count(json.marshal(value)) > 1024
}

mask contains sprintf("/input/parsed_body/params/arguments/%s", [name]) if {
	some name in large
	plain(name)
}

# OPA finds no argument under a name it would escape: a large one takes all arguments along
mask contains "/input/parsed_body/params/arguments" if {
	some name in large
	not plain(name)
}

plain(name) if regex.match(`^[\w.-]+$`, name)
