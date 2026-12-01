`timescale 1ns/1ps

// Unbounded formal verification harness for ai_ctrl_compute_cdc / ai_async_fifo
// data-hold (Ac_datahold01a), pointer-occupancy, and Gray-encoding invariants.
//
// DEPTH=16 matches ai_accel_dual_clock_command_path (FIFO_DEPTH=16). Payload
// bits are bit-sliced identically with no cross-bit logic in ai_async_fifo or
// ai_ctrl_compute_cdc, so DATA_WIDTH=8 preserves the exact 5-bit Gray pointer
// and enable-synchronizer control cone while allowing unbounded IC3/PDR proof.
module ai_ctrl_compute_cdc_datahold_formal_top (
    input wire ctrl_clk,
    input wire ctrl_resetn,
    input wire ctrl_cmd_valid,
    input wire ctrl_cmd_data,
    input wire ctrl_cpl_ready,
    input wire compute_clk,
    input wire compute_resetn,
    input wire compute_cmd_ready,
    input wire compute_cpl_valid,
    input wire compute_cpl_data
);
    wire ctrl_cmd_ready;
    wire ctrl_cpl_valid;
    wire ctrl_cpl_data;
    wire compute_cmd_valid;
    wire compute_cmd_data;
    wire compute_cpl_ready;

    ai_ctrl_compute_cdc #(
        .CMD_DATA_WIDTH(1),
        .CPL_DATA_WIDTH(1),
        .DEPTH(16)
    ) dut (
        .ctrl_clk(ctrl_clk),
        .ctrl_resetn(ctrl_resetn),
        .ctrl_cmd_valid(ctrl_cmd_valid),
        .ctrl_cmd_ready(ctrl_cmd_ready),
        .ctrl_cmd_data(ctrl_cmd_data),
        .ctrl_cpl_valid(ctrl_cpl_valid),
        .ctrl_cpl_ready(ctrl_cpl_ready),
        .ctrl_cpl_data(ctrl_cpl_data),
        .compute_clk(compute_clk),
        .compute_resetn(compute_resetn),
        .compute_cmd_valid(compute_cmd_valid),
        .compute_cmd_ready(compute_cmd_ready),
        .compute_cmd_data(compute_cmd_data),
        .compute_cpl_valid(compute_cpl_valid),
        .compute_cpl_ready(compute_cpl_ready),
        .compute_cpl_data(compute_cpl_data)
    );

    wire [4:0] cmd_occ = dut.command_fifo.wr_ptr_bin - dut.command_fifo.rd_ptr_bin;
    wire [4:0] cpl_occ = dut.completion_fifo.wr_ptr_bin - dut.completion_fifo.rd_ptr_bin;

    // ------------------------------------------------------------------------
    // 1. Occupancy bounds (0 <= wr_bin - rd_bin <= 16)
    // ------------------------------------------------------------------------
    ap_cmd_occ_ctrl: assert property (
        @(posedge ctrl_clk) disable iff (!ctrl_resetn || !compute_resetn)
        cmd_occ <= 5'd16
    );
    ap_cmd_occ_compute: assert property (
        @(posedge compute_clk) disable iff (!ctrl_resetn || !compute_resetn)
        cmd_occ <= 5'd16
    );
    ap_cpl_occ_compute: assert property (
        @(posedge compute_clk) disable iff (!ctrl_resetn || !compute_resetn)
        cpl_occ <= 5'd16
    );
    ap_cpl_occ_ctrl: assert property (
        @(posedge ctrl_clk) disable iff (!ctrl_resetn || !compute_resetn)
        cpl_occ <= 5'd16
    );

    // ------------------------------------------------------------------------
    // 2. Ac_datahold01a exact no-overwrite property:
    //    When the read side sees a valid entry (including when capturing into
    //    command_stage_data / completion_stage_data), the write side can NEVER
    //    write to the same memory slot in the source clock domain.
    // ------------------------------------------------------------------------
    ap_cmd_no_overwrite_active_slot: assert property (
        @(posedge ctrl_clk) disable iff (!ctrl_resetn || !compute_resetn)
        dut.command_fifo.rd_valid |->
            !(dut.command_fifo.wr_fire &&
              (dut.command_fifo.wr_ptr_bin[3:0] == dut.command_fifo.rd_ptr_bin[3:0]))
    );

    ap_cpl_no_overwrite_active_slot: assert property (
        @(posedge compute_clk) disable iff (!ctrl_resetn || !compute_resetn)
        dut.completion_fifo.rd_valid |->
            !(dut.completion_fifo.wr_fire &&
              (dut.completion_fifo.wr_ptr_bin[3:0] == dut.completion_fifo.rd_ptr_bin[3:0]))
    );

    // Destination-clock read data stability while rd_valid is held under backpressure
    ap_cmd_rd_data_stable_under_stall: assert property (
        @(posedge compute_clk) disable iff (!ctrl_resetn || !compute_resetn)
        (dut.command_fifo.rd_valid && !dut.command_fifo.rd_ready) |=>
            (dut.command_fifo.rd_valid && $stable(dut.command_fifo.rd_data))
    );

    ap_cpl_rd_data_stable_under_stall: assert property (
        @(posedge ctrl_clk) disable iff (!ctrl_resetn || !compute_resetn)
        (dut.completion_fifo.rd_valid && !dut.completion_fifo.rd_ready) |=>
            (dut.completion_fifo.rd_valid && $stable(dut.completion_fifo.rd_data))
    );

    // ------------------------------------------------------------------------
    // 3. Gray-pointer single-bit transition cross-check
    // ------------------------------------------------------------------------
    ap_cmd_wr_gray_onehot: assert property (
        @(posedge ctrl_clk) disable iff (!ctrl_resetn)
        dut.command_fifo.wr_fire |=> $onehot(dut.command_fifo.wr_ptr_gray ^ $past(dut.command_fifo.wr_ptr_gray))
    );
    ap_cmd_rd_gray_onehot: assert property (
        @(posedge compute_clk) disable iff (!compute_resetn)
        dut.command_fifo.rd_fire |=> $onehot(dut.command_fifo.rd_ptr_gray ^ $past(dut.command_fifo.rd_ptr_gray))
    );
    ap_cpl_wr_gray_onehot: assert property (
        @(posedge compute_clk) disable iff (!compute_resetn)
        dut.completion_fifo.wr_fire |=> $onehot(dut.completion_fifo.wr_ptr_gray ^ $past(dut.completion_fifo.wr_ptr_gray))
    );
    ap_cpl_rd_gray_onehot: assert property (
        @(posedge ctrl_clk) disable iff (!ctrl_resetn)
        dut.completion_fifo.rd_fire |=> $onehot(dut.completion_fifo.rd_ptr_gray ^ $past(dut.completion_fifo.rd_ptr_gray))
    );

    // ------------------------------------------------------------------------
    // 4. Non-vacuity covers (full, wrap through slot 15, and backpressure stall)
    // ------------------------------------------------------------------------
    cp_cmd_full: cover property (
        @(posedge ctrl_clk) disable iff (!ctrl_resetn || !compute_resetn)
        dut.command_fifo.wr_full
    );
    cp_cpl_full: cover property (
        @(posedge compute_clk) disable iff (!ctrl_resetn || !compute_resetn)
        dut.completion_fifo.wr_full
    );
    cp_cmd_read_slot15_capture: cover property (
        @(posedge compute_clk) disable iff (!ctrl_resetn || !compute_resetn)
        dut.command_fifo.rd_fire && (dut.command_fifo.rd_ptr_bin[3:0] == 4'd15)
    );
    cp_cpl_read_slot15_capture: cover property (
        @(posedge ctrl_clk) disable iff (!ctrl_resetn || !compute_resetn)
        dut.completion_fifo.rd_fire && (dut.completion_fifo.rd_ptr_bin[3:0] == 4'd15)
    );
    cp_cmd_backpressure_stall: cover property (
        @(posedge compute_clk) disable iff (!ctrl_resetn || !compute_resetn)
        dut.command_fifo.rd_valid && !dut.command_fifo.rd_ready
    );
    cp_cpl_backpressure_stall: cover property (
        @(posedge ctrl_clk) disable iff (!ctrl_resetn || !compute_resetn)
        dut.completion_fifo.rd_valid && !dut.completion_fifo.rd_ready
    );
endmodule
