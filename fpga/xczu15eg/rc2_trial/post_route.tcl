# Isolated, optional follow-up on a completed, routed checkpoint only.
# No bitstream, XSA, clock changes, incremental run or changes to the input DCP.
if {$argc != 2} {error "Expected a routed checkpoint and a new output directory"}
set dcp [file normalize [lindex $argv 0]]
set out [file normalize [lindex $argv 1]]
if {![file isfile $dcp] || [file exists $out]} {error "Check checkpoint and fresh output directory"}
file mkdir $out
set_param general.maxThreads 2
open_checkpoint $dcp
if {[get_property PART [current_design]] ne "xczu15eg-ffvb1156-2-i"} {error "Unexpected part"}
set fd [open [file join $out input.txt] w]
puts $fd "DCP=$dcp"
puts $fd "VIVADO=[version -short]"
foreach c [get_clocks] {puts $fd "CLOCK=$c period_ns=[get_property PERIOD $c]"}
close $fd
report_route_status -file $out/route_before.rpt
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -file $out/before.rpt
phys_opt_design -directive AggressiveExplore
write_checkpoint $out/optimized.dcp
report_route_status -file $out/route_after.rpt
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -file $out/after.rpt
report_drc -file $out/drc.rpt
report_methodology -file $out/methodology.rpt
report_timing -delay_type max -max_paths 100 -nworst 1 -file $out/setup100.rpt
report_timing -delay_type min -max_paths 50 -nworst 1 -file $out/hold50.rpt
close_design
