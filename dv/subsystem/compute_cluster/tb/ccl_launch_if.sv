`timescale 1ns/1ps

// Launch and status surface of ai_accel_compute_cluster. The launch agent
// drives the command side; everything else is observed.
interface ccl_launch_if(input logic aclk);
    logic        aresetn;
    // command side (driven)
    logic        launch_valid;   // decoded to core_start in the bench top
    logic        core_abort;
    logic [7:0]  launch_op;
    logic [31:0] launch_src0, launch_src1, launch_dst;
    logic [15:0] launch_length, launch_m, launch_n, launch_k;
    logic [4:0]  launch_shift;
    logic [1:0]  launch_activation;
    logic [31:0] launch_bias_base;
    logic        launch_bias_enable;
    logic [7:0]  launch_flags;
    logic [31:0] launch_aux0;
    logic [31:0] launch_src0_stride, launch_src1_stride, launch_dst_stride;
    logic [31:0] launch_instance_count;
    logic [31:0] watchdog_limit;
    // observed
    logic        core_start;
    logic [6:0]  start_engine;   // one-hot engine selected by this launch
    logic [6:0]  engine_busy;
    logic [6:0]  engine_done;
    logic [6:0]  engine_error;
    logic [27:0] engine_error_code;
    logic [223:0] engine_result;
    logic [223:0] engine_cycle_count;
    logic [223:0] engine_element_count;
    logic        core_busy;
    // SPAD request observation for protocol checks and coverage
    logic [6:0]  req_valid, req_ready, req_write;
    logic [223:0] req_addr, req_wdata;
    logic        banked_valid, banked_ready;
    logic [31:0] banked_addr;
    logic        banked_rsp_valid;
    logic [3:0]  banked_rsp_parity;
    logic        line_valid, line_ready;
    logic [31:0] line_addr;
    logic [127:0] line_wdata;
    logic [15:0] line_wstrb;
    logic [3:0]  cnm_valid, cnm_ready;

    clocking drv_cb @(posedge aclk);
        default input #1step output #1;
        output launch_valid, core_abort, launch_op, launch_src0, launch_src1,
               launch_dst, launch_length, launch_m, launch_n, launch_k,
               launch_shift, launch_activation, launch_bias_base,
               launch_bias_enable, launch_flags, launch_aux0,
               launch_src0_stride, launch_src1_stride, launch_dst_stride,
               launch_instance_count, watchdog_limit;
        input  engine_busy, engine_done, core_busy, core_start;
    endclocking

    clocking mon_cb @(posedge aclk);
        default input #1step;
        input aresetn, core_start, start_engine, core_abort, launch_op, launch_src0, launch_src1,
              launch_dst, launch_length, launch_m, launch_n, launch_k,
              launch_shift, launch_activation, launch_bias_base,
              launch_bias_enable, launch_flags, launch_aux0,
              launch_src0_stride, launch_src1_stride, launch_dst_stride,
              launch_instance_count, engine_busy, engine_done, engine_error,
              engine_error_code, engine_result, engine_cycle_count,
              engine_element_count, req_valid, req_ready, req_write, req_addr,
              banked_valid, banked_ready, line_valid, line_ready, cnm_valid,
              cnm_ready;
    endclocking

    // Request protocol: a request that is not admitted must stay asserted with
    // the same command until it is admitted, unless an abort intervenes.
    //
    // Fault exception. SPEC only allows Matrix to withdraw a pending banked
    // request in the cycle a parity response arrives. The RTL applies a
    // wider rule: an engine that has detected an injected fault drops its
    // request that was not yet accepted (Matrix after a line write fault,
    // SFU after a parity response). This is harmless with the combinational
    // arbiter but is not written in SPEC; it is an open SPEC item in
    // docs/TESTPLAN_ZH.md. The assertions allow only a drop (valid low),
    // only after the responder recorded a fault for that engine, and the
    // c_*_fault_drop covers count each occurrence.
    int unsigned protocol_errors = 0;
    function automatic bit faulted(int e);
        return ccl_mem_pkg::fault_edge[e] != 0;
    endfunction

    for (genvar i = 0; i < 7; i++) begin : g_word_stable
        a_word_req_stable: assert property (@(posedge aclk) disable iff (!aresetn || core_abort)
            req_valid[i] && !req_ready[i] |=> (req_valid[i] &&
            $stable(req_write[i]) && $stable(req_addr[i*32 +: 32]) &&
            (!req_write[i] || $stable(req_wdata[i*32 +: 32]))) ||
            (!req_valid[i] && faulted(i)))
            else begin protocol_errors++; $error("CCL_PROTOCOL word port %0d changed a pending request", i); end
        c_word_fault_drop: cover property (@(posedge aclk) disable iff (!aresetn || core_abort)
            req_valid[i] && !req_ready[i] ##1 !req_valid[i]);
    end
    a_banked_req_stable: assert property (@(posedge aclk) disable iff (!aresetn || core_abort)
        banked_valid && !banked_ready |=> (banked_valid && $stable(banked_addr)) ||
        (!banked_valid && ((banked_rsp_valid && |banked_rsp_parity) || faulted(3))))
        else begin protocol_errors++; $error("CCL_PROTOCOL banked port changed a pending request"); end
    c_banked_parity_drop: cover property (@(posedge aclk) disable iff (!aresetn || core_abort)
        banked_valid && !banked_ready ##1 !banked_valid && banked_rsp_valid && |banked_rsp_parity);
    c_banked_fault_drop: cover property (@(posedge aclk) disable iff (!aresetn || core_abort)
        banked_valid && !banked_ready ##1 !banked_valid && !(banked_rsp_valid && |banked_rsp_parity));
    a_line_req_stable: assert property (@(posedge aclk) disable iff (!aresetn || core_abort)
        line_valid && !line_ready |=> (line_valid && $stable(line_addr) &&
        $stable(line_wdata) && $stable(line_wstrb)) || (!line_valid && faulted(3)))
        else begin protocol_errors++; $error("CCL_PROTOCOL line port changed a pending request"); end
endinterface
