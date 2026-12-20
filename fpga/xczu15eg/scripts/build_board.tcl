source [file join [file dirname [info script]] spad_config.tcl]
# NMAForge XCZU15EG PS/PL integration and bitstream flow.
#
# The board has a custom ZynqMP PS DDR/MIO layout.  Rather than guessing that
# configuration, this script clones the configured PS cell from a private
# board-owner reference project, then enables only the PL interfaces needed by
# NMAForge. The reference project is deliberately not part of this repository.
set SCRIPT_DIR [file normalize [file dirname [info script]]]
set FPGA_DIR [file normalize "$SCRIPT_DIR/.."]
set REPO_ROOT [file normalize "$FPGA_DIR/../.."]
set PART_NAME $FPGA_PART
set BUILD_DIR [expr {[info exists ::env(NMAFORGE_BOARD_BUILD)] ? [file normalize $::env(NMAFORGE_BOARD_BUILD)] : "$FPGA_DIR/build/board"}]
set REPORT_DIR "$BUILD_DIR/reports"
set jobs 8
if {[info exists ::env(NMAFORGE_VIVADO_THREADS)]} {
    source "$SCRIPT_DIR/configure_vivado_threads.tcl"
    # Serialize child runs when a per-process thread budget is selected.
    set jobs 1
}
set VENDOR_XPR ""
if {[info exists ::env(NMAFORGE_VENDOR_XPR)]} {
    set VENDOR_XPR [file normalize $::env(NMAFORGE_VENDOR_XPR)]
} elseif {[info exists ::env(CIMFORGE_VENDOR_XPR)]} {
    # Temporary compatibility alias for existing private automation.
    set VENDOR_XPR [file normalize $::env(CIMFORGE_VENDOR_XPR)]
}
if {![file exists $VENDOR_XPR]} {
    error "Set NMAFORGE_VENDOR_XPR to the private board PS reference .xpr"
}

# Capture every configured PS property from the board-vendor reference.
open_project $VENDOR_XPR -quiet
if {[get_property PART [current_project]] ne $PART_NAME} {error "Vendor reference part mismatch"}
set vendor_bd [get_files -quiet */design_1.bd]
if {[llength $vendor_bd] == 0} {
    error "No design_1.bd found in vendor project: $VENDOR_XPR"
}
open_bd_design [lindex $vendor_bd 0] -quiet
set vendor_ps [get_bd_cells -quiet -filter {VLNV =~ "xilinx.com:ip:zynq_ultra_ps_e:*"}]
if {[llength $vendor_ps] != 1} {
    error "Expected one ZynqMP PS cell in vendor design"
}
set ps_config [list]
foreach prop [list_property $vendor_ps] {
    if {[string match "CONFIG.*" $prop]} {
        # Derived frequency/interrupt-count fields and Component_Name are
        # read-only in Vivado 2024.1.  Their values are recomputed after the
        # writable board configuration is applied.
        if {[string match "CONFIG.Component_Name" $prop] ||
            [string match "CONFIG.PSU__M_AXI_GP*__FREQMHZ" $prop] ||
            [string match "CONFIG.PSU__S_AXI_GP*__FREQMHZ" $prop] ||
            [string match "CONFIG.PSU__NUM_F2P*__INTR__INPUTS" $prop] ||
            [string match "CONFIG.PSU__TSU__BUFG_PORT_LOOPBACK" $prop]} {
            continue
        }
        set value [get_property $prop $vendor_ps]
        if {$value ne ""} {
            lappend ps_config $prop $value
        }
    }
}
close_project

file mkdir $BUILD_DIR
file mkdir $REPORT_DIR
create_project -force cimforge_board $BUILD_DIR -part $PART_NAME
set_property target_language Verilog [current_project]
source "$FPGA_DIR/ai_accel_rtl.tcl"
add_files -norecurse $AI_ACCEL_RTL_FILES
update_compile_order -fileset sources_1

create_bd_design cimforge_system
set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:* ps8]
set_property -dict $ps_config $ps
# PL0 is the single configurable clock domain (default 100 MHz). GP0 is
# M_AXI_HPM0_FPD; GP2 is S_AXI_HP0_FPD on ZynqMP. IRQ0 feeds pl_ps_irq0.
set_property -dict [list \
    CONFIG.PSU__FPGA_PL0_ENABLE {1} \
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ $PL_FREQ_MHZ \
    CONFIG.PSU__USE__M_AXI_GP0 {1} \
    CONFIG.PSU__USE__S_AXI_GP2 {1} \
    CONFIG.PSU__USE__IRQ0 {1}] $ps

