module rdc_corrected(
    input  wire clk,
    input  wire reset_n,
    input  wire d,
    output reg  q
);
    reg source_q;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            source_q <= 1'b0;
            q <= 1'b0;
        end else begin
            source_q <= d;
            q <= source_q;
        end
    end
endmodule
