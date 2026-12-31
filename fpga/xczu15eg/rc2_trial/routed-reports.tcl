# Preserve the original flow verdict even if supplemental report collection fails.
set script_dir [file dirname [info script]]
set flow_status [catch {
    source [file join $script_dir src fpga xczu15eg scripts build_board.tcl]
} flow_message flow_options]
set report_dir [file join $::env(NMAFORGE_BOARD_BUILD) reports]
if {[file exists [file join $report_dir timing_routed.rpt]]} {
    report_route_status -file [file join $report_dir route_status.rpt]
    report_clocks -file [file join $report_dir clocks_routed.rpt]
}
if {$flow_status} {
    return -options $flow_options $flow_message
}