set rst [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:* rst_pl]
# Match the board vendor's proven PS->PL control topology. AXI Interconnect
# performs the HPM0 AXI4-to-accelerator AXI4-Lite/data-width conversion with
# explicit per-interface clock/reset pins, which are also easier to inspect
# during first-silicon bring-up than SmartConnect's internal clock mapper.
set ctrl_ic [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_interconnect:* ctrl_ic]
set data_smc [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:* data_smc]
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] $ctrl_ic
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1} CONFIG.NUM_CLKS {1}] $data_smc
set irq_concat [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat:* irq_concat]
set_property CONFIG.NUM_PORTS {1} $irq_concat
if {$ENABLE_ILA} {
    set ctrl_ila [create_bd_cell -type ip -vlnv xilinx.com:ip:system_ila:* system_ila_ctrl]
    set_property -dict [list CONFIG.C_MON_TYPE {MIX} CONFIG.C_NUM_MONITOR_SLOTS {2} CONFIG.C_NUM_OF_PROBES {2} CONFIG.C_DATA_DEPTH {4096}] $ctrl_ila
}

# ai_accel_top carries explicit X_INTERFACE metadata, so Vivado exposes S_AXI
# and M_AXI as module-reference interfaces.
set accel [create_bd_cell -type module -reference ai_accel_top accel_0]
set_property -dict [list CONFIG.SPAD_WORDS_PER_BANK $SPAD_WORDS_PER_BANK \
    CONFIG.ENABLE_CNM $ENABLE_CNM CONFIG.ENABLE_MATRIX_B_CACHE $ENABLE_MATRIX_B_CACHE \
    CONFIG.DMA_MAX_BURST_BEATS $DMA_MAX_BURST_BEATS] $accel

connect_bd_intf_net [get_bd_intf_pins ps8/M_AXI_HPM0_FPD] [get_bd_intf_pins ctrl_ic/S00_AXI]
connect_bd_intf_net -intf_net ctrl_axi_lite \
    [get_bd_intf_pins ctrl_ic/M00_AXI] [get_bd_intf_pins accel_0/S_AXI]
connect_bd_intf_net -intf_net data_axi \
    [get_bd_intf_pins accel_0/M_AXI] [get_bd_intf_pins data_smc/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins data_smc/M00_AXI] [get_bd_intf_pins ps8/S_AXI_HP0_FPD]
if {$ENABLE_ILA} {
    connect_bd_intf_net -intf_net ctrl_axi_lite \
        [get_bd_intf_pins accel_0/S_AXI] [get_bd_intf_pins system_ila_ctrl/SLOT_0_AXI]
    connect_bd_intf_net -intf_net data_axi \
        [get_bd_intf_pins accel_0/M_AXI] [get_bd_intf_pins system_ila_ctrl/SLOT_1_AXI]
}

connect_bd_net [get_bd_pins ps8/pl_clk0] \
    [get_bd_pins ps8/maxihpm0_fpd_aclk] \
    [get_bd_pins ps8/saxihp0_fpd_aclk] \
    [get_bd_pins rst_pl/slowest_sync_clk] \
    [get_bd_pins ctrl_ic/ACLK] \
    [get_bd_pins ctrl_ic/S00_ACLK] \
    [get_bd_pins ctrl_ic/M00_ACLK] \
    [get_bd_pins data_smc/aclk] \
    [get_bd_pins accel_0/aclk]
connect_bd_net [get_bd_pins ps8/pl_resetn0] [get_bd_pins rst_pl/ext_reset_in]
connect_bd_net [get_bd_pins rst_pl/peripheral_aresetn] \
    [get_bd_pins ctrl_ic/ARESETN] \
    [get_bd_pins ctrl_ic/S00_ARESETN] \
    [get_bd_pins ctrl_ic/M00_ARESETN] \
    [get_bd_pins data_smc/aresetn] \
    [get_bd_pins accel_0/aresetn]
