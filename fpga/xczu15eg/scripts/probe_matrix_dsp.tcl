# Isolated Matrix-array DSP synthesis probe for a selected source snapshot.
# Required: NMAFORGE_DSP_PROBE_RTL and NMAFORGE_DSP_PROBE_OUT.
# Optional: NMAFORGE_DSP_ARRAY_SIZE (4 or 16), NMAFORGE_VIVADO_THREADS.
set SCRIPT_DIR [file dirname [info script]]
source "$SCRIPT_DIR/configure_vivado_threads.tcl"
foreach name {NMAFORGE_DSP_PROBE_RTL NMAFORGE_DSP_PROBE_OUT} {
    if {![info exists ::env($name)]} {error "Set $name"}
}
set size 4
if {[info exists ::env(NMAFORGE_DSP_ARRAY_SIZE)]} {set size $::env(NMAFORGE_DSP_ARRAY_SIZE)}
if {$size ni {4 16}} {error "NMAFORGE_DSP_ARRAY_SIZE must be 4 or 16"}
set out [file normalize $::env(NMAFORGE_DSP_PROBE_OUT)]
file mkdir $out
create_project -in_memory -part xczu15eg-ffvb1156-2-i
read_verilog -sv $::env(NMAFORGE_DSP_PROBE_RTL)
synth_design -top ai_tensor_matrix_array -part xczu15eg-ffvb1156-2-i \
    -mode out_of_context -generic "ARRAY_SIZE=$size PRODUCT_PIPELINE=1"
create_clock -period 10 [get_ports clk]
report_utilization -file "$out/utilization.rpt"
report_timing_summary -file "$out/timing_synth.rpt"
puts "NMA_DSP_PROBE size=$size DSP=[llength [get_cells -hier -filter {REF_NAME == DSP48E2}]]"
exit
