`timescale 1ns / 1ps

// Multi-engine CMDQ issue and in-order retirement controller.
//
// Each of the seven compute engines and the queued DMA engine (engine 7,
// opcode 0x60) may own one active command. Completed
// records are buffered in a FIFO_DEPTH-entry FIFO (eight by default) and
// become visible in the same order in which their descriptors were accepted.
// With event_on_complete=1 (CMD_CTRL[1], latched when the queue starts) a
// successful command's signal mask is published when its engine completes
// instead of when it retires, so later work does not wait behind a long
// unrelated command (for example a queued DMA prefetch). Macro descriptors are
// handed to the legacy command processor after earlier parallel work drains;
// this preserves the existing child-fetch and fail-stop semantics.
module ai_parallel_compute_dispatcher #(
    parameter integer FIFO_DEPTH = 8
)(
    input wire clk,
    input wire resetn,
    input wire submit,
    input wire abort,
    input wire scheduler_ready,
    input wire [63:0] cmdq_base,
    input wire [31:0] cmdq_size,
    input wire [31:0] cmdq_tail,
    input wire desc_external,
    input wire event_on_complete,
    input wire cmdq_head_load,
    input wire [31:0] cmdq_head_seed,
    input wire cplq_tail_load,
    input wire [31:0] cplq_tail_seed,
    input wire [31:0] cplq_base,
    input wire [31:0] cplq_size,
    input wire [31:0] cplq_head,
    input wire completion_protected,
    input wire sync_legacy_state,
    input wire [31:0] legacy_cmdq_head,
    input wire [31:0] legacy_cplq_tail,
    input wire [15:0] legacy_dependency_events,

    input wire fetch_done,
    input wire fetch_error,
    input wire [7:0] desc_op,
    input wire [15:0] desc_task_id,
    input wire [31:0] desc_src0,
    input wire [31:0] desc_src1,
    input wire [31:0] desc_dst,
    input wire [15:0] desc_length,
    input wire [15:0] desc_m,
    input wire [15:0] desc_n,
    input wire [15:0] desc_k,
    input wire [4:0] desc_shift,
    input wire [1:0] desc_activation,
    input wire [31:0] desc_bias_base,
    input wire desc_bias_enable,
    input wire [7:0] desc_flags,
    input wire [31:0] desc_aux0,
    input wire [31:0] desc_src0_stride,
    input wire [31:0] desc_src1_stride,
    input wire [31:0] desc_dst_stride,
    input wire [15:0] desc_batch_count,
    input wire [15:0] desc_head_count,
    input wire [15:0] desc_wait_mask,
    input wire [15:0] desc_signal_mask,
    input wire [15:0] desc_clear_mask,
    input wire [7:0] desc_version,

    input wire [7:0] engine_busy,
    input wire [7:0] engine_done,
    input wire [7:0] engine_error,
    input wire [31:0] engine_error_code,
    input wire [255:0] engine_result,
    input wire [255:0] engine_cycles,
    input wire [255:0] engine_elements,
    input wire completion_busy,
    input wire completion_done,

    output reg fetch_start,
    output reg [63:0] fetch_base,
    output reg fetch_external,
    output reg launch_valid,
    output reg [7:0] launch_op,
    output reg [15:0] launch_task_id,
    output reg [31:0] launch_src0,
    output reg [31:0] launch_src1,
    output reg [31:0] launch_dst,
    output reg [15:0] launch_length,
    output reg [15:0] launch_m,
    output reg [15:0] launch_n,
    output reg [15:0] launch_k,
    output reg [4:0] launch_shift,
    output reg [1:0] launch_activation,
    output reg [31:0] launch_bias_base,
    output reg launch_bias_enable,
    output reg [7:0] launch_flags,
    output reg [31:0] launch_aux0,
    output reg [31:0] launch_src0_stride,
    output reg [31:0] launch_src1_stride,
    output reg [31:0] launch_dst_stride,
    output reg [15:0] launch_batch_count,
    output reg [15:0] launch_head_count,

    output reg completion_start,
    output wire [31:0] completion_base,
    output wire [31:0] completion_index,
    output reg [15:0] completion_task_id,
    output reg [3:0] completion_status,
    output reg [3:0] completion_error_code,
    output reg [31:0] completion_result,
    output reg [31:0] completion_elements,

    output reg [31:0] cmdq_head,
    output reg [31:0] cplq_tail,
    output wire busy,
    output reg event_valid,
    output reg event_error,
    output reg [3:0] event_error_code,
    output reg [31:0] event_result,
    output reg [31:0] event_cycles,
    output reg [31:0] event_elements,
    output reg [15:0] dependency_events,
    output reg legacy_handoff
);
    localparam [1:0] ISSUE_IDLE = 2'd0;
    localparam [1:0] ISSUE_FETCH = 2'd1;
    localparam [1:0] ISSUE_DECODE = 2'd2;
    localparam [3:0] ERR_ABORT = 4'd3;
    localparam [3:0] ERR_FETCH = 4'd6;
    localparam [3:0] ERR_DESC = 4'd7;
    localparam [3:0] ERR_EMPTY = 4'd8;
    localparam [3:0] ERR_CPL = 4'd9;
    localparam [3:0] ERR_PROT = 4'd10;
    localparam [3:0] ERR_DEPENDENCY = 4'd12;
    localparam [3:0] CPL_DONE = 4'd1;
    localparam [3:0] CPL_ERROR = 4'd2;

    reg [1:0] issue_state_r;
    reg queue_active_r;
    reg aborting_r;
    reg retire_wait_r;
    reg [15:0] dependency_wait_cycles_r;
    localparam integer PTR_W = (FIFO_DEPTH <= 2) ? 1 : $clog2(FIFO_DEPTH);
    localparam [PTR_W:0] FIFO_COUNT_ZERO = {(PTR_W+1){1'b0}};
    localparam [PTR_W+1:0] FIFO_DEPTH_LIMIT = FIFO_DEPTH;
    reg [PTR_W-1:0] fifo_head_r, fifo_tail_r;
    reg [PTR_W:0] fifo_count_r;
    reg event_on_complete_r;
    reg [7:0] engine_active_r;
    reg [PTR_W-1:0] engine_fifo_slot_r [0:7];
    reg fifo_done_r [0:FIFO_DEPTH-1];
    reg fifo_error_r [0:FIFO_DEPTH-1];
    reg [3:0] fifo_error_code_r [0:FIFO_DEPTH-1];
    reg [15:0] fifo_task_id_r [0:FIFO_DEPTH-1];
    reg [15:0] fifo_signal_mask_r [0:FIFO_DEPTH-1];
    reg fifo_completion_required_r [0:FIFO_DEPTH-1];
    reg [31:0] fifo_result_r [0:FIFO_DEPTH-1];
    reg [31:0] fifo_cycles_r [0:FIFO_DEPTH-1];
    reg [31:0] fifo_elements_r [0:FIFO_DEPTH-1];

    wire [31:0] cmdq_head_index, cmdq_head_next;
    wire [31:0] cmdq_after_next_index;
    wire [31:0] cplq_tail_index, cplq_tail_next;
    ai_ring_pointer_next cmdq_pointer_u(
        .pointer(cmdq_head), .queue_size(cmdq_size),
        .index(cmdq_head_index), .next_pointer(cmdq_head_next)
    );
    wire [31:0] cmdq_after_next_normalized =
        (cmdq_size != 32'd0 && cmdq_head_next >= cmdq_size) ?
        32'd0 : cmdq_head_next;
    assign cmdq_after_next_index = cmdq_after_next_normalized;
    ai_ring_pointer_next cplq_pointer_u(
        .pointer(cplq_tail), .queue_size(cplq_size),
        .index(cplq_tail_index), .next_pointer(cplq_tail_next)
    );
    wire cplq_full = cplq_size != 0 && cplq_tail_next == cplq_head;
    wire completion_available = cplq_size != 0 && !cplq_full && !completion_protected;
    wire [15:0] wait_events_missing = desc_wait_mask & ~dependency_events;
    wire dependencies_ready = (wait_events_missing == 16'd0);
    wire validator_op_valid, validator_is_macro;
    wire validator_is_tensor_matrix, validator_is_tensor_sfu;
    wire validator_version_valid, validator_dimensions_valid;
    wire validator_alignment_error;
    wire macro_op_comb;
    wire descriptor_invalid_comb, validator_descriptor_invalid;
    // The validator sees a registered copy of the fetched descriptor, so the
    // descriptor source select in the top level is not part of its path
    // (400 MHz). DECODE waits three settle cycles: one for this copy, one for
    // the validator's registered arithmetic (PIPE=1) and one for the
    // registered validator result.
    reg [7:0]  v_op, v_version, v_flags;
    reg [31:0] v_src0, v_src1, v_dst, v_bias_base, v_aux0;
    reg [31:0] v_src0_stride, v_src1_stride, v_dst_stride;
    reg [15:0] v_length, v_m, v_n, v_k, v_batch_count, v_head_count;
    reg [4:0]  v_shift;
    reg [1:0]  v_activation;
    reg        v_bias_enable;
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            v_op <= 8'd0; v_version <= 8'd0; v_flags <= 8'd0;
            v_src0 <= 32'd0; v_src1 <= 32'd0; v_dst <= 32'd0;
            v_bias_base <= 32'd0; v_aux0 <= 32'd0;
            v_src0_stride <= 32'd0; v_src1_stride <= 32'd0; v_dst_stride <= 32'd0;
            v_length <= 16'd0; v_m <= 16'd0; v_n <= 16'd0; v_k <= 16'd0;
            v_batch_count <= 16'd0; v_head_count <= 16'd0;
            v_shift <= 5'd0; v_activation <= 2'd0; v_bias_enable <= 1'b0;
        end else begin
            v_op <= desc_op; v_version <= desc_version; v_flags <= desc_flags;
            v_src0 <= desc_src0; v_src1 <= desc_src1; v_dst <= desc_dst;
            v_bias_base <= desc_bias_base; v_aux0 <= desc_aux0;
            v_src0_stride <= desc_src0_stride; v_src1_stride <= desc_src1_stride;
            v_dst_stride <= desc_dst_stride;
            v_length <= desc_length; v_m <= desc_m; v_n <= desc_n; v_k <= desc_k;
            v_batch_count <= desc_batch_count; v_head_count <= desc_head_count;
            v_shift <= desc_shift; v_activation <= desc_activation;
            v_bias_enable <= desc_bias_enable;
        end
    end
    ai_descriptor_validator #(.PIPE(1)) descriptor_validator_u(
        .clk(clk), .resetn(resetn),
        .op(v_op), .version(v_version), .src0(v_src0), .src1(v_src1),
        .dst(v_dst), .bias_base(v_bias_base), .length(v_length),
        .m_size(v_m), .n_size(v_n), .k_words(v_k),
        .bias_enable(v_bias_enable), .flags(v_flags), .scale_shift(v_shift),
        .activation(v_activation), .aux0(v_aux0),
        .src0_stride(v_src0_stride), .src1_stride(v_src1_stride),
        .dst_stride(v_dst_stride), .batch_count(v_batch_count),
        .head_count(v_head_count), .macro_child_fetch(1'b0),
        .queued_dma_allowed(1'b1),
        .op_valid(validator_op_valid), .is_macro(validator_is_macro),
        .is_tensor_matrix(validator_is_tensor_matrix),
        .is_tensor_sfu(validator_is_tensor_sfu),
        .version_valid(validator_version_valid),
        .dimensions_valid(validator_dimensions_valid),
        .alignment_error(validator_alignment_error),
        .descriptor_invalid(validator_descriptor_invalid)
    );
    assign macro_op_comb = validator_is_macro;
    assign descriptor_invalid_comb = validator_descriptor_invalid ||
                                !validator_op_valid ||
                                !validator_version_valid ||
                                !validator_dimensions_valid ||
                                validator_alignment_error;

    function [2:0] engine_for_op;
        input [7:0] op;
        begin
            if (op == 8'h50 || op == 8'h51) engine_for_op = 3'd1;
            else if (op == 8'h20 || op == 8'h21) engine_for_op = 3'd2;
            else if (op == 8'h30 || op == 8'h31 ||
                     op == 8'h52 || op == 8'h53)
                engine_for_op = 3'd3;
            else if (op >= 8'h32 && op <= 8'h3b) engine_for_op = 3'd4;
            else if (op == 8'h16 || op == 8'h17) engine_for_op = 3'd5;
            else if (op == 8'h43 || op == 8'h44) engine_for_op = 3'd6;
            else if (op == 8'h60) engine_for_op = 3'd7;
            else engine_for_op = 3'd0;
        end
    endfunction

    wire [2:0] desc_engine_comb = validator_is_tensor_matrix ? 3'd3 :
                             validator_is_tensor_sfu ? 3'd4 :
                             engine_for_op(v_op);
    // The validator's size arithmetic is registered: DECODE spends three settle
    // cycles (decode_settle_r) while the fetched descriptor, which the fetch
    // unit holds until the next fetch, is copied and checked; decisions use
    // the registered result in the following cycles.
    reg [1:0] decode_settle_r;
    reg macro_op, descriptor_invalid;
    reg [2:0] desc_engine;
    wire decode_now = (issue_state_r == ISSUE_DECODE) && (decode_settle_r == 2'd0);
    wire desc_engine_ready = !engine_active_r[desc_engine] && !engine_busy[desc_engine];
    wire can_enqueue = {1'b0, fifo_count_r} < FIFO_DEPTH_LIMIT;
    wire enqueue_from_fetch = issue_state_r == ISSUE_FETCH && fetch_done &&
                              can_enqueue && (abort || aborting_r || fetch_error);
    wire enqueue_from_decode = decode_now && can_enqueue &&
        (abort || aborting_r || descriptor_invalid ||
         (!dependencies_ready && dependency_wait_cycles_r == 16'hffff) ||
         (dependencies_ready && !macro_op && desc_engine_ready));
    wire head_entry_ready = fifo_count_r != FIFO_COUNT_ZERO && fifo_done_r[fifo_head_r];
    wire head_needs_completion = fifo_completion_required_r[fifo_head_r];
    wire retire_without_cpl = head_entry_ready && !retire_wait_r &&
                              (!head_needs_completion || completion_protected ||
                               cplq_size == 0);
    wire retire_start_cpl = head_entry_ready && !retire_wait_r &&
                            head_needs_completion && !completion_protected &&
                            cplq_size != 0 && !cplq_full && !completion_busy;
    wire retire_complete_cpl = retire_wait_r && completion_done;
    wire dequeue_fire = retire_without_cpl || retire_complete_cpl;
    wire retire_success = dequeue_fire && !fifo_error_r[fifo_head_r] &&
                          (retire_complete_cpl ||
                           (retire_without_cpl && !head_needs_completion));
    wire dispatch_descriptor = enqueue_from_decode && dependencies_ready &&
                               !macro_op && !descriptor_invalid &&
                               !abort && !aborting_r;
    // Signal masks published this cycle: at retirement (default, in CMDQ
    // order) or, in event-on-complete mode, when an engine finishes without
    // error while the queue is not aborting.
    wire [15:0] early_signal_engine [0:7];
    genvar ge;
    generate
        for (ge = 0; ge < 8; ge = ge + 1) begin : gen_early_signal
            assign early_signal_engine[ge] =
                (engine_active_r[ge] && engine_done[ge] && !engine_error[ge] &&
                 !abort && !aborting_r) ?
                fifo_signal_mask_r[engine_fifo_slot_r[ge]] : 16'd0;
        end
    endgenerate
    wire [15:0] early_signal_comb =
        early_signal_engine[0] | early_signal_engine[1] |
        early_signal_engine[2] | early_signal_engine[3] |
        early_signal_engine[4] | early_signal_engine[5] |
        early_signal_engine[6] | early_signal_engine[7];
    wire [15:0] event_signal_now = event_on_complete_r ? early_signal_comb :
        (retire_success ? fifo_signal_mask_r[fifo_head_r] : 16'd0);
    assign completion_base = cplq_base;
    assign completion_index = cplq_tail_index;
    assign busy = queue_active_r || (fifo_count_r != FIFO_COUNT_ZERO) || retire_wait_r ||
                  (issue_state_r != ISSUE_IDLE);

    wire fetch_err_abort_fire = (issue_state_r == ISSUE_FETCH) &&
                                (abort || aborting_r) && fetch_done && can_enqueue;
    wire fetch_err_bus_fire   = (issue_state_r == ISSUE_FETCH) &&
                                !(abort || aborting_r) && fetch_done &&
                                fetch_error && can_enqueue;
    wire decode_err_abort_fire = decode_now &&
                                 (abort || aborting_r) && can_enqueue;
    wire decode_err_desc_fire  = decode_now &&
                                 !(abort || aborting_r) && descriptor_invalid &&
                                 can_enqueue;
    wire decode_err_dep_fire   = decode_now &&
                                 !(abort || aborting_r) && !descriptor_invalid &&
                                 !dependencies_ready &&
                                 (dependency_wait_cycles_r == 16'hffff) &&
                                 can_enqueue;
    wire enqueue_err_fire = fetch_err_abort_fire || fetch_err_bus_fire ||
                            decode_err_abort_fire || decode_err_desc_fire ||
                            decode_err_dep_fire;
    wire [3:0] enqueue_err_code =
        (fetch_err_abort_fire || decode_err_abort_fire) ? ERR_ABORT :
        fetch_err_bus_fire ? ERR_FETCH :
        decode_err_desc_fire ? ERR_DESC : ERR_DEPENDENCY;
    wire [31:0] enqueue_err_result =
        decode_err_dep_fire ? {16'd0, dependency_events} : 32'd0;

    wire accept_desc_fire = decode_now &&
                            !(abort || aborting_r) && !descriptor_invalid &&
                            dependencies_ready && !macro_op &&
                            can_enqueue && desc_engine_ready;
    wire next_fetch_after_enqueue = !aborting_r && !abort &&
                                    (cmdq_after_next_index != cmdq_tail);

    wire idle_submit_cond = (issue_state_r == ISSUE_IDLE) && !queue_active_r &&
                            (fifo_count_r == FIFO_COUNT_ZERO) && !retire_wait_r &&
                            submit && scheduler_ready;
    wire idle_submit_empty_err = idle_submit_cond && (cmdq_size != 0) &&
                                 (cmdq_head_index == cmdq_tail);
    wire idle_submit_cpl_err   = idle_submit_cond && (cmdq_size != 0) &&
                                 (cmdq_head_index != cmdq_tail) &&
                                 (cplq_size != 0) && !completion_available;
    wire idle_submit_fetch_fire = idle_submit_cond && (cmdq_size != 0) &&
                                  (cmdq_head_index != cmdq_tail) &&
                                  !((cplq_size != 0) && !completion_available);
    wire idle_active_drain_abort = (issue_state_r == ISSUE_IDLE) && queue_active_r &&
                                   (abort || aborting_r) &&
                                   (fifo_count_r == FIFO_COUNT_ZERO) && !retire_wait_r;
    wire idle_active_fetch_fire  = (issue_state_r == ISSUE_IDLE) && queue_active_r &&
                                   !(abort || aborting_r) && (cmdq_size != 0) &&
                                   (cmdq_head_index != cmdq_tail) && can_enqueue;
    wire macro_handoff_fire = decode_now &&
                              !(abort || aborting_r) && !descriptor_invalid &&
                              dependencies_ready && macro_op &&
                              (fifo_count_r == FIFO_COUNT_ZERO) && !retire_wait_r &&
                              !completion_busy;

    wire [FIFO_DEPTH-1:0]    slot_eng_done;
    wire [FIFO_DEPTH-1:0]    slot_eng_err;
    wire [FIFO_DEPTH*4-1:0]  slot_eng_err_code_flat;
    wire [FIFO_DEPTH*32-1:0] slot_eng_result_flat;
    wire [FIFO_DEPTH*32-1:0] slot_eng_cycles_flat;
    wire [FIFO_DEPTH*32-1:0] slot_eng_elements_flat;

    genvar gs;
    generate
        for (gs = 0; gs < FIFO_DEPTH; gs = gs + 1) begin : gen_slot_retire
            localparam [PTR_W-1:0] SLOT_IDX = gs;
            wire [7:0] match_e = {
                engine_active_r[7] && engine_done[7] && (engine_fifo_slot_r[7] == SLOT_IDX),
                engine_active_r[6] && engine_done[6] && (engine_fifo_slot_r[6] == SLOT_IDX),
                engine_active_r[5] && engine_done[5] && (engine_fifo_slot_r[5] == SLOT_IDX),
                engine_active_r[4] && engine_done[4] && (engine_fifo_slot_r[4] == SLOT_IDX),
                engine_active_r[3] && engine_done[3] && (engine_fifo_slot_r[3] == SLOT_IDX),
                engine_active_r[2] && engine_done[2] && (engine_fifo_slot_r[2] == SLOT_IDX),
                engine_active_r[1] && engine_done[1] && (engine_fifo_slot_r[1] == SLOT_IDX),
                engine_active_r[0] && engine_done[0] && (engine_fifo_slot_r[0] == SLOT_IDX)
            };
            wire [2:0] sel_e = match_e[7] ? 3'd7 : match_e[6] ? 3'd6 : match_e[5] ? 3'd5 :
                               match_e[4] ? 3'd4 : match_e[3] ? 3'd3 :
                               match_e[2] ? 3'd2 : match_e[1] ? 3'd1 : 3'd0;
            assign slot_eng_done[gs] = |match_e;
            assign slot_eng_err[gs]  = engine_error[sel_e] || abort || aborting_r;
            assign slot_eng_err_code_flat[gs*4 +: 4] = engine_error[sel_e] ?
                engine_error_code[sel_e*4 +: 4] :
                ((abort || aborting_r) ? ERR_ABORT : 4'd0);
            assign slot_eng_result_flat[gs*32 +: 32]   = engine_result[sel_e*32 +: 32];
            assign slot_eng_cycles_flat[gs*32 +: 32]   = engine_cycles[sel_e*32 +: 32];
            assign slot_eng_elements_flat[gs*32 +: 32] = engine_elements[sel_e*32 +: 32];
        end
    endgenerate

    integer i;
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            issue_state_r <= ISSUE_IDLE;
            queue_active_r <= 1'b0;
            aborting_r <= 1'b0;
            retire_wait_r <= 1'b0;
            dependency_wait_cycles_r <= 16'd0;
            decode_settle_r <= 2'd0;
            macro_op <= 1'b0;
            descriptor_invalid <= 1'b0;
            desc_engine <= 3'd0;
            fifo_head_r <= {PTR_W{1'b0}};
            fifo_tail_r <= {PTR_W{1'b0}};
            fifo_count_r <= FIFO_COUNT_ZERO;
            event_on_complete_r <= 1'b0;
            engine_active_r <= 8'd0;
            fetch_start <= 1'b0;
            fetch_base <= 64'd0;
            fetch_external <= 1'b0;
            launch_valid <= 1'b0;
            launch_op <= 8'd0;
            launch_task_id <= 16'd0;
            launch_src0 <= 32'd0;
            launch_src1 <= 32'd0;
            launch_dst <= 32'd0;
            launch_length <= 16'd0;
            launch_m <= 16'd0;
            launch_n <= 16'd0;
            launch_k <= 16'd0;
            launch_shift <= 5'd0;
            launch_activation <= 2'd0;
            launch_bias_base <= 32'd0;
            launch_bias_enable <= 1'b0;
            launch_flags <= 8'd0;
            launch_aux0 <= 32'd0;
            launch_src0_stride <= 32'd0;
            launch_src1_stride <= 32'd0;
            launch_dst_stride <= 32'd0;
            launch_batch_count <= 16'd1;
            launch_head_count <= 16'd1;
            completion_start <= 1'b0;
            completion_task_id <= 16'd0;
            completion_status <= 4'd0;
            completion_error_code <= 4'd0;
            completion_result <= 32'd0;
            completion_elements <= 32'd0;
            cmdq_head <= 32'd0;
            cplq_tail <= 32'd0;
            event_valid <= 1'b0;
            event_error <= 1'b0;
            event_error_code <= 4'd0;
            event_result <= 32'd0;
            event_cycles <= 32'd0;
            event_elements <= 32'd0;
            dependency_events <= 16'd0;
            legacy_handoff <= 1'b0;
            for (i = 0; i < FIFO_DEPTH; i = i + 1) begin
                fifo_done_r[i] <= 1'b0;
                fifo_error_r[i] <= 1'b0;
                fifo_error_code_r[i] <= 4'd0;
                fifo_task_id_r[i] <= 16'd0;
                fifo_signal_mask_r[i] <= 16'd0;
                fifo_completion_required_r[i] <= 1'b0;
                fifo_result_r[i] <= 32'd0;
                fifo_cycles_r[i] <= 32'd0;
                fifo_elements_r[i] <= 32'd0;
            end
            for (i = 0; i < 8; i = i + 1)
                engine_fifo_slot_r[i] <= {PTR_W{1'b0}};
        end else begin
            legacy_handoff <= macro_handoff_fire;

            if (enqueue_err_fire || accept_desc_fire)
                cmdq_head <= cmdq_head_next;
            else if (cmdq_head_load)
                cmdq_head <= cmdq_head_seed;
            else if (sync_legacy_state && !busy)
                cmdq_head <= legacy_cmdq_head;

            if (dequeue_fire && retire_complete_cpl)
                cplq_tail <= cplq_tail_next;
            else if (cplq_tail_load)
                cplq_tail <= cplq_tail_seed;
            else if (sync_legacy_state && !busy)
                cplq_tail <= legacy_cplq_tail;

            if (idle_submit_fetch_fire || idle_active_drain_abort)
                aborting_r <= 1'b0;
            else if (abort)
                aborting_r <= 1'b1;

            if (dequeue_fire)
                retire_wait_r <= 1'b0;
            else if (retire_start_cpl)
                retire_wait_r <= 1'b1;

            if (enqueue_err_fire || accept_desc_fire)
                fifo_tail_r <= fifo_tail_r + 1'b1;

            if (dequeue_fire)
                fifo_head_r <= fifo_head_r + 1'b1;

            for (i = 0; i < 8; i = i + 1) begin
                if (accept_desc_fire && ({29'd0, desc_engine} == i)) begin
                    engine_fifo_slot_r[i] <= fifo_tail_r;
                    engine_active_r[i] <= 1'b1;
                end else if (engine_active_r[i] && engine_done[i]) begin
                    engine_active_r[i] <= 1'b0;
                end
            end

            for (i = 0; i < FIFO_DEPTH; i = i + 1) begin
                if (enqueue_err_fire && ({{(32-PTR_W){1'b0}}, fifo_tail_r} == i)) begin
                    fifo_task_id_r[i] <= desc_task_id;
                    fifo_signal_mask_r[i] <= 16'd0;
                    fifo_completion_required_r[i] <= (cplq_size != 0);
                    fifo_error_r[i] <= 1'b1;
                    fifo_error_code_r[i] <= enqueue_err_code;
                    fifo_result_r[i] <= enqueue_err_result;
                    fifo_cycles_r[i] <= 32'd0;
                    fifo_elements_r[i] <= 32'd0;
                    fifo_done_r[i] <= 1'b1;
                end else if (accept_desc_fire && ({{(32-PTR_W){1'b0}}, fifo_tail_r} == i)) begin
                    fifo_task_id_r[i] <= desc_task_id;
                    fifo_signal_mask_r[i] <= desc_signal_mask;
                    fifo_completion_required_r[i] <= (cplq_size != 0);
                    fifo_error_r[i] <= 1'b0;
                    fifo_error_code_r[i] <= 4'd0;
                    fifo_result_r[i] <= 32'd0;
                    fifo_cycles_r[i] <= 32'd0;
                    fifo_elements_r[i] <= 32'd0;
                    fifo_done_r[i] <= 1'b0;
                end else begin
                    if (dequeue_fire && ({{(32-PTR_W){1'b0}}, fifo_head_r} == i))
                        fifo_done_r[i] <= 1'b0;
                    else if (slot_eng_done[i])
                        fifo_done_r[i] <= 1'b1;

                    if (slot_eng_done[i]) begin
                        fifo_error_r[i] <= slot_eng_err[i];
                        fifo_error_code_r[i] <= slot_eng_err_code_flat[i*4 +: 4];
                        fifo_result_r[i] <= slot_eng_result_flat[i*32 +: 32];
                        fifo_cycles_r[i] <= slot_eng_cycles_flat[i*32 +: 32];
                        fifo_elements_r[i] <= slot_eng_elements_flat[i*32 +: 32];
                    end
                end
            end

            if (accept_desc_fire) begin
                {launch_valid, launch_op, launch_task_id, launch_src0, launch_src1,
                 launch_dst, launch_length, launch_m, launch_n, launch_k,
                 launch_shift, launch_activation, launch_bias_base,
                 launch_bias_enable, launch_flags, launch_aux0,
                 launch_src0_stride, launch_src1_stride, launch_dst_stride,
                 launch_batch_count, launch_head_count} <=
                {1'b1, desc_op, desc_task_id, desc_src0, desc_src1, desc_dst,
                 desc_length, desc_m, desc_n, desc_k, desc_shift, desc_activation,
                 desc_bias_base, desc_bias_enable, desc_flags, desc_aux0,
                 desc_src0_stride, desc_src1_stride, desc_dst_stride,
                 desc_batch_count == 16'd0 ? 16'd1 : desc_batch_count,
                 desc_head_count == 16'd0 ? 16'd1 : desc_head_count};
            end else begin
                launch_valid <= 1'b0;
            end

            if (retire_start_cpl) begin
                completion_start <= 1'b1;
                completion_task_id <= fifo_task_id_r[fifo_head_r];
                completion_status <= fifo_error_r[fifo_head_r] ? CPL_ERROR : CPL_DONE;
                completion_error_code <= fifo_error_r[fifo_head_r] ?
                                         fifo_error_code_r[fifo_head_r] : 4'd0;
                completion_result <= fifo_result_r[fifo_head_r];
                completion_elements <= fifo_elements_r[fifo_head_r];
            end else begin
                completion_start <= 1'b0;
            end

            if (idle_submit_empty_err) begin
                event_valid <= 1'b1;
                event_error <= 1'b1;
                event_error_code <= ERR_EMPTY;
            end else if (idle_submit_cpl_err) begin
                event_valid <= 1'b1;
                event_error <= 1'b1;
                event_error_code <= completion_protected ? ERR_PROT : ERR_CPL;
            end else if (dequeue_fire) begin
                event_valid <= 1'b1;
                event_error <= (retire_without_cpl && head_needs_completion) ?
                               1'b1 : fifo_error_r[fifo_head_r];
                event_error_code <= (retire_without_cpl && head_needs_completion) ?
                                    ERR_PROT : fifo_error_code_r[fifo_head_r];
                event_result <= fifo_result_r[fifo_head_r];
                event_cycles <= fifo_cycles_r[fifo_head_r];
                event_elements <= fifo_elements_r[fifo_head_r];
            end else begin
                event_valid <= 1'b0;
            end

            if (idle_submit_fetch_fire || idle_active_fetch_fire) begin
                fetch_start <= 1'b1;
                fetch_base <= cmdq_base + (cmdq_head_index << 6);
                fetch_external <= desc_external;
            end else if ((enqueue_err_fire || accept_desc_fire) &&
                         next_fetch_after_enqueue) begin
                fetch_start <= 1'b1;
                fetch_base <= cmdq_base + (cmdq_after_next_index << 6);
                fetch_external <= desc_external;
            end else begin
                fetch_start <= 1'b0;
            end

            if (sync_legacy_state && !busy)
                dependency_events <= legacy_dependency_events;
            else if (dispatch_descriptor || (|event_signal_now)) begin
                dependency_events <=
                    (dependency_events | event_signal_now) &
                    ~(dispatch_descriptor ? desc_clear_mask : 16'd0);
            end

            case ({(enqueue_from_fetch || enqueue_from_decode), dequeue_fire})
                2'b10: fifo_count_r <= fifo_count_r + 1'b1;
                2'b01: fifo_count_r <= (fifo_count_r != FIFO_COUNT_ZERO) ?
                                       (fifo_count_r - 1'b1) : FIFO_COUNT_ZERO;
                default: fifo_count_r <= fifo_count_r;
            endcase

            macro_op <= macro_op_comb;
            descriptor_invalid <= descriptor_invalid_comb;
            desc_engine <= desc_engine_comb;
            case (issue_state_r)
                ISSUE_IDLE: begin
                    if (idle_submit_fetch_fire) begin
                        queue_active_r <= 1'b1;
                        event_on_complete_r <= event_on_complete;
                        issue_state_r <= ISSUE_FETCH;
                    end else if (queue_active_r) begin
                        if (abort || aborting_r) begin
                            if (fifo_count_r == FIFO_COUNT_ZERO && !retire_wait_r)
                                queue_active_r <= 1'b0;
                        end else if (cmdq_size != 0 && cmdq_head_index != cmdq_tail &&
                                     can_enqueue) begin
                            issue_state_r <= ISSUE_FETCH;
                        end else if (fifo_count_r == FIFO_COUNT_ZERO && !retire_wait_r &&
                                     cmdq_head_index == cmdq_tail) begin
                            queue_active_r <= 1'b0;
                        end
                    end
                end

                ISSUE_FETCH: begin
                    if (abort || aborting_r) begin
                        if (fetch_done && can_enqueue) begin
                            issue_state_r <= next_fetch_after_enqueue ?
                                             ISSUE_FETCH : ISSUE_IDLE;
                            if (fifo_count_r == FIFO_COUNT_ZERO && !retire_wait_r)
                                queue_active_r <= 1'b1;
                        end
                    end else if (fetch_done) begin
                        if (fetch_error) begin
                            if (can_enqueue)
                                issue_state_r <= next_fetch_after_enqueue ?
                                                 ISSUE_FETCH : ISSUE_IDLE;
                        end else begin
                            issue_state_r <= ISSUE_DECODE;
                            decode_settle_r <= 2'd3;
                            dependency_wait_cycles_r <= 16'd0;
                        end
                    end
                end

                ISSUE_DECODE: begin
                    if (decode_settle_r != 2'd0) begin
                        // descriptor copy, validator arithmetic and validator result are registered
                        decode_settle_r <= decode_settle_r - 2'd1;
                    end else if (abort || aborting_r) begin
                        if (can_enqueue)
                            issue_state_r <= next_fetch_after_enqueue ?
                                             ISSUE_FETCH : ISSUE_IDLE;
                    end else if (descriptor_invalid) begin
                        if (can_enqueue)
                            issue_state_r <= next_fetch_after_enqueue ?
                                             ISSUE_FETCH : ISSUE_IDLE;
                    end else if (!dependencies_ready) begin
                        if (dependency_wait_cycles_r == 16'hffff) begin
                            if (can_enqueue)
                                issue_state_r <= next_fetch_after_enqueue ?
                                                 ISSUE_FETCH : ISSUE_IDLE;
                        end else begin
                            dependency_wait_cycles_r <= dependency_wait_cycles_r + 16'd1;
                        end
                    end else if (macro_op) begin
                        if (fifo_count_r == FIFO_COUNT_ZERO && !retire_wait_r && !completion_busy) begin
                            queue_active_r <= 1'b0;
                            issue_state_r <= ISSUE_IDLE;
                        end
                    end else if (can_enqueue && desc_engine_ready) begin
                        dependency_wait_cycles_r <= 16'd0;
                        issue_state_r <= next_fetch_after_enqueue ?
                                         ISSUE_FETCH : ISSUE_IDLE;
                    end
                end
                default: issue_state_r <= ISSUE_IDLE;
            endcase
        end
    end
endmodule
