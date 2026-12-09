`timescale 1ns/1ps

// Stand-alone bench for ai_accel_compute_cluster. The DUT is the cluster
// only; ai_accel_opcode_decode classifies the launch opcode exactly as
// ai_accel_top does, and ccl_spad_bfm serves every SPAD port.
module tb_ccl_top;
    import uvm_pkg::*;
    import ccl_pkg::*;

`ifndef CCL_ENABLE_CNM
    `define CCL_ENABLE_CNM 1
`endif
`ifndef CCL_ENABLE_MATRIX_B_CACHE
    `define CCL_ENABLE_MATRIX_B_CACHE 1
`endif

    logic aclk = 1'b0;
    always #5 aclk = ~aclk;

    ccl_launch_if lif(aclk);

    // launch classification, as in ai_accel_top
    logic op_valid, is_int8, is_banked, is_matrix, is_sfu, is_cnn_kv;
    logic is_macro, is_bf16, is_fp16, conv_op;
    ai_accel_opcode_decode decode_u(
        .op(lif.launch_op), .op_valid(op_valid), .is_int8(is_int8),
        .is_banked(is_banked), .is_tensor_matrix(is_matrix),
        .is_tensor_sfu(is_sfu), .is_cnn_kv(is_cnn_kv), .is_macro(is_macro),
        .is_bf16_dot(is_bf16), .is_fp16_dot(is_fp16));
    assign conv_op = is_int8 && ((lif.launch_op == 8'h16) || (lif.launch_op == 8'h17));
    assign lif.core_start = lif.launch_valid && (op_valid || is_macro || is_bf16 || is_fp16);
    // Engine start conditions of ai_accel_compute_cluster, as a one-hot vector.
    wire fp_op = (lif.launch_op == 8'h50) || (lif.launch_op == 8'h51);
    assign lif.start_engine = {7{lif.core_start}} & {
        is_cnn_kv, conv_op, is_sfu, is_matrix, is_banked, fp_op,
        !(is_banked || is_matrix || is_sfu || conv_op || is_cnn_kv || fp_op)};

    // SPAD wiring
    logic scalar_v, scalar_w, fp_v, fp_w, bk_v, bk_w, mx_v, mx_w, sfu_v, sfu_w;
    logic conv_v, conv_w, kv_v, kv_w;
    logic [31:0] scalar_a, scalar_d, fp_a, fp_d, bk_a, bk_d, mx_a, mx_d;
    logic [31:0] sfu_a, sfu_d, conv_a, conv_d, kv_a, kv_d;
    logic [6:0]   core_ready, core_prot, core_rsp_valid, core_rsp_err;
    logic [223:0] core_rsp_rdata;
    logic         banked_rv, banked_ready, banked_prot, banked_rsp;
    logic [31:0]  banked_ra, bd0, bd1, bd2, bd3;
    logic [3:0]   banked_par;
    logic [3:0]   cnm_v, cnm_ready, cnm_rsp, cnm_par;
    logic [31:0]  cnm_a0, cnm_a1, cnm_a2, cnm_a3, cd0, cd1, cd2, cd3;
    logic         cnm_prot;
    logic         line_v, line_w, line_ready, line_prot, line_raw;
    logic [31:0]  line_a;
    logic [127:0] line_d;
    logic [15:0]  line_s;

    assign lif.req_valid = {kv_v, conv_v, sfu_v, mx_v, bk_v, fp_v, scalar_v};
    assign lif.req_write = {kv_w, conv_w, sfu_w, mx_w, bk_w, fp_w, scalar_w};
    assign lif.req_addr  = {kv_a, conv_a, sfu_a, mx_a, bk_a, fp_a, scalar_a};
    assign lif.req_wdata = {kv_d, conv_d, sfu_d, mx_d, bk_d, fp_d, scalar_d};
    assign lif.req_ready = core_ready;
    assign lif.banked_valid = banked_rv;
    assign lif.banked_ready = banked_ready;
    assign lif.banked_addr  = banked_ra;
    assign lif.banked_rsp_valid  = banked_rsp;
    assign lif.banked_rsp_parity = banked_par;
    assign lif.line_valid = line_v;
    assign lif.line_ready = line_ready;
    assign lif.line_addr  = line_a;
    assign lif.line_wdata = line_d;
    assign lif.line_wstrb = line_s;
    assign lif.cnm_valid = cnm_v;
    assign lif.cnm_ready = cnm_ready;
    assign lif.engine_busy = {dut.kv_busy, dut.conv_busy, dut.sfu_busy, dut.matrix_busy,
                              dut.banked_busy, dut.fp_busy, dut.scalar_busy};

    ai_accel_compute_cluster #(
        .ENABLE_CNM(`CCL_ENABLE_CNM),
        .ENABLE_MATRIX_B_CACHE(`CCL_ENABLE_MATRIX_B_CACHE)
    ) dut (
        .aclk(aclk), .aresetn(lif.aresetn),
        .core_start(lif.core_start), .core_abort(lif.core_abort),
        .banked_op(is_banked), .tensor_matrix_op(is_matrix), .tensor_sfu_op(is_sfu),
        .conv_linebuffer_op(conv_op), .kv_cache_op(is_cnn_kv),
        .launch_op(lif.launch_op), .launch_src0(lif.launch_src0),
        .launch_src1(lif.launch_src1), .launch_dst(lif.launch_dst),
        .launch_length(lif.launch_length), .launch_m(lif.launch_m),
        .launch_n(lif.launch_n), .launch_k(lif.launch_k),
        .launch_shift(lif.launch_shift), .launch_activation(lif.launch_activation),
        .launch_bias_base(lif.launch_bias_base), .launch_bias_enable(lif.launch_bias_enable),
        .launch_flags(lif.launch_flags), .launch_aux0(lif.launch_aux0),
        .launch_src0_stride(lif.launch_src0_stride), .launch_src1_stride(lif.launch_src1_stride),
        .launch_dst_stride(lif.launch_dst_stride),
        .launch_instance_count(lif.launch_instance_count),
        .watchdog_limit(lif.watchdog_limit),
        .arb_cnm_ready(cnm_ready), .cnm_rsp_valid(cnm_rsp),
        .cnm_data0(cd0), .cnm_data1(cd1), .cnm_data2(cd2), .cnm_data3(cd3),
        .cnm_parity(cnm_par), .cnm_protection_error(cnm_prot),
        .banked_data0(bd0), .banked_data1(bd1), .banked_data2(bd2), .banked_data3(bd3),
        .banked_parity(banked_par), .arb_banked_ready(banked_ready),
        .banked_rsp_valid(banked_rsp), .banked_protection_error(banked_prot),
        .engine_core_ready(core_ready), .engine_core_rsp_valid(core_rsp_valid),
        .engine_core_rsp_rdata(core_rsp_rdata), .engine_core_rsp_error(core_rsp_err),
        .engine_core_protection_error(core_prot),
        .arb_core_line_ready(line_ready), .line_prot_error(line_prot),
        .spad_line_raw_error(line_raw),
        .cnm_read_valid(cnm_v), .cnm_read_addr0(cnm_a0), .cnm_read_addr1(cnm_a1),
        .cnm_read_addr2(cnm_a2), .cnm_read_addr3(cnm_a3),
        .banked_spad_valid(bk_v), .banked_spad_write(bk_w), .banked_spad_addr(bk_a),
        .banked_spad_wdata(bk_d),
        .matrix_banked_read_valid(banked_rv), .matrix_banked_read_addr(banked_ra),
        .matrix_spad_valid(mx_v), .matrix_spad_write(mx_w), .matrix_spad_addr(mx_a),
        .matrix_spad_wdata(mx_d),
        .matrix_line_valid(line_v), .matrix_line_write(line_w), .matrix_line_addr(line_a),
        .matrix_line_wdata(line_d), .matrix_line_wstrb(line_s),
        .sfu_spad_valid(sfu_v), .sfu_spad_write(sfu_w), .sfu_spad_addr(sfu_a), .sfu_spad_wdata(sfu_d),
        .conv_spad_valid(conv_v), .conv_spad_write(conv_w), .conv_spad_addr(conv_a), .conv_spad_wdata(conv_d),
        .kv_spad_valid(kv_v), .kv_spad_write(kv_w), .kv_spad_addr(kv_a), .kv_spad_wdata(kv_d),
        .scalar_spad_valid(scalar_v), .scalar_spad_write(scalar_w), .scalar_spad_addr(scalar_a),
        .scalar_spad_wdata(scalar_d),
        .fp_spad_valid(fp_v), .fp_spad_write(fp_w), .fp_spad_addr(fp_a), .fp_spad_wdata(fp_d),
        .scalar_busy(), .fp_busy(), .banked_busy(), .matrix_busy(), .sfu_busy(),
        .conv_busy(), .kv_busy(),
        .core_busy(lif.core_busy), .core_done(), .core_error(), .core_error_code(),
        .core_result(), .core_cycle_count(), .core_element_count(),
        .engine_done(lif.engine_done), .engine_error(lif.engine_error),
        .engine_error_code(lif.engine_error_code), .engine_result(lif.engine_result),
        .engine_cycle_count(lif.engine_cycle_count),
        .engine_element_count(lif.engine_element_count),
        .matrix_perf_mac_active(), .matrix_perf_banked_wait(),
        .cnm_local_accumulate_events(), .cnm_global_reduce_events(),
        .cnm_banked_read_issue_events(), .cnm_prefetch_events(),
        .cnm_pipeline_compute_events(), .cnm_response_wait_cycles()
    );

    ccl_spad_bfm spad_u(
        .clk(aclk), .resetn(lif.aresetn),
        .req_valid(lif.req_valid), .req_write(lif.req_write),
        .req_addr(lif.req_addr), .req_wdata(lif.req_wdata),
        .engine_core_ready(core_ready), .engine_core_protection_error(core_prot),
        .engine_core_rsp_valid(core_rsp_valid), .engine_core_rsp_rdata(core_rsp_rdata),
        .engine_core_rsp_error(core_rsp_err),
        .banked_valid(banked_rv), .banked_addr(banked_ra), .arb_banked_ready(banked_ready),
        .banked_protection_error(banked_prot), .banked_rsp_valid(banked_rsp),
        .banked_data0(bd0), .banked_data1(bd1), .banked_data2(bd2), .banked_data3(bd3),
        .banked_parity(banked_par),
        .cnm_valid(cnm_v), .cnm_addr0(cnm_a0), .cnm_addr1(cnm_a1), .cnm_addr2(cnm_a2),
        .cnm_addr3(cnm_a3), .arb_cnm_ready(cnm_ready), .cnm_rsp_valid(cnm_rsp),
        .cnm_data0(cd0), .cnm_data1(cd1), .cnm_data2(cd2), .cnm_data3(cd3),
        .cnm_parity(cnm_par), .cnm_protection_error(cnm_prot),
        .line_valid(line_v), .line_write(line_w), .line_addr(line_a), .line_wdata(line_d),
        .line_wstrb(line_s), .arb_core_line_ready(line_ready), .line_prot_error(line_prot),
        .spad_line_raw_error(line_raw)
    );

    // SPEC v1.4 4.2.2 same-cycle exception priority (white-box). For each
    // engine, the first cycle of a task in which core_abort or the engine's
    // own watchdog condition is true decides the outcome; when both are true
    // in that cycle, the completion code must follow the frozen priority:
    // Abort > Watchdog for Scalar, CNM, Matrix, SFU and Mixed FP (no pending
    // SPAD error in these runs), Watchdog > Abort for Conv and KV.
    logic [6:0] wd_now;
    logic cnm_wd;
    if (`CCL_ENABLE_CNM != 0) begin : g_cnm_wd
        assign cnm_wd = dut.g_cnm.banked_core_u.busy && (dut.g_cnm.banked_core_u.watchdog_limit_r != 0) &&
                        (dut.g_cnm.banked_core_u.cycle_count >= dut.g_cnm.banked_core_u.watchdog_limit_r);
    end else begin : g_no_cnm_wd
        assign cnm_wd = 1'b0;
    end
    always_comb begin
        wd_now[0] = dut.core_u.watchdog_expired;
        wd_now[1] = dut.mixed_precision_dot_core_u.watchdog_expired;
        wd_now[2] = cnm_wd;
        wd_now[3] = dut.tensor_matrix_u.watchdog_expired;
        wd_now[4] = dut.tensor_sfu_u.watchdog_expired || dut.tensor_sfu_u.stream_u.watchdog_expired;
        wd_now[5] = dut.conv_linebuffer_u.busy && (dut.conv_linebuffer_u.watchdog_r != 0) &&
                    (dut.conv_linebuffer_u.cycle_count >= dut.conv_linebuffer_u.watchdog_r);
        wd_now[6] = dut.kv_cache_u.watchdog_expired;
    end
    // TP35: the same table with the SPAD error inputs. Event classes per
    // engine and cycle (bit 0 abort, 1 watchdog, 2 protection - for Mixed FP
    // read protection -, 3 Mixed FP write protection, 4 parity), taken at the
    // engine's own SPAD error inputs while it is busy:
    //   Scalar, CNM, Matrix, SFU: Abort > Watchdog > Protection > Parity
    //   Mixed FP (nothing pending): Parity > Read prot > Write prot > Abort > Watchdog
    //   Conv, KV: Watchdog > Abort > SPAD error (protection and parity merged, code 7)
    // Two or more classes in the first event cycle of a task: the completion
    // code must follow the table (strict, all engines). A first event alone
    // followed by other classes in later cycles: the SPEC fixes "first
    // sampled error wins" for Mixed FP; Matrix keeps it too since the O2 fix
    // (both strict); the other engines are counted per outcome (O2).
    logic [4:0] ev_now[7];
    always_comb begin
        for (int e = 0; e < 7; e++) ev_now[e] = '0;
        for (int e = 0; e < 7; e++) begin
            ev_now[e][0] = lif.core_abort;
            ev_now[e][1] = wd_now[e];
        end
        ev_now[0][2] = core_prot[0];
        ev_now[0][4] = core_rsp_valid[0] && core_rsp_err[0];
        ev_now[1][2] = core_prot[1] && !fp_w;
        ev_now[1][3] = core_prot[1] && fp_w;
        ev_now[1][4] = core_rsp_valid[1] && core_rsp_err[1];
        ev_now[2][2] = core_prot[2] || ((|cnm_rsp) && cnm_prot);
        ev_now[2][4] = |(cnm_rsp & cnm_par);
        ev_now[3][2] = core_prot[3] || banked_prot || line_prot || line_raw;
        ev_now[3][4] = (core_rsp_valid[3] && core_rsp_err[3]) || (banked_rsp && (|banked_par));
        ev_now[4][2] = core_prot[4];
        ev_now[4][4] = core_rsp_valid[4] && core_rsp_err[4];
        for (int e = 5; e < 7; e++)
            ev_now[e][2] = core_prot[e] || (core_rsp_valid[e] && core_rsp_err[e]);
        // REQ-CL-029: the final write-back does not sample abort or the
        // watchdog (Mixed FP ST_WRITE = 4'd6, SFU stream P_FINISH = 4'd12)
        if (dut.mixed_precision_dot_core_u.state_r == 4'd6) ev_now[1][1:0] = 2'b00;
        if (dut.tensor_sfu_u.stream_u.phase_r == 4'd12) ev_now[4][1:0] = 2'b00;
    end
    function automatic bit [3:0] prio_want(int e, bit [4:0] m);
        if (e == 1) return m[4] ? 4'd5 : (m[2] || m[3]) ? 4'd6 : m[0] ? 4'd3 : 4'd4;
        if (e >= 5) return m[1] ? 4'd4 : m[0] ? 4'd3 : 4'd7;
        return m[0] ? 4'd3 : m[1] ? 4'd4 : m[2] ? 4'd6 : 4'd5;
    endfunction
    bit [6:0] ev_seen;
    logic [4:0] ev_first[7], ev_later[7];
    int unsigned prio_coincidences[7], prio_errors;
    int unsigned prio2_same[7], prio2_cross[7], prio2_cross_first[7], prio2_cross_other[7], prio2_raced[7];
    int unsigned prio2_other_kinds[string];
    always @(posedge aclk) begin
        for (int e = 0; e < 7; e++) begin
            if (lif.engine_done[e] && ev_seen[e]) begin
                automatic bit [3:0] got = lif.engine_error_code[e*4 +: 4];
                automatic bit [3:0] want = prio_want(e, ev_first[e]);
                automatic bit multi = $countones(ev_first[e]) > 1;
                if (multi) begin
                    if (ev_first[e][1:0] == 2'b11) prio_coincidences[e]++;
                    if (ev_first[e][4:2] != 0) prio2_same[e]++;
                    if (!lif.engine_error[e] || got != want) begin
                        prio_errors++;
                        uvm_pkg::uvm_report_error("CCL_PRIO", $sformatf(
                            "engine %0d: events %05b (abort,wd,prot,wprot,parity = bits 0..4) in the same first cycle, completed error=%0b code=%0d, SPEC priority wants %0d",
                            e, ev_first[e], lif.engine_error[e], got, want));
                    end
                end else if ((ev_later[e] & ~ev_first[e]) != 0) begin
                    prio2_cross[e]++;
                    if (!lif.engine_error[e]) prio2_raced[e]++;
                    else if (got == want) prio2_cross_first[e]++;
                    else begin
                        automatic string k = $sformatf("engine %0d first %05b later %05b code %0d", e, ev_first[e], ev_later[e], got);
                        prio2_cross_other[e]++;
                        if (!prio2_other_kinds.exists(k)) prio2_other_kinds[k] = 0;
                        prio2_other_kinds[k] = prio2_other_kinds[k] + 1;
                        if (e == 1 || e == 3) begin
                            prio_errors++;
                            uvm_pkg::uvm_report_error("CCL_PRIO", $sformatf(
                                "engine %0d: first event %05b, later %05b, completed code %0d, first-sampled error wants %0d",
                                e, ev_first[e], ev_later[e], got, want));
                        end
                    end
                end
            end
            if (!lif.engine_busy[e] || lif.engine_done[e]) begin
                ev_seen[e] <= 1'b0; ev_first[e] <= '0; ev_later[e] <= '0;
            end else if (!ev_seen[e] && ev_now[e] != 0) begin
                ev_seen[e] <= 1'b1;
                ev_first[e] <= ev_now[e];
            end else if (ev_seen[e]) begin
                ev_later[e] <= ev_later[e] | ev_now[e];
            end
        end
    end
    final begin
        $display("CCL_PRIO_SUMMARY coincidences scalar=%0d fp=%0d cnm=%0d matrix=%0d sfu=%0d conv=%0d kv=%0d errors=%0d",
                 prio_coincidences[0], prio_coincidences[1], prio_coincidences[2], prio_coincidences[3],
                 prio_coincidences[4], prio_coincidences[5], prio_coincidences[6], prio_errors);
        for (int e = 0; e < 7; e++)
            $display("CCL_PRIO2_SUMMARY engine %0d same_cycle_with_spad=%0d cross_cycle=%0d first_wins=%0d other=%0d clean=%0d",
                     e, prio2_same[e], prio2_cross[e], prio2_cross_first[e], prio2_cross_other[e], prio2_raced[e]);
        foreach (prio2_other_kinds[k]) $display("CCL_PRIO2_OTHER %s x%0d", k, prio2_other_kinds[k]);
        $display("CCL_TILE_FWD consumes=%0d", tile_fwd_consumes);
    end
    // TP36: launches that took the Matrix elastic tile-forward consume path
    int unsigned tile_fwd_consumes;
    logic tile_fwd_q;
    always @(posedge aclk) begin
        tile_fwd_q <= dut.tensor_matrix_u.tile_forward_consume_active_r;
        if (dut.tensor_matrix_u.tile_forward_consume_active_r && !tile_fwd_q) tile_fwd_consumes++;
    end

    initial begin
        uvm_config_db#(virtual ccl_launch_if)::set(null, "*", "lif", lif);
        run_test();
    end
endmodule
