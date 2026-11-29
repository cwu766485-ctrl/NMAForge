module rdc_unsafe(
    input  wire clk,
    input  wire reset_a_n,
    input  wire reset_b_n,
    input  wire d,
    output reg  q
);
    reg source_q;

    always @(posedge clk or negedge reset_a_n) begin
        if (!reset_a_n)
            source_q <= 1'b0;
        else
            source_q <= d;
    end

    always @(posedge clk or negedge reset_b_n) begin
        if (!reset_b_n)
            q <= 1'b0;
        else
            q <= source_q;
    end
endmodule
