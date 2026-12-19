# Recover the export/report tail of build_board.tcl after a completed route
# and bitstream generation. Use the original profile and project directory.
# This script never launches synthesis, placement or routing.
set SCRIPT_DIR [file normalize [file dirname [info script]]]
set FPGA_DIR [file normalize "$SCRIPT_DIR/.."]
set REPO_ROOT [file normalize "$FPGA_DIR/../.."]
source "$SCRIPT_DIR/spad_config.tcl"
if {[info exists ::env(NMAFORGE_VIVADO_THREADS)]} {
    source "$SCRIPT_DIR/configure_vivado_threads.tcl"
}
set BUILD_DIR [expr {[info exists ::env(NMAFORGE_BOARD_BUILD)] ? [file normalize $::env(NMAFORGE_BOARD_BUILD)] : "$FPGA_DIR/build/board"}]
set REPORT_DIR "$BUILD_DIR/reports"
set PROJECT "$BUILD_DIR/cimforge_board.xpr"

if {![file exists $PROJECT]} {
    error "CIMForge board project not found: $PROJECT"
}
file mkdir $REPORT_DIR
open_project $PROJECT
set PART_NAME [get_property PART [current_project]]
if {$PART_NAME ne $FPGA_PART} {error "Board part mismatch"}
open_bd_design [get_files cimforge_system.bd]
set accel [get_bd_cells accel_0]
foreach name {SPAD_WORDS_PER_BANK ENABLE_CNM ENABLE_MATRIX_B_CACHE DMA_MAX_BURST_BEATS} {
    if {[get_property CONFIG.$name $accel] != [set $name]} {
        error "Board profile mismatch: $name"
    }
}
set dma_meta [get_property CONFIG.MAX_BURST_LENGTH [get_bd_intf_pins accel_0/M_AXI]]
if {$dma_meta eq "" || $dma_meta < $DMA_MAX_BURST_BEATS} {error "DMA burst metadata mismatch"}
if {[get_property CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ [get_bd_cells ps8]] != $PL_FREQ_MHZ} {
    error "Board clock configuration mismatch"
}
if {([llength [get_bd_cells -quiet system_ila_ctrl]] != 0) != $ENABLE_ILA} {
    error "Board ILA configuration mismatch"
}
close_bd_design [current_bd_design]
if {![file isfile "$BUILD_DIR/cimforge_board.runs/impl_1/cimforge_system_wrapper_routed.dcp"] ||
    ![file isfile "$BUILD_DIR/cimforge_board.runs/impl_1/cimforge_system_wrapper.bit"]} {
    error "Missing routed checkpoint or bitstream"
}
open_run impl_1

report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose \
    -file "$REPORT_DIR/timing_routed.rpt"
report_utilization -hierarchical -file "$REPORT_DIR/utilization_routed.rpt"
report_drc -file "$REPORT_DIR/drc_routed.rpt"
report_methodology -file "$REPORT_DIR/methodology_routed.rpt"
report_power -file "$REPORT_DIR/power_routed.rpt"
set drc_errors [get_drc_violations -quiet -filter {SEVERITY == Error}]
set psu_candidates [glob -nocomplain "$BUILD_DIR/cimforge_board.gen/sources_1/bd/cimforge_system/ip/*ps8*/psu_init.tcl"]
if {[llength $psu_candidates] != 1} {error "Expected unique generated PSU_INIT Tcl"}
file copy -force [lindex $psu_candidates 0] "$BUILD_DIR/psu_init.tcl"

file copy -force \
    "$BUILD_DIR/cimforge_board.runs/impl_1/cimforge_system_wrapper.bit" \
    "$BUILD_DIR/cimforge_board.bit"
write_hw_platform -fixed -include_bit -force "$BUILD_DIR/cimforge_board.xsa"
if {$ENABLE_ILA} {write_debug_probes -force "$BUILD_DIR/cimforge_board.ltx"}

set setup_slack [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
set hold_slack [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
set git_commit "unknown"
set git_dirty "unknown"
catch {set git_commit [string trim [exec git -C $REPO_ROOT rev-parse HEAD]]}
catch {set git_dirty [expr {[string length [string trim [exec git -C $REPO_ROOT status --short]]] > 0}]}
set sum_fd [open "$REPORT_DIR/board_summary.txt" w]
foreach {key value} [list PROFILE $NMA_PROFILE VIVADO_VERSION [version -short] \
    MMIO_BASE $MMIO_BASE HW_VERSION $HW_VERSION PART $PART_NAME PL_FREQ_MHZ $PL_FREQ_MHZ \
    SPAD_WORDS_PER_BANK $SPAD_WORDS_PER_BANK ENABLE_CNM $ENABLE_CNM \
    ENABLE_MATRIX_B_CACHE $ENABLE_MATRIX_B_CACHE DMA_MAX_BURST_BEATS $DMA_MAX_BURST_BEATS \
    SPAD_BYTES $SPAD_BYTES ENABLE_ILA $ENABLE_ILA SETUP_SLACK_NS $setup_slack \
    HOLD_SLACK_NS $hold_slack DRC_ERRORS [llength $drc_errors] DMA_METADATA_MAX_BURST $dma_meta \
    GIT_COMMIT $git_commit GIT_DIRTY $git_dirty] {
    puts $sum_fd "$key=$value"
}
close $sum_fd
puts "CIMForge board routed timing: setup_slack=$setup_slack hold_slack=$hold_slack"
if {$setup_slack < 0.0 || $hold_slack < 0.0 || [llength $drc_errors]} {
    error "CIMForge board timing closure failed"
}
close_project
exit
