`timescale 1ns / 1ps

// Matrix command controller using a parameterized output-stationary INT8 array.
// The external descriptor and the legacy 4x4 tile-major SPAD layout are
// unchanged. A 16x16 array gathers four 4x4 row/column groups per K-word
// slice, accumulates one 16x16 macro-tile, then writes four results per line.
module ai_tensor_matrix_core #(
    parameter integer ARRAY_SIZE = 16,
    parameter integer MAX_OUTSTANDING_READS = 8,
    parameter [0:0] ENABLE_A_TILE_CACHE = 1'b1,
    parameter [0:0] ENABLE_NEXT_K_PREFETCH = 1'b1,
    parameter [0:0] ENABLE_GEMV_B_TILE_CACHE = 1'b1,
    parameter [0:0] ENABLE_GEMM_B_TILE_CACHE = 1'b1,
    parameter [0:0] ENABLE_ELASTIC_TILE_FORWARDING = 1'b1,
    parameter [0:0] ENABLE_FUSED_PINGPONG_WRITEBACK = 1'b1,
    parameter [0:0] ENABLE_MATRIX_OUTPUT_OVERLAP = 1'b1,
    parameter [0:0] ENABLE_MATRIX_DIRECT_PREFETCH = 1'b1,
    parameter [0:0] ENABLE_GEMV_FILL_MAC_OVERLAP = 1'b1,
    // GEMM K loop: snapshot each K group's A/B words when its lane 0 enters
    // the array so the read buffer frees at MAC start, and issue the next
    // group's prefetch without waiting for the previous one to drain.
    parameter [0:0] ENABLE_GEMM_OPERAND_STAGE = 1'b1
)(
    input  wire        clk,
    input  wire        resetn,
    input  wire        start,
    input  wire        abort,
    input  wire [7:0]  op_mode,
    input  wire [31:0] src0_base,
    input  wire [31:0] src1_base,
    input  wire [31:0] bias_base,
    input  wire [31:0] dst_base,
    input  wire [15:0] m_size,
    input  wire [15:0] n_size,
    input  wire [15:0] k_words,
    input  wire [31:0] instance_count,
    input  wire [31:0] src0_batch_stride,
    input  wire [31:0] src1_batch_stride,
    input  wire [31:0] dst_batch_stride,
    input  wire        transpose_a,
    input  wire        transpose_b,
    input  wire        bias_enable,
    input  wire [4:0]  scale_shift,
    input  wire [1:0]  activation,
    // GEMM accumulate epilogue (descriptor flags[7] on 0x30/0x31):
    // C[i][j] = sat32(C_old[i][j] + post_process(A*B + bias)).
    input  wire        accumulate,
    input  wire [31:0] aux0,
    input  wire [31:0] watchdog_limit,

    input  wire [31:0] bank0_data,
    input  wire [31:0] bank1_data,
    input  wire [31:0] bank2_data,
    input  wire [31:0] bank3_data,
    input  wire [3:0]  bank_parity_error,
    output reg         banked_read_valid,
    output reg  [31:0] banked_addr,
    input  wire        banked_ready,
    input  wire        banked_rsp_valid,
    input  wire        banked_protection_error,

    output reg         spad_valid,
    output reg         spad_write,
    output reg  [31:0] spad_addr,
    output reg  [31:0] spad_wdata,
    input  wire        spad_ready,
    input  wire        spad_rsp_valid,
    input  wire [31:0] spad_rdata,
    input  wire        spad_parity_error,
    input  wire        spad_protection_error,
    output reg         line_valid,
    output wire        line_write,
    output reg  [31:0] line_addr,
    output reg  [127:0] line_wdata,
    output wire [15:0] line_wstrb,
    input  wire        line_ready,
    input  wire        line_protection_error,

    output reg         busy,
    output reg         done,
    output reg         error,
    output reg  [3:0]  error_code,
    output reg  [31:0] result,
    output reg  [31:0] cycle_count,
    output reg  [31:0] element_count,
    output wire        perf_mac_active,
    output wire        perf_banked_wait
);
    localparam integer ARRAY_GROUPS = ARRAY_SIZE / 4;
    // Keep one A macro-tile's K groups for reuse across adjacent N tiles.
    // Larger K commands remain legal and bypass this bounded local cache.
    localparam integer A_TILE_CACHE_K_WORDS = 16;
    localparam integer TILE_INDEX_WIDTH =
        (ARRAY_SIZE <= 2) ? 1 : $clog2(ARRAY_SIZE);
    localparam integer ARRAY_INDEX_WIDTH =
        (ARRAY_SIZE * ARRAY_SIZE <= 2) ? 1 : $clog2(ARRAY_SIZE * ARRAY_SIZE);

    localparam [7:0] OP_TENSOR_GEMM       = 8'h30;
    localparam [7:0] OP_TENSOR_BATCH_GEMM = 8'h31;
    localparam [7:0] OP_TENSOR_GEMV_KFOLD = 8'h52;
    localparam [7:0] OP_TENSOR_GEMM_REQUANT_TILE_A = 8'h53;

    localparam [3:0] ERR_CONFIG     = 4'd1;
    localparam [3:0] ERR_OP         = 4'd2;
    localparam [3:0] ERR_ABORT      = 4'd3;
    localparam [3:0] ERR_WATCHDOG   = 4'd4;
    localparam [3:0] ERR_PARITY     = 4'd5;
    localparam [3:0] ERR_PROTECTION = 4'd6;

    localparam [3:0] ST_IDLE      = 4'd0;
    localparam [3:0] ST_A_REQ     = 4'd1;
    localparam [3:0] ST_A_WAIT    = 4'd2;
    localparam [3:0] ST_B_REQ     = 4'd3;
    localparam [3:0] ST_B_WAIT    = 4'd4;
    localparam [3:0] ST_BIAS_REQ  = 4'd5;
    localparam [3:0] ST_BIAS_WAIT = 4'd6;
    localparam [3:0] ST_PREP_MAC  = 4'd7;
    localparam [3:0] ST_MAC       = 4'd8;
    localparam [3:0] ST_WRITE     = 4'd9;
    localparam [3:0] ST_NEXT      = 4'd10;
    localparam [3:0] ST_DONE      = 4'd11;
    localparam [3:0] ST_ERROR     = 4'd12;
    localparam [3:0] ST_ERROR_DRAIN = 4'd13;
    localparam [3:0] ST_PREFETCH_WAIT = 4'd14;
    localparam [3:0] ST_GEMV_B_FILL = 4'd15;
    localparam [2:0] PF_IDLE      = 3'd0;
    localparam [2:0] PF_A_REQ     = 3'd1;
    localparam [2:0] PF_A_DRAIN   = 3'd2;
    localparam [2:0] PF_B_REQ     = 3'd3;
    localparam [2:0] PF_B_DRAIN   = 3'd4;
    localparam integer READ_FIFO_PTR_WIDTH =
        (MAX_OUTSTANDING_READS <= 2) ? 1 : $clog2(MAX_OUTSTANDING_READS);
    localparam integer READ_FIFO_COUNT_WIDTH = READ_FIFO_PTR_WIDTH + 1;
    localparam [READ_FIFO_PTR_WIDTH-1:0] READ_FIFO_LAST =
        MAX_OUTSTANDING_READS - 1;

    reg [3:0] state_r;
    wire st_mac_live;
    reg        acc_mode_r;
    reg [1:0]  acc_phase_r;
    reg [127:0] acc_old_r;
    wire acc_line_ready_to_write = !acc_mode_r || (acc_phase_r == 2'd2);
    // Passive per-command profile used by VCS regressions. Indexes follow the
    // ST_* encoding below; the aggregate stalls split request arbitration,
    // response latency, and output writeback backpressure without changing
    // the command interface or FSM decisions.
    reg [31:0] perf_state_cycles [0:15];
    reg [31:0] perf_arbiter_stall_cycles;
    reg [31:0] perf_response_wait_cycles;
    reg [31:0] perf_writeback_wait_cycles;
    reg [31:0] perf_prefetch_a_req_cycles;
    reg [31:0] perf_prefetch_a_drain_cycles;
    reg [31:0] perf_prefetch_b_req_cycles;
    reg [31:0] perf_prefetch_b_drain_cycles;
    reg [31:0] perf_prefetch_overlap_cycles;
    reg [31:0] perf_prefetch_wait_cycles;
    reg [31:0] perf_prefetch_completed;
    reg [31:0] perf_a_tile_cache_hits;
    reg [31:0] perf_gemv_b_cache_hits;
    reg [31:0] perf_gemv_b_cache_reads_saved;
    reg [31:0] perf_gemm_b_cache_hits;
    reg [31:0] perf_gemm_b_cache_reads_saved;
    reg [2:0] prefetch_state_r;
    reg [2:0] prefetch_group_r;
    reg [15:0] prefetch_k_group_r;
    reg prefetch_buffer_r;
    reg [1:0] prefetch_valid_r;
    reg compute_buffer_r;
    reg prefetch_kick;
    reg [15:0] prefetch_kick_k_group;
    reg prefetch_kick_buffer;
    reg prefetch_consume;
    reg prefetch_consume_buffer;
    reg [READ_FIFO_COUNT_WIDTH-1:0] read_outstanding_count;
    reg [READ_FIFO_PTR_WIDTH-1:0] read_fifo_wr_ptr, read_fifo_rd_ptr;
    // {operand B, 4x4 group, K group, N-tile, full bank-word address}. The fixed-latency
    // response path has no ID, so accepted request ownership is retained here.
    reg [70:0] read_response_meta_fifo [0:MAX_OUTSTANDING_READS-1];
    reg [31:0] read_response_offset_fifo [0:MAX_OUTSTANDING_READS-1];
    reg [19:0] read_response_offset_tag_fifo [0:MAX_OUTSTANDING_READS-1];
    reg [READ_FIFO_COUNT_WIDTH-1:0] perf_outstanding_highwater;
    reg [31:0] perf_fifo_full_cycles;
    reg [15:0] m_r, n_r, k_words_r;
    reg [31:0] instance_count_r, instance_r;
    reg [15:0] row_tile_r, col_tile_r, k_group_r;
    reg [1:0] lane_r;
    // The MAC array registers its products (PRODUCT_PIPELINE=1), so the last
    // MAC of a tile is accumulated one cycle later. Before ST_WRITE/ST_NEXT
    // read or clear the accumulators, ST_MAC spends one drain cycle in which
    // it behaves as if it were not in ST_MAC (st_mac_live=0).
    reg mac_drain_r;
    reg [3:0] mac_drain_target_r;
    reg [2:0] read_group_r;
    reg [TILE_INDEX_WIDTH-1:0] write_row_r, write_col_r;
    reg [1:0] write_lane_r;
    reg [TILE_INDEX_WIDTH:0] bias_index_r;
    reg transpose_a_r, transpose_b_r, bias_enable_r, bias_loaded_r;
    reg [4:0] scale_shift_r;
    reg [1:0] activation_r;
    reg [4:0] requant_shift_r;
    reg fused_output_r;
    reg fused_linearized_output_r;
    reg [1:0] fused_linearized_line_index_r;
    reg gemv_kfold_r;
    reg gemv_b_bulk_fill_r;
    reg gemv_b_panel_cached_r;
    reg gemv_b_fill_next_panel_r;
    reg gemv_b_stream_enable_r;
    reg gemv_next_panel_kick_pending_r;
    reg gemv_panel_advance_pending_r;
    // A word-port bias read was accepted and its response (data or error)
    // has not returned yet; error completion must wait for it.
    reg bias_word_rd_pending_r;
    reg [A_TILE_CACHE_K_WORDS-1:0] gemv_a_stream_valid_r;
    reg [15:0] gemv_k_elements_r;
    reg [31:0] watchdog_limit_r;

    reg [31:0] a_batch_base_r, b_batch_base_r, dst_batch_base_r;
    reg [31:0] bias_batch_base_r;
    reg [31:0] a_tile_base_r, b_tile_base_r;
    reg [31:0] dst_row_tile_base_r, dst_tile_base_r, dst_row_addr_r;
    reg [31:0] bias_tile_base_r;
    reg [31:0] src0_batch_stride_r, src1_batch_stride_r, dst_batch_stride_r;
    reg [31:0] dst_row_stride_r;
    // One completed 16x16 output tile can drain to SPAD while the live MAC
    // array starts the next tile. Values are post-processed into INT32 at the
    // ownership transfer, so the decoupling buffer is exactly 1 KiB.
    reg matrix_overlap_enabled_r;
    reg matrix_overlap_capture_pending_r;
    reg matrix_overlap_wb_active_r;
    reg signed [63:0] matrix_overlap_accumulator_r [0:255];
    reg [4:0] matrix_overlap_shift_r;
    reg [1:0] matrix_overlap_activation_r;
    reg [31:0] matrix_overlap_dst_base_r;
    reg [31:0] matrix_overlap_row_stride_r;
    reg [3:0] matrix_overlap_write_row_r;
    reg [3:0] matrix_overlap_write_col_r;
    reg [31:0] perf_matrix_overlap_cycles;
    wire prefetch_direct_kick;
    reg [127:0] fused_line_buffer_r;
    reg fused_commit_pending_r;
    wire [31:0] fused_word_current;
    // Two ordered output lines. The original register is bank zero; packing
    // never changes a full bank, even while its protected write is stalled.
    reg [127:0] fused_line_buffer1_r;
    reg [31:0] fused_line_addr0_r, fused_line_addr1_r;
    reg [1:0] fused_line_full_r;
    reg fused_pack_bank_r, fused_commit_bank_r, fused_pack_done_r;

    // Optional 16x16 INT8 producer/consumer tile cache. Two physical banks
    // allow a consumer to read the previous tile while a fused command fills
    // the other bank. Only a complete, explicitly tagged tile becomes valid.
    reg [127:0] tile_forward_lines_r [0:1][0:15];
    reg tile_forward_valid_r;
    reg tile_forward_bank_r;
    reg [31:0] tile_forward_tag_base_r;
    reg tile_forward_capture_active_r;
    reg tile_forward_consume_active_r;
    reg tile_forward_read_bank_r;
    reg tile_forward_write_bank_r;
    reg [15:0] tile_forward_capture_mask_r;
    reg [31:0] perf_tile_forward_hits;
    reg [31:0] perf_tile_forward_reads_saved;

    reg [31:0] a_tile_words_r [0:1][0:ARRAY_SIZE-1];
    reg [31:0] b_tile_words_r [0:1][0:ARRAY_SIZE-1];
    // GEMM operand staging (ENABLE_GEMM_OPERAND_STAGE).
    reg [31:0] a_stage_words_r [0:ARRAY_SIZE-1];
    reg [31:0] b_stage_words_r [0:ARRAY_SIZE-1];
    reg [1:0]  stage_hold_r;        // buffer holds a K group not yet snapshotted
    reg [15:0] stage_next_k_r;      // next K group to prefetch (0: none kicked yet)
    reg [1:0]  stage_drain_pend_r;  // buffer issued, waiting for its responses
    reg [READ_FIFO_COUNT_WIDTH-1:0] stage_buf_pend_r [0:1];
    reg [31:0] a_tile_cache_words_r [0:A_TILE_CACHE_K_WORDS-1][0:ARRAY_SIZE-1];
    // Four 1 KiB B macro-tiles retain the four N panels of a 64-column
    // command while the existing A cache retains the active M panel.
    reg [31:0] gemm_b_tile_cache_words_r
        [0:3][0:A_TILE_CACHE_K_WORDS-1][0:ARRAY_SIZE-1];
    reg [A_TILE_CACHE_K_WORDS-1:0] gemm_b_tile_cache_valid_r [0:3];
    reg [ARRAY_GROUPS-1:0] gemm_b_cache_group_seen_r
        [0:3][0:A_TILE_CACHE_K_WORDS-1];
    reg [15:0] gemm_b_tile_cache_tag_r [0:3];
    reg [ARRAY_GROUPS-1:0] a_cache_group_seen_r [0:A_TILE_CACHE_K_WORDS-1];
    reg [A_TILE_CACHE_K_WORDS-1:0] a_cache_valid_r;
    reg [31:0] a_cache_base_r;
    reg [ARRAY_GROUPS-1:0] gemv_b_cache_group_seen_r
        [0:A_TILE_CACHE_K_WORDS-1];
    // GEMV reuses the existing 1 KiB A-cache data array as a command-local
    // B-fold cache. GEMM and GEMV are mutually exclusive Matrix commands.
    reg [A_TILE_CACHE_K_WORDS-1:0] gemv_b_cache_valid_r;
    reg signed [31:0] bias_words_r [0:ARRAY_SIZE-1];

    wire [ARRAY_SIZE*ARRAY_SIZE*64-1:0] array_accumulator_vector;
    reg [ARRAY_SIZE*8-1:0] array_load_a, array_load_b;
    reg [ARRAY_SIZE*ARRAY_SIZE*8-1:0] array_load_b_matrix;
    reg [1:0] array_load_lane;
    wire array_buffer_write_valid;
    wire array_buffer_write_bank;
    wire array_mac_enable;
    wire array_clear_accumulators;

    integer vector_i;
    integer reset_i;
    integer perf_i;
    integer cache_i;
    integer cache_slot_i;
    integer matrix_col_i;

    // The tile's valid row and column counts are registered (400 MHz): the
    // controller updates them at every write of m_r, n_r, row_tile_r,
    // col_tile_r or gemv_kfold_r with the arithmetic of tile_valid_rows/cols below, so the
    // SPAD request path starts at a register rather than at m_r.
    reg  [31:0] valid_rows_r;
    reg  [31:0] valid_cols_r;
    wire [31:0] valid_rows = valid_rows_r;
    wire [31:0] valid_cols = valid_cols_r;
    function [31:0] tile_valid_rows;
        input [15:0] m;
        input [15:0] row_tile;
        input        kfold;
        reg   [31:0] span;
        reg   [31:0] remaining;
        begin
            span = kfold ? 32'd4 : ARRAY_SIZE;
            remaining = {16'd0,m} - (kfold ? ({16'd0,row_tile} * 32'd4) :
                                             ({16'd0,row_tile} * ARRAY_SIZE));
            tile_valid_rows = remaining > span ? span : remaining;
        end
    endfunction
    function [31:0] tile_valid_cols;
        input [15:0] n;
        input [15:0] col_tile;
        reg   [31:0] remaining;
        begin
            remaining = {16'd0,n} - ({16'd0,col_tile} * ARRAY_SIZE);
            tile_valid_cols = remaining > ARRAY_SIZE ? ARRAY_SIZE : remaining;
        end
    endfunction
`ifdef NMA_MATRIX_GEOMETRY_CHECK
    always @(posedge clk)
        if (resetn &&
            ((valid_rows_r != tile_valid_rows(m_r, row_tile_r, gemv_kfold_r)) ||
             (valid_cols_r != tile_valid_cols(n_r, col_tile_r))))
            $display("NMA_GEOMETRY_MISMATCH t=%0t state=%0d", $time, state_r);
