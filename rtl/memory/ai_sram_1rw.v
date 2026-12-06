`timescale 1ns / 1ps

// Single-port synchronous SRAM for engine-local buffers.
//   ce && !we : q holds mem[addr] after the edge and keeps it until the next read
//   ce &&  we : lanes with lane_we set are written; q is not specified
// No reset and no initial contents: the user must write before reading.
// This file is the simulation/FPGA form. The ASIC flow replaces it with
// syn/asic/rtl/ai_sram_1rw_asic.v, which maps the same ports onto macros.
module ai_sram_1rw #(
    parameter integer DEPTH = 1024,
    parameter integer ADDR_W = 10,
    parameter integer LANES = 1          // 32-bit lanes
)(
    input  wire                clk,
    input  wire                ce,
    input  wire                we,
    input  wire [LANES-1:0]    lane_we,
    input  wire [ADDR_W-1:0]   addr,
    input  wire [LANES*32-1:0] d,
    output wire [LANES*32-1:0] q
);
    genvar l;
    generate for (l = 0; l < LANES; l = l + 1) begin : g_lane
        (* ram_style = "block" *) reg [31:0] mem [0:DEPTH-1];
        reg [31:0] q_r;
        always @(posedge clk) begin
            if (ce) begin
                if (we) begin
                    if (lane_we[l]) mem[addr] <= d[l*32 +: 32];
                end else q_r <= mem[addr];
            end
        end
        assign q[l*32 +: 32] = q_r;
    end endgenerate
endmodule
