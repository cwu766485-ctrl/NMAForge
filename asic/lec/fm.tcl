# Formality: RTL (the DC source list and parameters) against the DC netlist.
# Started by `asic/run.sh lec <run>`, which sets every NMA_* variable.
#
# Reference       asic/syn/scripts/rtl_list.tcl + $NMA_SRAM_WRAPPER, no defines,
#                 elaborated with $NMA_PARAMS (the same as dc.tcl)
# Implementation  $NMA_OUT/netlist/$top.v
# Guidance        $NMA_OUT/netlist/$top.svf
# Libraries       standard cells and SRAM .db of the DC corner, read once and
#                 shared; the SRAM macros are library cells on both sides
#
# Optional: NMA_FM_EFFORT (verification_effort_level: low|medium|high|super),
# NMA_FM_TIMEOUT (verification_timeout_limit, h:m:s), NMA_FM_CORES,
# NMA_FM_DP_EFFORT (verification_datapath_effort_level).
# NMA_FM_CLOCK_GATE is set by run.sh when the run was compiled with clock gating.
set repo   $::env(NMA_REPO)
set out    $::env(NMA_OUT)
set top    $::env(NMA_TOP)
set run    [file tail $out]
set corner $::env(NMA_DC_CORNER)
set rpt    $out/lec
file mkdir $rpt $out/lec/work

foreach f [list $out/netlist/$top.v $out/netlist/$top.svf] {
    if {![file exists $f]} { puts "NMA_FAIL lec: no $f"; exit 2 }
}

set_app_var synopsys_auto_setup true
set_app_var hdlin_dwroot $::env(NMA_DC_ROOT)
set_app_var verification_failing_point_limit 0
set_host_options -max_cores [expr {[info exists ::env(NMA_FM_CORES)] ? $::env(NMA_FM_CORES) : $::env(NMA_CORES)}]
if {[info exists ::env(NMA_FM_EFFORT)]}  { set_app_var verification_effort_level $::env(NMA_FM_EFFORT) }
if {[info exists ::env(NMA_FM_TIMEOUT)]} { set_app_var verification_timeout_limit $::env(NMA_FM_TIMEOUT) }
# Datapath pre-verification during SVF processing (automatic|low|medium|high|unlimited).
# "automatic" may spend hours on one divider before verify starts; with "low" the
# hard part moves to verify, which verification_timeout_limit bounds.
if {[info exists ::env(NMA_FM_DP_EFFORT)]} { set_app_var verification_datapath_effort_level $::env(NMA_FM_DP_EFFORT) }
# A netlist with DC clock gating (latch-based ICG, clock held low when disabled).
if {[info exists ::env(NMA_FM_CLOCK_GATE)]} { set_app_var verification_clock_gate_hold_mode low }

set_svf $out/netlist/$top.svf

foreach db [concat $::env(NMA_STD_DB_$corner) $::env(NMA_SRAM_DB_$corner)] { read_db $db }

set rtl_repo [expr {[info exists ::env(NMA_RTL_REPO)] ? $::env(NMA_RTL_REPO) : $repo}]
source $repo/asic/syn/scripts/rtl_list.tcl
set rtl [nma_rtl_list $rtl_repo]
lappend rtl $::env(NMA_SRAM_WRAPPER)
if {![read_sverilog -r $rtl]} { puts "NMA_FAIL lec: read reference"; exit 3 }
if {$::env(NMA_PARAMS) eq ""} { set ok [set_top r:/WORK/$top] } \
else { set ok [set_top r:/WORK/$top -parameter $::env(NMA_PARAMS)] }
if {!$ok} { puts "NMA_FAIL lec: elaborate reference"; exit 3 }

if {![read_verilog -i $out/netlist/$top.v]} { puts "NMA_FAIL lec: read netlist"; exit 4 }
if {![set_top i:/WORK/$top]} { puts "NMA_FAIL lec: link netlist"; exit 4 }

redirect -file $rpt/black_boxes.rpt { report_black_boxes }
redirect -file $rpt/guidance.rpt    { report_guidance -summary }
redirect -file $rpt/match.log       { match }
redirect -file $rpt/unmatched.rpt   { report_unmatched_points }

# verify returns 1 only when the result is SUCCEEDED.
redirect -file $rpt/verify.log { set vok [verify] }

redirect -file $rpt/status.rpt          { report_status }
redirect -file $rpt/failing.rpt         { report_failing_points }
redirect -file $rpt/aborted.rpt         { report_aborted_points }
redirect -file $rpt/unverified.rpt      { report_unverified_points }
redirect -file $rpt/guidance_after.rpt  { report_guidance -summary }
redirect -file $rpt/datapath.rpt        { report_guidance -datapath -long }
redirect -variable status_text          { report_status }
set n_unmatched_ref  [llength [report_unmatched_points -reference -list]]
set n_unmatched_impl [llength [report_unmatched_points -implementation -list]]

# Counts from the report text (last column, TOTAL, of each compare-point row).
proc row_total {text label} {
    foreach line [split $text \n] {
        if {[string match "*$label*" $line]} { return [lindex [regexp -all -inline {\d+} $line] end] }
    }
    return 0
}
set result INCONCLUSIVE
regexp {Verification (SUCCEEDED|FAILED|INCONCLUSIVE)} $status_text -> result
if {$vok && $result ne "SUCCEEDED"} { set result SUCCEEDED }
set line [format "NMA_LEC run=%s result=%s passing=%s failing=%s aborted=%s unverified=%s unmatched_ref=%s unmatched_impl=%s" \
    $run $result [row_total $status_text "Passing (equivalent)"] [row_total $status_text "Failing (not equivalent)"] \
    [row_total $status_text "Aborted"] [row_total $status_text "Unverified"] \
    $n_unmatched_ref $n_unmatched_impl]
set fh [open $rpt/summary.txt w]; puts $fh $line; close $fh
puts $line
# Keep the session for debugging hierarchical fallbacks: fm_shell -session lec/fm.fss
if {$result ne "SUCCEEDED"} { save_session -replace $rpt/fm }
exit
