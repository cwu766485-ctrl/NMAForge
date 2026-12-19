# Real Vivado probe-resolution/insertion audit on the actual synthesized module.
# No placement, routing, programming, or official bitstream is generated.
if {![info exists ::env(NMAFORGE_DEBUG_DCP)]} {error "NMAFORGE_DEBUG_DCP required"}
open_checkpoint $::env(NMAFORGE_DEBUG_DCP)
set clk [get_nets -quiet -of_objects [get_ports aclk]]
if {[llength $clk] != 1} {error "Unexpected OOC aclk net: $clk"}
set ::env(NMAFORGE_ILA_CLOCK_NET) [lindex $clk 0]
set ::env(NMAFORGE_ILA_SCOPE) {^inst/}
source [file join [file dirname [info script]] ../scripts/insert_internal_ila.tcl]
puts "NMA_INTERNAL_ILA_AUDIT_PASS cores=[get_debug_cores]"
exit
