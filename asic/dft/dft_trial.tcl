# Simplified DFT Readiness Audit (r17) + Scan/ICG-TE Trial (ai_int8_compute_core).
# Writes all outputs under $NMA_DFT_OUT (does not modify r17 netlist).
set repo    $::env(NMA_REPO)
set out     $::env(NMA_DFT_OUT)
set r17_ddc $::env(NMA_R17_DDC)
set corner  $::env(NMA_DC_CORNER)
file mkdir $out $out/reports

set_app_var target_library $::env(NMA_STD_DB_$corner)
set_app_var link_library   [concat * $::env(NMA_STD_DB_$corner) $::env(NMA_SRAM_DB_$corner)]
set_app_var search_path    [list . $repo]

set skip_r17 [expr {[info exists ::env(NMA_DFT_SKIP_R17)] && $::env(NMA_DFT_SKIP_R17) eq "1"}]
if {!$skip_r17} {
# --- Part A: r17_top_2p5ns_lec_friendly_cg DFT Readiness Audit ---
read_ddc $r17_ddc
current_design ai_accel_top
link

set r17_icgs [get_cells -hier -quiet -filter "is_integrated_clock_gating_cell==true"]
set r17_seqs [get_cells -hier -quiet -filter "is_hierarchical==false && is_sequential==true && is_integrated_clock_gating_cell!=true"]
set r17_te0 0
foreach_in_collection c $r17_icgs {
    set te_pin [get_pins -of_objects $c -quiet -filter "full_name=~/TE"]
    if {[sizeof_collection $te_pin] > 0} {
        set net [get_nets -of_objects $te_pin -quiet]
        if {[sizeof_collection $net] > 0} {
            set nname [get_object_name $net]
            if {[string match "*SYNOPSYS_UNCONNECTED*" $nname] || [string match "*logic_0*" $nname] || [string match "*1'b0*" $nname]} {
                incr r17_te0
            }
        }
    }
}
create_test_protocol -infer_asynch -infer_clock
redirect -file $out/reports/r17_dft_drc.rpt { dft_drc }
puts "NMA_DFT_R17_AUDIT seq_regs=[sizeof_collection $r17_seqs] icgs=[sizeof_collection $r17_icgs] te_tied_zero=$r17_te0"
remove_design -all
} else {
    puts "NMA_DFT_R17_AUDIT skipped=1 (using existing reports/r17_dft_drc.rpt)"
}

# --- Part B: Simplified Scan + ICG TE Hookup Trial on ai_int8_compute_core ---
set_app_var target_library $::env(NMA_STD_DB_$corner)
set_app_var link_library   [concat * $::env(NMA_STD_DB_$corner)]

define_design_lib WORK -path $out/work
analyze -format sverilog [list \
    $repo/rtl/compute/int8/ai_int8_datapath.v \
    $repo/rtl/compute/int8/ai_int8_compute_core.v]
elaborate ai_int8_compute_core
current_design ai_int8_compute_core
link

create_clock -name clk -period 2.5 [get_ports clk]
set_clock_gating_style -sequential_cell latch -positive_edge_logic {integrated} \
    -control_point before -control_signal scan_enable -minimum_bitwidth 4

compile_ultra -gate_clock -scan -no_autoungroup

# DFT configuration: 1 scan chain, dedicated test_se driving scan + ICG TE
set test_default_delay 0
set test_default_bidir_delay 0
set test_default_strobe 40
set test_default_period 100

set_dft_signal -view existing_dft -type ScanClock -port clk -timing {45 55}
set_dft_signal -view existing_dft -type Reset -port resetn -active_state 0
set_dft_signal -view spec -type ScanEnable -port test_se -active_state 1
set_dft_signal -view spec -type ScanDataIn -port scan_in
set_dft_signal -view spec -type ScanDataOut -port scan_out
set_scan_configuration -chain_count 1

create_test_protocol
redirect -file $out/reports/scan_dft_drc_pre.rpt { dft_drc }
insert_dft
redirect -file $out/reports/scan_dft_drc_post.rpt { dft_drc }
redirect -file $out/reports/scan_path.rpt { report_scan_path -view existing_dft -chain all }

redirect -file $out/reports/scan_clock_gating.rpt { report_clock_gating }
set trial_icgs [get_cells -hier -quiet -filter "full_name=~*clk_gate*"]
set trial_seqs [get_cells -hier -quiet -filter "is_hierarchical==false && is_sequential==true"]
set trial_scan_flops [get_cells -hier -quiet -filter "is_hierarchical==false && scan_element==true"]
set te_connected 0
foreach_in_collection c $trial_icgs {
    set te_pin [get_pins -of_objects $c -quiet -filter "full_name=~*/TE"]
    if {[sizeof_collection $te_pin] > 0} {
        set net [get_nets -of_objects $te_pin -quiet]
        if {[sizeof_collection $net] > 0} {
            set drv [all_connected $net]
            if {[string match "*test_se*" [get_object_name $drv]]} { incr te_connected }
        }
    }
}

write_test_protocol -output $out/ai_int8_compute_core_scan.spf
write -format verilog -hierarchy -output $out/ai_int8_compute_core_scan.v
write -format ddc     -hierarchy -output $out/ai_int8_compute_core_scan.ddc

puts "NMA_DFT_TRIAL design=ai_int8_compute_core seq_regs=[sizeof_collection $trial_seqs] scan_flops=[sizeof_collection $trial_scan_flops] icgs=[sizeof_collection $trial_icgs] icg_te_test_se=$te_connected"
exit