`endif
    wire [31:0] a_group_count = gemv_kfold_r ? valid_rows : (valid_rows >> 2);
    wire [31:0] gemv_k_remaining = {16'd0,gemv_k_elements_r} -
                                    ({16'd0,k_group_r} << 2);
    wire [31:0] gemv_k_valid_lanes = gemv_k_remaining > 32'd4 ?
                                      32'd4 : gemv_k_remaining;
    wire [31:0] gemv_b_k_remaining = {16'd0,gemv_k_elements_r} -
                                      ({16'd0,k_group_r} << 2);
    wire [31:0] gemv_b_k_valid_lanes = gemv_b_k_remaining > 32'd4 ?
                                        32'd4 : gemv_b_k_remaining;
    wire [31:0] gemv_b_prefetch_remaining = {16'd0,gemv_k_elements_r} -
        ({16'd0,prefetch_kick_k_group} << 2);
    wire [31:0] gemv_b_prefetch_valid_lanes =
        gemv_b_prefetch_remaining > 32'd4 ? 32'd4 :
                                             gemv_b_prefetch_remaining;
    wire [31:0] b_group_count = gemv_kfold_r ? gemv_k_valid_lanes :
                                                       (valid_cols >> 2);
    wire [3:0] gemv_next_k_group_index = k_group_r[3:0] + 1'b1;
    wire gemv_bulk_stream_first_ready = gemv_b_stream_enable_r &&
        (ENABLE_GEMV_FILL_MAC_OVERLAP ?
         (gemv_b_cache_valid_r[0] && gemv_a_stream_valid_r[0]) :
         (((gemv_b_cache_valid_r &
            ({A_TILE_CACHE_K_WORDS{1'b1}} >> (A_TILE_CACHE_K_WORDS - k_words_r))) ==
           ({A_TILE_CACHE_K_WORDS{1'b1}} >> (A_TILE_CACHE_K_WORDS - k_words_r))) &&
          ((gemv_a_stream_valid_r &
            ({A_TILE_CACHE_K_WORDS{1'b1}} >> (A_TILE_CACHE_K_WORDS - k_words_r))) ==
           ({A_TILE_CACHE_K_WORDS{1'b1}} >> (A_TILE_CACHE_K_WORDS - k_words_r)))));
    wire gemv_bulk_stream_next_ready = gemv_b_stream_enable_r &&
        gemv_b_cache_valid_r[gemv_next_k_group_index] &&
        gemv_a_stream_valid_r[gemv_next_k_group_index];
    wire [31:0] gemv_a_row_stride =
        ({16'd0,gemv_k_elements_r} + 32'd15) & 32'hffff_fff0;
    wire [31:0] gemv_b_row_stride =
        ({16'd0,n_r} + 32'd15) & 32'hffff_fff0;
    wire [31:0] gemv_col_tile_offset =
        {16'd0,col_tile_r} * ARRAY_SIZE;
    wire [31:0] gemv_prefetch_col_tile_offset =
        ({16'd0,col_tile_r} + {31'd0,gemv_b_fill_next_panel_r}) *
        ARRAY_SIZE;
    wire [31:0] prefetch_gemv_k_remaining =
        {16'd0,gemv_k_elements_r} -
        ({16'd0,(prefetch_direct_kick ? prefetch_kick_k_group :
                                       prefetch_k_group_r)} << 2);
    wire [31:0] prefetch_gemv_k_valid_lanes =
        prefetch_gemv_k_remaining > 32'd4 ? 32'd4 :
                                                   prefetch_gemv_k_remaining;
    wire [31:0] prefetch_b_group_count = gemv_kfold_r ?
        prefetch_gemv_k_valid_lanes : b_group_count;
    wire [31:0] m_tile_count = gemv_kfold_r ?
        (({16'd0,m_r} + 32'd3) / 32'd4) :
        (({16'd0,m_r} + ARRAY_SIZE - 1) / ARRAY_SIZE);
    wire [31:0] n_tile_count =
        ({16'd0,n_r} + ARRAY_SIZE - 1) / ARRAY_SIZE;

    // Destination advance per row tile: stride times a constant row count.
    wire [31:0] dst_row_tile_step =
        fused_linearized_output_r ? (dst_row_stride_r * ARRAY_SIZE) :
        fused_output_r ? (dst_row_stride_r * (ARRAY_SIZE/4)) :
        gemv_kfold_r ? (dst_row_stride_r * 32'd4) :
                       (dst_row_stride_r * ARRAY_SIZE);
    wire [31:0] matrix_tile_span_bytes =
        {16'd0,k_words_r} * ARRAY_GROUPS * 32'd16;
    wire [31:0] banked_word_offset =
        (({29'd0,read_group_r} * {16'd0,k_words_r}) +
          {16'd0,k_group_r}) << 4;
    wire [31:0] legacy_a_read_addr = a_tile_base_r + banked_word_offset;
    wire [31:0] legacy_b_read_addr = b_tile_base_r + banked_word_offset;
    // The first product K-fold descriptor uses dense row-major operands. Each
    // A request reads one 16-byte segment of an output row; each B request
    // reads one 16-byte row segment of output columns.
    wire [31:0] gemv_a_read_addr =
        (a_tile_base_r + ({29'd0,read_group_r} * gemv_a_row_stride) +
         ({16'd0,k_group_r} << 2)) & 32'hffff_fff0;
    wire [31:0] gemv_b_read_addr = b_tile_base_r +
        ((({16'd0,k_group_r} << 2) + {29'd0,read_group_r}) *
         gemv_b_row_stride) + gemv_col_tile_offset;
    wire [31:0] a_read_addr = gemv_kfold_r ? gemv_a_read_addr :
                                                    legacy_a_read_addr;
    wire [31:0] b_read_addr = gemv_kfold_r ? gemv_b_read_addr :
                                                    legacy_b_read_addr;
    wire prefetch_active;
    wire prefetch_issue_active;
    wire tile_forward_a_copy = (state_r == ST_A_REQ) &&
                               tile_forward_consume_active_r;
    wire prefetch_is_b_req = (prefetch_state_r == PF_B_REQ);
    wire prefetch_request_pending;
    wire prefetch_direct_is_b;
    wire prefetch_request_is_b = prefetch_direct_kick ?
        prefetch_direct_is_b : prefetch_is_b_req;
    wire [15:0] prefetch_address_k_group = prefetch_direct_kick ?
        prefetch_kick_k_group : prefetch_k_group_r;
    wire [31:0] prefetch_word_offset =
        (({29'd0,(prefetch_direct_kick ? 3'd0 : prefetch_group_r)} *
          {16'd0,k_words_r}) + {16'd0,prefetch_address_k_group}) << 4;
    wire [31:0] prefetch_a_addr = a_tile_base_r + prefetch_word_offset;
    wire [31:0] prefetch_b_addr = b_tile_base_r + prefetch_word_offset;
    wire [31:0] prefetch_gemv_a_addr =
        (a_tile_base_r + ({29'd0,(prefetch_direct_kick ? 3'd0 :
                                   prefetch_group_r)} * gemv_a_row_stride) +
         ({16'd0,prefetch_address_k_group} << 2)) & 32'hffff_fff0;
    wire [31:0] prefetch_gemv_b_addr = b_tile_base_r +
        ((({16'd0,prefetch_address_k_group} << 2) +
          {29'd0,(prefetch_direct_kick ? 3'd0 : prefetch_group_r)}) *
         gemv_b_row_stride) +
        gemv_prefetch_col_tile_offset;
    wire [31:0] prefetch_read_addr = gemv_kfold_r ?
        (prefetch_request_is_b ? prefetch_gemv_b_addr : prefetch_gemv_a_addr) :
        (prefetch_request_is_b ? prefetch_b_addr : prefetch_a_addr);
    wire banked_request_is_prefetch = prefetch_issue_active;
    wire banked_request_is_b = prefetch_direct_kick ? prefetch_direct_is_b :
                               prefetch_active ? prefetch_is_b_req :
                               (state_r == ST_B_REQ);
    wire [2:0] banked_request_group = prefetch_direct_kick ? 3'd0 :
                                      prefetch_active ? prefetch_group_r :
                                      read_group_r;
    wire [15:0] banked_request_k_group = prefetch_direct_kick ?
                                         prefetch_kick_k_group :
                                         prefetch_active ? prefetch_k_group_r :
                                         k_group_r;
    wire banked_request_buffer = prefetch_direct_kick ? prefetch_kick_buffer :
                                 prefetch_active ? prefetch_buffer_r : 1'b0;
    wire gemv_a_line_reuse = gemv_kfold_r && (k_group_r[1:0] != 2'b00);
    // Product GEMV has a single instance. Cache eligibility uses the same
    // command-level 33-bit overlap check as initial bulk-fill selection.
    // Capture the invariant predicate before the prefetch control path.
    reg gemv_b_dst_overlap_r;
    reg gemv_b_single_panel_r;
    wire [31:0] gemv_b_request_stride =
        ({16'd0,n_size} + 32'd15) & 32'hffff_fff0;
    wire [32:0] gemv_b_request_end = {1'b0,src1_base} +
        ({16'd0,k_words} * gemv_b_request_stride);
    wire [32:0] gemv_dst_request_end = {1'b0,dst_base} +
        ({16'd0,m_size} * {16'd0,n_size} * 32'd4);
    wire gemv_b_request_dst_overlap =
        ({1'b0,src1_base} < gemv_dst_request_end) &&
        ({1'b0,dst_base} < gemv_b_request_end);
    wire gemv_b_bulk_fill_request =
        ENABLE_GEMV_B_TILE_CACHE &&
        (op_mode == OP_TENSOR_GEMV_KFOLD) && (m_size == 16'd1) &&
        (n_size > 16'd16) && !bias_enable &&
        ((({16'd0,k_words} + 32'd3) >> 2) <= A_TILE_CACHE_K_WORDS) &&
        !gemv_b_request_dst_overlap;
    // The M>4 mode keeps one B panel across row tiles. Its entries carry no
    // column-tile tag and are not invalidated when the column tile advances,
    // so it is valid only with a single panel (N<=16); wide N with M>4 reads
    // B per tile. (The M=1 bulk-fill/panel modes invalidate per panel.)
    wire gemv_b_cache_allowed = ENABLE_GEMV_B_TILE_CACHE && gemv_kfold_r &&
                                (gemv_b_single_panel_r || gemv_b_bulk_fill_r ||
                                 gemv_b_panel_cached_r) &&
                                !gemv_b_dst_overlap_r;
    wire gemv_b_cache_hit = gemv_b_cache_allowed &&
                            (k_group_r < A_TILE_CACHE_K_WORDS) &&
                            gemv_b_cache_valid_r[k_group_r[3:0]];
    wire gemv_b_prefetch_hit = gemv_b_cache_allowed &&
                               (prefetch_kick_k_group < A_TILE_CACHE_K_WORDS) &&
                               gemv_b_cache_valid_r[prefetch_kick_k_group[3:0]];
    wire a_cache_tag_match = ENABLE_A_TILE_CACHE && !gemv_kfold_r &&
                             (k_words_r <= A_TILE_CACHE_K_WORDS) &&
                             (a_cache_base_r == a_tile_base_r);
    wire a_cache_initial_hit = a_cache_tag_match &&
                               a_cache_valid_r[k_group_r[3:0]];
    wire a_cache_prefetch_hit = ENABLE_A_TILE_CACHE &&
        (k_words_r <= A_TILE_CACHE_K_WORDS) &&
        (a_cache_base_r == a_tile_base_r) &&
        (prefetch_kick_k_group < A_TILE_CACHE_K_WORDS) &&
        a_cache_valid_r[prefetch_kick_k_group[3:0]];
    wire gemm_b_cache_enabled = ENABLE_GEMM_B_TILE_CACHE &&
        !gemv_kfold_r && !transpose_b_r && (m_tile_count > 1) &&
        (n_tile_count > 1) && (n_tile_count <= 4) &&
        (k_words_r <= A_TILE_CACHE_K_WORDS);
    wire gemm_b_cache_hit = gemm_b_cache_enabled &&
        (col_tile_r < 16'd4) &&
        (gemm_b_tile_cache_tag_r[col_tile_r[1:0]] == col_tile_r) &&
        (k_group_r < A_TILE_CACHE_K_WORDS) &&
        gemm_b_tile_cache_valid_r[col_tile_r[1:0]][k_group_r[3:0]];
    wire gemm_b_cache_prefetch_hit = gemm_b_cache_enabled &&
        (col_tile_r < 16'd4) &&
        (gemm_b_tile_cache_tag_r[col_tile_r[1:0]] == col_tile_r) &&
        (prefetch_kick_k_group < A_TILE_CACHE_K_WORDS) &&
        gemm_b_tile_cache_valid_r[col_tile_r[1:0]]
            [prefetch_kick_k_group[3:0]];
    wire gemm_b_cache_initial_copy = (state_r == ST_B_REQ) &&
        (read_group_r == 0) && gemm_b_cache_hit;
    wire gemm_b_cache_prefetch_copy = prefetch_kick &&
        (prefetch_state_r == PF_IDLE) && gemm_b_cache_prefetch_hit;
    assign prefetch_direct_is_b = gemv_kfold_r &&
                                  (prefetch_kick_k_group[1:0] != 2'b00);
    assign prefetch_direct_kick = ENABLE_MATRIX_DIRECT_PREFETCH &&
        prefetch_kick &&
        (prefetch_state_r == PF_IDLE) && !tile_forward_consume_active_r &&
        ((!gemv_kfold_r && !a_cache_prefetch_hit) ||
         (gemv_kfold_r && !gemv_b_bulk_fill_r &&
          !gemv_b_prefetch_hit));
    assign prefetch_active = (prefetch_state_r != PF_IDLE);
    assign prefetch_issue_active = prefetch_active || prefetch_direct_kick;
    assign prefetch_request_pending = prefetch_direct_kick ||
        ((prefetch_state_r == PF_A_REQ) &&
         ({29'd0,prefetch_group_r} < a_group_count)) ||
        ((prefetch_state_r == PF_B_REQ) &&
         ({29'd0,prefetch_group_r} < prefetch_b_group_count));
    wire a_cache_initial_copy = (state_r == ST_A_REQ) &&
                                (read_group_r == 0) && a_cache_initial_hit;
    wire a_cache_prefetch_copy = prefetch_kick &&
                                 (prefetch_state_r == PF_IDLE) &&
                                 a_cache_prefetch_hit;
    wire gemv_a_prefetch_reuse = gemv_kfold_r &&
                                  (prefetch_kick_k_group[1:0] != 2'b00);
    wire gemv_a_prefetch_copy = prefetch_kick &&
                                (prefetch_state_r == PF_IDLE) &&
                                gemv_a_prefetch_reuse;
    wire bank_response_has_parity_error = |bank_parity_error;
    wire banked_read_accept = banked_read_valid && banked_ready;
    wire read_request_pending = prefetch_issue_active ? prefetch_request_pending :
        (((state_r == ST_A_REQ) && !a_cache_initial_copy &&
          !tile_forward_a_copy &&
          !gemv_a_line_reuse &&
          ({29'd0,read_group_r} < a_group_count)) ||
         ((state_r == ST_B_REQ) && !gemm_b_cache_initial_copy &&
          ({29'd0,read_group_r} < b_group_count)));
    wire banked_response_accept = banked_rsp_valid &&
                                  (read_outstanding_count != 0);
    wire banked_response_fault = banked_response_accept &&
                                 bank_response_has_parity_error;
    wire banked_request_fault = banked_read_accept &&
                                banked_protection_error;
    wire read_fifo_push = banked_read_accept;
    wire read_fifo_pop = banked_response_accept;
    wire [READ_FIFO_COUNT_WIDTH-1:0] read_outstanding_next =
        read_outstanding_count +
        (read_fifo_push && !read_fifo_pop) -
        (read_fifo_pop && !read_fifo_push);
    wire prefetch_complete;
    wire [READ_FIFO_PTR_WIDTH-1:0] read_fifo_wr_next =
        (read_fifo_wr_ptr == READ_FIFO_LAST) ?
        {READ_FIFO_PTR_WIDTH{1'b0}} : read_fifo_wr_ptr + 1'b1;
    wire [READ_FIFO_PTR_WIDTH-1:0] read_fifo_rd_next =
        (read_fifo_rd_ptr == READ_FIFO_LAST) ?
        {READ_FIFO_PTR_WIDTH{1'b0}} : read_fifo_rd_ptr + 1'b1;
    wire [70:0] response_meta = read_response_meta_fifo[read_fifo_rd_ptr];
    // Bit 70 tags a bias line read (bias words 4g..4g+3 of the column tile,
    // g = response_group). Bit 69 tags an accumulate-epilogue read of the old
    // C line. Both bypass the A/B operand buffers and the context check.
    wire response_bias = response_meta[70];
    wire response_acc = response_meta[69];
    wire response_buffer = response_meta[68];
    wire response_operand_b = response_meta[67];
    wire [2:0] response_group = response_meta[66:64];
    wire [15:0] response_k_group = response_meta[63:48];
    wire [15:0] response_col_tile = response_meta[47:32];
    wire [31:0] response_request_addr = response_meta[31:0];
    wire [31:0] gemv_response_k_remaining =
        {16'd0,gemv_k_elements_r} - ({16'd0,response_k_group} << 2);
    wire [31:0] gemv_response_k_valid_lanes =
        gemv_response_k_remaining > 32'd4 ? 32'd4 :
                                             gemv_response_k_remaining;
    wire [ARRAY_GROUPS-1:0] gemv_response_b_group_mask =
        {ARRAY_GROUPS{1'b1}} >> (ARRAY_GROUPS - gemv_response_k_valid_lanes);
    wire [ARRAY_GROUPS-1:0] a_cache_response_group_mask =
        {{(ARRAY_GROUPS-1){1'b0}},1'b1} << response_group;
    wire [ARRAY_GROUPS-1:0] a_cache_required_group_mask =
        {ARRAY_GROUPS{1'b1}} >> (ARRAY_GROUPS - a_group_count);
    wire [ARRAY_GROUPS-1:0] gemm_b_cache_required_group_mask =
        {ARRAY_GROUPS{1'b1}} >> (ARRAY_GROUPS - b_group_count);
    // Compute the independent address-check offset when accepting the
    // request. Command dimensions/strides are immutable until all accepted
    // reads drain. Keep current tile bases and panel offset in the response
    // check, so a response against stale context is still rejected.
    wire [31:0] request_check_group_offset =
        (({29'd0,banked_request_group} * {16'd0,k_words_r}) +
         {16'd0,banked_request_k_group}) << 4;
    wire [31:0] request_check_gemv_a_offset =
        ({29'd0,banked_request_group} * gemv_a_row_stride) +
        ({16'd0,banked_request_k_group} << 2);
    wire [18:0] request_check_gemv_b_row =
        {1'b0,banked_request_k_group,2'b00} + {16'd0,banked_request_group};
    (* use_dsp = "yes" *) wire [27:0] request_check_gemv_b_words;
    assign request_check_gemv_b_words =
        request_check_gemv_b_row * gemv_b_row_stride[16:4];
    wire [31:0] request_check_offset = gemv_kfold_r ?
        (banked_request_is_b ? {request_check_gemv_b_words,4'b0} :
                              request_check_gemv_a_offset) :
        request_check_group_offset;
    wire [31:0] response_check_offset =
        read_response_offset_fifo[read_fifo_rd_ptr];
    wire response_check_tag_mismatch =
        read_response_offset_tag_fifo[read_fifo_rd_ptr] !=
        {response_operand_b,response_group,response_k_group};
    wire [31:0] gemv_response_a_addr =
        (a_tile_base_r + response_check_offset) & 32'hffff_fff0;
    (* use_dsp = "no" *) wire [31:0] gemv_response_b_addr;
    assign gemv_response_b_addr = b_tile_base_r +
        response_check_offset + gemv_prefetch_col_tile_offset;
    wire [31:0] response_expected_addr = gemv_kfold_r ?
        (response_operand_b ? gemv_response_b_addr : gemv_response_a_addr) :
        (response_operand_b ? (b_tile_base_r + response_check_offset) :
                              (a_tile_base_r + response_check_offset));
    wire banked_response_context_fault = banked_response_accept &&
        !response_acc && !response_bias && (state_r != ST_ERROR_DRAIN) &&
        (response_check_tag_mismatch || (response_k_group >= k_words_r) ||
         (response_request_addr != response_expected_addr));
    wire [31:0] bias_read_addr =
        bias_tile_base_r + ({{(32-TILE_INDEX_WIDTH-1){1'b0}},bias_index_r} << 2);

    wire [31:0] line_byte_offset =
        {{(32-TILE_INDEX_WIDTH){1'b0}},write_col_r} << 2;
    wire [31:0] scalar_word_index =
        {{(32-TILE_INDEX_WIDTH){1'b0}},write_col_r} + {30'd0,write_lane_r};
    wire [31:0] write_row_addr = dst_row_addr_r + line_byte_offset;
    wire fused_linearized_full_row = fused_linearized_output_r &&
                                     (n_r == 16'd16);
    wire [31:0] fused_linearized_line_addr =
        dst_row_addr_r + ({28'd0,(fused_linearized_full_row ?
                                    write_lane_r :
                                    fused_linearized_line_index_r)} << 4);
    wire [127:0] fused_linearized_line_data = fused_linearized_full_row ?
        fused_line_buffer_r :
        {96'd0,fused_line_buffer_r[
            fused_linearized_line_index_r*32 +: 32]};
    wire gemv_line_has_four_valid_columns = !gemv_kfold_r ||
        (({28'd0,write_col_r} + 32'd4) <= valid_cols);
    wire line_store_eligible = fused_linearized_full_row ||
                               ((write_row_addr[3:0] == 4'd0) &&
                                gemv_line_has_four_valid_columns);
    wire scalar_output_valid = !gemv_kfold_r ||
        (({28'd0,write_col_r} + {30'd0,write_lane_r}) < valid_cols);
    wire fused_requant_output = fused_output_r;
    // Preserve the legacy path for partial tiles, other arrays/layouts and
    // explicit elastic forwarding (whose capture index uses commit pointers).
    wire fused_pingpong = (ENABLE_FUSED_PINGPONG_WRITEBACK != 0) && (ARRAY_SIZE == 16) &&
        fused_requant_output && (valid_rows == 16) && (valid_cols == 16) &&
        (!fused_linearized_output_r || fused_linearized_full_row) &&
        (dst_tile_base_r[3:0] == 0) &&
        !tile_forward_capture_active_r && !tile_forward_consume_active_r;
    wire [127:0] fused_commit_data = fused_commit_bank_r ?
        fused_line_buffer1_r : fused_line_buffer_r;
    wire fused_pingpong_commit = fused_line_full_r[fused_commit_bank_r] && line_ready;
    wire matrix_overlap_tile_eligible = matrix_overlap_enabled_r &&
        (valid_rows == 32'd16) && (valid_cols == 32'd16);
    wire matrix_overlap_launch = (state_r == ST_NEXT) &&
        matrix_overlap_capture_pending_r && !matrix_overlap_wb_active_r;
    reg matrix_overlap_data_valid_r;
    reg [127:0] matrix_overlap_data_r;
    wire [3:0] matrix_overlap_fetch_row = matrix_overlap_data_valid_r &&
        (matrix_overlap_write_col_r == 4'd12) ?
        matrix_overlap_write_row_r + 1'b1 : matrix_overlap_write_row_r;
    wire [3:0] matrix_overlap_fetch_col = matrix_overlap_data_valid_r ?
        (matrix_overlap_write_col_r == 4'd12 ? 4'd0 : matrix_overlap_write_col_r + 4'd4) :
        matrix_overlap_write_col_r;
    wire [7:0] matrix_overlap_index0 =
        {matrix_overlap_fetch_row,4'b0} + {4'd0,matrix_overlap_fetch_col};
    wire [31:0] matrix_overlap_word0 =
        post_process_matrix(matrix_overlap_accumulator_r[matrix_overlap_index0],
                            32'sd0,matrix_overlap_shift_r,matrix_overlap_activation_r);
    wire [31:0] matrix_overlap_word1 =
        post_process_matrix(matrix_overlap_accumulator_r[matrix_overlap_index0 + 8'd1],
                            32'sd0,matrix_overlap_shift_r,matrix_overlap_activation_r);
    wire [31:0] matrix_overlap_word2 =
        post_process_matrix(matrix_overlap_accumulator_r[matrix_overlap_index0 + 8'd2],
                            32'sd0,matrix_overlap_shift_r,matrix_overlap_activation_r);
    wire [31:0] matrix_overlap_word3 =
        post_process_matrix(matrix_overlap_accumulator_r[matrix_overlap_index0 + 8'd3],
                            32'sd0,matrix_overlap_shift_r,matrix_overlap_activation_r);
    wire [31:0] matrix_overlap_line_addr = matrix_overlap_dst_base_r +
        ({28'd0,matrix_overlap_write_row_r} * matrix_overlap_row_stride_r) +
        ({28'd0,matrix_overlap_write_col_r} << 2);
    wire matrix_overlap_write_accept = matrix_overlap_wb_active_r &&
                                      matrix_overlap_data_valid_r && line_ready;
    wire matrix_overlap_write_fault = matrix_overlap_write_accept &&
                                      line_protection_error;
    wire gemv_kfold_command = (op_mode == OP_TENSOR_GEMV_KFOLD);
    wire valid_operation = (op_mode == OP_TENSOR_GEMM) ||
                           (op_mode == OP_TENSOR_BATCH_GEMM) ||
                           (op_mode == OP_TENSOR_GEMV_KFOLD) ||
                           (op_mode == OP_TENSOR_GEMM_REQUANT_TILE_A);
    wire invalid_gemv_contract = gemv_kfold_command &&
        ((ARRAY_SIZE != 16) || (m_size > 16'd16) ||
         (n_size > 16'd256) ||
         ((n_size > 16'd16) && (n_size[3:0] != 4'd0)) ||
         (k_words == 16'd0) || transpose_a ||
         transpose_b || (aux0 != 32'd0) || (instance_count > 32'd1) ||
         (src0_batch_stride != 32'd0) || (src1_batch_stride != 32'd0) ||
         (dst_batch_stride != 32'd0));
    wire fused_linearized_request =
        (op_mode == OP_TENSOR_GEMM_REQUANT_TILE_A) && aux0[7];
    wire invalid_tile_forward_contract =
        ((op_mode == OP_TENSOR_GEMM_REQUANT_TILE_A) &&
         ((aux0[31:8] != 0) ||
          (fused_linearized_request &&
           ((aux0[6:5] != 0) ||
            !(((n_size == 16'd4) && (m_size <= 16'd64)) ||
              ((n_size == 16'd16) && (m_size <= 16'd512))) ||
            (instance_count > 16'd1) ||
            (dst_batch_stride != 0) || transpose_a || transpose_b ||
            (|dst_base[3:0]))) ||
          (aux0[5] && ((m_size != 16'd16) || (n_size != 16'd16) ||
                       (instance_count > 32'd1) ||
                       (dst_batch_stride != 0))) ||
          (aux0[6] && ((m_size != 16'd16) ||
                       (k_words != ARRAY_GROUPS) || transpose_a ||
                       (instance_count > 32'd1) ||
                       (src0_batch_stride != 0)))));
    wire invalid_dimensions = (m_size == 0) || (n_size == 0) ||
                              (k_words == 0) ||
                              (!gemv_kfold_command &&
                               (|m_size[1:0] || |n_size[1:0])) ||
                              (ARRAY_SIZE < 4) ||
                              ((ARRAY_SIZE % 4) != 0) ||
                              invalid_gemv_contract;
    wire invalid_alignment = |src0_base[3:0] || |src1_base[3:0] ||
                             |dst_base[1:0] || (bias_enable && |bias_base[1:0]);
    wire invalid_accumulate = accumulate &&
        (((op_mode != OP_TENSOR_GEMM) && (op_mode != OP_TENSOR_BATCH_GEMM)) ||
         |dst_base[3:0] ||
         ((instance_count > 32'd1) && |dst_batch_stride[3:0]));
    wire last_k_group = (k_group_r == k_words_r - 1'b1);
    wire watchdog_expired = busy && (watchdog_limit_r != 0) &&
                            (cycle_count >= watchdog_limit_r);
    wire acc_read_request = acc_mode_r && (state_r == ST_WRITE) &&
        (acc_phase_r == 2'd0) && !prefetch_issue_active &&
        (read_outstanding_count < MAX_OUTSTANDING_READS) &&
        !abort && !watchdog_expired && !banked_response_fault &&
        !banked_response_context_fault;
    wire acc_read_issue = acc_read_request && banked_ready;
    // A 16-byte aligned bias tile whose column count is a multiple of four is
    // fetched as whole lines through the banked port (bias_index_r counts
    // lines); other tiles keep the scalar word path.
    wire bias_line_mode = (bias_tile_base_r[3:0] == 4'd0) &&
                          (valid_cols[1:0] == 2'b00);
    wire [31:0] bias_line_count = valid_cols >> 2;
    wire bias_line_request = (state_r == ST_BIAS_REQ) && bias_line_mode &&
        !prefetch_issue_active &&
        ({{(32-TILE_INDEX_WIDTH-1){1'b0}},bias_index_r} < bias_line_count) &&
        (read_outstanding_count < MAX_OUTSTANDING_READS) &&
        !abort && !watchdog_expired && !banked_response_fault &&
        !banked_response_context_fault;
    wire bias_line_issue = bias_line_request && banked_ready;
    wire gemv_b_initial_copy =
        ((((state_r == ST_A_REQ) && gemv_a_line_reuse) ||
          ((state_r == ST_A_WAIT) && (read_outstanding_next == 0))) &&
         gemv_b_cache_hit && !abort && !watchdog_expired);
    wire gemv_bulk_initial_operand_load =
        (state_r == ST_GEMV_B_FILL) &&
        (gemv_b_stream_enable_r ? gemv_bulk_stream_first_ready :
         prefetch_valid_r[~compute_buffer_r]);
    wire gemv_bulk_next_operand_load = gemv_b_panel_cached_r &&
        !last_k_group &&
        (!gemv_b_stream_enable_r || gemv_bulk_stream_next_ready) &&
        (st_mac_live ||
         (gemv_b_stream_enable_r && (state_r == ST_PREFETCH_WAIT)));
    wire gemv_bulk_operand_load = gemv_bulk_initial_operand_load ||
                                  gemv_bulk_next_operand_load;
    // K-group operand words are already present in the inactive read buffer
    // when prefetch_valid is raised. Load lane zero there on the final MAC
    // edge, or on the last prefetch-wait edge, to remove a standalone PREP.
    wire matrix_next_operand_preload = !gemv_kfold_r &&
        prefetch_valid_r[~compute_buffer_r] &&
        ((st_mac_live && (lane_r == 2'd3) && !last_k_group) ||
         (state_r == ST_PREFETCH_WAIT));
    wire matrix_operand_source_buffer = matrix_next_operand_preload ?
        ~compute_buffer_r : compute_buffer_r;
    // GEMM operand staging. Lane 0 of a K group is loaded from its read
    // buffer (PREP or the preload edge) while all 32 words are copied into the
    // stage; lanes 1-3 come from the stage, so the buffer is free for the
    // K group two ahead. Each buffer counts its own outstanding reads, so the
    // next prefetch issues while the previous one is still draining.
    wire stage_mode = (ENABLE_GEMM_OPERAND_STAGE != 0) &&
                      (ENABLE_NEXT_K_PREFETCH != 0) && !gemv_kfold_r &&
                      !tile_forward_consume_active_r;
    wire stage_capture = stage_mode &&
        ((state_r == ST_PREP_MAC) || matrix_next_operand_preload);
    wire stage_load_from_stage = stage_mode && st_mac_live &&
                                 !matrix_next_operand_preload;
    wire stage_push_operand = read_fifo_push && !acc_read_issue &&
                              !bias_line_issue;
    wire stage_pop_operand = read_fifo_pop && !response_acc && !response_bias;
    wire [READ_FIFO_COUNT_WIDTH-1:0] stage_pend_next0 = stage_buf_pend_r[0] +
        (stage_push_operand && !banked_request_buffer) -
        (stage_pop_operand && !response_buffer);
    wire [READ_FIFO_COUNT_WIDTH-1:0] stage_pend_next1 = stage_buf_pend_r[1] +
        (stage_push_operand && banked_request_buffer) -
        (stage_pop_operand && response_buffer);
    wire [1:0] stage_valid_set = stage_drain_pend_r &
        {(stage_pend_next1 == 0), (stage_pend_next0 == 0)};
    wire stage_pf_issue_done = stage_mode && !gemv_b_bulk_fill_r &&
        (prefetch_state_r == PF_B_REQ) && banked_request_is_prefetch &&
        banked_read_accept &&
        (({29'd0,prefetch_group_r} + 32'd1) >= prefetch_b_group_count);
    wire stage_pf_idle_next =
        ((prefetch_state_r == PF_IDLE) && !prefetch_kick) ||
        stage_pf_issue_done ||
        (stage_mode && (prefetch_state_r == PF_B_DRAIN));
    wire [1:0] stage_hold_next = stage_hold_r &
        ~(stage_capture ? (2'b01 << matrix_operand_source_buffer) : 2'b00);
    wire stage_auto_kick = stage_mode &&
        (st_mac_live || (state_r == ST_PREFETCH_WAIT)) &&
        !prefetch_kick && stage_pf_idle_next &&
        (stage_next_k_r != 16'd0) && (stage_next_k_r < k_words_r) &&
        !stage_hold_next[stage_next_k_r[0]] &&
        !abort && !watchdog_expired && !banked_request_fault &&
        !banked_response_fault && !banked_response_context_fault;
    assign prefetch_complete = stage_mode ? (|stage_valid_set) :
        ((prefetch_state_r == PF_B_DRAIN) && (read_outstanding_next == 0));
    wire gemv_stream_next_operand_preload = gemv_kfold_r &&
        !gemv_b_bulk_fill_r && !gemv_b_panel_cached_r &&
        prefetch_valid_r[~compute_buffer_r] &&
        ((st_mac_live && !last_k_group) ||
         (state_r == ST_PREFETCH_WAIT));
    wire [15:0] gemv_operand_load_k_group =
        gemv_stream_next_operand_preload ? (k_group_r + 1'b1) : k_group_r;
    wire gemv_operand_source_buffer = gemv_stream_next_operand_preload ?
        ~compute_buffer_r : compute_buffer_r;
    wire [31:0] gemv_operand_load_k_remaining =
        {16'd0,gemv_k_elements_r} -
        ({16'd0,gemv_operand_load_k_group} << 2);
    wire [31:0] gemv_operand_load_k_valid_lanes =
        gemv_operand_load_k_remaining > 32'd4 ? 32'd4 :
                                                 gemv_operand_load_k_remaining;
    wire [15:0] gemv_bulk_operand_k_group =
        gemv_bulk_initial_operand_load ? 16'd0 : (k_group_r + 1'b1);
    wire [31:0] gemv_bulk_operand_k_remaining =
        {16'd0,gemv_k_elements_r} -
        ({16'd0,gemv_bulk_operand_k_group} << 2);
    wire [31:0] gemv_bulk_operand_k_valid_lanes =
        gemv_bulk_operand_k_remaining > 32'd4 ? 32'd4 :
                                                gemv_bulk_operand_k_remaining;
    wire gemv_b_prefetch_copy = prefetch_kick &&
                                (prefetch_state_r == PF_IDLE) &&
                                gemv_b_prefetch_hit && !abort &&
                                !watchdog_expired;
    reg writeback_data_valid_r;
    reg [127:0] writeback_data_r;
    wire writeback_payload_ready = fused_requant_output || writeback_data_valid_r;
    wire output_write_accepted = fused_pingpong ? fused_pingpong_commit :
                                writeback_payload_ready &&
                                ((line_store_eligible && line_ready &&
                                  !matrix_overlap_wb_active_r &&
                                  acc_line_ready_to_write &&
                                  (!fused_requant_output || fused_commit_pending_r)) ||
                                 (!line_store_eligible && scalar_output_valid &&
                                  spad_ready));
    wire gemv_cached_last_write = gemv_b_bulk_fill_r && gemv_kfold_r &&
        (state_r == ST_WRITE) && output_write_accepted &&
        line_store_eligible &&
        (({28'd0,write_col_r} + 32'd4) >= valid_cols) &&
        (({28'd0,write_row_r} + 32'd1) >= valid_rows) &&
        (({16'd0,col_tile_r} + 32'd1) < n_tile_count);
    wire output_write_has_protection_error = fused_pingpong ?
        line_protection_error :
        (line_store_eligible && line_protection_error &&
         (!fused_requant_output || fused_commit_pending_r)) ||
        (!line_store_eligible && scalar_output_valid && spad_protection_error);

    // While the registered line is held at the SPAD interface, select and
    // process the following output group. Capture it only on retirement of
    // the current group. The first group costs one fill cycle; subsequent
    // accepted line stores retain one-line-per-cycle throughput.
    wire writeback_next_row = ({28'd0,write_col_r} + 32'd4) >= valid_cols;
    wire [TILE_INDEX_WIDTH-1:0] writeback_fetch_row =
        !fused_requant_output && writeback_data_valid_r && writeback_next_row ?
        write_row_r + 1'b1 : write_row_r;
    wire [TILE_INDEX_WIDTH-1:0] writeback_fetch_col =
        !fused_requant_output && writeback_data_valid_r ?
        (writeback_next_row ? {TILE_INDEX_WIDTH{1'b0}} : write_col_r + 4) : write_col_r;
    wire [31:0] write_row_for_output = fused_requant_output ?
        ({{(32-TILE_INDEX_WIDTH){1'b0}},write_row_r} + {30'd0,write_lane_r}) :
        {{(32-TILE_INDEX_WIDTH){1'b0}},writeback_fetch_row};
    wire [31:0] write_index0 =
        (write_row_for_output * ARRAY_SIZE) +
        {{(32-TILE_INDEX_WIDTH){1'b0}},writeback_fetch_col};
    // Every write column advances in groups of four, including scalar tails.
    // Select one contiguous accumulator line instead of four separate words.
    wire [255:0] write_acc_line = array_accumulator_vector[
        (write_index0 >> 2)*256 +: 256];
    wire signed [63:0] write_acc0 = gemv_kfold_r ?
        gemv_reduced_accumulator(array_accumulator_vector,writeback_fetch_row,writeback_fetch_col) :
        $signed(write_acc_line[0 +: 64]);
    wire signed [63:0] write_acc1 = gemv_kfold_r ?
        gemv_reduced_accumulator(array_accumulator_vector,writeback_fetch_row,writeback_fetch_col+1) :
        $signed(write_acc_line[64 +: 64]);
    wire signed [63:0] write_acc2 = gemv_kfold_r ?
        gemv_reduced_accumulator(array_accumulator_vector,writeback_fetch_row,writeback_fetch_col+2) :
        $signed(write_acc_line[128 +: 64]);
    wire signed [63:0] write_acc3 = gemv_kfold_r ?
        gemv_reduced_accumulator(array_accumulator_vector,writeback_fetch_row,writeback_fetch_col+3) :
        $signed(write_acc_line[192 +: 64]);
    wire signed [31:0] write_bias0 =
        bias_enable_r ? bias_words_r[writeback_fetch_col] : 32'sd0;
    wire signed [31:0] write_bias1 =
        bias_enable_r ? bias_words_r[writeback_fetch_col+1'b1] : 32'sd0;
    wire signed [31:0] write_bias2 =
        bias_enable_r ? bias_words_r[writeback_fetch_col+2'd2] : 32'sd0;
    wire signed [31:0] write_bias3 =
        bias_enable_r ? bias_words_r[writeback_fetch_col+2'd3] : 32'sd0;
    wire [31:0] write_fetch_result0 =
        post_process_matrix(write_acc0,write_bias0,scale_shift_r,activation_r);
    wire [31:0] write_fetch_result1 =
        post_process_matrix(write_acc1,write_bias1,scale_shift_r,activation_r);
    wire [31:0] write_fetch_result2 =
        post_process_matrix(write_acc2,write_bias2,scale_shift_r,activation_r);
    wire [31:0] write_fetch_result3 =
        post_process_matrix(write_acc3,write_bias3,scale_shift_r,activation_r);
    wire [31:0] write_result0 = fused_requant_output ? write_fetch_result0 : writeback_data_r[31:0];
    wire [31:0] write_result1 = fused_requant_output ? write_fetch_result1 : writeback_data_r[63:32];
    wire [31:0] write_result2 = fused_requant_output ? write_fetch_result2 : writeback_data_r[95:64];
    wire [31:0] write_result3 = fused_requant_output ? write_fetch_result3 : writeback_data_r[127:96];
    // Accumulate epilogue: one old-C line is read through the banked port
    // (phase 0 -> 1), captured on its response (1 -> 2), then the saturated
    // sums are written as one line (2 -> 0). Only line stores are used.
    wire [31:0] acc_sum0 = sat_add_i32(acc_old_r[31:0],   write_result0);
    wire [31:0] acc_sum1 = sat_add_i32(acc_old_r[63:32],  write_result1);
    wire [31:0] acc_sum2 = sat_add_i32(acc_old_r[95:64],  write_result2);
    wire [31:0] acc_sum3 = sat_add_i32(acc_old_r[127:96], write_result3);
    wire [31:0] scalar_write_result =
        (write_lane_r == 2'd0) ? write_result0 :
        (write_lane_r == 2'd1) ? write_result1 :
        (write_lane_r == 2'd2) ? write_result2 : write_result3;

    wire tile_forward_capture_request =
        ENABLE_ELASTIC_TILE_FORWARDING &&
        (ARRAY_SIZE == 16) &&
        (op_mode == OP_TENSOR_GEMM_REQUANT_TILE_A) && aux0[5] &&
        (m_size == 16'd16) && (n_size == 16'd16) &&
        ((instance_count == 0) || (instance_count == 1)) &&
        (dst_batch_stride == 0);
    wire tile_forward_consume_request =
        ENABLE_ELASTIC_TILE_FORWARDING && (ARRAY_SIZE == 16) &&
        (op_mode == OP_TENSOR_GEMM_REQUANT_TILE_A) && aux0[6] &&
        tile_forward_valid_r &&
        (src0_base == tile_forward_tag_base_r) &&
        (m_size == 16'd16) && (k_words == ARRAY_GROUPS) &&
        !transpose_a && ((instance_count == 0) || (instance_count == 1)) &&
        (src0_batch_stride == 0);
    wire [3:0] tile_forward_capture_line_index =
        ((write_row_r >> 2) * 4) + (write_col_r >> 2);
    wire tile_forward_capture_valid = tile_forward_capture_active_r &&
        fused_requant_output && line_valid && line_store_eligible;
    wire tile_forward_capture_ready =
        !tile_forward_capture_mask_r[tile_forward_capture_line_index];
    wire tile_forward_capture_fire = tile_forward_capture_valid &&
        tile_forward_capture_ready && line_ready &&
        !output_write_has_protection_error;

    assign perf_mac_active = st_mac_live;
    assign perf_banked_wait =
        (((state_r == ST_A_WAIT) || (state_r == ST_B_WAIT) ||
          (state_r == ST_PREFETCH_WAIT)) &&
         (read_outstanding_count != 0) && !banked_rsp_valid);
    assign line_write = 1'b1;
    assign line_wstrb = 16'hffff;

    function [7:0] matrix_tile_element;
        input [31:0] w0;
        input [31:0] w1;
        input [31:0] w2;
        input [31:0] w3;
        input [1:0] major;
        input [1:0] k_lane;
        input transpose;
        reg [31:0] selected_word;
        reg [1:0] word_index;
        reg [1:0] byte_index;
        begin
            word_index = transpose ? k_lane : major;
            byte_index = transpose ? major : k_lane;
            case (word_index)
                2'd0: selected_word = w0;
                2'd1: selected_word = w1;
                2'd2: selected_word = w2;
                default: selected_word = w3;
            endcase
            case (byte_index)
                2'd0: matrix_tile_element = selected_word[7:0];
                2'd1: matrix_tile_element = selected_word[15:8];
                2'd2: matrix_tile_element = selected_word[23:16];
                default: matrix_tile_element = selected_word[31:24];
            endcase
        end
    endfunction

    function [31:0] post_process_matrix;
        input signed [63:0] accumulated;
        input signed [31:0] bias_value;
        input [4:0] shift;
        input [1:0] activation_mode;
        // Four signed 40-bit accumulators fit in 42 bits; a signed 32-bit
        // bias fits with one more bit. The narrowing is internal only.
        reg signed [42:0] biased;
        reg signed [42:0] shifted;
        reg signed [42:0] activated;
        begin
            biased = $signed({accumulated[41],accumulated[41:0]}) +
                     $signed({{11{bias_value[31]}},bias_value});
            shifted = biased >>> shift;
            if (activation_mode == 2'd1)
                activated = shifted < 0 ? 43'sd0 : shifted;
            else if (activation_mode == 2'd2)
                activated = shifted < 0 ? 43'sd0 :
                            (shifted > 43'sd6 ? 43'sd6 : shifted);
            else
                activated = shifted;

            if (activated > 43'sd2147483647)
                post_process_matrix = 32'h7fff_ffff;
            else if (activated < -43'sd2147483648)
                post_process_matrix = 32'h8000_0000;
            else
                post_process_matrix = activated[31:0];
        end
    endfunction

    function [31:0] sat_add_i32;
        input [31:0] a;
        input [31:0] b;
        reg signed [32:0] sum;
        begin
            sum = {a[31],a} + {b[31],b};
            if (sum > 33'sd2147483647)
                sat_add_i32 = 32'h7fff_ffff;
            else if (sum < -33'sd2147483648)
                sat_add_i32 = 32'h8000_0000;
            else
                sat_add_i32 = sum[31:0];
        end
    endfunction

    function signed [63:0] gemv_reduced_accumulator;
        // Explicit data dependency: the selected coordinates can remain fixed
        // through the final MAC drain while the accumulator values change.
        input [ARRAY_SIZE*ARRAY_SIZE*64-1:0] accumulators;
        input [TILE_INDEX_WIDTH-1:0] logical_row;
        input [TILE_INDEX_WIDTH-1:0] logical_col;
        integer fold_lane;
        integer physical_index;
        reg signed [63:0] sum;
        begin
            sum = 64'sd0;
            for (fold_lane = 0; fold_lane < 4; fold_lane = fold_lane + 1) begin
                physical_index = ((({28'd0, logical_row} * 4) + fold_lane) * ARRAY_SIZE) +
                                 {28'd0, logical_col};
                sum = sum + $signed(accumulators[
                    physical_index*64 +: 64]);
            end
            gemv_reduced_accumulator = sum;
        end
    endfunction

    function [7:0] requant_matrix_i8;
        input signed [31:0] value;
        input [4:0] shift;
        reg signed [31:0] shifted;
        begin
            shifted = value >>> shift;
            if (shifted > 32'sd127)
                requant_matrix_i8 = 8'h7f;
            else if (shifted < -32'sd128)
                requant_matrix_i8 = 8'h80;
            else
                requant_matrix_i8 = shifted[7:0];
        end
    endfunction

    function [1:0] vec_mod4;
        input integer idx;
        begin
            case (idx % 4)
                0: vec_mod4 = 2'd0;
                1: vec_mod4 = 2'd1;
                2: vec_mod4 = 2'd2;
                default: vec_mod4 = 2'd3;
            endcase
        end
    endfunction

    wire [16:0] k_words_kfold_padded = ({1'b0, k_words} + 17'd3) >> 2;

    assign fused_word_current = {
        requant_matrix_i8($signed(write_result3), requant_shift_r),
        requant_matrix_i8($signed(write_result2), requant_shift_r),
        requant_matrix_i8($signed(write_result1), requant_shift_r),
        requant_matrix_i8($signed(write_result0), requant_shift_r)
    };

    always @* begin
        banked_read_valid = 1'b0;
        banked_addr = 32'd0;
        if (prefetch_issue_active && prefetch_request_pending &&
            (read_outstanding_count < MAX_OUTSTANDING_READS) &&
            (state_r != ST_ERROR_DRAIN) && (state_r != ST_ERROR) &&
            !abort && !watchdog_expired && !banked_response_fault &&
            !banked_response_context_fault) begin
            banked_read_valid = 1'b1;
            banked_addr = prefetch_read_addr;
        end else if (!prefetch_issue_active && (state_r == ST_A_REQ) &&
            !a_cache_initial_copy &&
            !tile_forward_a_copy &&
            !gemv_a_line_reuse &&
            ({29'd0,read_group_r} < a_group_count) &&
            (read_outstanding_count < MAX_OUTSTANDING_READS) &&
            !abort && !watchdog_expired && !banked_response_fault &&
            !banked_response_context_fault) begin
            banked_read_valid = 1'b1;
            banked_addr = a_read_addr;
        end else if (!prefetch_issue_active && (state_r == ST_B_REQ) &&
                     !gemm_b_cache_initial_copy &&
                     ({29'd0,read_group_r} < b_group_count) &&
                     (read_outstanding_count < MAX_OUTSTANDING_READS) &&
                     !abort && !watchdog_expired && !banked_response_fault &&
                     !banked_response_context_fault) begin
            banked_read_valid = 1'b1;
            banked_addr = b_read_addr;
        end else if (acc_read_request) begin
            banked_read_valid = 1'b1;
            banked_addr = write_row_addr;
        end else if (bias_line_request) begin
            banked_read_valid = 1'b1;
            banked_addr = bias_tile_base_r +
                ({{(32-TILE_INDEX_WIDTH-1){1'b0}},bias_index_r} << 4);
        end

        spad_valid = ((state_r == ST_BIAS_REQ) && !bias_line_mode) ||
                     ((state_r == ST_WRITE) && !fused_requant_output &&
                      writeback_data_valid_r && !line_store_eligible && scalar_output_valid);
        spad_write = (state_r == ST_WRITE) && !fused_requant_output &&
                     !line_store_eligible && scalar_output_valid;
        spad_addr = (state_r == ST_BIAS_REQ) ? bias_read_addr :
                    (dst_row_addr_r + (scalar_word_index << 2));
        spad_wdata = scalar_write_result;

        if (matrix_overlap_wb_active_r) begin
            line_valid = matrix_overlap_data_valid_r;
            line_addr = matrix_overlap_line_addr;
            line_wdata = matrix_overlap_data_r;
        end else if (fused_pingpong) begin
            line_valid = (state_r == ST_WRITE) &&
                         fused_line_full_r[fused_commit_bank_r];
            line_addr = fused_commit_bank_r ? fused_line_addr1_r : fused_line_addr0_r;
            line_wdata = fused_commit_data;
        end else begin
            line_valid = (state_r == ST_WRITE) && line_store_eligible &&
                         writeback_payload_ready &&
                         acc_line_ready_to_write &&
                         (!fused_requant_output || fused_commit_pending_r);
            line_addr = fused_linearized_output_r ? fused_linearized_line_addr :
                        write_row_addr;
            line_wdata = fused_linearized_output_r ? fused_linearized_line_data :
                         (fused_requant_output ? fused_line_buffer_r :
                          acc_mode_r ? {acc_sum3,acc_sum2,acc_sum1,acc_sum0} :
                          {write_result3,write_result2,write_result1,write_result0});
        end

        if (matrix_next_operand_preload || (state_r == ST_PREP_MAC))
            array_load_lane = 2'd0;
        else if (st_mac_live && (lane_r != 2'd3))
            array_load_lane = lane_r + 1'b1;
        else
            array_load_lane = lane_r;

        array_load_b_matrix = {ARRAY_SIZE*ARRAY_SIZE*8{1'b0}};
        for (vector_i = 0; vector_i < ARRAY_SIZE; vector_i = vector_i + 1) begin
            if (gemv_kfold_r) begin
                if (gemv_bulk_operand_load &&
                    (((vector_i / 4) >= valid_rows) ||
                     ((vector_i % 4) >= gemv_bulk_operand_k_valid_lanes)))
                    array_load_a[vector_i*8 +: 8] = 8'd0;
                else if (gemv_bulk_operand_load)
                    array_load_a[vector_i*8 +: 8] = matrix_tile_element(
                        a_tile_words_r[1][
                            ((gemv_bulk_operand_k_group[3:2] * ARRAY_GROUPS) +
                             (vector_i/4)*4)+0],
                        a_tile_words_r[1][
                            ((gemv_bulk_operand_k_group[3:2] * ARRAY_GROUPS) +
                             (vector_i/4)*4)+1],
                        a_tile_words_r[1][
                            ((gemv_bulk_operand_k_group[3:2] * ARRAY_GROUPS) +
                             (vector_i/4)*4)+2],
                        a_tile_words_r[1][
                            ((gemv_bulk_operand_k_group[3:2] * ARRAY_GROUPS) +
                             (vector_i/4)*4)+3],
                        gemv_bulk_operand_k_group[1:0],vec_mod4(vector_i),1'b0);
                else if (((vector_i / 4) >= valid_rows) ||
                         ((vector_i % 4) >=
                          (gemv_stream_next_operand_preload ?
                           gemv_operand_load_k_valid_lanes :
                           gemv_k_valid_lanes)))
                    array_load_a[vector_i*8 +: 8] = 8'd0;
                else
                    array_load_a[vector_i*8 +: 8] = matrix_tile_element(
                        a_tile_words_r[gemv_operand_source_buffer][(vector_i/4)*4+0],
                        a_tile_words_r[gemv_operand_source_buffer][(vector_i/4)*4+1],
                        a_tile_words_r[gemv_operand_source_buffer][(vector_i/4)*4+2],
                        a_tile_words_r[gemv_operand_source_buffer][(vector_i/4)*4+3],
                        gemv_operand_load_k_group[1:0],vec_mod4(vector_i),1'b0);
                array_load_b[vector_i*8 +: 8] = 8'd0;
                for (matrix_col_i = 0; matrix_col_i < ARRAY_SIZE;
                     matrix_col_i = matrix_col_i + 1) begin
                    if (gemv_bulk_operand_load &&
                        (((vector_i / 4) >= valid_rows) ||
                         ((vector_i % 4) >= gemv_bulk_operand_k_valid_lanes) ||
                         (matrix_col_i >= valid_cols)))
                        array_load_b_matrix[
                            (vector_i*ARRAY_SIZE+matrix_col_i)*8 +: 8] = 8'd0;
                    else if (gemv_bulk_operand_load)
                        array_load_b_matrix[
                            (vector_i*ARRAY_SIZE+matrix_col_i)*8 +: 8] =
                            a_tile_cache_words_r[
                                gemv_bulk_operand_k_group[3:0]][
                                ((vector_i%4)*4)+(matrix_col_i/4)]
                                [(matrix_col_i%4)*8 +: 8];
                    else if (((vector_i / 4) >= valid_rows) ||
                        ((vector_i % 4) >=
                         (gemv_stream_next_operand_preload ?
                          gemv_operand_load_k_valid_lanes :
                          gemv_k_valid_lanes)) ||
                        (matrix_col_i >= valid_cols))
                        array_load_b_matrix[
                            (vector_i*ARRAY_SIZE+matrix_col_i)*8 +: 8] = 8'd0;
                    else
                        array_load_b_matrix[
                            (vector_i*ARRAY_SIZE+matrix_col_i)*8 +: 8] =
                            b_tile_words_r[gemv_operand_source_buffer][
                                ((vector_i%4)*4)+(matrix_col_i/4)]
                                [(matrix_col_i%4)*8 +: 8];
                end
            end else if (stage_load_from_stage) begin
                array_load_a[vector_i*8 +: 8] = matrix_tile_element(
                    a_stage_words_r[(vector_i/4)*4+0],
                    a_stage_words_r[(vector_i/4)*4+1],
                    a_stage_words_r[(vector_i/4)*4+2],
                    a_stage_words_r[(vector_i/4)*4+3],
                    vec_mod4(vector_i),array_load_lane,transpose_a_r);
                array_load_b[vector_i*8 +: 8] = matrix_tile_element(
                    b_stage_words_r[(vector_i/4)*4+0],
                    b_stage_words_r[(vector_i/4)*4+1],
                    b_stage_words_r[(vector_i/4)*4+2],
                    b_stage_words_r[(vector_i/4)*4+3],
                    vec_mod4(vector_i),array_load_lane,transpose_b_r);
            end else begin
                array_load_a[vector_i*8 +: 8] = matrix_tile_element(
                    a_tile_words_r[matrix_operand_source_buffer][(vector_i/4)*4+0],
                    a_tile_words_r[matrix_operand_source_buffer][(vector_i/4)*4+1],
                    a_tile_words_r[matrix_operand_source_buffer][(vector_i/4)*4+2],
                    a_tile_words_r[matrix_operand_source_buffer][(vector_i/4)*4+3],
                    vec_mod4(vector_i),array_load_lane,transpose_a_r);
                array_load_b[vector_i*8 +: 8] = matrix_tile_element(
                    b_tile_words_r[matrix_operand_source_buffer][(vector_i/4)*4+0],
                    b_tile_words_r[matrix_operand_source_buffer][(vector_i/4)*4+1],
                    b_tile_words_r[matrix_operand_source_buffer][(vector_i/4)*4+2],
                    b_tile_words_r[matrix_operand_source_buffer][(vector_i/4)*4+3],
                    vec_mod4(vector_i),array_load_lane,transpose_b_r);
            end
        end
    end

    assign array_buffer_write_valid = (state_r == ST_PREP_MAC) ||
                                      matrix_next_operand_preload ||
                                      gemv_stream_next_operand_preload ||
                                      gemv_bulk_initial_operand_load ||
                                      gemv_bulk_next_operand_load ||
                                      (st_mac_live && !gemv_kfold_r &&
                                       (lane_r != 2'd3));
    assign array_buffer_write_bank = (matrix_next_operand_preload ||
                                      gemv_stream_next_operand_preload) ?
                                     1'b0 :
                                     gemv_bulk_next_operand_load ?
                                     ~compute_buffer_r :
                                     ((state_r == ST_PREP_MAC) ||
                                      gemv_bulk_initial_operand_load) ?
                                     1'b0 : ~lane_r[0];
    assign st_mac_live = (state_r == ST_MAC) && !mac_drain_r;
    assign array_mac_enable = st_mac_live && !abort &&
                              !watchdog_expired;
    assign array_clear_accumulators = ((state_r == ST_IDLE) && start) ||
                                      ((state_r == ST_NEXT) &&
                                       (!matrix_overlap_capture_pending_r ||
                                        !matrix_overlap_wb_active_r)) ||
                                      gemv_cached_last_write;

    ai_tensor_matrix_array #(
        .ARRAY_SIZE(ARRAY_SIZE),
        .PRODUCT_PIPELINE(1),
        .RESULT_INDEX_WIDTH(ARRAY_INDEX_WIDTH)
    ) mac_array_u (
        .clk(clk),
        .resetn(resetn),
        .clear_accumulators(array_clear_accumulators),
        .buffer_write_valid(array_buffer_write_valid),
        .buffer_write_bank(array_buffer_write_bank),
        .buffer_write_a(array_load_a),
        .buffer_write_b(array_load_b),
        .buffer_write_b_matrix(array_load_b_matrix),
        .mac_enable(array_mac_enable),
        .mac_bank(gemv_b_panel_cached_r ? compute_buffer_r : lane_r[0]),
        .gemv_kfold_mode(gemv_kfold_r),
        .result_index(write_index0[ARRAY_INDEX_WIDTH-1:0]),
        .result_bias(32'sd0),
        .result_shift(5'd0),
        .result_activation(2'd0),
        .accumulator_vector(array_accumulator_vector),
        .selected_accumulator(),
        .selected_result(),
        .selected_overflow()
    );

    wire pf_abort_clear = abort || watchdog_expired || banked_request_fault ||
        banked_response_fault || banked_response_context_fault ||
        (state_r == ST_ERROR_DRAIN) || (state_r == ST_ERROR);
    wire pf_b_req_done = (prefetch_state_r == PF_B_REQ) &&
        banked_request_is_prefetch && banked_read_accept &&
        (({29'd0,prefetch_group_r} + 32'd1) >= prefetch_b_group_count) &&
        !(gemv_b_bulk_fill_r &&
          (({16'd0,prefetch_k_group_r} + 32'd1) < {16'd0,k_words_r}));
    wire pf_set_stage_drain = !pf_abort_clear &&
        !(prefetch_kick && (prefetch_state_r == PF_IDLE)) &&
        stage_mode && (pf_b_req_done || (prefetch_state_r == PF_B_DRAIN));
    wire pf_set_valid_direct = !pf_abort_clear &&
        !(prefetch_kick && (prefetch_state_r == PF_IDLE)) &&
        (prefetch_state_r == PF_B_DRAIN) && !stage_mode &&
        (read_outstanding_next == 0);

    // Background K-group fetch. It writes only the inactive operand buffer;
    // the response FIFO still provides the accepted-request ownership for
    // both initial reads and prefetch reads.
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            prefetch_state_r <= PF_IDLE;
            prefetch_group_r <= 3'd0;
            prefetch_k_group_r <= 16'd0;
            prefetch_buffer_r <= 1'b0;
            prefetch_valid_r <= 2'b00;
            stage_drain_pend_r <= 2'b00;
            stage_buf_pend_r[0] <= {READ_FIFO_COUNT_WIDTH{1'b0}};
            stage_buf_pend_r[1] <= {READ_FIFO_COUNT_WIDTH{1'b0}};
        end else begin
            // Per-buffer outstanding operand reads (every accepted A/B read,
            // including the error drain, so the counts stay exact).
            stage_buf_pend_r[0] <= stage_pend_next0;
            stage_buf_pend_r[1] <= stage_pend_next1;
            if (pf_abort_clear) begin
                prefetch_valid_r <= 2'b00;
                stage_drain_pend_r <= 2'b00;
            end else begin
                prefetch_valid_r[0] <=
                    (prefetch_kick && (prefetch_state_r == PF_IDLE) && !prefetch_kick_buffer) ? 1'b0 :
                    (pf_set_valid_direct && !prefetch_buffer_r) ? 1'b1 :
                    stage_valid_set[0] ? 1'b1 :
                    (prefetch_consume && !prefetch_consume_buffer) ? 1'b0 :
                    prefetch_valid_r[0];
                prefetch_valid_r[1] <=
                    (prefetch_kick && (prefetch_state_r == PF_IDLE) && prefetch_kick_buffer) ? 1'b0 :
                    (pf_set_valid_direct && prefetch_buffer_r) ? 1'b1 :
                    stage_valid_set[1] ? 1'b1 :
                    (prefetch_consume && prefetch_consume_buffer) ? 1'b0 :
                    prefetch_valid_r[1];
                stage_drain_pend_r[0] <=
                    (pf_set_stage_drain && !prefetch_buffer_r) ? 1'b1 :
                    (stage_drain_pend_r[0] && !stage_valid_set[0]);
                stage_drain_pend_r[1] <=
                    (pf_set_stage_drain && prefetch_buffer_r) ? 1'b1 :
                    (stage_drain_pend_r[1] && !stage_valid_set[1]);
            end

            if (pf_abort_clear) begin
                prefetch_state_r <= PF_IDLE;
            end else if (prefetch_kick && (prefetch_state_r == PF_IDLE)) begin
                prefetch_k_group_r <= prefetch_kick_k_group;
                prefetch_buffer_r <= prefetch_kick_buffer;
                if (prefetch_direct_kick && banked_read_accept) begin
                    if (prefetch_direct_is_b) begin
                        if (prefetch_b_group_count <= 32'd1) begin
                            prefetch_group_r <= 3'd0;
                            prefetch_state_r <= PF_B_DRAIN;
                        end else begin
                            prefetch_group_r <= 3'd1;
                            prefetch_state_r <= PF_B_REQ;
                        end
                    end else if (a_group_count <= 32'd1) begin
                        prefetch_group_r <= 3'd0;
                        if (gemv_kfold_r && !gemv_b_bulk_fill_r)
                            prefetch_state_r <= PF_A_DRAIN;
                        else
                            prefetch_state_r <= gemm_b_cache_prefetch_hit ?
                                                PF_B_DRAIN : PF_B_REQ;
                    end else begin
                        prefetch_group_r <= 3'd1;
                        prefetch_state_r <= PF_A_REQ;
                    end
                end else begin
                    prefetch_group_r <= 3'd0;
                    if (gemv_b_bulk_fill_r)
                    prefetch_state_r <=
                        (prefetch_kick_k_group[1:0] == 2'b00) ?
                        PF_A_REQ : PF_B_REQ;
                    else
                        prefetch_state_r <=
                        (a_cache_prefetch_hit || gemv_a_prefetch_reuse ||
                         tile_forward_consume_active_r) ?
                        ((gemv_b_prefetch_hit || gemm_b_cache_prefetch_hit) ?
                         PF_B_DRAIN : PF_B_REQ) :
                        PF_A_REQ;
                end
            end else begin
                case (prefetch_state_r)
                    PF_A_REQ: begin
                        if (banked_request_is_prefetch && banked_read_accept) begin
                            if (({29'd0,prefetch_group_r} + 32'd1) >= a_group_count) begin
                                // FIFO metadata identifies each A/B response.
                                // Start B without draining A; PF_B_DRAIN still
                                // waits for every accepted response before use.
                                if (gemv_kfold_r && gemv_b_bulk_fill_r) begin
                                    prefetch_group_r <= 3'd0;
                                    prefetch_state_r <= PF_B_REQ;
                                end else if (gemv_kfold_r)
                                    prefetch_state_r <= PF_A_DRAIN;
                                else begin
                                    prefetch_group_r <= 3'd0;
                                    prefetch_state_r <=
                                        gemm_b_cache_prefetch_hit ?
                                        PF_B_DRAIN : PF_B_REQ;
                                end
                            end else
                                prefetch_group_r <= prefetch_group_r + 1'b1;
                        end
                    end
                    PF_A_DRAIN: begin
                        if (read_outstanding_next == 0) begin
                            prefetch_group_r <= 3'd0;
                            prefetch_state_r <= gemv_b_prefetch_hit ?
                                                PF_B_DRAIN : PF_B_REQ;
                        end
                    end
                    PF_B_REQ: begin
                        if (banked_request_is_prefetch && banked_read_accept) begin
                            if (({29'd0,prefetch_group_r} + 32'd1) >=
                                prefetch_b_group_count) begin
                                if (gemv_b_bulk_fill_r &&
                                    (({16'd0,prefetch_k_group_r} + 32'd1) <
                                     {16'd0,k_words_r})) begin
                                    prefetch_k_group_r <=
                                        prefetch_k_group_r + 1'b1;
                                    prefetch_group_r <= 3'd0;
                                    if (prefetch_k_group_r[1:0] == 2'b11)
                                        prefetch_state_r <= PF_A_REQ;
                                end else if (stage_mode) begin
                                    prefetch_state_r <= PF_IDLE;
                                end else begin
                                    prefetch_state_r <= PF_B_DRAIN;
                                end
                            end else begin
                                prefetch_group_r <= prefetch_group_r + 1'b1;
                            end
                        end
                    end
                    PF_B_DRAIN: begin
                        if (stage_mode) begin
                            prefetch_state_r <= PF_IDLE;
                        end else if (read_outstanding_next == 0) begin
                            prefetch_state_r <= PF_IDLE;
                        end
                    end
                    default: prefetch_state_r <= PF_IDLE;
                endcase
            end
        end
    end

    // Accumulate-epilogue sequencing. A read of the old C line is issued in
    // ST_WRITE, its banked response (tagged in the metadata FIFO) is
    // captured, and only then is the summed line offered to the line port.
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            acc_mode_r <= 1'b0;
            acc_phase_r <= 2'd0;
            acc_old_r <= 128'd0;
        end else begin
            if ((state_r == ST_IDLE) && start)
                acc_mode_r <= accumulate && !invalid_accumulate;
            if (state_r != ST_WRITE) begin
                acc_phase_r <= 2'd0;
            end else begin
                case (acc_phase_r)
                    2'd0: if (acc_read_issue) acc_phase_r <= 2'd1;
                    2'd1: if (read_fifo_pop && response_acc &&
                              !bank_response_has_parity_error) begin
                        acc_old_r <= {bank3_data,bank2_data,bank1_data,bank0_data};
                        acc_phase_r <= 2'd2;
                    end
                    2'd2: if (output_write_accepted) acc_phase_r <= 2'd0;
                    default: acc_phase_r <= 2'd0;
                endcase
            end
        end
    end

    wire [127:0] bank_rsp_pack = {bank3_data, bank2_data, bank1_data, bank0_data};
    wire rsp_data_fire = read_fifo_pop && !response_acc && !response_bias &&
        !bank_response_has_parity_error && !banked_response_context_fault &&
        (state_r != ST_ERROR_DRAIN) && !abort && !watchdog_expired;
    wire b_rsp_write_fire = rsp_data_fire && response_operand_b;
    wire a_rsp_write_fire = rsp_data_fire && !response_operand_b;
    wire tile_forward_prefetch_copy = prefetch_kick && (prefetch_state_r == PF_IDLE) &&
        tile_forward_consume_active_r;
    wire gemm_b_cache_write_fire = b_rsp_write_fire && gemm_b_cache_enabled &&
        (response_col_tile < 16'd4) && (response_k_group < A_TILE_CACHE_K_WORDS) &&
        (gemm_b_tile_cache_tag_r[response_col_tile[1:0]] == response_col_tile);
    wire a_cache_b_write_fire = b_rsp_write_fire && gemv_b_cache_allowed &&
        (response_k_group < A_TILE_CACHE_K_WORDS);
    wire a_cache_a_write_fire = a_rsp_write_fire && a_cache_tag_match &&
        (response_k_group < A_TILE_CACHE_K_WORDS);

    // Unreset payload storage (written before valid/metadata flags are set).
    // Kept outside async-reset always blocks to prevent STARC05-1.3.1.3.
    integer storage_i;
    always @(posedge clk) begin
        if (read_fifo_push) begin
            read_response_meta_fifo[read_fifo_wr_ptr] <= {
                bias_line_issue, acc_read_issue, banked_request_buffer,
                banked_request_is_b,
                bias_line_issue ? bias_index_r[2:0] : banked_request_group,
                banked_request_k_group,
                col_tile_r, banked_addr
            };
            read_response_offset_fifo[read_fifo_wr_ptr] <= request_check_offset;
            read_response_offset_tag_fifo[read_fifo_wr_ptr] <= {
                banked_request_is_b, banked_request_group, banked_request_k_group
            };
        end
        if (tile_forward_capture_fire) begin
            tile_forward_lines_r[tile_forward_write_bank_r]
                                [tile_forward_capture_line_index] <= line_wdata;
        end
        if (gemm_b_cache_write_fire) begin
            for (storage_i = 0; storage_i < ARRAY_SIZE; storage_i = storage_i + 1) begin
                if ({29'd0, response_group} == (storage_i / 4))
                    gemm_b_tile_cache_words_r[response_col_tile[1:0]]
                        [response_k_group[3:0]][storage_i] <=
                        bank_rsp_pack[(storage_i % 4)*32 +: 32];
            end
        end
    end

    // Resettable operand tile buffers and A/GEMV-B cache words.
    // One single if/else-if per constant index avoids W415a / STARC05-2.2.3.3.
    integer tile_w_i, tile_c_i;
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            for (tile_w_i = 0; tile_w_i < ARRAY_SIZE; tile_w_i = tile_w_i + 1) begin
                a_tile_words_r[0][tile_w_i] <= 32'd0;
                a_tile_words_r[1][tile_w_i] <= 32'd0;
                b_tile_words_r[0][tile_w_i] <= 32'd0;
                b_tile_words_r[1][tile_w_i] <= 32'd0;
            end
            for (tile_c_i = 0; tile_c_i < A_TILE_CACHE_K_WORDS; tile_c_i = tile_c_i + 1) begin
                for (tile_w_i = 0; tile_w_i < ARRAY_SIZE; tile_w_i = tile_w_i + 1)
                    a_tile_cache_words_r[tile_c_i][tile_w_i] <= 32'd0;
            end
        end else begin
            for (tile_w_i = 0; tile_w_i < ARRAY_SIZE; tile_w_i = tile_w_i + 1) begin
                // a_tile_words_r[0]
                if (tile_forward_a_copy && !compute_buffer_r)
                    a_tile_words_r[0][tile_w_i] <=
                        tile_forward_lines_r[tile_forward_read_bank_r]
                            [((tile_w_i / 4) * 4) + k_group_r]
                            [(tile_w_i % 4)*32 +: 32];
                else if (tile_forward_prefetch_copy && !prefetch_kick_buffer)
                    a_tile_words_r[0][tile_w_i] <=
                        tile_forward_lines_r[tile_forward_read_bank_r]
                            [((tile_w_i / 4) * 4) + prefetch_kick_k_group]
                            [(tile_w_i % 4)*32 +: 32];
                else if (gemv_a_prefetch_copy && !prefetch_kick_buffer)
                    a_tile_words_r[0][tile_w_i] <=
                        a_tile_words_r[compute_buffer_r][tile_w_i];
                else if (a_cache_prefetch_copy && !prefetch_kick_buffer)
                    a_tile_words_r[0][tile_w_i] <=
                        a_tile_cache_words_r[prefetch_kick_k_group[3:0]][tile_w_i];
                else if (a_cache_initial_copy && !compute_buffer_r)
                    a_tile_words_r[0][tile_w_i] <=
                        a_tile_cache_words_r[k_group_r[3:0]][tile_w_i];
                else if (a_rsp_write_fire && !response_buffer &&
                         (gemv_b_bulk_fill_r ?
                          ((tile_w_i / 4) == (({30'd0, response_k_group[3:2]} * (ARRAY_GROUPS / 4)) + {29'd0, response_group})) :
                          ((tile_w_i / 4) == {29'd0, response_group})))
                    a_tile_words_r[0][tile_w_i] <=
                        bank_rsp_pack[(tile_w_i % 4)*32 +: 32];

                // a_tile_words_r[1]
                if (tile_forward_a_copy && compute_buffer_r)
                    a_tile_words_r[1][tile_w_i] <=
                        tile_forward_lines_r[tile_forward_read_bank_r]
                            [((tile_w_i / 4) * 4) + k_group_r]
                            [(tile_w_i % 4)*32 +: 32];
                else if (tile_forward_prefetch_copy && prefetch_kick_buffer)
                    a_tile_words_r[1][tile_w_i] <=
                        tile_forward_lines_r[tile_forward_read_bank_r]
                            [((tile_w_i / 4) * 4) + prefetch_kick_k_group]
                            [(tile_w_i % 4)*32 +: 32];
                else if (gemv_a_prefetch_copy && prefetch_kick_buffer)
                    a_tile_words_r[1][tile_w_i] <=
                        a_tile_words_r[compute_buffer_r][tile_w_i];
                else if (a_cache_prefetch_copy && prefetch_kick_buffer)
                    a_tile_words_r[1][tile_w_i] <=
                        a_tile_cache_words_r[prefetch_kick_k_group[3:0]][tile_w_i];
                else if (a_cache_initial_copy && compute_buffer_r)
                    a_tile_words_r[1][tile_w_i] <=
                        a_tile_cache_words_r[k_group_r[3:0]][tile_w_i];
                else if (a_rsp_write_fire && response_buffer &&
                         (gemv_b_bulk_fill_r ?
                          ((tile_w_i / 4) == (({30'd0, response_k_group[3:2]} * (ARRAY_GROUPS / 4)) + {29'd0, response_group})) :
                          ((tile_w_i / 4) == {29'd0, response_group})))
                    a_tile_words_r[1][tile_w_i] <=
                        bank_rsp_pack[(tile_w_i % 4)*32 +: 32];

                // b_tile_words_r[0]
                if (gemm_b_cache_prefetch_copy && !prefetch_kick_buffer)
                    b_tile_words_r[0][tile_w_i] <=
                        gemm_b_tile_cache_words_r[col_tile_r[1:0]]
                            [prefetch_kick_k_group[3:0]][tile_w_i];
                else if (gemm_b_cache_initial_copy && !compute_buffer_r)
                    b_tile_words_r[0][tile_w_i] <=
                        gemm_b_tile_cache_words_r[col_tile_r[1:0]]
                            [k_group_r[3:0]][tile_w_i];
                else if (gemv_b_prefetch_copy && !prefetch_kick_buffer)
                    b_tile_words_r[0][tile_w_i] <=
                        a_tile_cache_words_r[prefetch_kick_k_group[3:0]][tile_w_i];
                else if (gemv_b_initial_copy && !compute_buffer_r)
                    b_tile_words_r[0][tile_w_i] <=
                        a_tile_cache_words_r[k_group_r[3:0]][tile_w_i];
                else if (b_rsp_write_fire && !response_buffer &&
                         ((tile_w_i / 4) == {29'd0, response_group}))
                    b_tile_words_r[0][tile_w_i] <=
                        bank_rsp_pack[(tile_w_i % 4)*32 +: 32];

                // b_tile_words_r[1]
                if (gemm_b_cache_prefetch_copy && prefetch_kick_buffer)
                    b_tile_words_r[1][tile_w_i] <=
                        gemm_b_tile_cache_words_r[col_tile_r[1:0]]
                            [prefetch_kick_k_group[3:0]][tile_w_i];
                else if (gemm_b_cache_initial_copy && compute_buffer_r)
                    b_tile_words_r[1][tile_w_i] <=
                        gemm_b_tile_cache_words_r[col_tile_r[1:0]]
                            [k_group_r[3:0]][tile_w_i];
                else if (gemv_b_prefetch_copy && prefetch_kick_buffer)
                    b_tile_words_r[1][tile_w_i] <=
                        a_tile_cache_words_r[prefetch_kick_k_group[3:0]][tile_w_i];
                else if (gemv_b_initial_copy && compute_buffer_r)
                    b_tile_words_r[1][tile_w_i] <=
                        a_tile_cache_words_r[k_group_r[3:0]][tile_w_i];
                else if (b_rsp_write_fire && response_buffer &&
                         ((tile_w_i / 4) == {29'd0, response_group}))
                    b_tile_words_r[1][tile_w_i] <=
                        bank_rsp_pack[(tile_w_i % 4)*32 +: 32];

                // a_tile_cache_words_r
                if ((a_cache_a_write_fire || a_cache_b_write_fire) &&
                    ((tile_w_i / 4) == {29'd0, response_group}))
                    a_tile_cache_words_r[response_k_group[3:0]][tile_w_i] <=
                        bank_rsp_pack[(tile_w_i % 4)*32 +: 32];
            end
        end
    end

    wire main_fault_trap =
        (busy && abort && (state_r != ST_ERROR) && (state_r != ST_ERROR_DRAIN)) ||
        (watchdog_expired && (state_r != ST_ERROR) && (state_r != ST_ERROR_DRAIN)) ||
        ((banked_request_fault || banked_response_fault) &&
         (state_r != ST_ERROR) && (state_r != ST_ERROR_DRAIN)) ||
        banked_response_context_fault || matrix_overlap_write_fault;
    wire start_config_invalid =
        !valid_operation || invalid_dimensions || invalid_alignment ||
        invalid_gemv_contract || invalid_accumulate ||
        invalid_tile_forward_contract ||
        ((op_mode == OP_TENSOR_GEMM_REQUANT_TILE_A) &&
         ((|dst_base[3:0]) ||
          ((dst_batch_stride != 0) && (|dst_batch_stride[3:0]))));
    wire main_idle_start = !main_fault_trap && (state_r == ST_IDLE) && start;
    wire overlap_abort_clear = abort || watchdog_expired || banked_request_fault ||
        banked_response_fault || banked_response_context_fault ||
        matrix_overlap_write_fault || (state_r == ST_ERROR_DRAIN) ||
        (state_r == ST_ERROR);
    wire st_write_pingpong_commit = !main_fault_trap && (state_r == ST_WRITE) &&
        fused_pingpong && output_write_accepted && !output_write_has_protection_error;
    wire st_write_std_commit = !main_fault_trap && (state_r == ST_WRITE) &&
        !fused_pingpong &&
        !(!line_store_eligible && !scalar_output_valid) &&
        !(fused_requant_output && !fused_commit_pending_r) &&
        output_write_accepted && !output_write_has_protection_error;
    wire st_next_active = !main_fault_trap && (state_r == ST_NEXT) &&
        !(matrix_overlap_capture_pending_r && matrix_overlap_wb_active_r);
    wire st_next_row_advance = st_next_active &&
        !(({16'd0,col_tile_r} + 32'd1) < n_tile_count) &&
        (({16'd0,row_tile_r} + 32'd1) < m_tile_count);
    wire st_next_batch_advance = st_next_active &&
        !(({16'd0,col_tile_r} + 32'd1) < n_tile_count) &&
        !(({16'd0,row_tile_r} + 32'd1) < m_tile_count) &&
        ((instance_r + 1'b1) < instance_count_r);
    wire st_mac_gemv_panel_reset = !main_fault_trap && st_mac_live &&
        gemv_kfold_r && last_k_group && !gemv_b_stream_enable_r &&
        gemv_b_panel_cached_r && (({16'd0,col_tile_r} + 32'd1) < n_tile_count);
    wire st_gemv_fill_panel_adv = !main_fault_trap && (state_r == ST_GEMV_B_FILL) &&
        gemv_b_stream_enable_r && gemv_panel_advance_pending_r &&
        (prefetch_state_r == PF_IDLE) && (read_outstanding_next == 0);

    wire writeback_skip_group = !line_store_eligible && !scalar_output_valid;
    wire writeback_advance_group = output_write_accepted &&
        (line_store_eligible || write_lane_r == 2'd3);
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            writeback_data_valid_r <= 1'b0;
            writeback_data_r <= 128'd0;
            matrix_overlap_data_valid_r <= 1'b0;
            matrix_overlap_data_r <= 128'd0;
        end else begin
            if ((state_r != ST_WRITE) || fused_requant_output || main_fault_trap ||
                (output_write_accepted && output_write_has_protection_error)) begin
                writeback_data_valid_r <= 1'b0;
            end else if ((!writeback_data_valid_r && !writeback_skip_group) ||
                         (writeback_data_valid_r && (writeback_advance_group || writeback_skip_group))) begin
                writeback_data_valid_r <= 1'b1;
                writeback_data_r <= {write_fetch_result3,write_fetch_result2,
                                     write_fetch_result1,write_fetch_result0};
            end

            if (!matrix_overlap_wb_active_r || overlap_abort_clear || main_idle_start) begin
                matrix_overlap_data_valid_r <= 1'b0;
            end else if (!matrix_overlap_data_valid_r || matrix_overlap_write_accept) begin
                matrix_overlap_data_valid_r <= 1'b1;
                matrix_overlap_data_r <= {matrix_overlap_word3,matrix_overlap_word2,
                                          matrix_overlap_word1,matrix_overlap_word0};
            end
        end
    end

    // Prefetch kick control (single sequential owner, identical priority to FSM).
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            prefetch_kick <= 1'b0;
            prefetch_kick_k_group <= 16'd0;
            prefetch_kick_buffer <= 1'b0;
        end else if (main_fault_trap) begin
            prefetch_kick <= 1'b0;
        end else if ((state_r == ST_IDLE) && start && !start_config_invalid &&
                     gemv_b_bulk_fill_request) begin
            prefetch_kick <= 1'b1;
            prefetch_kick_k_group <= 16'd0;
            prefetch_kick_buffer <= 1'b1;
        end else if ((state_r == ST_A_WAIT) && (read_outstanding_next == 0) &&
                     gemv_b_cache_hit && ENABLE_NEXT_K_PREFETCH &&
                     !gemv_b_panel_cached_r &&
                     (({16'd0,k_group_r} + 32'd1) < {16'd0,k_words_r})) begin
            prefetch_kick <= 1'b1;
            prefetch_kick_k_group <= k_group_r + 1'b1;
            prefetch_kick_buffer <= ~compute_buffer_r;
        end else if ((state_r == ST_B_REQ) && gemm_b_cache_initial_copy &&
                     !(bias_enable_r && !bias_loaded_r) &&
                     ENABLE_NEXT_K_PREFETCH && (k_group_r == 0) && (k_words_r > 1)) begin
            prefetch_kick <= 1'b1;
            prefetch_kick_k_group <= 16'd1;
            prefetch_kick_buffer <= 1'b1;
        end else if ((state_r == ST_B_WAIT) && (read_outstanding_next == 0) &&
                     !(bias_enable_r && !bias_loaded_r) &&
                     ENABLE_NEXT_K_PREFETCH &&
                     ((gemv_kfold_r && (({16'd0,k_group_r} + 32'd1) < {16'd0,k_words_r})) ||
                      (!gemv_kfold_r && (k_words_r > 1)))) begin
            prefetch_kick <= 1'b1;
            prefetch_kick_k_group <= gemv_kfold_r ? (k_group_r + 1'b1) : 16'd1;
            prefetch_kick_buffer <= gemv_kfold_r ? ~compute_buffer_r : 1'b1;
        end else if ((state_r == ST_BIAS_WAIT) &&
                     ((bias_line_mode && (read_outstanding_next == 0)) ||
                      (!bias_line_mode && spad_rsp_valid && !spad_parity_error &&
                       !(({27'd0,bias_index_r} + 32'd1) < valid_cols))) &&
                     ENABLE_NEXT_K_PREFETCH && !gemv_b_panel_cached_r &&
                     ((gemv_kfold_r && (({16'd0,k_group_r} + 32'd1) < {16'd0,k_words_r})) ||
                      (!gemv_kfold_r && (k_group_r == 0) && (k_words_r > 1)))) begin
            prefetch_kick <= 1'b1;
            prefetch_kick_k_group <= gemv_kfold_r ? (k_group_r + 1'b1) : 16'd1;
            prefetch_kick_buffer <= gemv_kfold_r ? ~compute_buffer_r : 1'b1;
        end else if (st_mac_gemv_panel_reset) begin
            prefetch_kick <= 1'b1;
            prefetch_kick_k_group <= 16'd0;
            prefetch_kick_buffer <= 1'b1;
        end else if (st_mac_live && gemv_kfold_r && !last_k_group &&
                     !gemv_b_panel_cached_r && ENABLE_NEXT_K_PREFETCH &&
                     prefetch_valid_r[~compute_buffer_r] &&
                     (({16'd0,k_group_r} + 32'd2) < {16'd0,k_words_r})) begin
            prefetch_kick <= 1'b1;
            prefetch_kick_k_group <= k_group_r + 2'd2;
            prefetch_kick_buffer <= compute_buffer_r;
        end else if (st_mac_live && !gemv_kfold_r && (lane_r == 2'd3) &&
                     !last_k_group && ENABLE_NEXT_K_PREFETCH &&
                     prefetch_valid_r[~compute_buffer_r] && !stage_mode &&
                     (({16'd0,k_group_r} + 32'd2) < {16'd0,k_words_r})) begin
            prefetch_kick <= 1'b1;
            prefetch_kick_k_group <= k_group_r + 2'd2;
            prefetch_kick_buffer <= compute_buffer_r;
        end else if ((state_r == ST_PREFETCH_WAIT) &&
                     !(gemv_b_stream_enable_r && gemv_b_panel_cached_r &&
                       gemv_bulk_stream_next_ready) &&
                     ENABLE_NEXT_K_PREFETCH && prefetch_valid_r[~compute_buffer_r] &&
                     !stage_mode && (({16'd0,k_group_r} + 32'd2) < {16'd0,k_words_r})) begin
            prefetch_kick <= 1'b1;
            prefetch_kick_k_group <= k_group_r + 2'd2;
            prefetch_kick_buffer <= compute_buffer_r;
        end else if (st_gemv_fill_panel_adv ||
                     ((state_r == ST_GEMV_B_FILL) && gemv_b_stream_enable_r &&
                      !gemv_panel_advance_pending_r && !gemv_bulk_stream_first_ready &&
                      gemv_next_panel_kick_pending_r &&
                      prefetch_valid_r[~compute_buffer_r] &&
                      (prefetch_state_r == PF_IDLE))) begin
            prefetch_kick <= 1'b1;
            prefetch_kick_k_group <= 16'd0;
            prefetch_kick_buffer <= 1'b1;
        end else if (stage_auto_kick) begin
            prefetch_kick <= 1'b1;
            prefetch_kick_k_group <= stage_next_k_r;
            prefetch_kick_buffer <= stage_next_k_r[0];
        end else begin
            prefetch_kick <= 1'b0;
        end
    end

    // Snapshot the raw accumulator tile and its epilogue configuration.
    // Apply the identical post-process function to four words at the line
    // writeback interface, avoiding 256 parallel variable shifts/saturators.
    // A launch in an abort cycle is never consumed because writeback is idle.
    integer ovl_i;
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            for (ovl_i = 0; ovl_i < 256; ovl_i = ovl_i + 1)
                matrix_overlap_accumulator_r[ovl_i] <= 64'sd0;
            matrix_overlap_shift_r <= 5'd0;
            matrix_overlap_activation_r <= 2'd0;
        end else if (matrix_overlap_launch) begin
            matrix_overlap_shift_r <= scale_shift_r;
            matrix_overlap_activation_r <= activation_r;
            for (ovl_i = 0; ovl_i < 256; ovl_i = ovl_i + 1)
                matrix_overlap_accumulator_r[ovl_i] <=
                    $signed(array_accumulator_vector[ovl_i*64 +: 64]);
        end
    end

    // Overlap writeback state (single sequential owner).
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            matrix_overlap_capture_pending_r <= 1'b0;
            matrix_overlap_wb_active_r <= 1'b0;
            matrix_overlap_dst_base_r <= 32'd0;
            matrix_overlap_row_stride_r <= 32'd0;
            matrix_overlap_write_row_r <= 4'd0;
            matrix_overlap_write_col_r <= 4'd0;
        end else begin
            if (overlap_abort_clear || main_idle_start) begin
                matrix_overlap_wb_active_r <= 1'b0;
                matrix_overlap_capture_pending_r <= 1'b0;
                if (main_idle_start) begin
                    matrix_overlap_write_row_r <= 4'd0;
                    matrix_overlap_write_col_r <= 4'd0;
                end
            end else begin
                if (matrix_overlap_launch) begin
                    matrix_overlap_dst_base_r <= dst_tile_base_r;
                    matrix_overlap_row_stride_r <= dst_row_stride_r;
                    matrix_overlap_write_row_r <= 4'd0;
                    matrix_overlap_write_col_r <= 4'd0;
                    matrix_overlap_wb_active_r <= 1'b1;
                end else if (matrix_overlap_write_accept && !matrix_overlap_write_fault) begin
                    if (matrix_overlap_write_row_r == 4'd15 &&
                        matrix_overlap_write_col_r == 4'd12) begin
                        matrix_overlap_wb_active_r <= 1'b0;
                    end else if (matrix_overlap_write_col_r == 4'd12) begin
                        matrix_overlap_write_col_r <= 4'd0;
                        matrix_overlap_write_row_r <= matrix_overlap_write_row_r + 1'b1;
                    end else begin
                        matrix_overlap_write_col_r <= matrix_overlap_write_col_r + 4'd4;
                    end
                end

                if (!main_fault_trap && st_mac_live && !gemv_kfold_r &&
                    (lane_r == 2'd3) && last_k_group && matrix_overlap_tile_eligible)
                    matrix_overlap_capture_pending_r <= 1'b1;
                else if (st_next_active && matrix_overlap_capture_pending_r)
                    matrix_overlap_capture_pending_r <= 1'b0;
            end
        end
    end

    // Output result and retired element counter (single sequential owner).
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            result <= 32'd0;
            element_count <= 32'd0;
        end else if (main_idle_start) begin
            element_count <= 32'd0;
        end else if (st_write_pingpong_commit) begin
            result <= {{24{fused_commit_data[127]}}, fused_commit_data[127:120]};
            element_count <= element_count +
                (fused_linearized_output_r ? 32'd4 : 32'd16);
        end else if (st_write_std_commit) begin
            result <= fused_requant_output ?
                {{24{fused_line_buffer_r[127]}}, fused_line_buffer_r[127:120]} :
                (line_store_eligible ? write_result3 : scalar_write_result);
            element_count <= element_count +
                (fused_requant_output ? (fused_linearized_output_r ? 32'd4 : 32'd16) :
                 (line_store_eligible ? 32'd4 : 32'd1));
        end else if (matrix_overlap_write_accept && !matrix_overlap_write_fault) begin
            result <= matrix_overlap_data_r[127:96];
            element_count <= element_count + 32'd4;
        end
    end

    // Cache validity / seen masks and GEMV stream validity (single sequential owner).
    integer cmeta_i, cslot_i;
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            a_cache_valid_r <= {A_TILE_CACHE_K_WORDS{1'b0}};
            gemv_b_cache_valid_r <= {A_TILE_CACHE_K_WORDS{1'b0}};
            gemv_a_stream_valid_r <= {A_TILE_CACHE_K_WORDS{1'b0}};
            for (cmeta_i = 0; cmeta_i < A_TILE_CACHE_K_WORDS; cmeta_i = cmeta_i + 1) begin
                a_cache_group_seen_r[cmeta_i] <= {ARRAY_GROUPS{1'b0}};
                gemv_b_cache_group_seen_r[cmeta_i] <= {ARRAY_GROUPS{1'b0}};
            end
            for (cslot_i = 0; cslot_i < 4; cslot_i = cslot_i + 1) begin
                gemm_b_tile_cache_valid_r[cslot_i] <= {A_TILE_CACHE_K_WORDS{1'b0}};
                gemm_b_tile_cache_tag_r[cslot_i] <= cslot_i;
                for (cmeta_i = 0; cmeta_i < A_TILE_CACHE_K_WORDS; cmeta_i = cmeta_i + 1)
                    gemm_b_cache_group_seen_r[cslot_i][cmeta_i] <= {ARRAY_GROUPS{1'b0}};
            end
        end else begin
            // A-tile cache valid/seen
            if (main_idle_start || st_next_row_advance || st_next_batch_advance) begin
                a_cache_valid_r <= {A_TILE_CACHE_K_WORDS{1'b0}};
                for (cmeta_i = 0; cmeta_i < A_TILE_CACHE_K_WORDS; cmeta_i = cmeta_i + 1)
                    a_cache_group_seen_r[cmeta_i] <= {ARRAY_GROUPS{1'b0}};
            end else if (a_cache_a_write_fire) begin
                a_cache_group_seen_r[response_k_group[3:0]][response_group] <= 1'b1;
                if (((a_cache_group_seen_r[response_k_group[3:0]] |
                      a_cache_response_group_mask) ==
                     a_cache_required_group_mask) &&
                    (response_group + 1'b1 >= a_group_count))
                    a_cache_valid_r[response_k_group[3:0]] <= 1'b1;
            end

            // GEMV B-tile cache valid/seen
            if (main_idle_start || st_mac_gemv_panel_reset || st_gemv_fill_panel_adv) begin
                gemv_b_cache_valid_r <= {A_TILE_CACHE_K_WORDS{1'b0}};
                for (cmeta_i = 0; cmeta_i < A_TILE_CACHE_K_WORDS; cmeta_i = cmeta_i + 1)
                    gemv_b_cache_group_seen_r[cmeta_i] <= {ARRAY_GROUPS{1'b0}};
            end else begin
                if (a_cache_b_write_fire && gemv_b_bulk_fill_r)
                    gemv_b_cache_group_seen_r[response_k_group[3:0]] <=
                        gemv_b_cache_group_seen_r[response_k_group[3:0]] |
                        ({{(ARRAY_GROUPS-1){1'b0}},1'b1} << response_group);
                if (!main_fault_trap && (state_r == ST_B_WAIT) &&
                    (read_outstanding_next == 0) && gemv_b_cache_allowed &&
                    (k_group_r < A_TILE_CACHE_K_WORDS))
                    gemv_b_cache_valid_r[k_group_r[3:0]] <= 1'b1;
                else if (busy && prefetch_complete && gemv_b_cache_allowed &&
                         (prefetch_k_group_r < A_TILE_CACHE_K_WORDS))
                    gemv_b_cache_valid_r[prefetch_k_group_r[3:0]] <= 1'b1;
                else if (a_cache_b_write_fire && gemv_b_bulk_fill_r &&
                         ((gemv_b_cache_group_seen_r[response_k_group[3:0]] |
                           ({{(ARRAY_GROUPS-1){1'b0}},1'b1} << response_group)) ==
                          gemv_response_b_group_mask))
                    gemv_b_cache_valid_r[response_k_group[3:0]] <= 1'b1;
            end

            // GEMM B-tile cache valid/seen/tag
            if (main_idle_start || st_next_batch_advance) begin
                for (cslot_i = 0; cslot_i < 4; cslot_i = cslot_i + 1) begin
                    gemm_b_tile_cache_valid_r[cslot_i] <= {A_TILE_CACHE_K_WORDS{1'b0}};
                    gemm_b_tile_cache_tag_r[cslot_i] <= cslot_i;
                    for (cmeta_i = 0; cmeta_i < A_TILE_CACHE_K_WORDS; cmeta_i = cmeta_i + 1)
                        gemm_b_cache_group_seen_r[cslot_i][cmeta_i] <= {ARRAY_GROUPS{1'b0}};
                end
            end else if (gemm_b_cache_write_fire) begin
                gemm_b_cache_group_seen_r[response_col_tile[1:0]][response_k_group[3:0]] <=
                    gemm_b_cache_group_seen_r[response_col_tile[1:0]][response_k_group[3:0]] |
                    ({{(ARRAY_GROUPS-1){1'b0}},1'b1} << response_group);
                if ((gemm_b_cache_group_seen_r[response_col_tile[1:0]][response_k_group[3:0]] |
                     ({{(ARRAY_GROUPS-1){1'b0}},1'b1} << response_group)) ==
                    gemm_b_cache_required_group_mask)
                    gemm_b_tile_cache_valid_r[response_col_tile[1:0]][response_k_group[3:0]] <= 1'b1;
            end

            // GEMV A-stream valid
            if (main_idle_start || st_gemv_fill_panel_adv) begin
                gemv_a_stream_valid_r <= {A_TILE_CACHE_K_WORDS{1'b0}};
            end else if (a_rsp_write_fire && gemv_b_bulk_fill_r &&
                         gemv_b_stream_enable_r &&
                         (response_k_group[1:0] == 2'b00) &&
                         (({29'd0,response_group} + 32'd1) >= a_group_count)) begin
                for (cmeta_i = 0; cmeta_i < A_TILE_CACHE_K_WORDS; cmeta_i = cmeta_i + 1) begin
                    if ((cmeta_i >= {16'd0,response_k_group}) &&
                        (cmeta_i < ({16'd0,response_k_group} + 32'd4)) &&
                        (cmeta_i < {16'd0,k_words_r}))
                        gemv_a_stream_valid_r[cmeta_i] <= 1'b1;
                end
            end
        end
    end

    // Tile-forwarding metadata (single sequential owner).
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            tile_forward_valid_r <= 1'b0;
            tile_forward_bank_r <= 1'b0;
            tile_forward_tag_base_r <= 32'd0;
            tile_forward_capture_active_r <= 1'b0;
            tile_forward_consume_active_r <= 1'b0;
            tile_forward_read_bank_r <= 1'b0;
            tile_forward_write_bank_r <= 1'b0;
            tile_forward_capture_mask_r <= 16'd0;
        end else if (main_idle_start) begin
            tile_forward_consume_active_r <= tile_forward_consume_request;
            tile_forward_read_bank_r <= tile_forward_bank_r;
            tile_forward_capture_active_r <= tile_forward_capture_request;
            tile_forward_write_bank_r <= tile_forward_valid_r ? ~tile_forward_bank_r : 1'b0;
            tile_forward_capture_mask_r <= 16'd0;
            if (!tile_forward_consume_request)
                tile_forward_valid_r <= 1'b0;
        end else if (!main_fault_trap && (state_r == ST_DONE) && !matrix_overlap_wb_active_r) begin
            if (tile_forward_capture_active_r &&
                (tile_forward_capture_mask_r == 16'hffff)) begin
                tile_forward_valid_r <= 1'b1;
                tile_forward_bank_r <= tile_forward_write_bank_r;
                tile_forward_tag_base_r <= dst_batch_base_r;
            end else if (tile_forward_consume_active_r || tile_forward_capture_active_r) begin
                tile_forward_valid_r <= 1'b0;
            end
            tile_forward_capture_active_r <= 1'b0;
            tile_forward_consume_active_r <= 1'b0;
        end else if (!main_fault_trap && (state_r == ST_ERROR)) begin
            tile_forward_valid_r <= 1'b0;
            tile_forward_capture_active_r <= 1'b0;
            tile_forward_consume_active_r <= 1'b0;
            tile_forward_capture_mask_r <= 16'd0;
        end else if (tile_forward_capture_fire) begin
            tile_forward_capture_mask_r[tile_forward_capture_line_index] <= 1'b1;
        end else if (tile_forward_capture_valid && !tile_forward_capture_ready) begin
            tile_forward_capture_active_r <= 1'b0;
            tile_forward_valid_r <= 1'b0;
        end
    end

    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            state_r <= ST_IDLE;
            busy <= 1'b0;
            done <= 1'b0;
            error <= 1'b0;
            error_code <= 4'd0;
            cycle_count <= 32'd0;
            perf_arbiter_stall_cycles <= 32'd0;
            perf_response_wait_cycles <= 32'd0;
            perf_writeback_wait_cycles <= 32'd0;
            perf_matrix_overlap_cycles <= 32'd0;
            perf_prefetch_a_req_cycles <= 32'd0;
            perf_prefetch_a_drain_cycles <= 32'd0;
            perf_prefetch_b_req_cycles <= 32'd0;
            perf_prefetch_b_drain_cycles <= 32'd0;
            perf_prefetch_overlap_cycles <= 32'd0;
            perf_prefetch_wait_cycles <= 32'd0;
            perf_prefetch_completed <= 32'd0;
            perf_a_tile_cache_hits <= 32'd0;
            perf_gemv_b_cache_hits <= 32'd0;
            perf_gemv_b_cache_reads_saved <= 32'd0;
            perf_gemm_b_cache_hits <= 32'd0;
            perf_gemm_b_cache_reads_saved <= 32'd0;
            perf_tile_forward_hits <= 32'd0;
            perf_tile_forward_reads_saved <= 32'd0;
            compute_buffer_r <= 1'b0;
            stage_hold_r <= 2'b00;
            stage_next_k_r <= 16'd0;
            for (reset_i = 0; reset_i < ARRAY_SIZE; reset_i = reset_i + 1) begin
                a_stage_words_r[reset_i] <= 32'd0;
                b_stage_words_r[reset_i] <= 32'd0;
            end
            prefetch_consume <= 1'b0;
            prefetch_consume_buffer <= 1'b0;
            read_outstanding_count <= {READ_FIFO_COUNT_WIDTH{1'b0}};
            bias_word_rd_pending_r <= 1'b0;
            read_fifo_wr_ptr <= {READ_FIFO_PTR_WIDTH{1'b0}};
            read_fifo_rd_ptr <= {READ_FIFO_PTR_WIDTH{1'b0}};
            perf_outstanding_highwater <= {READ_FIFO_COUNT_WIDTH{1'b0}};
            perf_fifo_full_cycles <= 32'd0;
            for (perf_i = 0; perf_i <= ST_GEMV_B_FILL; perf_i = perf_i + 1)
                perf_state_cycles[perf_i] <= 32'd0;
            m_r <= 16'd0;
            n_r <= 16'd0;
            k_words_r <= 16'd0;
            instance_count_r <= 32'd0;
            instance_r <= 32'd0;
            row_tile_r <= 16'd0;
            col_tile_r <= 16'd0;
            valid_rows_r <= 32'd0;
            valid_cols_r <= 32'd0;
            k_group_r <= 16'd0;
            lane_r <= 2'd0;
            mac_drain_r <= 1'b0;
            mac_drain_target_r <= 4'd0;
            read_group_r <= 3'd0;
            write_row_r <= {TILE_INDEX_WIDTH{1'b0}};
            write_col_r <= {TILE_INDEX_WIDTH{1'b0}};
            write_lane_r <= 2'd0;
            bias_index_r <= {(TILE_INDEX_WIDTH+1){1'b0}};
            transpose_a_r <= 1'b0;
            transpose_b_r <= 1'b0;
            bias_enable_r <= 1'b0;
            bias_loaded_r <= 1'b0;
            scale_shift_r <= 5'd0;
            activation_r <= 2'd0;
            requant_shift_r <= 5'd0;
            fused_output_r <= 1'b0;
            fused_linearized_output_r <= 1'b0;
            fused_linearized_line_index_r <= 2'd0;
            gemv_kfold_r <= 1'b0;
            gemv_b_bulk_fill_r <= 1'b0;
            gemv_b_panel_cached_r <= 1'b0;
            gemv_b_fill_next_panel_r <= 1'b0;
            gemv_b_stream_enable_r <= 1'b0;
            gemv_next_panel_kick_pending_r <= 1'b0;
            gemv_panel_advance_pending_r <= 1'b0;
            gemv_k_elements_r <= 16'd0;
            gemv_b_dst_overlap_r <= 1'b0;
            gemv_b_single_panel_r <= 1'b0;
            watchdog_limit_r <= 32'd0;
            a_batch_base_r <= 32'd0;
            b_batch_base_r <= 32'd0;
            dst_batch_base_r <= 32'd0;
            bias_batch_base_r <= 32'd0;
            a_tile_base_r <= 32'd0;
            b_tile_base_r <= 32'd0;
            dst_row_tile_base_r <= 32'd0;
            dst_tile_base_r <= 32'd0;
            dst_row_addr_r <= 32'd0;
            bias_tile_base_r <= 32'd0;
            src0_batch_stride_r <= 32'd0;
            src1_batch_stride_r <= 32'd0;
            dst_batch_stride_r <= 32'd0;
            dst_row_stride_r <= 32'd0;
            matrix_overlap_enabled_r <= 1'b0;
            fused_line_buffer_r <= 128'd0;
            fused_commit_pending_r <= 1'b0;
            fused_line_buffer1_r <= 128'd0;
            fused_line_addr0_r <= 32'd0;
            fused_line_addr1_r <= 32'd0;
            fused_line_full_r <= 2'b00;
            fused_pack_bank_r <= 1'b0;
            fused_commit_bank_r <= 1'b0;
            fused_pack_done_r <= 1'b0;
            for (reset_i = 0; reset_i < ARRAY_SIZE; reset_i = reset_i + 1) begin
                bias_words_r[reset_i] <= 32'sd0;
            end
            a_cache_base_r <= 32'd0;
        end else begin
            done <= 1'b0;
            prefetch_consume <= 1'b0;

            // GEMM operand staging: snapshot, buffer hold and the self-timed
            // prefetch of K group stage_next_k_r into buffer stage_next_k_r[0]
            // (K group g always lives in buffer g % 2).
            if (stage_capture)
                for (reset_i = 0; reset_i < ARRAY_SIZE; reset_i = reset_i + 1) begin
                    a_stage_words_r[reset_i] <=
                        a_tile_words_r[matrix_operand_source_buffer][reset_i];
                    b_stage_words_r[reset_i] <=
                        b_tile_words_r[matrix_operand_source_buffer][reset_i];
                end
            if ((state_r == ST_IDLE) || (state_r == ST_ERROR) ||
                (state_r == ST_ERROR_DRAIN)) begin
                stage_hold_r <= 2'b00;
                stage_next_k_r <= 16'd0;
            end else if ((state_r == ST_A_REQ) && (k_group_r == 16'd0)) begin
                stage_hold_r <= 2'b01;
                stage_next_k_r <= 16'd0;
            end else begin
                stage_hold_r <= stage_hold_next |
                    ((prefetch_kick && (prefetch_state_r == PF_IDLE)) ?
                     (2'b01 << prefetch_kick_buffer) : 2'b00);
                if (prefetch_kick)
                    stage_next_k_r <= prefetch_kick_k_group + 1'b1;
            end

            // The banked SPAD has no response ready or transaction ID. Keep
            // accepted Matrix metadata in order until each registered
            // response arrives. A response can coincide with a new accept.
            if (read_fifo_push) begin
                read_fifo_wr_ptr <= read_fifo_wr_next;
            end
            if (read_fifo_pop)
                read_fifo_rd_ptr <= read_fifo_rd_next;
            case ({read_fifo_push, read_fifo_pop})
                2'b10: read_outstanding_count <= read_outstanding_count + 1'b1;
                2'b01: read_outstanding_count <= read_outstanding_count - 1'b1;
                default: read_outstanding_count <= read_outstanding_count;
            endcase

            if (read_fifo_pop && response_bias && !bank_response_has_parity_error &&
                (state_r != ST_ERROR_DRAIN) && !abort && !watchdog_expired) begin
                bias_words_r[response_group*4+0] <= bank0_data;
                bias_words_r[response_group*4+1] <= bank1_data;
                bias_words_r[response_group*4+2] <= bank2_data;
                bias_words_r[response_group*4+3] <= bank3_data;
            end

            if ((state_r == ST_IDLE) && start)
                cycle_count <= 32'd0;
            else if (busy)
                cycle_count <= cycle_count + 1'b1;

            // Profile only while a command owns the controller. These
            // counters are observational: no counter feeds a ready, valid,
            // state transition, or arithmetic control signal.
            if ((state_r == ST_IDLE) && start) begin
                perf_arbiter_stall_cycles <= 32'd0;
                perf_response_wait_cycles <= 32'd0;
                perf_writeback_wait_cycles <= 32'd0;
                perf_matrix_overlap_cycles <= 32'd0;
                perf_prefetch_a_req_cycles <= 32'd0;
                perf_prefetch_a_drain_cycles <= 32'd0;
                perf_prefetch_b_req_cycles <= 32'd0;
                perf_prefetch_b_drain_cycles <= 32'd0;
                perf_prefetch_overlap_cycles <= 32'd0;
                perf_prefetch_wait_cycles <= 32'd0;
                perf_prefetch_completed <= 32'd0;
                perf_a_tile_cache_hits <= 32'd0;
                perf_gemv_b_cache_hits <= 32'd0;
                perf_gemv_b_cache_reads_saved <= 32'd0;
                perf_gemm_b_cache_hits <= 32'd0;
                perf_gemm_b_cache_reads_saved <= 32'd0;
                perf_tile_forward_hits <= 32'd0;
                perf_tile_forward_reads_saved <= 32'd0;
                perf_outstanding_highwater <= {READ_FIFO_COUNT_WIDTH{1'b0}};
                perf_fifo_full_cycles <= 32'd0;
                for (perf_i = 0; perf_i <= ST_GEMV_B_FILL; perf_i = perf_i + 1)
                    perf_state_cycles[perf_i] <= 32'd0;
            end else if (busy) begin
                if (state_r <= ST_GEMV_B_FILL)
                    perf_state_cycles[state_r] <=
                        perf_state_cycles[state_r] + 1'b1;
                if ((prefetch_state_r == PF_A_REQ) ||
                    (prefetch_direct_kick && banked_read_accept && !prefetch_direct_is_b))
                    perf_prefetch_a_req_cycles <=
                        perf_prefetch_a_req_cycles + 1'b1;
                if (prefetch_state_r == PF_A_DRAIN)
                    perf_prefetch_a_drain_cycles <=
                        perf_prefetch_a_drain_cycles + 1'b1;
                if ((prefetch_state_r == PF_B_REQ) ||
                    (prefetch_direct_kick && banked_read_accept && prefetch_direct_is_b))
                    perf_prefetch_b_req_cycles <=
                        perf_prefetch_b_req_cycles + 1'b1;
                if (prefetch_state_r == PF_B_DRAIN)
                    perf_prefetch_b_drain_cycles <=
                        perf_prefetch_b_drain_cycles + 1'b1;
                if (st_mac_live && prefetch_issue_active)
                    perf_prefetch_overlap_cycles <=
                        perf_prefetch_overlap_cycles + 1'b1;
                if (state_r == ST_PREFETCH_WAIT)
                    perf_prefetch_wait_cycles <=
                        perf_prefetch_wait_cycles + 1'b1;
                if (prefetch_complete)
                    perf_prefetch_completed <= perf_prefetch_completed + 1'b1;
                if (matrix_overlap_wb_active_r)
                    perf_matrix_overlap_cycles <=
                        perf_matrix_overlap_cycles + 1'b1;
                if (a_cache_initial_copy || a_cache_prefetch_copy)
                    perf_a_tile_cache_hits <= perf_a_tile_cache_hits + 1'b1;
                if (gemv_b_initial_copy || gemv_b_prefetch_copy) begin
                    perf_gemv_b_cache_hits <= perf_gemv_b_cache_hits +
                        (gemv_b_initial_copy ? 32'd1 : 32'd0) +
                        (gemv_b_prefetch_copy ? 32'd1 : 32'd0);
                    perf_gemv_b_cache_reads_saved <= perf_gemv_b_cache_reads_saved +
                        (gemv_b_initial_copy ? gemv_b_k_valid_lanes : 32'd0) +
                        (gemv_b_prefetch_copy ? gemv_b_prefetch_valid_lanes : 32'd0);
                end
                if (gemm_b_cache_initial_copy || gemm_b_cache_prefetch_copy) begin
                    perf_gemm_b_cache_hits <= perf_gemm_b_cache_hits +
                        (gemm_b_cache_initial_copy ? 32'd1 : 32'd0) +
                        (gemm_b_cache_prefetch_copy ? 32'd1 : 32'd0);
                    perf_gemm_b_cache_reads_saved <= perf_gemm_b_cache_reads_saved +
                        (gemm_b_cache_initial_copy ? b_group_count : 32'd0) +
                        (gemm_b_cache_prefetch_copy ? b_group_count : 32'd0);
                end
                if (tile_forward_a_copy && (col_tile_r == 0) && (k_group_r == 0))
                    perf_tile_forward_hits <= perf_tile_forward_hits + 1'b1;
                if ((tile_forward_prefetch_copy || tile_forward_a_copy) && (col_tile_r == 0))
                    perf_tile_forward_reads_saved <= perf_tile_forward_reads_saved +
                        (tile_forward_prefetch_copy ? a_group_count : 32'd0) +
                        (tile_forward_a_copy ? a_group_count : 32'd0);
                if (read_outstanding_next > perf_outstanding_highwater)
                    perf_outstanding_highwater <= read_outstanding_next;
                if (read_request_pending &&
                    (read_outstanding_count == MAX_OUTSTANDING_READS))
                    perf_fifo_full_cycles <= perf_fifo_full_cycles + 1'b1;
                if ((banked_read_valid && !banked_ready) ||
                    (spad_valid && !spad_ready) ||
                    (line_valid && !line_ready))
                    perf_arbiter_stall_cycles <=
                        perf_arbiter_stall_cycles + 1'b1;
                if ((((state_r == ST_A_REQ) || (state_r == ST_A_WAIT) ||
                      (state_r == ST_B_REQ) || (state_r == ST_B_WAIT)) &&
                     (read_outstanding_count != 0) && !banked_rsp_valid) ||
                    ((state_r == ST_BIAS_WAIT) &&
                     (bias_line_mode ?
                      ((read_outstanding_count != 0) && !banked_rsp_valid) :
                      !spad_rsp_valid)))
                    perf_response_wait_cycles <=
                        perf_response_wait_cycles + 1'b1;
                if (((state_r == ST_WRITE) && !output_write_accepted) ||
                    (matrix_overlap_wb_active_r && !line_ready))
                    perf_writeback_wait_cycles <=
                        perf_writeback_wait_cycles + 1'b1;
            end

            if ((state_r == ST_BIAS_REQ) && !bias_line_mode && spad_ready)
                bias_word_rd_pending_r <= 1'b1;
            else if (spad_rsp_valid)
                bias_word_rd_pending_r <= 1'b0;

            if (busy && abort && (state_r != ST_ERROR) &&
                (state_r != ST_ERROR_DRAIN)) begin
                error_code <= ERR_ABORT;
                state_r <= ST_ERROR_DRAIN;
            end else if (watchdog_expired && (state_r != ST_ERROR) &&
                         (state_r != ST_ERROR_DRAIN)) begin
                error_code <= ERR_WATCHDOG;
                state_r <= ST_ERROR_DRAIN;
            // The first sampled error stays the final cause (SPEC 4.2.2,
            // O2): once in ST_ERROR/ST_ERROR_DRAIN, a protection or parity
            // response of a read still in flight is only drained.
            end else if (banked_request_fault && (state_r != ST_ERROR) &&
                         (state_r != ST_ERROR_DRAIN)) begin
                error_code <= ERR_PROTECTION;
                state_r <= ST_ERROR_DRAIN;
            end else if (banked_response_fault && (state_r != ST_ERROR) &&
                         (state_r != ST_ERROR_DRAIN)) begin
                error_code <= ERR_PARITY;
                state_r <= ST_ERROR_DRAIN;
            end else if (banked_response_context_fault) begin
                error_code <= ERR_CONFIG;
                state_r <= ST_ERROR_DRAIN;
            end else if (matrix_overlap_write_fault) begin
                error_code <= ERR_PROTECTION;
                state_r <= ST_ERROR_DRAIN;
            end else begin
                case (state_r)
                    ST_IDLE: begin
                        busy <= 1'b0;
                        mac_drain_r <= 1'b0;
                        error <= 1'b0;
                        error_code <= 4'd0;
                        if (start) begin
                            m_r <= m_size;
                            n_r <= n_size;
                            k_words_r <= (op_mode == OP_TENSOR_GEMV_KFOLD) ?
                                k_words_kfold_padded[15:0] : k_words;
                            gemv_k_elements_r <=
                                (op_mode == OP_TENSOR_GEMV_KFOLD) ? k_words : 16'd0;
                            gemv_b_dst_overlap_r <= gemv_b_request_dst_overlap;
                            gemv_b_single_panel_r <= (m_size > 16'd4) && (n_size <= 16'd16);
                            instance_count_r <= (instance_count == 0) ?
                                                32'd1 : instance_count;
                            transpose_a_r <= transpose_a;
                            transpose_b_r <= transpose_b;
                            bias_enable_r <= bias_enable;
                            matrix_overlap_enabled_r <=
                                ENABLE_MATRIX_OUTPUT_OVERLAP &&
                                (ARRAY_SIZE == 16) &&
                                ((op_mode == OP_TENSOR_GEMM) ||
                                 (op_mode == OP_TENSOR_BATCH_GEMM)) &&
                                !bias_enable && !accumulate &&
                                (m_size[3:0] == 4'd0) &&
                                (n_size[3:0] == 4'd0) &&
                                (dst_base[3:0] == 4'd0) &&
                                ((instance_count <= 32'd1) ||
                                 (dst_batch_stride[3:0] == 4'd0));
                            scale_shift_r <= scale_shift;
                            activation_r <= activation;
                            requant_shift_r <= aux0[4:0];
                            fused_output_r <=
                                (op_mode == OP_TENSOR_GEMM_REQUANT_TILE_A);
                            fused_linearized_output_r <= fused_linearized_request;
                            fused_linearized_line_index_r <= 2'd0;
                            gemv_kfold_r <=
                                (op_mode == OP_TENSOR_GEMV_KFOLD);
                            gemv_b_stream_enable_r <=
                                (op_mode == OP_TENSOR_GEMV_KFOLD) &&
                                (m_size == 16'd1) &&
                                gemv_b_bulk_fill_request;
                            gemv_next_panel_kick_pending_r <= 1'b0;
                            gemv_panel_advance_pending_r <= 1'b0;
                            watchdog_limit_r <= watchdog_limit;
                            a_batch_base_r <= src0_base;
                            b_batch_base_r <= src1_base;
                            dst_batch_base_r <= dst_base;
                            bias_batch_base_r <= bias_base;
                            a_tile_base_r <= src0_base;
                            b_tile_base_r <= src1_base;
                            dst_row_tile_base_r <= dst_base;
                            dst_tile_base_r <= dst_base;
                            dst_row_addr_r <= dst_base;
                            bias_tile_base_r <= bias_base;
                            a_cache_base_r <= src0_base;
                            src0_batch_stride_r <= (src0_batch_stride == 0) ?
                                (({16'd0,m_size} >> 2) * {16'd0,k_words} * 32'd16) :
                                src0_batch_stride;
                            src1_batch_stride_r <= (src1_batch_stride == 0) ?
                                (({16'd0,n_size} >> 2) * {16'd0,k_words} * 32'd16) :
                                src1_batch_stride;
                            dst_batch_stride_r <= (dst_batch_stride == 0) ?
                                ({16'd0,m_size} * {16'd0,n_size} *
                                 (op_mode == OP_TENSOR_GEMM_REQUANT_TILE_A ?
                                  32'd1 : 32'd4)) :
                                dst_batch_stride;
                            dst_row_stride_r <= fused_linearized_request ?
                                                32'd16 :
                                                {14'd0,n_size,2'b00};
                            instance_r <= 32'd0;
                            row_tile_r <= 16'd0;
                            col_tile_r <= 16'd0;
                            valid_rows_r <= tile_valid_rows(m_size, 16'd0,
                                (op_mode == OP_TENSOR_GEMV_KFOLD));
                            valid_cols_r <= tile_valid_cols(n_size, 16'd0);
                            k_group_r <= 16'd0;
                            read_group_r <= 3'd0;
                            compute_buffer_r <= 1'b0;
                            write_row_r <= {TILE_INDEX_WIDTH{1'b0}};
                            write_col_r <= {TILE_INDEX_WIDTH{1'b0}};
                            write_lane_r <= 2'd0;
                            fused_commit_pending_r <= 1'b0;
                            fused_line_full_r <= 2'b00;
                            fused_pack_bank_r <= 1'b0;
                            fused_commit_bank_r <= 1'b0;
                            fused_pack_done_r <= 1'b0;
                            bias_index_r <= {(TILE_INDEX_WIDTH+1){1'b0}};
                            bias_loaded_r <= 1'b0;
                            busy <= 1'b1;
                            if (!valid_operation) begin
                                error_code <= ERR_OP;
                                state_r <= ST_ERROR;
                            end else if (invalid_dimensions || invalid_alignment ||
                                invalid_gemv_contract || invalid_accumulate ||
                                invalid_tile_forward_contract ||
                                ((op_mode == OP_TENSOR_GEMM_REQUANT_TILE_A) &&
                                 ((|dst_base[3:0]) ||
                                  ((dst_batch_stride != 0) &&
                                   (|dst_batch_stride[3:0]))))) begin
                                error_code <= ERR_CONFIG;
                                state_r <= ST_ERROR;
                            end else begin
                                state_r <= ST_A_REQ;
                                gemv_b_bulk_fill_r <= gemv_b_bulk_fill_request;
                                gemv_b_panel_cached_r <= 1'b0;
                                gemv_b_fill_next_panel_r <= 1'b0;
                                if (gemv_b_bulk_fill_request) begin
                                    state_r <= ST_GEMV_B_FILL;
                                end
                            end
                        end
                    end

                    ST_A_REQ: begin
                        if (gemv_a_line_reuse) begin
                            read_group_r <= 3'd0;
                            state_r <= gemv_b_cache_hit ? ST_PREP_MAC : ST_B_REQ;
                        end else if (tile_forward_a_copy) begin
                            read_group_r <= 3'd0;
                            state_r <= ST_B_REQ;
                        end else if (a_cache_initial_copy) begin
                            read_group_r <= 3'd0;
                            state_r <= ST_B_REQ;
                        end else if (banked_read_accept) begin
                            if (({29'd0,read_group_r} + 32'd1) >= a_group_count) begin
                                state_r <= ST_A_WAIT;
                            end else begin
                                read_group_r <= read_group_r + 1'b1;
                            end
                        end
                    end

                    ST_A_WAIT: begin
                        if (read_outstanding_next == 0) begin
                            read_group_r <= 3'd0;
                            if (gemv_b_cache_hit) begin
                                state_r <= ST_PREP_MAC;
                            end else begin
                                state_r <= ST_B_REQ;
                            end
                        end
                    end

                    ST_B_REQ: begin
                        if (gemm_b_cache_initial_copy) begin
                            read_group_r <= 3'd0;
                            if (bias_enable_r && !bias_loaded_r) begin
                                bias_index_r <= {(TILE_INDEX_WIDTH+1){1'b0}};
                                state_r <= ST_BIAS_REQ;
                            end else begin
                                state_r <= ST_PREP_MAC;
                            end
                        end else if (banked_read_accept) begin
                            if (({29'd0,read_group_r} + 32'd1) >= b_group_count) begin
                                state_r <= ST_B_WAIT;
                            end else begin
                                read_group_r <= read_group_r + 1'b1;
                            end
                        end
                    end

                    ST_B_WAIT: begin
                        if (read_outstanding_next == 0) begin
                            read_group_r <= 3'd0;
                            if (bias_enable_r && !bias_loaded_r) begin
                                bias_index_r <= {(TILE_INDEX_WIDTH+1){1'b0}};
                                state_r <= ST_BIAS_REQ;
                            end else begin
                                state_r <= ST_PREP_MAC;
                            end
                        end
                    end

                    ST_BIAS_REQ: begin
                        if (bias_line_mode) begin
                            if (bias_line_issue) begin
                                bias_index_r <= bias_index_r + 1'b1;
                                if (({{(32-TILE_INDEX_WIDTH-1){1'b0}},bias_index_r} +
                                     32'd1) >= bias_line_count)
                                    state_r <= ST_BIAS_WAIT;
                            end
                        end else if (spad_ready) begin
                            if (spad_protection_error) begin
                                // the denied read still returns a response and
                                // banked prefetch reads may be in flight:
                                // drain both before completing
                                error_code <= ERR_PROTECTION;
                                state_r <= ST_ERROR_DRAIN;
                            end else begin
                                state_r <= ST_BIAS_WAIT;
                            end
                        end
                    end

                    ST_BIAS_WAIT: begin
                        if (bias_line_mode) begin
                            if (read_outstanding_next == 0) begin
                                bias_loaded_r <= 1'b1;
                                state_r <= ST_PREP_MAC;
                            end
                        end else if (spad_rsp_valid) begin
                            if (spad_parity_error) begin
                                error_code <= ERR_PARITY;
                                state_r <= ST_ERROR_DRAIN;
                            end else begin
                                bias_words_r[bias_index_r] <= spad_rdata;
                                if (({27'd0,bias_index_r} + 32'd1) < valid_cols) begin
                                    bias_index_r <= bias_index_r + 1'b1;
                                    state_r <= ST_BIAS_REQ;
                                end else begin
                                    bias_loaded_r <= 1'b1;
                                    state_r <= ST_PREP_MAC;
                                end
                            end
                        end
                    end

                    ST_PREP_MAC: begin
                        lane_r <= 2'd0;
                        state_r <= ST_MAC;
                    end

                    ST_MAC: begin
                        if (mac_drain_r) begin
                            // last products are accumulated this cycle
                            mac_drain_r <= 1'b0;
                            state_r <= mac_drain_target_r;
                        end else begin
                            if (gemv_kfold_r) begin
                                if (last_k_group) begin
                                    write_row_r <= {TILE_INDEX_WIDTH{1'b0}};
                                    write_col_r <= {TILE_INDEX_WIDTH{1'b0}};
                                    write_lane_r <= 2'd0;
                                    dst_row_addr_r <= dst_tile_base_r;
                                    if (!gemv_b_stream_enable_r &&
                                        gemv_b_panel_cached_r &&
                                        (({16'd0,col_tile_r} + 32'd1) <
                                         n_tile_count)) begin
                                        gemv_b_bulk_fill_r <= 1'b1;
                                        gemv_b_panel_cached_r <= 1'b0;
                                        gemv_b_fill_next_panel_r <= 1'b1;
                                    end
                                    mac_drain_r <= 1'b1; mac_drain_target_r <= ST_WRITE;
                                end else if (gemv_b_panel_cached_r) begin
                                    if (!gemv_b_stream_enable_r ||
                                        gemv_bulk_stream_next_ready) begin
                                        k_group_r <= k_group_r + 1'b1;
                                        compute_buffer_r <= ~compute_buffer_r;
                                        read_group_r <= 3'd0;
                                        state_r <= ST_MAC;
                                    end else begin
                                        read_group_r <= 3'd0;
                                        state_r <= ST_PREFETCH_WAIT;
                                    end
                                end else if (!ENABLE_NEXT_K_PREFETCH) begin
                                    k_group_r <= k_group_r + 1'b1;
                                    compute_buffer_r <= 1'b0;
                                    read_group_r <= 3'd0;
                                    state_r <= ST_A_REQ;
                                end else if (prefetch_valid_r[~compute_buffer_r]) begin
                                    k_group_r <= k_group_r + 1'b1;
                                    compute_buffer_r <= ~compute_buffer_r;
                                    prefetch_consume <= 1'b1;
                                    prefetch_consume_buffer <= ~compute_buffer_r;
                                    read_group_r <= 3'd0;
                                    state_r <= ST_MAC;
                                end else begin
                                    read_group_r <= 3'd0;
                                    state_r <= ST_PREFETCH_WAIT;
                                end
                            end else if (lane_r == 2'd3) begin
                                lane_r <= 2'd0;
                                if (last_k_group) begin
                                    write_row_r <= {TILE_INDEX_WIDTH{1'b0}};
                                    write_col_r <= {TILE_INDEX_WIDTH{1'b0}};
                                    write_lane_r <= 2'd0;
                                    dst_row_addr_r <= dst_tile_base_r;
                                    if (matrix_overlap_tile_eligible) begin
                                        mac_drain_r <= 1'b1; mac_drain_target_r <= ST_NEXT;
                                    end else begin
                                        mac_drain_r <= 1'b1; mac_drain_target_r <= ST_WRITE;
                                    end
                                end else if (!ENABLE_NEXT_K_PREFETCH) begin
                                    k_group_r <= k_group_r + 1'b1;
                                    compute_buffer_r <= 1'b0;
                                    read_group_r <= 3'd0;
                                    state_r <= ST_A_REQ;
                                end else if (prefetch_valid_r[~compute_buffer_r]) begin
                                    k_group_r <= k_group_r + 1'b1;
                                    compute_buffer_r <= ~compute_buffer_r;
                                    prefetch_consume <= 1'b1;
                                    prefetch_consume_buffer <= ~compute_buffer_r;
                                    read_group_r <= 3'd0;
                                    state_r <= ST_MAC;
                                end else begin
                                    read_group_r <= 3'd0;
                                    state_r <= ST_PREFETCH_WAIT;
                                end
                            end else begin
                                lane_r <= lane_r + 1'b1;
                            end
                        end
                    end

                    ST_PREFETCH_WAIT: begin
                        if (gemv_b_stream_enable_r &&
                            gemv_b_panel_cached_r &&
                            gemv_bulk_stream_next_ready) begin
                            k_group_r <= k_group_r + 1'b1;
                            compute_buffer_r <= ~compute_buffer_r;
                            read_group_r <= 3'd0;
                            state_r <= ST_MAC;
                        end else if (!ENABLE_NEXT_K_PREFETCH) begin
                            k_group_r <= k_group_r + 1'b1;
                            compute_buffer_r <= 1'b0;
                            read_group_r <= 3'd0;
                            state_r <= ST_A_REQ;
                        end else if (prefetch_valid_r[~compute_buffer_r]) begin
                            k_group_r <= k_group_r + 1'b1;
                            compute_buffer_r <= ~compute_buffer_r;
                            prefetch_consume <= 1'b1;
                            prefetch_consume_buffer <= ~compute_buffer_r;
                            read_group_r <= 3'd0;
                            state_r <= ST_MAC;
                        end
                    end

                    ST_GEMV_B_FILL: begin
                        if (gemv_b_stream_enable_r) begin
                            if (gemv_panel_advance_pending_r &&
                                (prefetch_state_r == PF_IDLE) &&
                                (read_outstanding_next == 0)) begin
                                // Keep the active panel identity stable until
                                // every accepted read response has drained.
                                // Then advance the context before issuing the
                                // next panel's first request.
                                col_tile_r <= col_tile_r + 1'b1;
                                valid_cols_r <= tile_valid_cols(n_r, col_tile_r + 1'b1);
                                dst_tile_base_r <= dst_tile_base_r +
                                    (ARRAY_SIZE * 4);
                                dst_row_addr_r <= dst_row_tile_base_r +
                                    (ARRAY_SIZE * 4);
                                bias_tile_base_r <= bias_tile_base_r +
                                    (ARRAY_SIZE * 4);
                                bias_loaded_r <= 1'b0;
                                gemv_b_panel_cached_r <= 1'b0;
                                gemv_b_fill_next_panel_r <= 1'b0;
                                if (prefetch_valid_r[~compute_buffer_r]) begin
                                    prefetch_consume <= 1'b1;
                                    prefetch_consume_buffer <=
                                        ~compute_buffer_r;
                                end
                                gemv_panel_advance_pending_r <= 1'b0;
                            end else if (!gemv_panel_advance_pending_r &&
                                         gemv_bulk_stream_first_ready) begin
                                if (prefetch_valid_r[~compute_buffer_r]) begin
                                    prefetch_consume <= 1'b1;
                                    prefetch_consume_buffer <=
                                        ~compute_buffer_r;
                                end
                                gemv_b_panel_cached_r <= 1'b1;
                                gemv_b_fill_next_panel_r <= 1'b0;
                                k_group_r <= 16'd0;
                                compute_buffer_r <= 1'b0;
                                read_group_r <= 3'd0;
                                state_r <= ST_MAC;
                            end else if (!gemv_panel_advance_pending_r &&
                                         gemv_next_panel_kick_pending_r &&
                                         prefetch_valid_r[~compute_buffer_r] &&
                                         (prefetch_state_r == PF_IDLE)) begin
                                prefetch_consume <= 1'b1;
                                prefetch_consume_buffer <= ~compute_buffer_r;
                                gemv_next_panel_kick_pending_r <= 1'b0;
                            end
                        end else if (prefetch_valid_r[~compute_buffer_r]) begin
                            prefetch_consume <= 1'b1;
                            prefetch_consume_buffer <= ~compute_buffer_r;
                            gemv_b_bulk_fill_r <= 1'b0;
                            gemv_b_panel_cached_r <= 1'b1;
                            gemv_b_fill_next_panel_r <= 1'b0;
                            k_group_r <= 16'd0;
                            compute_buffer_r <= 1'b0;
                            read_group_r <= 3'd0;
                            state_r <= ST_MAC;
                        end
                    end

                    ST_WRITE: begin
                        if (fused_pingpong) begin
                            // Protection failure at the head wins over local
                            // packing. No younger line is offered or retired.
                            if (output_write_accepted && output_write_has_protection_error) begin
                                fused_line_full_r <= 2'b00;
                                error_code <= ERR_PROTECTION;
                                state_r <= ST_ERROR;
                            end else begin
                                fused_line_full_r[0] <=
                                    (!fused_pack_done_r && !fused_line_full_r[fused_pack_bank_r] &&
                                     ((fused_linearized_full_row && write_col_r == 12) ||
                                      (!fused_linearized_full_row && write_lane_r == 3)) &&
                                     !fused_pack_bank_r) ? 1'b1 :
                                    (output_write_accepted && !fused_commit_bank_r) ? 1'b0 :
                                    fused_line_full_r[0];
                                fused_line_full_r[1] <=
                                    (!fused_pack_done_r && !fused_line_full_r[fused_pack_bank_r] &&
                                     ((fused_linearized_full_row && write_col_r == 12) ||
                                      (!fused_linearized_full_row && write_lane_r == 3)) &&
                                     fused_pack_bank_r) ? 1'b1 :
                                    (output_write_accepted && fused_commit_bank_r) ? 1'b0 :
                                    fused_line_full_r[1];
                                if (output_write_accepted) begin
                                    fused_commit_bank_r <= ~fused_commit_bank_r;
                                    // The final commit is the drain barrier.
                                    // Only ST_NEXT may clear the accumulator.
                                    if (fused_pack_done_r &&
                                        !fused_line_full_r[~fused_commit_bank_r])
                                        state_r <= ST_NEXT;
                                end
                                if (!fused_pack_done_r && !fused_line_full_r[fused_pack_bank_r]) begin
                                    if (fused_pack_bank_r)
                                        fused_line_buffer1_r[(fused_linearized_full_row ?
                                            {write_col_r[3:2],5'b0} : {write_lane_r,5'b0}) +: 32] <= fused_word_current;
                                    else
                                        fused_line_buffer_r[(fused_linearized_full_row ?
                                            {write_col_r[3:2],5'b0} : {write_lane_r,5'b0}) +: 32] <= fused_word_current;
                                    if ((fused_linearized_full_row && write_col_r == 12) ||
                                        (!fused_linearized_full_row && write_lane_r == 3)) begin
                                        if (fused_pack_bank_r)
                                            fused_line_addr1_r <= fused_linearized_full_row ?
                                                fused_linearized_line_addr : write_row_addr;
                                        else
                                            fused_line_addr0_r <= fused_linearized_full_row ?
                                                fused_linearized_line_addr : write_row_addr;
                                        fused_pack_bank_r <= ~fused_pack_bank_r;
                                        if (fused_linearized_full_row) begin
                                            write_col_r <= 0;
                                            if (write_lane_r != 3) write_lane_r <= write_lane_r + 1'b1;
                                            else begin
                                                write_lane_r <= 0;
                                                if (write_row_r == 12) fused_pack_done_r <= 1'b1;
                                                else begin
                                                    write_row_r <= write_row_r + 4;
                                                    dst_row_addr_r <= dst_row_addr_r + (dst_row_stride_r << 2);
                                                end
                                            end
                                        end else begin
                                            write_lane_r <= 0;
                                            if (write_col_r != 12) write_col_r <= write_col_r + 4;
                                            else begin
                                                write_col_r <= 0;
                                                if (write_row_r == 12) fused_pack_done_r <= 1'b1;
                                                else begin
                                                    write_row_r <= write_row_r + 4;
                                                    dst_row_addr_r <= dst_row_addr_r + dst_row_stride_r;
                                                end
                                            end
                                        end
                                    end else if (fused_linearized_full_row)
                                        write_col_r <= write_col_r + 4;
                                    else write_lane_r <= write_lane_r + 1'b1;
                                end
                            end
                        end else if (!line_store_eligible && !scalar_output_valid) begin
                            write_lane_r <= 2'd0;
                            if (({28'd0,write_col_r} + 32'd4) < valid_cols) begin
                                write_col_r <= write_col_r + 4;
                            end else if (({28'd0,write_row_r} + 32'd1) < valid_rows) begin
                                write_col_r <= {TILE_INDEX_WIDTH{1'b0}};
                                write_row_r <= write_row_r + 1'b1;
                                dst_row_addr_r <= dst_row_addr_r + dst_row_stride_r;
                            end else begin
                                state_r <= ST_NEXT;
                            end
                        end else if (fused_requant_output && !fused_commit_pending_r) begin
                            if (fused_linearized_full_row) begin
                                fused_line_buffer_r[write_col_r[3:2]*32 +: 32] <=
                                    fused_word_current;
                                if (({16'd0,write_col_r} + 32'd4) < valid_cols)
                                    write_col_r <= write_col_r + 4;
                                else
                                    fused_commit_pending_r <= 1'b1;
                            end else begin
                                fused_line_buffer_r[write_lane_r*32 +: 32] <=
                                    fused_word_current;
                                if (write_lane_r == 2'd3)
                                    fused_commit_pending_r <= 1'b1;
                                else
                                    write_lane_r <= write_lane_r + 1'b1;
                            end
                        end else if (output_write_accepted) begin
                            if (output_write_has_protection_error) begin
                                error_code <= ERR_PROTECTION;
                                state_r <= ST_ERROR;
                            end else begin
                                if (fused_requant_output) begin
                                    if (fused_linearized_full_row) begin
                                        fused_commit_pending_r <= 1'b0;
                                        write_col_r <= {TILE_INDEX_WIDTH{1'b0}};
                                        if (write_lane_r != 2'd3) begin
                                            write_lane_r <= write_lane_r + 1'b1;
                                        end else begin
                                            write_lane_r <= 2'd0;
                                            if (({28'd0,write_row_r} + 32'd4) < valid_rows) begin
                                                write_row_r <= write_row_r + 4;
                                                dst_row_addr_r <= dst_row_addr_r +
                                                    (dst_row_stride_r << 2);
                                            end else begin
                                                state_r <= ST_NEXT;
                                            end
                                        end
                                    end else if (fused_linearized_output_r &&
                                        (fused_linearized_line_index_r != 2'd3)) begin
                                        fused_linearized_line_index_r <=
                                            fused_linearized_line_index_r + 1'b1;
                                    end else begin
                                        fused_commit_pending_r <= 1'b0;
                                        fused_linearized_line_index_r <= 2'd0;
                                        write_lane_r <= 2'd0;
                                        if (({28'd0,write_col_r} + 32'd4) < valid_cols) begin
                                            write_col_r <= write_col_r + 4;
                                        end else if (({28'd0,write_row_r} + 32'd4) < valid_rows) begin
                                            write_col_r <= {TILE_INDEX_WIDTH{1'b0}};
                                            write_row_r <= write_row_r + 4;
                                            dst_row_addr_r <= dst_row_addr_r +
                                                (fused_linearized_output_r ?
                                                 (dst_row_stride_r << 2) :
                                                 dst_row_stride_r);
                                        end else begin
                                            state_r <= ST_NEXT;
                                        end
                                    end
                                end else if (!line_store_eligible && (write_lane_r != 2'd3)) begin
                                    write_lane_r <= write_lane_r + 1'b1;
                                end else begin
                                    write_lane_r <= 2'd0;
                                    if (({28'd0,write_col_r} + 32'd4) < valid_cols) begin
                                        write_col_r <= write_col_r + 4;
                                    end else if (({28'd0,write_row_r} + 32'd1) < valid_rows) begin
                                        write_col_r <= {TILE_INDEX_WIDTH{1'b0}};
                                        write_row_r <= write_row_r + 1'b1;
                                        dst_row_addr_r <= dst_row_addr_r + dst_row_stride_r;
                                    end else if (gemv_cached_last_write) begin
                                        k_group_r <= 16'd0;
                                        read_group_r <= 3'd0;
                                        compute_buffer_r <= 1'b0;
                                        write_row_r <= {TILE_INDEX_WIDTH{1'b0}};
                                        write_col_r <= {TILE_INDEX_WIDTH{1'b0}};
                                        write_lane_r <= 2'd0;
                                        if (gemv_b_stream_enable_r) begin
                                            gemv_panel_advance_pending_r <= 1'b1;
                                            gemv_next_panel_kick_pending_r <=
                                                1'b0;
                                        end else begin
                                            gemv_b_fill_next_panel_r <= 1'b0;
                                        end
                                        state_r <= ST_GEMV_B_FILL;
                                    end else begin
                                        state_r <= ST_NEXT;
                                    end
                                end
                            end
                        end
                    end

                    ST_NEXT: begin
                        if (matrix_overlap_capture_pending_r &&
                            matrix_overlap_wb_active_r) begin
                            // Keep the accumulator intact until the sole
                            // output buffer becomes available.
                        end else begin
                        fused_line_full_r <= 2'b00;
                        fused_pack_bank_r <= 1'b0;
                        fused_commit_bank_r <= 1'b0;
                        fused_pack_done_r <= 1'b0;
                        k_group_r <= 16'd0;
                        read_group_r <= 3'd0;
                        lane_r <= 2'd0;
                        compute_buffer_r <= 1'b0;
                        write_lane_r <= 2'd0;
                        fused_commit_pending_r <= 1'b0;
                        bias_loaded_r <= 1'b0;
                        if ((({16'd0,col_tile_r} + 32'd1) < n_tile_count) &&
                            gemv_b_bulk_fill_r && gemv_b_stream_enable_r) begin
                            // Streamed B bulk fill: hand the panel advance
                            // to ST_GEMV_B_FILL, as the cached last write
                            // does, so the panel cache is invalidated and
                            // the next panel's first B group is kicked
                            // after every read has drained.
                            gemv_panel_advance_pending_r <= 1'b1;
                            gemv_next_panel_kick_pending_r <= 1'b0;
                            state_r <= ST_GEMV_B_FILL;
                        end else if (({16'd0,col_tile_r} + 32'd1) < n_tile_count) begin
                            col_tile_r <= col_tile_r + 1'b1;
                            valid_cols_r <= tile_valid_cols(n_r, col_tile_r + 1'b1);
                            if (!gemv_kfold_r)
                                b_tile_base_r <=
                                    b_tile_base_r + matrix_tile_span_bytes;
                            dst_tile_base_r <= dst_tile_base_r + (ARRAY_SIZE * 4);
                            dst_row_addr_r <= dst_row_tile_base_r;
                            bias_tile_base_r <= bias_tile_base_r + (ARRAY_SIZE * 4);
                            if (gemv_b_bulk_fill_r) begin
                                gemv_b_fill_next_panel_r <= 1'b0;
                                state_r <= ST_GEMV_B_FILL;
                            end else begin
                                state_r <= ST_A_REQ;
                            end
                        end else if (({16'd0,row_tile_r} + 32'd1) < m_tile_count) begin
                            row_tile_r <= row_tile_r + 1'b1;
                            col_tile_r <= 16'd0;
                            valid_rows_r <= tile_valid_rows(m_r, row_tile_r + 1'b1,
                                                            gemv_kfold_r);
                            valid_cols_r <= tile_valid_cols(n_r, 16'd0);
                            a_tile_base_r <= a_tile_base_r +
                                (gemv_kfold_r ? (gemv_a_row_stride << 2) :
                                                matrix_tile_span_bytes);
                            a_cache_base_r <= a_tile_base_r +
                                (gemv_kfold_r ? (gemv_a_row_stride << 2) :
                                                matrix_tile_span_bytes);
                            b_tile_base_r <= b_batch_base_r;
                            dst_row_tile_base_r <= dst_row_tile_base_r +
                                dst_row_tile_step;
                            dst_tile_base_r <= dst_row_tile_base_r +
                                dst_row_tile_step;
                            dst_row_addr_r <= dst_row_tile_base_r +
                                dst_row_tile_step;
                            bias_tile_base_r <= bias_batch_base_r;
                            state_r <= ST_A_REQ;
                        end else if ((instance_r + 1'b1) < instance_count_r) begin
                            instance_r <= instance_r + 1'b1;
                            row_tile_r <= 16'd0;
                            col_tile_r <= 16'd0;
                            valid_rows_r <= tile_valid_rows(m_r, 16'd0, gemv_kfold_r);
                            valid_cols_r <= tile_valid_cols(n_r, 16'd0);
                            a_batch_base_r <= a_batch_base_r + src0_batch_stride_r;
                            b_batch_base_r <= b_batch_base_r + src1_batch_stride_r;
                            dst_batch_base_r <= dst_batch_base_r + dst_batch_stride_r;
                            a_tile_base_r <= a_batch_base_r + src0_batch_stride_r;
                            a_cache_base_r <= a_batch_base_r + src0_batch_stride_r;
                            b_tile_base_r <= b_batch_base_r + src1_batch_stride_r;
                            dst_row_tile_base_r <= dst_batch_base_r + dst_batch_stride_r;
                            dst_tile_base_r <= dst_batch_base_r + dst_batch_stride_r;
                            dst_row_addr_r <= dst_batch_base_r + dst_batch_stride_r;
                            bias_tile_base_r <= bias_batch_base_r;
                            state_r <= ST_A_REQ;
                        end else begin
                            state_r <= ST_DONE;
                        end
                        end
                    end

                    ST_DONE: begin
                        if (matrix_overlap_wb_active_r) begin
                            // Completion is the writeback drain barrier.
                        end else begin
                        busy <= 1'b0;
                        done <= 1'b1;
                        error <= 1'b0;
                        state_r <= ST_IDLE;
                        end
                    end

                    ST_ERROR: begin
                        busy <= 1'b0;
                        done <= 1'b1;
                        error <= 1'b1;
                        state_r <= ST_IDLE;
                    end

                    ST_ERROR_DRAIN: begin
                        if ((read_outstanding_next == 0) && !bias_word_rd_pending_r)
                            state_r <= ST_ERROR;
                    end

                    default: state_r <= ST_IDLE;
                endcase
            end
        end
    end

endmodule
