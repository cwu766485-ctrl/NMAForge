`timescale 1ns / 1ps

// ASIC form of rtl/memory/ai_sram_1rw.v: one 2048-deep single-port SRAM cell,
// 32 or 64 bits wide. The smallest macro available is 2048 deep, so shallower
// buffers leave part of it unused.
module ai_sram_1rw #(
    parameter integer DEPTH = 1024,
    parameter integer ADDR_W = 10,
    parameter integer LANES = 1
)(
    input  wire                clk,
    input  wire                ce,
    input  wire                we,
    input  wire [LANES-1:0]    lane_we,
    input  wire [ADDR_W-1:0]   addr,
    input  wire [LANES*32-1:0] d,
    output wire [LANES*32-1:0] q
);
    wire [10:0] a = {{(11-ADDR_W){1'b0}}, addr};
    generate
        if (DEPTH > 2048 || ADDR_W > 10 || LANES > 2) begin : unsupported
            initial $fatal(1, "ai_sram_1rw: no ASIC mapping for this shape");
        end
        if (LANES == 1) begin : g_32
            ai_sram_2048x32 u_sram (.clk(clk), .ce(ce), .we(we), .addr(a), .d(d),
                                    .bwe({32{lane_we[0]}}), .q(q));
        end else begin : g_64
            ai_sram_2048x64 u_sram (.clk(clk), .ce(ce), .we(we), .addr(a), .d(d),
                                    .bwe({{32{lane_we[1]}}, {32{lane_we[0]}}}), .q(q));
        end
    endgenerate
endmodule
