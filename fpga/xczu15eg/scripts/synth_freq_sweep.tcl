# OOC frequency sweep for ai_accel_top on XCZU15EG (100 / 150 / 200 / 250 MHz).
# Usage:
#   SPAD_WORDS_PER_BANK=32768 vivado -mode batch -source fpga/xczu15eg/scripts/synth_freq_sweep.tcl
set SCRIPT_DIR [file normalize [file dirname [info script]]]
set FPGA_DIR [file normalize "$SCRIPT_DIR/.."]
set REPO_ROOT [file normalize "$FPGA_DIR/../.."]

set SPAD_WORDS_PER_BANK [expr {[info exists ::env(SPAD_WORDS_PER_BANK)] ? $::env(SPAD_WORDS_PER_BANK) : 32768}]
set FPGA_PART [expr {[info exists ::env(FPGA_PART)] ? $::env(FPGA_PART) : "xczu15eg-ffvb1156-2-i"}]
set FREQ_LIST [expr {[info exists ::env(NMAFORGE_FREQ_LIST)] ? $::env(NMAFORGE_FREQ_LIST) : {100 150 200 250}}]
set SWEEP_DIR "$FPGA_DIR/build/freq_sweep"

file mkdir $SWEEP_DIR
source "$FPGA_DIR/ai_accel_rtl.tcl"

set csv_path "$SWEEP_DIR/freq_sweep_summary.csv"
set csv_fd [open $csv_path w]
puts $csv_fd "freq_mhz,period_ns,spad_words_per_bank,setup_wns_ns,setup_tns_ns,hold_wns_ns,luts,ffs,ramb36,uram,dsp48,timing_closed"
flush $csv_fd

proc extract_metric {text pattern} {
    if {[regexp -line $pattern $text -> val]} {
        return $val
    }
    return "0"
}

foreach freq_mhz $FREQ_LIST {
    set period_ns [format "%.3f" [expr {1000.0 / double($freq_mhz)}]]
    set run_dir "$SWEEP_DIR/${freq_mhz}mhz"
    set rpt_dir "$run_dir/reports"
    file mkdir $rpt_dir

    puts "=== NMAForge XCZU15EG OOC Frequency Sweep: ${freq_mhz} MHz (${period_ns} ns) ==="
    create_project -in_memory -part $FPGA_PART
    foreach rtl_file $AI_ACCEL_RTL_FILES {
        read_verilog -sv $rtl_file
    }

    synth_design -top ai_accel_top -part $FPGA_PART -mode out_of_context \
                 -flatten_hierarchy rebuilt -generic SPAD_WORDS_PER_BANK=$SPAD_WORDS_PER_BANK
    create_clock -name aclk -period $period_ns [get_ports aclk]
    set_false_path -from [get_ports aresetn]

    opt_design
    place_design
    phys_opt_design
    route_design
    phys_opt_design -directive AggressiveExplore

    report_timing_summary -delay_type min_max -max_paths 20 -report_unconstrained \
                          -file "$rpt_dir/timing_routed.rpt"
    report_utilization -file "$rpt_dir/utilization_routed.rpt"
    report_power -file "$rpt_dir/power_routed.rpt"
    write_checkpoint -force "$run_dir/ai_accel_top_${freq_mhz}mhz_routed.dcp"

    set setup_paths [get_timing_paths -delay_type max -max_paths 1]
    set hold_paths [get_timing_paths -delay_type min -max_paths 1]
    set setup_wns [expr {[llength $setup_paths] ? [get_property SLACK $setup_paths] : 0.0}]
    set hold_wns  [expr {[llength $hold_paths]  ? [get_property SLACK $hold_paths]  : 0.0}]

    set t_fd [open "$rpt_dir/timing_routed.rpt" r]
    set t_txt [read $t_fd]
    close $t_fd
    set setup_tns "0.0"
    if {[regexp {WNS\(ns\)\s+TNS\(ns\).*?\n\s*-+\s+-+\n\s*[0-9.-]+\s+([0-9.-]+)} $t_txt -> tns_val]} {
        set setup_tns $tns_val
    }

    set u_fd [open "$rpt_dir/utilization_routed.rpt" r]
    set u_txt [read $u_fd]
    close $u_fd
    set luts   [extract_metric $u_txt {\|\s*CLB LUTs\*?\s*\|\s*(\d+)}]
    set ffs    [extract_metric $u_txt {\|\s*CLB Registers\s*\|\s*(\d+)}]
    set ramb36 [extract_metric $u_txt {\|\s*RAMB36/FIFO\*\s*\|\s*(\d+)}]
    set uram   [extract_metric $u_txt {\|\s*URAM\s*\|\s*(\d+)}]
    set dsp48  [extract_metric $u_txt {\|\s*DSPs\s*\|\s*(\d+)}]
    set closed [expr {($setup_wns >= 0.0 && $hold_wns >= 0.0) ? "PASS" : "FAIL"}]

    puts $csv_fd "$freq_mhz,$period_ns,$SPAD_WORDS_PER_BANK,$setup_wns,$setup_tns,$hold_wns,$luts,$ffs,$ramb36,$uram,$dsp48,$closed"
    flush $csv_fd
    close_project
}

close $csv_fd
puts "Frequency sweep summary written to: $csv_path"
exit
