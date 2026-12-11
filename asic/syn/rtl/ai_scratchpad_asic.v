`timescale 1ns / 1ps

// ASIC implementation of ai_scratchpad on single-port (1RW) SRAM macros.
//
// It replaces rtl/memory/ai_scratchpad.v in the ASIC source list only and keeps
// the same module name and ports. The storage cell is ai_spad_sram_4096x32,
// a technology-neutral wrapper: the repository holds a behavioural model, the
// private overlay holds the foundry macro instance.
//
// One port per bank is sufficient because
//   - a host access that coincides with any scheduler request is rejected here
//     with host_error (host_conflict), and
//   - ai_spad_arbiter issues at most one scheduler class per cycle.
//
// Storage per bank: WORDS_PER_BANK/4096 data macros plus one parity macro.
// Parity is kept per byte (4 bits per word, 8 words per parity row), so byte
// writes need no read-modify-write. A word fails when the XOR of its data and
// parity bits is 1, which is the same odd-error detection as word parity.
//
// Read timing: request in cycle T, macro output in T+1, output register valid
// in T+2. The output register is required: the next request may overwrite the
// macro output in T+2.
`ifndef AI_SPAD_ASIC_MODULE
`define AI_SPAD_ASIC_MODULE ai_scratchpad
`endif
module `AI_SPAD_ASIC_MODULE #(
    parameter integer BANKS = 4,
    parameter integer WORDS_PER_BANK = 32768,
    parameter integer ROW_BITS = $clog2(WORDS_PER_BANK)
)(
    input wire clk,
    input wire host_valid, input wire host_write,
    input wire [31:0] host_addr, input wire [31:0] host_wdata,
    input wire [3:0] host_wstrb,
    output wire [31:0] host_rdata, output wire host_error,
    output wire host_parity_error,
    input wire compute_valid, input wire compute_write,
    input wire [31:0] compute_addr, input wire [31:0] compute_wdata,
    output wire [31:0] compute_rdata, output wire compute_parity_error,
    input wire line_valid, input wire line_write,
    input wire [31:0] line_addr, input wire [127:0] line_wdata,
    input wire [15:0] line_wstrb,
    output wire [127:0] line_rdata, output wire [3:0] line_parity_error,
    output wire line_error,
    input wire banked_read_valid, input wire [31:0] banked_addr,
    output wire [31:0] banked_data0, output wire [31:0] banked_data1,
    output wire [31:0] banked_data2, output wire [31:0] banked_data3,
    output wire [3:0] banked_parity_error,
    input wire [3:0] cnm_read_valid,
    input wire [31:0] cnm_addr0, input wire [31:0] cnm_addr1,
    input wire [31:0] cnm_addr2, input wire [31:0] cnm_addr3,
    output wire [31:0] cnm_data0, output wire [31:0] cnm_data1,
    output wire [31:0] cnm_data2, output wire [31:0] cnm_data3,
    output wire [3:0] cnm_parity_error
);
    localparam integer MACRO_ROW_BITS = 12;
    localparam integer SLICES = WORDS_PER_BANK / 4096;
    localparam integer SLICE_BITS = ROW_BITS - MACRO_ROW_BITS;
    localparam integer TOTAL_WORDS = BANKS * WORDS_PER_BANK;
    localparam integer TOTAL_BYTES = TOTAL_WORDS * 4;

    generate if ((BANKS != 4) || (WORDS_PER_BANK < 8192) || (WORDS_PER_BANK > 32768) ||
                 ((WORDS_PER_BANK & (WORDS_PER_BANK-1)) != 0) ||
                 (ROW_BITS != $clog2(WORDS_PER_BANK))) begin : invalid_spad_geometry
        initial $fatal(1, "ASIC SPAD supports four banks of 8192, 16384 or 32768 words");
    end endgenerate

    // ---- Request decode, identical to rtl/memory/ai_scratchpad.v ----------
    wire [31:0] host_word_addr = host_addr[31:2];
    wire [31:0] compute_word_addr = compute_addr[31:2];
    wire [1:0] host_bank = host_word_addr[1:0];
    wire [1:0] compute_bank = compute_word_addr[1:0];
    wire [ROW_BITS-1:0] host_row = host_addr[ROW_BITS+3:4];
    wire [ROW_BITS-1:0] compute_row = compute_addr[ROW_BITS+3:4];
    wire [ROW_BITS-1:0] line_row = line_addr[ROW_BITS+3:4];
    wire [ROW_BITS-1:0] banked_row = banked_addr[ROW_BITS+3:4];

    wire host_align_error = |host_addr[1:0];
    wire host_range_error = (host_word_addr >= TOTAL_WORDS);
    wire line_align_error = |line_addr[3:0];
    wire line_range_error = (line_addr > TOTAL_BYTES - 16);
    wire host_conflict = host_valid && (compute_valid || line_valid ||
                                        banked_read_valid || (|cnm_read_valid));
    wire host_access_ok = host_valid && !host_align_error && !host_range_error && !host_conflict;
    wire compute_access_ok = compute_valid && !(|compute_addr[1:0]) &&
                             (compute_word_addr < TOTAL_WORDS);
    wire line_access_ok = line_valid && !line_align_error && !line_range_error;
    wire banked_access_ok = banked_read_valid && !(|banked_addr[3:0]) &&
                            !(banked_addr > TOTAL_BYTES - 16);
    wire [3:0] cnm_lane_ok = {
        cnm_read_valid[3] && !(|cnm_addr3[1:0]) && (cnm_addr3[31:2] < TOTAL_WORDS),
        cnm_read_valid[2] && !(|cnm_addr2[1:0]) && (cnm_addr2[31:2] < TOTAL_WORDS),
        cnm_read_valid[1] && !(|cnm_addr1[1:0]) && (cnm_addr1[31:2] < TOTAL_WORDS),
        cnm_read_valid[0] && !(|cnm_addr0[1:0]) && (cnm_addr0[31:2] < TOTAL_WORDS)};
    wire cnm_access_ok = |cnm_lane_ok;

    assign host_error = host_align_error || host_range_error || host_conflict;
    assign line_error = line_valid && (line_align_error || line_range_error);

    // Scheduler priority: line, CNM, banked, scalar (as in the reference RTL).
    wire sel_line    = line_access_ok;
    wire sel_cnm     = !sel_line && cnm_access_ok;
    wire sel_banked  = !sel_line && !sel_cnm && banked_access_ok;
    wire sel_compute = !sel_line && !sel_cnm && !sel_banked && compute_access_ok;

    wire [4*ROW_BITS-1:0] cnm_rows = {cnm_addr3[ROW_BITS+3:4], cnm_addr2[ROW_BITS+3:4],
                                      cnm_addr1[ROW_BITS+3:4], cnm_addr0[ROW_BITS+3:4]};

    // ---- Response tags ----------------------------------------------------
    // No reset, like the reference: the arbiter and control fabric qualify data
    // with their own reset response-valid tags. Parity is cleared whenever no
    // read is returning, so it cannot leak from an older transaction.
    reg host_rd_q1, compute_rd_q1;
    reg [1:0] host_bank_q1, host_bank_q2, compute_bank_q1, compute_bank_q2;
    always @(posedge clk) begin
        host_rd_q1 <= host_access_ok && !host_write;
        compute_rd_q1 <= sel_compute && !compute_write;
        if (host_access_ok && !host_write) host_bank_q1 <= host_bank;
        if (sel_compute && !compute_write) compute_bank_q1 <= compute_bank;
        if (host_rd_q1) host_bank_q2 <= host_bank_q1;
        if (compute_rd_q1) compute_bank_q2 <= compute_bank_q1;
    end

    wire [127:0] bank_q;        // macro output, cycle T+1
    wire [3:0] bank_perr;
    reg [127:0] portb_data_r;   // scheduler response, cycle T+2
    reg [3:0] portb_perr_r;
    reg [31:0] host_data_r;     // host response, cycle T+2
    reg host_perr_r;

    genvar b, s;
    generate for (b = 0; b < 4; b = b + 1) begin : g_bank
        wire host_hit = host_access_ok && (host_bank == b);
        wire compute_hit = sel_compute && (compute_bank == b);
        wire cnm_hit = sel_cnm && cnm_lane_ok[b];
        wire enable = host_hit || sel_line || cnm_hit || sel_banked || compute_hit;
        wire write = host_hit ? host_write :
                     sel_line ? line_write : (compute_hit && compute_write);
        wire [ROW_BITS-1:0] row = host_hit ? host_row :
                                  sel_line ? line_row :
                                  sel_cnm ? cnm_rows[b*ROW_BITS +: ROW_BITS] :
                                  sel_banked ? banked_row : compute_row;
        wire [31:0] wdata = host_hit ? host_wdata :
                            sel_line ? line_wdata[b*32 +: 32] : compute_wdata;
        wire [3:0] wstrb = host_hit ? host_wstrb :
                           sel_line ? line_wstrb[b*4 +: 4] : 4'hf;
        wire [31:0] wmask = {{8{wstrb[3]}}, {8{wstrb[2]}}, {8{wstrb[1]}}, {8{wstrb[0]}}};
        wire [3:0] wparity = {^wdata[31:24], ^wdata[23:16], ^wdata[15:8], ^wdata[7:0]};
        wire [SLICE_BITS-1:0] slice = row[ROW_BITS-1:MACRO_ROW_BITS];

        reg [SLICE_BITS-1:0] slice_q1;
        reg [2:0] nibble_q1;
        reg portb_rd_q1;
        always @(posedge clk) begin
            portb_rd_q1 <= enable && !write && !host_hit;
            if (enable && !write) begin
                slice_q1 <= slice;
                nibble_q1 <= row[2:0];
            end
        end

        wire [SLICES*32-1:0] slice_q;
        for (s = 0; s < SLICES; s = s + 1) begin : g_slice
            ai_spad_sram_4096x32 data_sram_u (
                .clk(clk), .ce(enable && (slice == s)), .we(write),
                .addr(row[MACRO_ROW_BITS-1:0]), .d(wdata), .bwe(wmask),
                .q(slice_q[s*32 +: 32]));
        end
        wire [31:0] parity_q;
        wire [31:0] parity_bwe = {28'd0, wstrb} << {row[2:0], 2'b00};
        ai_spad_sram_4096x32 parity_sram_u (
            .clk(clk), .ce(enable), .we(write),
            .addr({{(MACRO_ROW_BITS+3-ROW_BITS){1'b0}}, row[ROW_BITS-1:3]}),
            .d({8{wparity}}), .bwe(parity_bwe), .q(parity_q));

        assign bank_q[b*32 +: 32] = slice_q[slice_q1*32 +: 32];
        wire [3:0] parity_nibble = parity_q[nibble_q1*4 +: 4];
        assign bank_perr[b] = (^bank_q[b*32 +: 32]) ^ (^parity_nibble);

        always @(posedge clk) begin
            if (portb_rd_q1) portb_data_r[b*32 +: 32] <= bank_q[b*32 +: 32];
            portb_perr_r[b] <= portb_rd_q1 && bank_perr[b];
        end
    end endgenerate

    always @(posedge clk) begin
        if (host_rd_q1) host_data_r <= bank_q[host_bank_q1*32 +: 32];
        host_perr_r <= host_rd_q1 && bank_perr[host_bank_q1];
    end

    assign host_rdata = host_data_r;
    assign host_parity_error = host_perr_r;
    assign compute_rdata = portb_data_r[compute_bank_q2*32 +: 32];
    assign compute_parity_error = portb_perr_r[compute_bank_q2];
    assign line_rdata = portb_data_r;
    assign line_parity_error = portb_perr_r;
    assign {banked_data3, banked_data2, banked_data1, banked_data0} = portb_data_r;
    assign banked_parity_error = portb_perr_r;
    assign {cnm_data3, cnm_data2, cnm_data1, cnm_data0} = portb_data_r;
    assign cnm_parity_error = portb_perr_r;
endmodule
