# Hierarchical / block-isolated Formality LEC for ai_accel_top.
# Started by `asic/run.sh lec_hier <run>`, which sets every NMA_* variable.
#
# Modes (NMA_FM_HIER_MODE, default "generate"):
#   generate   Elaborate ref/impl with SVF, write $out/lec_hier/hier_verify.tcl
#              via write_hierarchical_verification_script, and save setup session.
#   run        Generate (if needed) and source hier_verify.tcl.
#   blackbox   Black-box modules in NMA_FM_BLACKBOX (default:
#              "ai_tensor_matrix_core ai_tensor_sfu_core") and verify top.
#   subdesign  Verify a single subdesign NMA_FM_SUBDESIGN (e.g.
#              ai_tensor_matrix_core, ai_tensor_sfu_core,
#              ai_mixed_precision_dot_core) using the full-chip SVF.
#
# Optional:
#   NMA_FM_EFFORT     verification_effort_level (low|medium|high|super)
#   NMA_FM_TIMEOUT    verification_timeout_limit (h:m:s)
#   NMA_FM_CORES      max_cores (default NMA_CORES)
#   NMA_FM_DP_EFFORT  verification_datapath_effort_level (default "low" here to
#                     prevent SVF datapath hang/OOM)
#   NMA_FM_CLOCK_GATE set by run.sh when manifest has clock_gating=1

set repo   $::env(NMA_REPO)
set out    $::env(NMA_OUT)
set top    $::env(NMA_TOP)
set run    [file tail $out]
set corner $::env(NMA_DC_CORNER)
set mode   [expr {[info exists ::env(NMA_FM_HIER_MODE)] ? $::env(NMA_FM_HIER_MODE) : "generate"}]

if {$mode eq "subdesign"} {
    set sub [expr {[info exists ::env(NMA_FM_SUBDESIGN)] ? $::env(NMA_FM_SUBDESIGN) : ""}]
    if {$sub eq ""} { puts "NMA_FAIL lec_hier: NMA_FM_SUBDESIGN is required for mode=subdesign"; exit 2 }
    set rpt $out/lec_hier/$sub
} else {
    set sub ""
    set rpt $out/lec_hier
}
file mkdir $rpt $rpt/work

foreach f [list $out/netlist/$top.v $out/netlist/$top.svf] {
    if {![file exists $f]} { puts "NMA_FAIL lec_hier: no $f"; exit 2 }
}

set_app_var synopsys_auto_setup true
set_app_var hdlin_dwroot $::env(NMA_DC_ROOT)
set_app_var verification_failing_point_limit 0
set_host_options -max_cores [expr {[info exists ::env(NMA_FM_CORES)] ? $::env(NMA_FM_CORES) : $::env(NMA_CORES)}]
if {[info exists ::env(NMA_FM_EFFORT)]}  { set_app_var verification_effort_level $::env(NMA_FM_EFFORT) }
if {[info exists ::env(NMA_FM_TIMEOUT)]} { set_app_var verification_timeout_limit $::env(NMA_FM_TIMEOUT) }
# Default to low datapath pre-verification effort to avoid SVF hang/OOM.
set dp_effort [expr {[info exists ::env(NMA_FM_DP_EFFORT)] ? $::env(NMA_FM_DP_EFFORT) : "low"}]
set_app_var verification_datapath_effort_level $dp_effort
if {[info exists ::env(NMA_FM_CLOCK_GATE)]} { set_app_var verification_clock_gate_hold_mode low }

set_svf $out/netlist/$top.svf

foreach db [concat $::env(NMA_STD_DB_$corner) $::env(NMA_SRAM_DB_$corner)] { read_db $db }

set rtl_repo [expr {[info exists ::env(NMA_RTL_REPO)] ? $::env(NMA_RTL_REPO) : $repo}]
source $repo/asic/syn/scripts/rtl_list.tcl
set rtl [nma_rtl_list $rtl_repo]
lappend rtl $::env(NMA_SRAM_WRAPPER)
if {![read_sverilog -r $rtl]} { puts "NMA_FAIL lec_hier: read reference"; exit 3 }
if {$mode ne "subdesign"} {
    if {$::env(NMA_PARAMS) eq ""} { set ok [set_top r:/WORK/$top] } \
    else { set ok [set_top r:/WORK/$top -parameter $::env(NMA_PARAMS)] }
    if {!$ok} { puts "NMA_FAIL lec_hier: elaborate reference"; exit 3 }

    if {![read_verilog -i $out/netlist/$top.v]} { puts "NMA_FAIL lec_hier: read netlist"; exit 4 }
    if {![set_top i:/WORK/$top]} { puts "NMA_FAIL lec_hier: link netlist"; exit 4 }
} else {
    set sub_params [expr {[info exists ::env(NMA_FM_SUB_PARAMS)] ? $::env(NMA_FM_SUB_PARAMS) : ""}]
    if {$sub_params eq ""} { set ok [set_top r:/WORK/$sub] } \
    else { set ok [set_top r:/WORK/$sub -parameter $sub_params] }
    if {!$ok} { puts "NMA_FAIL lec_hier: set_top r:/WORK/$sub"; exit 5 }

    if {![read_verilog -i $out/netlist/$top.v]} { puts "NMA_FAIL lec_hier: read netlist"; exit 4 }
    set i_sub [get_designs -quiet i:/WORK/${sub}*]
    if {[sizeof_collection $i_sub] == 0 || ![set_top [index_collection $i_sub 0]]} {
        puts "NMA_FAIL lec_hier: set_top i:/WORK/$sub"; exit 5
    }
}

