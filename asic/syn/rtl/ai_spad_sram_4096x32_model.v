`timescale 1ns / 1ps

// Simulation model of the 4096x32 single-port SRAM cell. Synthesis uses the
// private overlay file that instantiates the foundry macro instead.
// Writes leave q unchanged here; the scratchpad never samples q after a write.
module ai_spad_sram_4096x32 (
    input wire clk, input wire ce, input wire we,
    input wire [11:0] addr, input wire [31:0] d, input wire [31:0] bwe,
    output reg [31:0] q
);
    reg [31:0] mem [0:4095];
    always @(posedge clk) if (ce) begin
        if (we) mem[addr] <= (mem[addr] & ~bwe) | (d & bwe);
        else q <= mem[addr];
    end
endmodule
