`timescale 1ns / 1ps

// Unified payload DMA for the NMAForge AI accelerator.
//
// The external data path is 128-bit AXI4.  Reads use IDs 1..4 and a per-ID
// burst buffer, so completed bursts may return out of order.  Writes use IDs
// 8..11; AXI4 write data remains ordered, while B responses may return in any
// order.  Both directions issue up to MAX_BURST_BEATS beats per burst and
// split requests at 4-KiB boundaries.
//
// One-dimensional, strided two-dimensional, gather-load, and tile traffic all
// use this module.  Word-aligned external rows are accepted: short 32-bit
// alignment beats are emitted until a 16-byte boundary is reached, after which
// the transfer automatically uses 128-bit bursts.  A partial final line is
// represented by a full 128-bit read beat or by WSTRB on writes.
module ai_axi128_dma #(
    parameter integer MAX_OUTSTANDING = 4,
    parameter integer MAX_BURST_BEATS = 16,
    parameter integer AXI_ADDR_WIDTH = 64
)(
    input  wire         clk,
    input  wire         resetn,
    input  wire         start,
    input  wire         abort,
    input  wire         store,
    input  wire [AXI_ADDR_WIDTH-1:0] ext_addr,
    input  wire [31:0]  spad_addr,
    input  wire [15:0]  length_words,
    input  wire [15:0]  row_words,
    input  wire [15:0]  row_count,
    input  wire [31:0]  ext_stride,
    input  wire [31:0]  spad_stride,
    input  wire         gather_enable,
    input  wire [31:0]  gather_index_base,
    input  wire [2:0]   read_outstanding,
    // INT4 block-exponent expansion (loads only, 1D): every 256-byte
    // super-block is one exponent beat (32 x 4-bit shifts) plus 15 data beats
    // of packed signed INT4. Each data beat becomes two 16-byte SPAD lines,
    // byte i = sat8(sext4(nibble i) << shift[line]). length_words counts
    // source words and must be a multiple of 64; ext_addr is 256-byte and
    // spad_addr 16-byte aligned. One super-block writes 30 lines (480 bytes).
    input  wire         expand_i4,
    output reg          busy,
    output reg          done,
    output reg          error,
    output reg  [3:0]   error_code,

    output wire         spad_valid,
    output wire         spad_write,
    output wire [31:0]  spad_addr_o,
    output wire [31:0]  spad_wdata,
    input  wire         spad_ready,
    input  wire         spad_rsp_valid,
    input  wire [31:0]  spad_rdata,
    input  wire         spad_req_error,
    input  wire         spad_rsp_error,
    output wire         spad_line_valid,
    output wire         spad_line_write,
    output wire [31:0]  spad_line_addr,
    output wire [127:0] spad_line_wdata,
    output wire [15:0]  spad_line_wstrb,
    input  wire         spad_line_ready,
    input  wire         spad_line_rsp_valid,
    input  wire [127:0] spad_line_rdata,
    input  wire         spad_line_req_error,
    input  wire         spad_line_rsp_error,
    input  wire [3:0]   spad_line_parity_error,

    output reg  [3:0]   m_axi_arid,
    output reg          m_axi_arvalid,
    output reg  [AXI_ADDR_WIDTH-1:0] m_axi_araddr,
    output reg  [7:0]   m_axi_arlen,
    output reg  [2:0]   m_axi_arsize,
    output wire [1:0]   m_axi_arburst,
    input  wire         m_axi_arready,
    input  wire [3:0]   m_axi_rid,
    input  wire [127:0] m_axi_rdata,
    input  wire [1:0]   m_axi_rresp,
    input  wire         m_axi_rvalid,
    input  wire         m_axi_rlast,
    output wire         m_axi_rready,

    output reg  [3:0]   m_axi_awid,
    output reg          m_axi_awvalid,
    output reg  [AXI_ADDR_WIDTH-1:0] m_axi_awaddr,
    output reg  [7:0]   m_axi_awlen,
    output reg  [2:0]   m_axi_awsize,
    output wire [1:0]   m_axi_awburst,
    input  wire         m_axi_awready,
    output reg          m_axi_wvalid,
    output reg  [127:0] m_axi_wdata,
    output reg  [15:0]  m_axi_wstrb,
    output wire         m_axi_wlast,
    input  wire         m_axi_wready,
    input  wire [3:0]   m_axi_bid,
    input  wire [1:0]   m_axi_bresp,
    input  wire         m_axi_bvalid,
    output wire         m_axi_bready,

    output wire [2:0]   rd_outstanding,
    output wire [2:0]   rd_highwater,
    output reg  [4:0]   r_beat_bytes,
    output reg  [4:0]   w_beat_bytes
);
    localparam [2:0] AXI_SIZE_32 = 3'd2;
    localparam [2:0] AXI_SIZE_128 = 3'd4;
    localparam [1:0] AXI_BURST_INCR = 2'b01;
    localparam [1:0] AXI_RESP_OKAY = 2'b00;
    // Read and write IDs use separate four-entry windows.  Keep the windows
    // named because response-ID decoding is part of the DMA correctness
    // contract, especially while abort drains accepted transactions.
    localparam [3:0] READ_ID_FIRST  = 4'd1;
    localparam [3:0] READ_ID_LAST   = 4'd4;
    localparam [3:0] WRITE_ID_FIRST = 4'd8;
    localparam [3:0] WRITE_ID_LAST  = 4'd11;
    localparam [3:0] ERR_NONE=4'd0, ERR_CONFIG=4'd1, ERR_AXI_RD=4'd2,
                     ERR_AXI_WR=4'd3, ERR_SPAD=4'd4, ERR_ABORT=4'd5;
    localparam [3:0] ST_IDLE=4'd0, ST_READ=4'd1, ST_WRITE_PLAN=4'd2,
                     ST_WRITE_GATHER=4'd3, ST_WRITE_AW=4'd4, ST_WRITE_W=4'd5,
                     ST_WRITE_DRAIN=4'd6, ST_DONE=4'd7, ST_ERROR=4'd8,
                     // Abort is not allowed to discard an AXI read response.
                     // This state accepts every already-issued read through
                     // RLAST, without committing it to scratchpad.
                     ST_ABORT_READ=4'd9;

    reg [3:0] state_r;
    reg       expand_r;
    reg [2:0] read_limit_r;
    reg [2:0] rd_highwater_r;
    reg       abort_pending_r;

    // Common row/burst planner.  row_count==0 denotes a one-dimensional job.
    reg [AXI_ADDR_WIDTH-1:0] plan_ext_r, plan_row_ext_r;
    reg [31:0] plan_spad_r, plan_row_spad_r;
    reg [15:0] plan_remaining_r, plan_rows_remaining_r;
    reg [15:0] row_words_r;
    reg [31:0] ext_stride_r, spad_stride_r;
    reg        planner_done_r;
    reg        gather_enable_r, gather_need_index_r, gather_wait_rsp_r;
    reg [31:0] gather_index_base_r;
    reg [15:0] gather_row_index_r;

    // Four tagged read-burst slots.  The data RAM is statically sized for four
    // IDs; MAX_OUTSTANDING controls admission and is clamped to that range.
    reg [3:0]  rd_slot_valid_r;
    reg [3:0]  rd_slot_complete_r;
    localparam integer BEAT_W = $clog2(MAX_BURST_BEATS+1);
    reg [BEAT_W-1:0] rd_slot_expected_r [0:3];
    reg [BEAT_W-1:0] rd_slot_received_r [0:3];
    reg [15:0] rd_slot_words_r [0:3];
    reg [15:0] rd_slot_word_index_r [0:3];
    reg [31:0] rd_slot_spad_r [0:3];
    reg [3:0]  rd_slot_wide_r;
    reg [1:0]  rd_slot_narrow_lane_r [0:3];
    reg [127:0] rd_data_r [0:(4*MAX_BURST_BEATS)-1];

    // One write burst is gathered from the scalar scratchpad port at a time.
    // Up to four previously transmitted bursts may independently await B.
    reg [127:0] wr_data_r [0:MAX_BURST_BEATS-1];
    reg [15:0] wr_burst_words_r;
    reg [BEAT_W-1:0] wr_burst_beats_r;
    reg [15:0] wr_word_index_r;
    reg [BEAT_W-1:0] wr_beat_index_r;
    reg        wr_read_pending_r;
    reg        wr_read_line_r;
    reg [3:0]  wr_pending_b_r;
    reg [2:0]  wr_pending_count_r;
    reg [1:0]  wr_active_tag_r;

    integer i;
    wire [2:0] rd_count_comb;
    wire [1:0] rd_free_slot_comb, rd_drain_slot_comb;
    wire rd_free_found_comb, rd_drain_found_comb;
    wire [1:0] rd_rid_index_comb;
    wire rid_is_dma_comb;
    wire [1:0] wr_bid_index_comb, wr_free_tag_comb;
    wire bid_is_dma_comb, wr_free_found_comb;
    wire        plan_wide_comb;
    wire [BEAT_W-1:0] plan_beats_comb;
    wire [15:0] plan_words_comb;
    wire [31:0] plan_bytes_comb;
    wire [BEAT_W-1:0] rd_drain_beat_comb;
    wire [127:0] rd_drain_data_comb;
    reg [15:0] final_write_strobe_comb;
    wire rd_drain_line_comb;
    wire wr_gather_line_comb;

    wire ar_fire = m_axi_arvalid && m_axi_arready;
    wire r_fire = m_axi_rvalid && m_axi_rready;
    wire aw_fire = m_axi_awvalid && m_axi_awready;
    wire w_fire = m_axi_wvalid && m_axi_wready;
    wire b_fire = m_axi_bvalid && m_axi_bready;
    wire wlast_fire = w_fire && m_axi_wlast;

    wire spad_fault_busy =
        (spad_req_error || spad_rsp_error || spad_line_req_error ||
         (spad_line_rsp_valid &&
          (spad_line_rsp_error || |spad_line_parity_error))) && busy;
    wire b_resp_fault = b_fire && (m_axi_bresp != AXI_RESP_OKAY);
    wire start_config_invalid =
        (((row_count == 16'd0) ? length_words : row_words) == 16'd0) ||
        (spad_addr[1:0] != 2'b00) ||
        (!gather_enable && (ext_addr[1:0] != 2'b00)) ||
        ((row_count != 16'd0) &&
         ((ext_stride[1:0] != 2'b00) || (spad_stride[1:0] != 2'b00))) ||
        (gather_enable &&
         (store || (row_count == 16'd0) || (gather_index_base[1:0] != 2'b00))) ||
        (expand_i4 &&
         (store || gather_enable || (row_count != 16'd0) ||
          (ext_addr[7:0] != 8'd0) || (length_words[5:0] != 6'd0) ||
          (spad_addr[3:0] != 4'd0) || ((MAX_BURST_BEATS % 16) != 0)));
    wire gather_align_fault =
        (state_r == ST_READ) && gather_wait_rsp_r && spad_rsp_valid &&
        (spad_rdata[1:0] != 2'b00);
    wire rd_axi_fault =
        r_fire &&
        ((m_axi_rresp != AXI_RESP_OKAY) ||
         (m_axi_rlast !=
          ((rd_slot_received_r[rd_rid_index_comb] + 1'b1) >=
           rd_slot_expected_r[rd_rid_index_comb])));
    wire [15:0] exp_half_idx = rd_slot_word_index_r[rd_drain_slot_comb];
    wire [14:0] exp_beat_idx = exp_half_idx[15:1];
    wire [3:0]  exp_pos = exp_beat_idx[3:0];
    wire        exp_is_shift_beat = (exp_pos == 4'd0);
    wire [4:0]  exp_line_in_sb = {exp_pos - 4'd1, 1'b0} + {4'd0, exp_half_idx[0]};
    wire [15:0] exp_step_size = exp_is_shift_beat ? 16'd2 : 16'd1;
    wire rd_drain_exp_hit   = expand_r && rd_drain_found_comb &&
                              (exp_is_shift_beat || spad_line_ready);
    wire rd_drain_exp_done  = rd_drain_exp_hit &&
        ((exp_half_idx + exp_step_size) >= rd_slot_words_r[rd_drain_slot_comb]);
    wire rd_drain_exp_step  = rd_drain_exp_hit && !rd_drain_exp_done;
    wire rd_drain_line_hit  = !expand_r && rd_drain_line_comb && spad_line_ready;
    wire rd_drain_line_done = rd_drain_line_hit &&
        ((rd_slot_word_index_r[rd_drain_slot_comb] + 16'd4) >=
         rd_slot_words_r[rd_drain_slot_comb]);
    wire rd_drain_line_step = rd_drain_line_hit && !rd_drain_line_done;
    wire rd_drain_word_hit  = !expand_r && rd_drain_found_comb && !rd_drain_line_comb && spad_ready;
    wire rd_drain_word_done = rd_drain_word_hit &&
        ((rd_slot_word_index_r[rd_drain_slot_comb] + 16'd1) >=
         rd_slot_words_r[rd_drain_slot_comb]);
    wire rd_drain_word_step = rd_drain_word_hit && !rd_drain_word_done;

    // Keep 4-KiB, narrow-beat and 128-bit burst planning separate from the
    // DMA lifecycle FSM.  This instance is purely combinational.
    ai_dma_burst_planner #(
        .MAX_BURST_BEATS(MAX_BURST_BEATS),
        .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH)
    ) burst_planner_u(
        .ext_addr(plan_ext_r), .remaining_words(plan_remaining_r),
        .plan_wide(plan_wide_comb), .plan_beats(plan_beats_comb),
        .plan_words(plan_words_comb), .plan_bytes(plan_bytes_comb)
    );

    // Slot ownership and response-tag selection are purely combinational.
    // The state machine below remains the only writer of slot metadata.
    ai_dma_read_slot_tracker #(
        .MAX_OUTSTANDING(MAX_OUTSTANDING),
        .READ_ID_FIRST(READ_ID_FIRST), .READ_ID_LAST(READ_ID_LAST)
    ) read_slot_tracker_u(
        .rd_slot_valid(rd_slot_valid_r), .rd_slot_complete(rd_slot_complete_r),
        .m_axi_rid(m_axi_rid), .rd_count(rd_count_comb),
        .rd_free_slot(rd_free_slot_comb), .rd_free_found(rd_free_found_comb),
        .rd_drain_slot(rd_drain_slot_comb), .rd_drain_found(rd_drain_found_comb),
        .rd_rid_index(rd_rid_index_comb), .rid_is_dma(rid_is_dma_comb)
    );
    ai_dma_write_response_tracker #(
        .WRITE_ID_FIRST(WRITE_ID_FIRST), .WRITE_ID_LAST(WRITE_ID_LAST)
    ) write_response_tracker_u(
        .wr_pending_b(wr_pending_b_r), .m_axi_bid(m_axi_bid),
        .wr_bid_index(wr_bid_index_comb), .bid_is_dma(bid_is_dma_comb),
        .wr_free_tag(wr_free_tag_comb), .wr_free_found(wr_free_found_comb)
    );

    // Scratchpad request selection is stateless.  It is kept out of the
    // lifecycle FSM so line/scalar transfer eligibility is locally visible.
    wire [127:0] exp_shift_beat = rd_data_r[(rd_drain_slot_comb * MAX_BURST_BEATS) +
                                            {exp_beat_idx[14:4], 4'd0}];
    wire [3:0]  exp_shift_raw = exp_shift_beat[{exp_line_in_sb, 2'b00} +: 4];
    wire [2:0]  exp_shift = (exp_shift_raw > 4'd4) ? 3'd4 : exp_shift_raw[2:0];
    wire [BEAT_W-1:0] rd_drain_beat_std;
    assign rd_drain_beat_comb = expand_r ? exp_beat_idx[BEAT_W-1:0] : rd_drain_beat_std;
    assign rd_drain_data_comb = rd_data_r[
        (rd_drain_slot_comb * MAX_BURST_BEATS) + rd_drain_beat_comb];
    wire [63:0] exp_src = exp_half_idx[0] ? rd_drain_data_comb[127:64] :
                                           rd_drain_data_comb[63:0];
    wire [127:0] exp_line_data;
    genvar exp_gi;
    generate
        for (exp_gi = 0; exp_gi < 16; exp_gi = exp_gi + 1) begin : g_exp_i4
            wire signed [11:0] exp_wide_lane =
                $signed({{8{exp_src[exp_gi*4+3]}}, exp_src[exp_gi*4 +: 4]}) <<< exp_shift;
            assign exp_line_data[exp_gi*8 +: 8] =
                (exp_wide_lane > 12'sd127) ? 8'h7f :
                (exp_wide_lane < -12'sd128) ? 8'h80 : exp_wide_lane[7:0];
        end
    endgenerate
    wire [31:0] exp_line_addr = rd_slot_spad_r[rd_drain_slot_comb] +
        (({17'd0, exp_beat_idx[14:4]} * 32'd480) + ({27'd0, exp_line_in_sb} << 4));
    wire exp_line_valid = expand_r && rd_drain_found_comb && !exp_is_shift_beat;
    ai_dma_spad_transfer_adapter #(.MAX_BURST_BEATS(MAX_BURST_BEATS)) spad_transfer_adapter_u(
        .read_active(state_r == ST_READ), .rd_drain_found(rd_drain_found_comb),
        .rd_expand(expand_r), .exp_line_valid(exp_line_valid),
        .exp_line_addr(exp_line_addr), .exp_line_data(exp_line_data),
        .rd_word_index(rd_slot_word_index_r[rd_drain_slot_comb]),
        .rd_words(rd_slot_words_r[rd_drain_slot_comb]),
        .rd_spad_base(rd_slot_spad_r[rd_drain_slot_comb]),
        .rd_wide(rd_slot_wide_r[rd_drain_slot_comb]),
        .rd_narrow_lane(rd_slot_narrow_lane_r[rd_drain_slot_comb]),
        .rd_data(rd_drain_data_comb), .gather_need_index(gather_need_index_r),
        .gather_wait_rsp(gather_wait_rsp_r), .gather_index_base(gather_index_base_r),
        .gather_row_index(gather_row_index_r),
        .write_gather_active(state_r == ST_WRITE_GATHER),
        .wr_read_pending(wr_read_pending_r), .wr_burst_words(wr_burst_words_r),
        .wr_word_index(wr_word_index_r), .wr_spad_base(plan_spad_r),
        .rd_beat_index(rd_drain_beat_std), .rd_line_eligible(rd_drain_line_comb),
        .wr_line_eligible(wr_gather_line_comb),
        .spad_valid(spad_valid), .spad_write(spad_write), .spad_addr(spad_addr_o),
        .spad_wdata(spad_wdata), .spad_line_valid(spad_line_valid),
        .spad_line_write(spad_line_write), .spad_line_addr(spad_line_addr),
        .spad_line_wdata(spad_line_wdata), .spad_line_wstrb(spad_line_wstrb)
    );

    always @(*) begin
        case (wr_burst_words_r[1:0])
          2'd1: final_write_strobe_comb = 16'h000f;
          2'd2: final_write_strobe_comb = 16'h00ff;
          2'd3: final_write_strobe_comb = 16'h0fff;
          default: final_write_strobe_comb = 16'hffff;
        endcase
    end

    assign m_axi_arburst = AXI_BURST_INCR;
    assign m_axi_awburst = AXI_BURST_INCR;
    assign m_axi_wlast = m_axi_wvalid &&
                         (wr_beat_index_r + 1'b1 >= wr_burst_beats_r);
    assign m_axi_rready = ((state_r == ST_READ) ||
                           (state_r == ST_ABORT_READ)) && rid_is_dma_comb &&
                          rd_slot_valid_r[rd_rid_index_comb] &&
                          ((state_r == ST_ABORT_READ) ||
                           !rd_slot_complete_r[rd_rid_index_comb]);
    assign m_axi_bready = bid_is_dma_comb &&
                          wr_pending_b_r[wr_bid_index_comb];
    assign rd_outstanding = rd_count_comb;
    assign rd_highwater = rd_highwater_r;

    // Read payload storage is intentionally unreset.  A slot is consumed only
    // after its valid/complete metadata is set, so reset values are irrelevant.
    // Keep this write outside the control-register reset block to avoid
    // classifying the asynchronous reset as a data-path enable/reset use.
    always @(posedge clk) begin
        if (r_fire)
            rd_data_r[(rd_rid_index_comb * MAX_BURST_BEATS) +
                      rd_slot_received_r[rd_rid_index_comb]] <= m_axi_rdata;
    end

    always @(*) begin
        r_beat_bytes = 5'd16;
        if (rid_is_dma_comb &&
            (rd_slot_received_r[rd_rid_index_comb] + 1'b1 >=
             rd_slot_expected_r[rd_rid_index_comb]) &&
            rd_slot_words_r[rd_rid_index_comb][1:0] != 2'b00)
            r_beat_bytes =
                {1'b0, rd_slot_words_r[rd_rid_index_comb][1:0], 2'b00};

        w_beat_bytes = 5'd16;
        if (m_axi_wlast && wr_burst_words_r[1:0] != 2'b00)
            w_beat_bytes = {1'b0, wr_burst_words_r[1:0], 2'b00};
    end

    always @(posedge clk or negedge resetn) begin
      if (!resetn) begin
        state_r <= ST_IDLE;
        expand_r <= 1'b0;
        busy <= 1'b0;
        done <= 1'b0;
        error <= 1'b0;
        error_code <= ERR_NONE;
        read_limit_r <= 3'd4;
        rd_highwater_r <= 3'd0;
        abort_pending_r <= 1'b0;
        plan_ext_r <= {AXI_ADDR_WIDTH{1'b0}};
        plan_spad_r <= 32'd0;
        plan_row_ext_r <= {AXI_ADDR_WIDTH{1'b0}};
        plan_row_spad_r <= 32'd0;
        plan_remaining_r <= 16'd0;
        plan_rows_remaining_r <= 16'd0;
        row_words_r <= 16'd0;
        ext_stride_r <= 32'd0;
        spad_stride_r <= 32'd0;
        planner_done_r <= 1'b0;
        gather_enable_r <= 1'b0;
        gather_need_index_r <= 1'b0;
        gather_wait_rsp_r <= 1'b0;
        gather_index_base_r <= 32'd0;
        gather_row_index_r <= 16'd0;
        rd_slot_valid_r <= 4'd0;
        rd_slot_complete_r <= 4'd0;
        rd_slot_wide_r <= 4'd0;
        wr_burst_words_r <= 16'd0;
        wr_burst_beats_r <= 5'd0;
        wr_word_index_r <= 16'd0;
        wr_beat_index_r <= 5'd0;
        wr_read_pending_r <= 1'b0;
        wr_read_line_r <= 1'b0;
        wr_pending_b_r <= 4'd0;
        wr_pending_count_r <= 3'd0;
        wr_active_tag_r <= 2'd0;
        m_axi_arid <= 4'd0;
        m_axi_arvalid <= 1'b0;
        m_axi_araddr <= {AXI_ADDR_WIDTH{1'b0}};
        m_axi_arlen <= 8'd0;
        m_axi_arsize <= AXI_SIZE_128;
        m_axi_awid <= 4'd0;
        m_axi_awvalid <= 1'b0;
        m_axi_awaddr <= {AXI_ADDR_WIDTH{1'b0}};
        m_axi_awlen <= 8'd0;
        m_axi_awsize <= AXI_SIZE_128;
        m_axi_wvalid <= 1'b0;
        m_axi_wdata <= 128'd0;
        m_axi_wstrb <= 16'd0;
        for (i = 0; i < MAX_BURST_BEATS; i = i + 1)
          wr_data_r[i] <= 128'd0;
        for (i=0; i<4; i=i+1) begin
          rd_slot_expected_r[i] <= 5'd0;
          rd_slot_received_r[i] <= 5'd0;
          rd_slot_words_r[i] <= 16'd0;
          rd_slot_word_index_r[i] <= 16'd0;
          rd_slot_spad_r[i] <= 32'd0;
          rd_slot_narrow_lane_r[i] <= 2'd0;
        end
        end else begin
        if (spad_fault_busy)
          done <= 1'b0;
        else
          done <= (state_r == ST_DONE) || (state_r == ST_ERROR);

        // Explicit priority consolidation for sticky error / error_code:
        // preserves exact final-NBA precedence across SPAD fault, read-side
        // abort/RRESP/gather faults, OoO BRESP faults, and write-side abort.
        if (spad_fault_busy) begin
          error <= 1'b1;
          error_code <= ERR_SPAD;
        end else if (state_r == ST_IDLE) begin
          error <= start && start_config_invalid;
          error_code <= (start && start_config_invalid) ? ERR_CONFIG : ERR_NONE;
        end else if ((state_r == ST_READ) && abort) begin
          error <= 1'b1;
          error_code <= ERR_ABORT;
        end else if ((state_r == ST_READ) && rd_axi_fault) begin
          error <= 1'b1;
          error_code <= ERR_AXI_RD;
        end else if (gather_align_fault) begin
          error <= 1'b1;
          error_code <= ERR_CONFIG;
        end else if (b_resp_fault) begin
          error <= 1'b1;
          error_code <= ERR_AXI_WR;
        end else if (abort && busy) begin
          error <= 1'b1;
          error_code <= ERR_ABORT;
        end

        // Abort is sticky until an accepted write burst has been drained.
        if (!spad_fault_busy && (state_r == ST_IDLE)) begin
          abort_pending_r <= 1'b0;
        end else if (abort && busy &&
                     ((state_r == ST_WRITE_W) || (state_r == ST_WRITE_DRAIN) ||
                      ((state_r == ST_WRITE_AW) && m_axi_awvalid))) begin
          abort_pending_r <= 1'b1;
        end

        // B responses are independent of write-data issue and may be OoO.
        if (!spad_fault_busy && (state_r == ST_IDLE) &&
            start && !start_config_invalid) begin
          wr_pending_b_r <= 4'd0;
          wr_pending_count_r <= 3'd0;
        end else begin
          for (i = 0; i < 4; i = i + 1) begin
            if (wlast_fire && ({30'd0, wr_active_tag_r} == i))
              wr_pending_b_r[i] <= 1'b1;
            else if (b_fire && ({30'd0, wr_bid_index_comb} == i))
              wr_pending_b_r[i] <= 1'b0;
          end
          case ({wlast_fire, b_fire})
            2'b10: wr_pending_count_r <= wr_pending_count_r + 1'b1;
            2'b01: wr_pending_count_r <= wr_pending_count_r - 1'b1;
            default: wr_pending_count_r <= wr_pending_count_r;
          endcase
        end

        // Read-slot metadata ownership across SPAD fault, start init, read, and drain.
        if (spad_fault_busy) begin
          if (state_r == ST_READ) begin
            for (i = 0; i < 4; i = i + 1) begin
              if (ar_fire && ({28'd0, (m_axi_arid - READ_ID_FIRST)} == i))
                rd_slot_valid_r[i] <= 1'b1;
              else if (rd_slot_complete_r[i] ||
                  (r_fire && m_axi_rlast && ({30'd0, rd_rid_index_comb} == i)))
                rd_slot_valid_r[i] <= 1'b0;
              rd_slot_complete_r[i] <= 1'b0;
            end
          end
        end else if ((state_r == ST_IDLE) && start && !start_config_invalid) begin
          rd_slot_valid_r <= 4'd0;
          rd_slot_complete_r <= 4'd0;
        end else if (state_r == ST_READ) begin
          for (i = 0; i < 4; i = i + 1) begin
            if ((abort || rd_axi_fault) &&
                (rd_slot_complete_r[i] ||
                 (r_fire && m_axi_rlast && ({30'd0, rd_rid_index_comb} == i))))
              rd_slot_valid_r[i] <= 1'b0;
            else if ((rd_drain_exp_done || rd_drain_line_done || rd_drain_word_done) &&
                     ({30'd0, rd_drain_slot_comb} == i))
              rd_slot_valid_r[i] <= 1'b0;
            else if (ar_fire && ({28'd0, (m_axi_arid - READ_ID_FIRST)} == i))
              rd_slot_valid_r[i] <= 1'b1;

            if (abort || rd_axi_fault ||
                ((rd_drain_exp_done || rd_drain_line_done || rd_drain_word_done) &&
                 ({30'd0, rd_drain_slot_comb} == i)) ||
                (ar_fire && ({28'd0, (m_axi_arid - READ_ID_FIRST)} == i)))
              rd_slot_complete_r[i] <= 1'b0;
            else if (r_fire && m_axi_rlast && ({30'd0, rd_rid_index_comb} == i))
              rd_slot_complete_r[i] <= 1'b1;

            if (ar_fire && ({28'd0, (m_axi_arid - READ_ID_FIRST)} == i)) begin
              rd_slot_expected_r[i] <= m_axi_arlen + 1'b1;
              rd_slot_received_r[i] <= {BEAT_W{1'b0}};
              rd_slot_words_r[i] <= expand_r ? (plan_words_comb >> 1) : plan_words_comb;
              rd_slot_word_index_r[i] <= 16'd0;
              rd_slot_spad_r[i] <= plan_spad_r;
              rd_slot_wide_r[i] <= (m_axi_arsize == AXI_SIZE_128);
              rd_slot_narrow_lane_r[i] <= m_axi_araddr[3:2];
            end else begin
              if (r_fire && !rd_axi_fault && !m_axi_rlast &&
                  ({30'd0, rd_rid_index_comb} == i))
                rd_slot_received_r[i] <= rd_slot_received_r[i] + 1'b1;
              if (rd_drain_exp_step && ({30'd0, rd_drain_slot_comb} == i))
                rd_slot_word_index_r[i] <= rd_slot_word_index_r[i] + exp_step_size;
              else if (rd_drain_line_step && ({30'd0, rd_drain_slot_comb} == i))
                rd_slot_word_index_r[i] <= rd_slot_word_index_r[i] + 16'd4;
              else if (rd_drain_word_step && ({30'd0, rd_drain_slot_comb} == i))
                rd_slot_word_index_r[i] <= rd_slot_word_index_r[i] + 16'd1;
            end
          end
        end else if (state_r == ST_ABORT_READ) begin
          for (i = 0; i < 4; i = i + 1) begin
            if (ar_fire && ({28'd0, (m_axi_arid - READ_ID_FIRST)} == i))
              rd_slot_valid_r[i] <= 1'b1;
            else if (r_fire && m_axi_rlast && ({30'd0, rd_rid_index_comb} == i))
              rd_slot_valid_r[i] <= 1'b0;
          end
        end

        if (spad_fault_busy) begin
          if (ar_fire) m_axi_arvalid <= 1'b0;
          m_axi_awvalid <= 1'b0;
          m_axi_wvalid <= 1'b0;
          if ((state_r == ST_READ) || (state_r == ST_ABORT_READ))
            state_r <= ST_ABORT_READ;
          else
            // A later store gather may fail while an earlier accepted
            // write burst still awaits B. Preserve ERR_SPAD and drain its
            // response before publishing terminal done.
            state_r <= (wr_pending_count_r != 3'd0) ? ST_WRITE_DRAIN : ST_ERROR;
        end else begin
          case (state_r)
            ST_IDLE: begin
              m_axi_arvalid <= 1'b0;
              m_axi_awvalid <= 1'b0;
              m_axi_wvalid <= 1'b0;
              if (start) begin
                if (start_config_invalid) begin
                  busy <= 1'b0;
                  state_r <= ST_ERROR;
                end else begin
                  busy <= 1'b1;
                  expand_r <= expand_i4;
                  rd_highwater_r <= 3'd0;
                  read_limit_r <= (read_outstanding == 3'd0) ? 3'd1 :
                                  (read_outstanding > MAX_OUTSTANDING ?
                                   MAX_OUTSTANDING[2:0] : read_outstanding);
                  plan_ext_r <= ext_addr;
                  plan_spad_r <= spad_addr;
                  plan_row_ext_r <= ext_addr;
                  plan_row_spad_r <= spad_addr;
                  plan_remaining_r <= (row_count == 16'd0) ?
                                      length_words : row_words;
                  plan_rows_remaining_r <= (row_count == 16'd0) ?
                                           16'd1 : row_count;
                  row_words_r <= row_words;
                  ext_stride_r <= ext_stride;
                  spad_stride_r <= spad_stride;
                  planner_done_r <= 1'b0;
                  gather_enable_r <= gather_enable;
                  gather_need_index_r <= gather_enable;
                  gather_wait_rsp_r <= 1'b0;
                  gather_index_base_r <= gather_index_base;
                  gather_row_index_r <= 16'd0;
                  state_r <= store ? ST_WRITE_PLAN : ST_READ;
                end
              end else begin
                busy <= 1'b0;
              end
            end

            ST_READ: begin
              if (gather_wait_rsp_r) begin
                if (spad_rsp_valid)
                  gather_wait_rsp_r <= 1'b0;
              end else if (gather_need_index_r && !rd_drain_found_comb && spad_ready) begin
                gather_wait_rsp_r <= 1'b1;
              end

              if (ar_fire) begin
                m_axi_arvalid <= 1'b0;
              end else if (!abort && !rd_axi_fault && !m_axi_arvalid && !planner_done_r &&
                           !gather_need_index_r && !gather_wait_rsp_r &&
                           rd_free_found_comb && rd_count_comb < read_limit_r) begin
                m_axi_arid <= READ_ID_FIRST + {2'd0, rd_free_slot_comb};
                m_axi_araddr <= plan_ext_r;
                m_axi_arlen <= plan_beats_comb - 1'b1;
                m_axi_arsize <= plan_wide_comb ?
                                AXI_SIZE_128 : AXI_SIZE_32;
                m_axi_arvalid <= 1'b1;
              end

              if (ar_fire) begin
                if (rd_count_comb + 1'b1 > rd_highwater_r)
                  rd_highwater_r <= rd_count_comb + 1'b1;

                if (plan_remaining_r == plan_words_comb) begin
                  if (plan_rows_remaining_r == 1) begin
                    planner_done_r <= 1'b1;
                  end else begin
                    plan_rows_remaining_r <= plan_rows_remaining_r - 1'b1;
                    plan_row_spad_r <= plan_row_spad_r + spad_stride_r;
                    plan_spad_r <= plan_row_spad_r + spad_stride_r;
                    if (gather_enable_r) begin
                      gather_row_index_r <= gather_row_index_r + 1'b1;
                      gather_need_index_r <= 1'b1;
                    end else begin
                      plan_row_ext_r <= plan_row_ext_r + ext_stride_r;
                      plan_ext_r <= plan_row_ext_r + ext_stride_r;
                      plan_remaining_r <= row_words_r;
                    end
                  end
                end else begin
                  plan_remaining_r <= plan_remaining_r - plan_words_comb;
                  plan_ext_r <= plan_ext_r + plan_bytes_comb;
                  plan_spad_r <= plan_spad_r + (expand_r ?
                                 ({22'd0, plan_words_comb[15:6]} * 32'd480) :
                                 ({16'd0, plan_words_comb} << 2));
                end
              end else if (gather_wait_rsp_r && spad_rsp_valid &&
                           (spad_rdata[1:0] == 2'b00)) begin
                plan_ext_r <= spad_rdata;
                plan_row_ext_r <= spad_rdata;
                plan_remaining_r <= row_words_r;
                gather_need_index_r <= 1'b0;
              end

              if (abort)
                state_r <= ST_ABORT_READ;
              else if (planner_done_r && rd_count_comb == 4'd0 &&
                       !m_axi_arvalid && !gather_wait_rsp_r)
                state_r <= ST_DONE;
              else if (rd_axi_fault)
                state_r <= ST_ABORT_READ;
              else if (gather_align_fault || b_resp_fault)
                state_r <= ST_ERROR;
            end

            ST_ABORT_READ: begin
              if (ar_fire) m_axi_arvalid <= 1'b0;
              if (rd_count_comb == 4'd0 && !m_axi_arvalid)
                state_r <= ST_ERROR;
            end

            ST_WRITE_PLAN: begin
              if (abort) begin
                m_axi_awvalid <= 1'b0;
                m_axi_wvalid <= 1'b0;
                state_r <= ST_WRITE_DRAIN;
              end else begin
                wr_burst_words_r <= plan_words_comb;
                wr_burst_beats_r <= plan_beats_comb;
                wr_word_index_r <= 16'd0;
                wr_read_pending_r <= 1'b0;
                wr_read_line_r <= 1'b0;
                m_axi_awlen <= plan_beats_comb - 1'b1;
                m_axi_awsize <= plan_wide_comb ?
                                AXI_SIZE_128 : AXI_SIZE_32;
                state_r <= ST_WRITE_GATHER;
              end
            end

            ST_WRITE_GATHER: begin
              if (abort) begin
                m_axi_awvalid <= 1'b0;
                m_axi_wvalid <= 1'b0;
                state_r <= ST_WRITE_DRAIN;
              end else begin
                if (!wr_read_pending_r) begin
                  if ((wr_gather_line_comb && spad_line_ready) ||
                      (!wr_gather_line_comb && spad_ready)) begin
                    wr_read_pending_r <= 1'b1;
                    wr_read_line_r <= wr_gather_line_comb;
                  end
                  if (b_resp_fault)
                    state_r <= ST_ERROR;
                end else if (spad_line_rsp_valid && wr_read_line_r) begin
                  wr_read_pending_r <= 1'b0;
                  wr_data_r[wr_word_index_r[15:2]] <= spad_line_rdata;
                  if (wr_word_index_r + 4 >= wr_burst_words_r)
                    state_r <= ST_WRITE_AW;
                  else begin
                    wr_word_index_r <= wr_word_index_r + 4;
                    if (b_resp_fault)
                      state_r <= ST_ERROR;
                  end
                end else if (spad_rsp_valid && !wr_read_line_r) begin
                  wr_read_pending_r <= 1'b0;
                  case (wr_word_index_r[1:0])
                    2'd0: wr_data_r[wr_word_index_r[15:2]][31:0] <= spad_rdata;
                    2'd1: wr_data_r[wr_word_index_r[15:2]][63:32] <= spad_rdata;
                    2'd2: wr_data_r[wr_word_index_r[15:2]][95:64] <= spad_rdata;
                    default: wr_data_r[wr_word_index_r[15:2]][127:96] <= spad_rdata;
                  endcase
                  if (wr_word_index_r + 1'b1 >= wr_burst_words_r)
                    state_r <= ST_WRITE_AW;
                  else begin
                    wr_word_index_r <= wr_word_index_r + 1'b1;
                    if (b_resp_fault)
                      state_r <= ST_ERROR;
                  end
                end else if (b_resp_fault) begin
                  state_r <= ST_ERROR;
                end
              end
            end

            ST_WRITE_AW: begin
              if (abort && !m_axi_awvalid) begin
                // Only an unpublished address may be cancelled.
                state_r <= ST_WRITE_DRAIN;
              end else if (aw_fire) begin
                wr_active_tag_r <= m_axi_awid - WRITE_ID_FIRST;
                m_axi_awvalid <= 1'b0;
                wr_beat_index_r <= 5'd0;
                if (m_axi_awsize == AXI_SIZE_32) begin
                  case (m_axi_awaddr[3:2])
                    2'd0: begin
                      m_axi_wdata <= {96'd0,wr_data_r[0][31:0]};
                      m_axi_wstrb <= 16'h000f;
                    end
                    2'd1: begin
                      m_axi_wdata <= {64'd0,wr_data_r[0][31:0],32'd0};
                      m_axi_wstrb <= 16'h00f0;
                    end
                    2'd2: begin
                      m_axi_wdata <= {32'd0,wr_data_r[0][31:0],64'd0};
                      m_axi_wstrb <= 16'h0f00;
                    end
                    default: begin
                      m_axi_wdata <= {wr_data_r[0][31:0],96'd0};
                      m_axi_wstrb <= 16'hf000;
                    end
                  endcase
                end else begin
                  m_axi_wdata <= wr_data_r[0];
                  m_axi_wstrb <= (wr_burst_beats_r == 1) ?
                                 final_write_strobe_comb : 16'hffff;
                end
                m_axi_wvalid <= 1'b1;
                state_r <= ST_WRITE_W;
              end else begin
                if (!m_axi_awvalid && wr_free_found_comb) begin
                  m_axi_awid <= WRITE_ID_FIRST + {2'd0, wr_free_tag_comb};
                  m_axi_awaddr <= plan_ext_r;
                  m_axi_awvalid <= 1'b1;
                end
                if (b_resp_fault)
                  state_r <= ST_ERROR;
              end
            end

            ST_WRITE_W: begin
              if (w_fire) begin
                if (m_axi_wlast) begin
                  m_axi_wvalid <= 1'b0;
                  if (abort || abort_pending_r || error || b_resp_fault) begin
                    // AW was accepted, hence AXI requires the complete W
                    // burst and its B response before done/error is exposed.
                    state_r <= ST_WRITE_DRAIN;
                  end else if (plan_remaining_r == wr_burst_words_r) begin
                    if (plan_rows_remaining_r == 1) begin
                      planner_done_r <= 1'b1;
                      state_r <= ST_WRITE_DRAIN;
                    end else begin
                      plan_rows_remaining_r <=
                          plan_rows_remaining_r - 1'b1;
                      plan_row_ext_r <= plan_row_ext_r + ext_stride_r;
                      plan_ext_r <= plan_row_ext_r + ext_stride_r;
                      plan_row_spad_r <= plan_row_spad_r + spad_stride_r;
                      plan_spad_r <= plan_row_spad_r + spad_stride_r;
                      plan_remaining_r <= row_words_r;
                      state_r <= ST_WRITE_PLAN;
                    end
                  end else begin
                    plan_remaining_r <=
                        plan_remaining_r - wr_burst_words_r;
                    plan_ext_r <= plan_ext_r +
                                  ((m_axi_awsize == AXI_SIZE_128) ?
                                   ({27'd0, wr_burst_beats_r} << 4) :
                                   ({16'd0, wr_burst_words_r} << 2));
                    plan_spad_r <= plan_spad_r +
                                   ({16'd0, wr_burst_words_r} << 2);
                    state_r <= ST_WRITE_PLAN;
                  end
                end else begin
                  wr_beat_index_r <= wr_beat_index_r + 1'b1;
                  m_axi_wdata <= wr_data_r[wr_beat_index_r + 1'b1];
                  if (wr_beat_index_r + 2 >= wr_burst_beats_r)
                    m_axi_wstrb <= final_write_strobe_comb;
                  else
                    m_axi_wstrb <= 16'hffff;
                  if (b_resp_fault)
                    state_r <= ST_ERROR;
                end
              end else if (b_resp_fault) begin
                state_r <= ST_ERROR;
              end
            end

            ST_WRITE_DRAIN: begin
              if (wr_pending_count_r == 3'd0)
                state_r <= (error || abort || abort_pending_r) ? ST_ERROR : ST_DONE;
              else if (b_resp_fault)
                state_r <= ST_ERROR;
            end

            ST_DONE: begin
              busy <= 1'b0;
              state_r <= ST_IDLE;
            end

            ST_ERROR: begin
              busy <= 1'b0;
              state_r <= ST_IDLE;
            end

            default: state_r <= ST_ERROR;
          endcase
        end
      end
    end
endmodule
