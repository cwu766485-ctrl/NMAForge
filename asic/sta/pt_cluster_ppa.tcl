# PrimeTime hierarchical Compute Cluster PPA (Timing, Cell/Reg/ICG) audit.
# Outputs $out/reports/cluster_ppa_$corner.rpt without exposing cell/library names.
set out    $::env(NMA_OUT)
set top    $::env(NMA_TOP)
set run    [file tail $out]
set corner $::env(NMA_PT_CORNER)
set rpt    $out/reports
file mkdir $rpt

set_app_var link_path [concat * $::env(NMA_STD_DB_$corner) $::env(NMA_SRAM_DB_$corner)]
set_app_var report_default_significant_digits 4
set_app_var timing_remove_clock_reconvergence_pessimism true
read_verilog $out/netlist/$top.v
current_design $top
if {![link_design $top]} { puts "NMA_FAIL link"; exit 2 }
source -echo -verbose $::env(NMA_SDC)
update_timing -full

set targets {
    {Full_NPU           .}
    {Compute_Cluster    compute_cluster_u}
    {Matrix_Core        compute_cluster_u/tensor_matrix_u}
    {Scalar_INT8        compute_cluster_u/core_u}
    {Mixed_Precision_FP compute_cluster_u/mixed_precision_dot_core_u}
    {SFU                compute_cluster_u/tensor_sfu_u}
    {CNN                compute_cluster_u/conv_linebuffer_u}
    {KV_Cache           compute_cluster_u/kv_cache_u}
}

proc path_wns {pins delay_type} {
    if {[sizeof_collection $pins] == 0} { return [list "NA" 0] }
    set worst_p [get_timing_paths -delay_type $delay_type -to $pins -max_paths 1]
    if {[sizeof_collection $worst_p] == 0} { return [list "NA" 0] }
    set sl [get_attribute -quiet [index_collection $worst_p 0] slack]
    set swns [expr {$sl ne "" ? [format "%.4f" $sl] : "NA"}]
    set viol 0
    if {$sl ne "" && $sl < 0.0} {
        set viol [sizeof_collection [get_timing_paths -delay_type $delay_type -to $pins -max_paths 1000 -slack_lesser_than 0.0]]
    }
    return [list $swns $viol]
}

set fh [open $rpt/cluster_ppa_${corner}.rpt w]
puts $fh "# NMA_CLUSTER_PPA run=$run corner=$corner"
puts $fh [format "%-20s %-42s %10s %10s %8s %10s %8s %10s %8s" \
    "Module" "Hierarchy" "LeafCells" "SeqRegs" "ICGs" "SetupWNS" "SetViol" "HoldWNS" "HoldViol"]
puts $fh [string repeat "-" 131]

foreach entry $targets {
    set label [lindex $entry 0]
    set hier  [lindex $entry 1]
    if {$hier eq "."} {
        set all_cells [get_cells -hier -quiet -filter "is_hierarchical==false"]
        set seq_cells [get_cells -hier -quiet -filter "is_hierarchical==false && is_sequential==true && is_integrated_clock_gating_cell!=true"]
        set icg_cells [get_cells -hier -quiet -filter "is_integrated_clock_gating_cell==true"]
        set max_p [get_timing_paths -delay_type max -max_paths 1]
        set min_p [get_timing_paths -delay_type min -max_paths 1]
        set swns [expr {[sizeof_collection $max_p] > 0 ? [format "%.4f" [get_attribute [index_collection $max_p 0] slack]] : "NA"}]
        set hwns [expr {[sizeof_collection $min_p] > 0 ? [format "%.4f" [get_attribute [index_collection $min_p 0] slack]] : "NA"}]
        set sviol [sizeof_collection [get_timing_paths -delay_type max -max_paths 1000 -slack_lesser_than 0.0]]
        set hviol [sizeof_collection [get_timing_paths -delay_type min -max_paths 1000 -slack_lesser_than 0.0]]
    } else {
        set all_cells [get_cells -hier -quiet -filter "is_hierarchical==false && full_name=~${hier}/*"]
        set seq_cells [get_cells -hier -quiet -filter "is_hierarchical==false && is_sequential==true && is_integrated_clock_gating_cell!=true && full_name=~${hier}/*"]
        set icg_cells [get_cells -hier -quiet -filter "is_integrated_clock_gating_cell==true && full_name=~${hier}/*"]
        set seq_all   [get_cells -hier -quiet -filter "is_sequential==true && full_name=~${hier}/*"]
        set end_pins  [get_pins -of_objects $seq_all -quiet -filter "direction==in && is_clock_pin==false"]
        lassign [path_wns $end_pins max] swns sviol
        lassign [path_wns $end_pins min] hwns hviol
    }
    set n_all [sizeof_collection $all_cells]
    set n_seq [sizeof_collection $seq_cells]
    set n_icg [sizeof_collection $icg_cells]
    set line [format "%-20s %-42s %10d %10d %8d %10s %8d %10s %8d" \
        $label $hier $n_all $n_seq $n_icg $swns $sviol $hwns $hviol]
    puts $fh $line
    puts "CLUSTER_PPA_ROW $corner $line"
}
close $fh
puts "NMA_CLUSTER_PPA_DONE run=$run corner=$corner file=$rpt/cluster_ppa_${corner}.rpt"
exit