proc row_total {text label} {
    foreach line [split $text \n] {
        if {[string match "*$label*" $line]} { return [lindex [regexp -all -inline {\d+} $line] end] }
    }
    return 0
}

proc write_lec_summary {rpt run mode target vok status_text n_unmatched_ref n_unmatched_impl} {
    set result INCONCLUSIVE
    regexp {Verification (SUCCEEDED|FAILED|INCONCLUSIVE)} $status_text -> result
    if {$vok && $result ne "SUCCEEDED"} { set result SUCCEEDED }
    set line [format "NMA_LEC_HIER run=%s mode=%s target=%s result=%s passing=%s failing=%s aborted=%s unverified=%s unmatched_ref=%s unmatched_impl=%s" \
        $run $mode $target $result \
        [row_total $status_text "Passing (equivalent)"] \
        [row_total $status_text "Failing (not equivalent)"] \
        [row_total $status_text "Aborted"] \
        [row_total $status_text "Unverified"] \
        $n_unmatched_ref $n_unmatched_impl]
    set fh [open $rpt/summary.txt w]; puts $fh $line; close $fh
    puts $line
    return $result
}

if {$mode eq "generate" || $mode eq "run"} {
    redirect -file $rpt/black_boxes.rpt { report_black_boxes }
    redirect -file $rpt/guidance.rpt    { report_guidance -summary }
    set hier_tcl $rpt/hier_verify.tcl
    redirect -file $rpt/hier_gen.log { write_hierarchical_verification_script -replace $hier_tcl }
    if {$mode eq "generate"} {
        save_session -replace $rpt/fm_hier_setup
        set line [format "NMA_LEC_HIER run=%s mode=generate target=%s result=GENERATED script=%s" $run $top $hier_tcl]
        set fh [open $rpt/summary.txt w]; puts $fh $line; close $fh
        puts $line
        exit
    }
    redirect -file $rpt/hier_verify.log { set vok [source $hier_tcl] }
    redirect -file $rpt/status.rpt     { report_status }
    redirect -file $rpt/failing.rpt    { report_failing_points }
    redirect -file $rpt/aborted.rpt    { report_aborted_points }
    redirect -file $rpt/unverified.rpt { report_unverified_points }
    redirect -variable status_text     { report_status }
    set n_unmatched_ref  [llength [report_unmatched_points -reference -list]]
    set n_unmatched_impl [llength [report_unmatched_points -implementation -list]]
    set res [write_lec_summary $rpt $run $mode $top $vok $status_text $n_unmatched_ref $n_unmatched_impl]
    if {$res ne "SUCCEEDED"} { save_session -replace $rpt/fm_hier }
    exit
} elseif {$mode eq "blackbox"} {
    set bblist [expr {[info exists ::env(NMA_FM_BLACKBOX)] ? $::env(NMA_FM_BLACKBOX) : "ai_tensor_matrix_core ai_tensor_sfu_core"}]
    foreach m $bblist {
        foreach side {r i} {
            foreach_in_collection d [get_designs -quiet ${side}:/WORK/${m}*] {
                catch { set_black_box $d }
            }
        }
    }
    redirect -file $rpt/black_boxes.rpt { report_black_boxes }
    redirect -file $rpt/guidance.rpt    { report_guidance -summary }
    redirect -file $rpt/match.log       { match }
    redirect -file $rpt/unmatched.rpt   { report_unmatched_points }
    redirect -file $rpt/verify.log      { set vok [verify] }
    redirect -file $rpt/status.rpt      { report_status }
    redirect -file $rpt/failing.rpt     { report_failing_points }
    redirect -file $rpt/aborted.rpt     { report_aborted_points }
    redirect -file $rpt/unverified.rpt  { report_unverified_points }
    redirect -variable status_text      { report_status }
    set n_unmatched_ref  [llength [report_unmatched_points -reference -list]]
    set n_unmatched_impl [llength [report_unmatched_points -implementation -list]]
    set res [write_lec_summary $rpt $run $mode $top $vok $status_text $n_unmatched_ref $n_unmatched_impl]
    if {$res ne "SUCCEEDED"} { save_session -replace $rpt/fm_bb }
    exit
} elseif {$mode eq "subdesign"} {
    redirect -file $rpt/black_boxes.rpt { report_black_boxes }
    redirect -file $rpt/guidance.rpt    { report_guidance -summary }
    redirect -file $rpt/match.log       { match }
    redirect -file $rpt/unmatched.rpt   { report_unmatched_points }
    redirect -file $rpt/verify.log      { set vok [verify] }
    redirect -file $rpt/status.rpt      { report_status }
    redirect -file $rpt/failing.rpt     { report_failing_points }
    redirect -file $rpt/aborted.rpt     { report_aborted_points }
    redirect -file $rpt/unverified.rpt  { report_unverified_points }
    redirect -variable status_text      { report_status }
    set n_unmatched_ref  [llength [report_unmatched_points -reference -list]]
    set n_unmatched_impl [llength [report_unmatched_points -implementation -list]]
    set res [write_lec_summary $rpt $run $mode $sub $vok $status_text $n_unmatched_ref $n_unmatched_impl]
    if {$res ne "SUCCEEDED"} { save_session -replace $rpt/fm_sub }
    exit
} else {
    puts "NMA_FAIL lec_hier: unknown NMA_FM_HIER_MODE=$mode (use generate|run|blackbox|subdesign)"
    exit 2
}
