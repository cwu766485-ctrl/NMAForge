# vivado -mode batch -source collect_timing.tcl -log collect_timing.log -journal collect_timing.jou -tclargs <fully-routed.dcp> <NEW-output-dir>
# Diagnostic only. Never edit clocks or write a bitstream.
if {$argc != 2} {error "Expected checkpoint and NEW report directory"}
set dcp [file normalize [lindex $argv 0]]
set out [file normalize [lindex $argv 1]]
if {![file isfile $dcp] || [file exists $out]} {error "Missing DCP or output directory already exists"}
file mkdir $out
set_param general.maxThreads 2
open_checkpoint $dcp
set fh [open [file join $out context.txt] w]
puts $fh "DCP=$dcp"
puts $fh "PART=[get_property PART [current_design]]"
puts $fh "VIVADO=[version -short]"
foreach c [get_clocks] {puts $fh "CLOCK=$c period_ns=[get_property PERIOD $c]"}
close $fh
report_route_status -file $out/route.rpt
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -file $out/summary.rpt
report_timing -delay_type max -max_paths 100 -nworst 1 -path_type full_clock_expanded -file $out/setup100.rpt
report_timing -delay_type min -max_paths 50 -nworst 1 -path_type full_clock_expanded -file $out/hold50.rpt
report_drc -file $out/drc.rpt
report_methodology -file $out/methodology.rpt
report_high_fanout_nets -file $out/fanout.rpt
report_design_analysis -congestion -file $out/congestion.rpt
foreach {kind cap} {max 20000 min 2000} {
    set fp [open $out/${kind}_violations.tsv w]
    puts $fp "slack_ns\tstart\tend"
    set paths [get_timing_paths -quiet -delay_type $kind -max_paths $cap -nworst 1 -slack_lesser_than 0.0]
    foreach p $paths {
        puts $fp [join [list [get_property SLACK $p] [get_property STARTPOINT_PIN $p] [get_property ENDPOINT_PIN $p]] "\t"]
    }
    close $fp
    puts "SAMPLE $kind [llength $paths] cap $cap. Use summary.rpt for authoritative totals."
}
close_design
