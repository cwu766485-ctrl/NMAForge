# Synopsys TestMAX simplified ATPG proof-of-concept on scan-inserted ai_int8_compute_core.
set out $::env(NMA_DFT_OUT)
set std_vlg $::env(NMA_STD_VLG)

read_netlist $out/ai_int8_compute_core_scan.v
foreach f $std_vlg {
    read_netlist $f -library
}
run_build_model ai_int8_compute_core
run_drc $out/ai_int8_compute_core_scan.spf
set_faults -model stuck
add_faults -all
run_atpg -auto_compression
report_summaries > $out/reports/tmax_atpg_summary.rpt
report_summaries
quit -force