connect_bd_net [get_bd_pins accel_0/irq] [get_bd_pins irq_concat/In0]
connect_bd_net [get_bd_pins irq_concat/dout] [get_bd_pins ps8/pl_ps_irq0]
if {$ENABLE_ILA} {
    connect_bd_net [get_bd_pins ps8/pl_clk0] [get_bd_pins system_ila_ctrl/clk]
    connect_bd_net [get_bd_pins rst_pl/peripheral_aresetn] [get_bd_pins system_ila_ctrl/resetn]
    connect_bd_net [get_bd_pins accel_0/irq] [get_bd_pins system_ila_ctrl/probe0]
    connect_bd_net [get_bd_pins rst_pl/peripheral_aresetn] [get_bd_pins system_ila_ctrl/probe1]
}

assign_bd_address
# Reserve a 1 MiB power-of-two aperture: the register page starts at offset 0,
# and this board profile's default 128 KiB scratchpad occupies 0x10000..0x2ffff; the 512 KiB product default fits the retained aperture.
set ps_data [get_bd_addr_spaces ps8/Data]
set accel_ctrl_segs [get_bd_addr_segs -of_objects $ps_data -filter {NAME =~ "*accel_0*"}]
if {[llength $accel_ctrl_segs] != 1} {
    error "Expected one PS-visible accelerator control segment, got: $accel_ctrl_segs"
}
assign_bd_address -force -target_address_space $ps_data \
    -offset $MMIO_BASE -range 1M [lindex $accel_ctrl_segs 0]

validate_bd_design
set dma_meta [get_property CONFIG.MAX_BURST_LENGTH [get_bd_intf_pins accel_0/M_AXI]]
if {$dma_meta eq "" || $dma_meta < $DMA_MAX_BURST_BEATS} {error "AXI burst metadata insufficient ($dma_meta)"}
puts "DMA interface burst metadata: $dma_meta (configured $DMA_MAX_BURST_BEATS)"
save_bd_design
set wrapper_files [make_wrapper -files [get_files cimforge_system.bd] -top]
add_files -norecurse $wrapper_files
set_property top cimforge_system_wrapper [current_fileset]
update_compile_order -fileset sources_1

if {[info exists ::env(NMAFORGE_VALIDATE_ONLY)] &&
    $::env(NMAFORGE_VALIDATE_ONLY) ne "0"} {
    if {[info exists ::env(NMAFORGE_EXPORT_PREIMPL)] && $::env(NMAFORGE_EXPORT_PREIMPL) eq "1"} {
        generate_target all [get_files cimforge_system.bd]
        write_hw_platform -fixed -force "$BUILD_DIR/cimforge_board_preimpl.xsa"
    }
    puts "NMAForge board block design validation completed."
    exit
}

generate_target all [get_files cimforge_system.bd]
write_hw_platform -fixed -force "$BUILD_DIR/cimforge_board_preimpl.xsa"
if {[info exists ::env(NMAFORGE_VIVADO_THREADS)]} {
    foreach run [get_runs -filter {IS_SYNTHESIS == 1}] {
        set_property STEPS.SYNTH_DESIGN.TCL.PRE "$SCRIPT_DIR/configure_vivado_threads.tcl" $run
    }
}
launch_runs synth_1 -jobs $jobs
wait_on_run synth_1
open_run synth_1
report_utilization -hierarchical -file "$REPORT_DIR/utilization_synth.rpt"
report_timing_summary -file "$REPORT_DIR/timing_synth.rpt"
report_drc -file "$REPORT_DIR/drc_synth.rpt"
close_design

