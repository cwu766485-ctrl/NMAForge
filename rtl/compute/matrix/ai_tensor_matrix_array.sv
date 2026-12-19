`timescale 1ns / 1ps

// Parameterized output-stationary INT8 matrix array.
//
// Each operand-buffer write loads one complete K-slice vector.  The two
// operand banks allow the controller to load the next K-slice while the
// current bank updates all ARRAY_SIZE*ARRAY_SIZE local accumulators.
// Address generation, SPAD arbitration and descriptor handling remain owned
// by the surrounding matrix controller.
module ai_tensor_matrix_array #(
    parameter integer ARRAY_SIZE = 8,
    // 1 registers the products and accumulates them one cycle after
    // mac_enable (400 MHz). The controller must then let one cycle pass after
    // its last mac_enable before it reads or clears the accumulators.
    parameter integer PRODUCT_PIPELINE = 0,
    parameter integer RESULT_INDEX_WIDTH =
        (ARRAY_SIZE*ARRAY_SIZE <= 1) ? 1 : $clog2(ARRAY_SIZE*ARRAY_SIZE)
)(
    input  wire                                  clk,
    input  wire                                  resetn,
    input  wire                                  clear_accumulators,

    input  wire                                  buffer_write_valid,
    input  wire                                  buffer_write_bank,
    input  wire [ARRAY_SIZE*8-1:0]               buffer_write_a,
    input  wire [ARRAY_SIZE*8-1:0]               buffer_write_b,
    input  wire [ARRAY_SIZE*ARRAY_SIZE*8-1:0]     buffer_write_b_matrix,

    input  wire                                  mac_enable,
    input  wire                                  mac_bank,
    input  wire                                  gemv_kfold_mode,

    input  wire [RESULT_INDEX_WIDTH-1:0]         result_index,
    input  wire signed [31:0]                    result_bias,
    input  wire [4:0]                            result_shift,
    input  wire [1:0]                            result_activation,
    output wire [ARRAY_SIZE*ARRAY_SIZE*64-1:0]     accumulator_vector,
    output reg signed [63:0]                     selected_accumulator,
    output reg [31:0]                            selected_result,
    output reg                                   selected_overflow
);
    localparam integer RESULT_COUNT = ARRAY_SIZE * ARRAY_SIZE;
    localparam [1:0] ACT_RELU  = 2'd1;
    localparam [1:0] ACT_RELU6 = 2'd2;

    reg [ARRAY_SIZE*8-1:0] operand_a_buffer [0:1];
    reg [ARRAY_SIZE*8-1:0] operand_b_buffer [0:1];
    // GEMV maps physical rows to (output row, K-fold lane), which requires
    // one B value per PE rather than the GEMM column-broadcast vector. This
    // second view shares the same multipliers and accumulator bank.
    reg [ARRAY_SIZE*ARRAY_SIZE*8-1:0] operand_b_matrix_buffer [0:1];
    // Accumulators are cleared for every output tile, so one accumulator sees at
    // most 65535 K words * 4 lanes of |product| <= 2^14, i.e. |sum| < 2^32.
    // 40 bits leave a factor of 128 of margin; readers get the 64-bit extension.
    localparam integer ACC_WIDTH = 40;
    reg signed [ACC_WIDTH-1:0] accumulator [0:RESULT_COUNT-1];
    wire signed [15:0] product [0:RESULT_COUNT-1];
    // Accumulate operands: the live products, or with PRODUCT_PIPELINE the
    // products registered on the previous mac_enable.
    reg  signed [15:0] product_r [0:RESULT_COUNT-1];
    reg                product_valid_r;
    wire               accumulate_now = (PRODUCT_PIPELINE != 0) ? product_valid_r : mac_enable;
    integer index;
    integer pindex;

    genvar row;
    genvar col;
    genvar acc_index;
    generate
        for (row = 0; row < ARRAY_SIZE; row = row + 1) begin : g_row
            for (col = 0; col < ARRAY_SIZE; col = col + 1) begin : g_col
                localparam integer PRODUCT_INDEX = row*ARRAY_SIZE + col;
                wire signed [7:0] a_value =
                    operand_a_buffer[mac_bank][row*8 +: 8];
                wire signed [7:0] b_value =
                    gemv_kfold_mode ?
                    operand_b_matrix_buffer[mac_bank][PRODUCT_INDEX*8 +: 8] :
                    operand_b_buffer[mac_bank][col*8 +: 8];
                (* use_dsp = "yes" *) wire signed [15:0] dsp_product;
                assign dsp_product = a_value * b_value;
                assign product[PRODUCT_INDEX] = dsp_product;
            end
        end
        for (acc_index = 0; acc_index < RESULT_COUNT; acc_index = acc_index + 1) begin : g_accumulator_export
            assign accumulator_vector[acc_index*64 +: 64] =
                {{(64-ACC_WIDTH){accumulator[acc_index][ACC_WIDTH-1]}},
                 accumulator[acc_index]};
        end
    endgenerate

    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            operand_a_buffer[0] <= {ARRAY_SIZE*8{1'b0}};
            operand_a_buffer[1] <= {ARRAY_SIZE*8{1'b0}};
            operand_b_buffer[0] <= {ARRAY_SIZE*8{1'b0}};
            operand_b_buffer[1] <= {ARRAY_SIZE*8{1'b0}};
            operand_b_matrix_buffer[0] <=
                {ARRAY_SIZE*ARRAY_SIZE*8{1'b0}};
            operand_b_matrix_buffer[1] <=
                {ARRAY_SIZE*ARRAY_SIZE*8{1'b0}};
            for (index = 0; index < RESULT_COUNT; index = index + 1)
                accumulator[index] <= {ACC_WIDTH{1'b0}};
        end else begin
            if (buffer_write_valid) begin
                operand_a_buffer[buffer_write_bank] <= buffer_write_a;
                operand_b_buffer[buffer_write_bank] <= buffer_write_b;
                operand_b_matrix_buffer[buffer_write_bank] <=
                    buffer_write_b_matrix;
            end

            if (clear_accumulators) begin
                for (index = 0; index < RESULT_COUNT; index = index + 1)
                    accumulator[index] <= {ACC_WIDTH{1'b0}};
            end else if (accumulate_now) begin
                for (index = 0; index < RESULT_COUNT; index = index + 1)
                    accumulator[index] <= accumulator[index] +
                        ((PRODUCT_PIPELINE != 0) ?
                         {{(ACC_WIDTH-16){product_r[index][15]}}, product_r[index]} :
                         {{(ACC_WIDTH-16){product[index][15]}}, product[index]});
            end
        end
    end

    generate
        if (PRODUCT_PIPELINE != 0) begin : g_product_pipeline
            always @(posedge clk or negedge resetn) begin
                if (!resetn) begin
                    product_valid_r <= 1'b0;
                    for (pindex = 0; pindex < RESULT_COUNT; pindex = pindex + 1)
                        product_r[pindex] <= 16'sd0;
                end else begin
                    product_valid_r <= mac_enable && !clear_accumulators;
                    if (mac_enable)
                        for (pindex = 0; pindex < RESULT_COUNT; pindex = pindex + 1)
                            product_r[pindex] <= product[pindex];
                end
            end
        end else begin : g_no_product_pipeline
            always @(*) begin
                product_valid_r = 1'b0;
                for (pindex = 0; pindex < RESULT_COUNT; pindex = pindex + 1)
                    product_r[pindex] = 16'sd0;
            end
        end
    endgenerate

    reg signed [63:0] biased_value;
    reg signed [63:0] shifted_value;
    reg signed [63:0] activated_value;
    always @* begin
        selected_accumulator = 64'sd0;
        if (result_index < RESULT_COUNT)
            selected_accumulator = {{(64-ACC_WIDTH){accumulator[result_index][ACC_WIDTH-1]}},
                                    accumulator[result_index]};

        biased_value = selected_accumulator +
                       {{32{result_bias[31]}}, result_bias};
        shifted_value = biased_value >>> result_shift;
        if (result_activation == ACT_RELU)
            activated_value = (shifted_value < 0) ? 64'sd0 : shifted_value;
        else if (result_activation == ACT_RELU6)
            activated_value = (shifted_value < 0) ? 64'sd0 :
                              (shifted_value > 64'sd6 ? 64'sd6 : shifted_value);
        else
            activated_value = shifted_value;

        selected_overflow = 1'b0;
        if (activated_value > 64'sh0000_0000_7fff_ffff) begin
            selected_result = 32'h7fff_ffff;
            selected_overflow = 1'b1;
        end else if (activated_value < -64'sd2147483648) begin
            selected_result = 32'h8000_0000;
            selected_overflow = 1'b1;
        end else begin
            selected_result = activated_value[31:0];
        end
    end
endmodule
