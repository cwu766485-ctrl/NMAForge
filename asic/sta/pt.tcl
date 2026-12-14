# PrimeTime pre-layout STA of one corner on the mapped netlist.
# The constraints are the source SDC, not the one written by DC.
set out $::env(NMA_OUT)
set top $::env(NMA_TOP)
set corner $::env(NMA_PT_CORNER)
set derate $::env(NMA_PT_DERATE)
set rpt $out/sta/$corner[expr {$derate == 1.0 ? {} : "_derate$derate"}]
file mkdir $rpt
set_app_var link_path [concat * $::env(NMA_STD_DB_$corner) $::env(NMA_SRAM_DB_$corner)]
set_app_var report_default_significant_digits 3
set_app_var timing_remove_clock_reconvergence_pessimism true
set_app_var timing_save_pin_arrival_and_slack true
read_verilog $out/netlist/$top.v
current_design $top
if {![link_design $top]} { puts "NMA_FAIL link"; exit 2 }
source -echo -verbose $::env(NMA_SDC)
if {$derate != 1.0} { set_timing_derate -late -data -cell_delay $derate }
redirect -file $rpt/check_timing.rpt { check_timing -verbose }
update_timing -full
if {[info exists ::env(NMA_WRITE_SDF)] && $::env(NMA_WRITE_SDF) ne "0"} {
    write_sdf -version 3.0 -context verilog $rpt/${top}_${corner}.sdf
}
redirect -file $rpt/analysis_coverage.rpt { report_analysis_coverage }
redirect -file $rpt/global_timing.rpt { report_global_timing }
redirect -file $rpt/timing_max.rpt { report_timing -delay_type max -max_paths 50 -nworst 1 -path_type full_clock -input_pins -nets -transition_time -capacitance -nosplit }
redirect -file $rpt/timing_min.rpt { report_timing -delay_type min -max_paths 50 -nworst 1 -path_type full_clock -input_pins -nosplit }
redirect -file $rpt/timing_reg2reg.rpt { report_timing -delay_type max -from [all_registers -clock_pins] -to [all_registers -data_pins] -max_paths 50 -nosplit }
redirect -file $rpt/recovery_removal.rpt {
    report_constraint -recovery -removal -min_pulse_width -min_period -verbose -nosplit }
redirect -file $rpt/violators.rpt { report_constraint -all_violators -nosplit }
redirect -file $rpt/qor.rpt { report_qor }
proc summary {dt paths} {
    set n 0; set tns 0.0; set wns ""
    foreach_in_collection p $paths {
        set s [get_attribute $p slack]
        if {$wns eq "" || $s < $wns} { set wns $s }
        if {$s < 0} { incr n; set tns [expr {$tns+$s}] }
    }
    return "${dt}_wns=$wns ${dt}_tns=$tns ${dt}_violating_endpoints=$n"
}
set setup [summary setup [get_timing_paths -delay_type max -max_paths 1000000 -slack_lesser_than 100]]
set hold  [summary hold  [get_timing_paths -delay_type min -max_paths 1000000 -slack_lesser_than 100]]
set r2r [get_attribute [get_timing_paths -delay_type max -from [all_registers -clock_pins] -to [all_registers -data_pins]] slack]
set fh [open $rpt/summary.txt w]
set line "NMA_STA corner=$corner derate=$derate period=$::env(NMA_PERIOD_NS) $setup $hold reg2reg_setup_wns=$r2r"
puts $fh $line; close $fh; puts $line
exit