if {$ENABLE_ILA && [info exists ::env(NMAFORGE_INTERNAL_ILA)] && $::env(NMAFORGE_INTERNAL_ILA) eq "1"} {
    set_property STEPS.OPT_DESIGN.TCL.PRE "$SCRIPT_DIR/insert_internal_ila.tcl" [get_runs impl_1]
}
if {[info exists ::env(NMAFORGE_VIVADO_THREADS)]} {
    set_property STEPS.INIT_DESIGN.TCL.PRE "$SCRIPT_DIR/configure_vivado_threads.tcl" [get_runs impl_1]
}
if {[info exists ::env(NMAFORGE_IMPL_STRATEGY)]} {
    set_property strategy $::env(NMAFORGE_IMPL_STRATEGY) [get_runs impl_1]
}
if {[info exists ::env(NMAFORGE_PLACE_DIRECTIVE)]} {
    set_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE $::env(NMAFORGE_PLACE_DIRECTIVE) [get_runs impl_1]
}
if {[info exists ::env(NMAFORGE_ROUTE_DIRECTIVE)]} {
    set_property STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE $::env(NMAFORGE_ROUTE_DIRECTIVE) [get_runs impl_1]
}
if {[info exists ::env(NMAFORGE_PHYS_OPT_DIRECTIVE)]} {
    set_property STEPS.PHYS_OPT_DESIGN.IS_ENABLED true [get_runs impl_1]
    set_property STEPS.PHYS_OPT_DESIGN.ARGS.DIRECTIVE $::env(NMAFORGE_PHYS_OPT_DIRECTIVE) [get_runs impl_1]
    foreach property {STEPS.PLACE_DESIGN.ARGS.DIRECTIVE STEPS.PHYS_OPT_DESIGN.IS_ENABLED STEPS.PHYS_OPT_DESIGN.ARGS.DIRECTIVE STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE} {
        puts "RC2_IMPL_PROPERTY $property=[get_property $property [get_runs impl_1]]"
    }
}
if {[info exists ::env(NMAFORGE_INCREMENTAL_CHECKPOINT)]} {
    set incremental_dcp [file normalize $::env(NMAFORGE_INCREMENTAL_CHECKPOINT)]
    if {![file isfile $incremental_dcp]} {error "Missing incremental checkpoint"}
    add_files -fileset utils_1 -norecurse $incremental_dcp
    set_property INCREMENTAL_CHECKPOINT $incremental_dcp [get_runs impl_1]
    if {[info exists ::env(NMAFORGE_INCREMENTAL_DIRECTIVE)]} {
        set incremental_directive $::env(NMAFORGE_INCREMENTAL_DIRECTIVE)
        if {$incremental_directive ni {RuntimeOptimized TimingClosure}} {
            error "Invalid incremental implementation directive"
        }
        set_property -name INCREMENTAL_CHECKPOINT.MORE_OPTIONS \
            -value [list -directive $incremental_directive] \
            -objects [get_runs impl_1]
    }
    puts "Using incremental implementation reference: $incremental_dcp"
}
launch_runs impl_1 -to_step write_bitstream -jobs $jobs
wait_on_run impl_1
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
if {$ENABLE_ILA} {
    write_debug_probes -force "$BUILD_DIR/cimforge_board.ltx"
}

set setup_slack [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
set hold_slack [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
set git_commit "unknown"
catch {set git_commit [string trim [exec git -C $REPO_ROOT rev-parse HEAD]]}

set sum_fd [open "$REPORT_DIR/board_summary.txt" w]
puts $sum_fd "PROFILE=$NMA_PROFILE"
puts $sum_fd "VIVADO_VERSION=[version -short]"
puts $sum_fd "MMIO_BASE=$MMIO_BASE"
puts $sum_fd "HW_VERSION=$HW_VERSION"
puts $sum_fd "PART=$PART_NAME"
puts $sum_fd "PL_FREQ_MHZ=$PL_FREQ_MHZ"
puts $sum_fd "SPAD_WORDS_PER_BANK=$SPAD_WORDS_PER_BANK"
puts $sum_fd "ENABLE_CNM=$ENABLE_CNM"
puts $sum_fd "ENABLE_MATRIX_B_CACHE=$ENABLE_MATRIX_B_CACHE"
puts $sum_fd "DMA_MAX_BURST_BEATS=$DMA_MAX_BURST_BEATS"
puts $sum_fd "SPAD_BYTES=$SPAD_BYTES"
puts $sum_fd "ENABLE_ILA=$ENABLE_ILA"
puts $sum_fd "SETUP_SLACK_NS=$setup_slack"
puts $sum_fd "HOLD_SLACK_NS=$hold_slack"
puts $sum_fd "DRC_ERRORS=[llength $drc_errors]"
puts $sum_fd "DMA_METADATA_MAX_BURST=$dma_meta"
puts $sum_fd "GIT_COMMIT=$git_commit"
set git_dirty unknown
catch {set git_dirty [expr {[string length [string trim [exec git -C $REPO_ROOT status --short]]] > 0}]}
puts $sum_fd "GIT_DIRTY=$git_dirty"
close $sum_fd

puts "CIMForge board routed timing (${PL_FREQ_MHZ} MHz): setup_slack=$setup_slack hold_slack=$hold_slack"
if {$setup_slack < 0.0 || $hold_slack < 0.0 || [llength $drc_errors]} {
    error "CIMForge board timing closure failed"
}
