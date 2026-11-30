set FORMAL_DIR [file dirname [file normalize [info script]]]
set ROOT [file normalize [file join $FORMAL_DIR ../../../..]]
set FIFO_RTL [file join $ROOT rtl control cdc ai_async_fifo.v]
set CDC_RTL  [file join $ROOT rtl control cdc ai_ctrl_compute_cdc.v]
set TOP      [file join $FORMAL_DIR ai_ctrl_compute_cdc_datahold_formal_top.sv]

set_app_var fml_mode_on true
read_verilog -rtl $FIFO_RTL
read_verilog -rtl $CDC_RTL
read_sverilog -rtl $TOP
elaborate -sva ai_ctrl_compute_cdc_datahold_formal_top

create_clock ctrl_clk -period 2
create_clock compute_clk -period 3
create_reset ctrl_resetn -sense low
create_reset compute_resetn -sense low
sim_config -default_input 0
sim_run 2
sim_save_reset
check_fv_setup -verbose
set_fml_var fml_max_time 180s

check_fv -property {
    ai_ctrl_compute_cdc_datahold_formal_top.ap_cmd_occ_ctrl
    ai_ctrl_compute_cdc_datahold_formal_top.ap_cmd_occ_compute
    ai_ctrl_compute_cdc_datahold_formal_top.ap_cmd_no_overwrite_active_slot
    ai_ctrl_compute_cdc_datahold_formal_top.ap_cmd_rd_data_stable_under_stall
    ai_ctrl_compute_cdc_datahold_formal_top.ap_cmd_wr_gray_onehot
    ai_ctrl_compute_cdc_datahold_formal_top.ap_cmd_rd_gray_onehot
}

check_fv -property {
    ai_ctrl_compute_cdc_datahold_formal_top.ap_cpl_occ_compute
    ai_ctrl_compute_cdc_datahold_formal_top.ap_cpl_occ_ctrl
    ai_ctrl_compute_cdc_datahold_formal_top.ap_cpl_no_overwrite_active_slot
    ai_ctrl_compute_cdc_datahold_formal_top.ap_cpl_rd_data_stable_under_stall
    ai_ctrl_compute_cdc_datahold_formal_top.ap_cpl_wr_gray_onehot
    ai_ctrl_compute_cdc_datahold_formal_top.ap_cpl_rd_gray_onehot
}
report_fv -usage assert -verbose

check_fv -property {
    ai_ctrl_compute_cdc_datahold_formal_top.cp_cmd_full
    ai_ctrl_compute_cdc_datahold_formal_top.cp_cpl_full
    ai_ctrl_compute_cdc_datahold_formal_top.cp_cmd_read_slot15_capture
    ai_ctrl_compute_cdc_datahold_formal_top.cp_cpl_read_slot15_capture
    ai_ctrl_compute_cdc_datahold_formal_top.cp_cmd_backpressure_stall
    ai_ctrl_compute_cdc_datahold_formal_top.cp_cpl_backpressure_stall
}
report_fv -usage cover -verbose
exit
