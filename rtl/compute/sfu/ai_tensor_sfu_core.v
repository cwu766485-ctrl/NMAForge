`timescale 1ns / 1ps

// A4 sequential vector/SFU engine for Transformer primitives.
//
// Fixed-point contracts:
//   SOFTMAX input  : signed Q8.8 log2-domain scores in one 32-bit word each.
//   SOFTMAX output : unsigned Q0.15 probability in bits [15:0] of each word.
//   RMSNORM input  : signed integer/Q8.8 values; gamma is signed Q0.15.
//   RMSNORM output : same numeric scale as gamma-normalized input, int32.
//   GELU/SILU      : signed Q8.8 input/output using bounded piecewise models.
//   REQUANT        : arithmetic right shift and signed INT8 saturation.  The
//                    default output is sign-extended to one 32-bit word;
//                    descriptor flag[4] packs four INT8 outputs per word.
//
// Softmax is numerically stable (subtract max) and uses a piecewise-linear
// exp2 approximation.  Division and reciprocal-square-root are iterative so
// they do not create unbounded combinational timing paths.
module ai_tensor_sfu_core #(
    // 1: eligible commands use ai_tensor_sfu_stream; 0: legacy FSM only.
    parameter integer FAST_PATH_ENABLE_P = 1,
`ifdef AI_ENABLE_SFU_GELU_RQ
    parameter integer ENABLE_SFU_GELU_RQ = 1
`else
    parameter integer ENABLE_SFU_GELU_RQ = 0
`endif
)(
    input  wire        clk,
    input  wire        resetn,
    input  wire        start,
    input  wire        abort,
    input  wire [7:0]  op_mode,
    input  wire [31:0] src0_base,
    input  wire [31:0] src1_base,
    input  wire [31:0] beta_base,
    input  wire        beta_enable,
    // Descriptor flag[4] turns REQUANT into a layout bridge: four saturated
    // INT8 results are packed into one word for a following matrix command.
    input  wire        pack_enable,
    // Descriptor flag[5] writes packed words in the Matrix A 4x4 tile order.
    input  wire        pack_tile_a,
    // Descriptor flag[7] (Round 35): GELU -> programmable LUT activation,
    // REQUANT -> round-to-nearest.  Executed by the streaming path only; the
    // legacy FSM rejects these modes with ERR_CONFIG instead of ignoring them.
    input  wire        act_flag,
    // Research ABI-v7.4 extension: flag[6] selects a signed INT8 Matrix-A
    // tile-major source row for LayerNorm (bounded 208x192 DeiT embedding).
    input  wire        input_tile_a,
    input  wire [31:0] src0_stride,
    input  wire [31:0] dst_base,
    input  wire [15:0] length,
    input  wire [15:0] m_size,
    input  wire [15:0] n_size,
    input  wire [4:0]  scale_shift,
    input  wire [31:0] epsilon,
    input  wire [31:0] watchdog_limit,

    output reg         spad_valid,
    output reg         spad_write,
    output reg  [31:0] spad_addr,
    output reg  [31:0] spad_wdata,
    input  wire        spad_ready,
    input  wire        spad_rsp_valid,
    input  wire [31:0] spad_rdata,
    input  wire        spad_parity_error,
    input  wire        spad_protection_error,

    output wire        busy,
    output wire        done,
    output wire        error,
    output wire [3:0]  error_code,
    output wire [31:0] result,
    output wire [31:0] cycle_count,
    output wire [31:0] element_count
);
    // Round 34: 1 enables the streaming fast path for eligible commands;
    // +define+AI_SFU_LEGACY_ONLY forces the original sequential FSM for A/B
    // equivalence runs.
`ifdef AI_SFU_LEGACY_ONLY
    localparam integer FAST_PATH_ENABLE = 0;
`else
    localparam integer FAST_PATH_ENABLE = FAST_PATH_ENABLE_P;
`endif
    // Round 38: 1024-entry row cache so LayerNorm rows up to D=1024 (GPT-2
    // D=768) stay on the stream path; Softmax keeps its Round 34 256 limit.
    localparam integer FAST_CACHE_DEPTH = 1024;
    localparam integer FAST_SOFTMAX_MAX = 256;
    localparam [7:0] OP_SOFTMAX_Q15 = 8'h32;
    localparam [7:0] OP_RMSNORM_Q15 = 8'h33;
    localparam [7:0] OP_RESIDUAL_I32= 8'h34;
    localparam [7:0] OP_GELU_Q8_8   = 8'h35;
    localparam [7:0] OP_REQUANT_I8  = 8'h36;
    localparam [7:0] OP_SILU_Q8_8   = 8'h37;
    localparam [7:0] OP_LAYERNORM_Q15= 8'h38;
    // Decoder attention primitive. epsilon[15:0] carries the query token
    // index; score columns greater than that index are causally masked.
    localparam [7:0] OP_CAUSAL_SOFTMAX_Q15 = 8'h39;
    // Research-only opcode; not part of the product ABI until reviewed.
    localparam [7:0] OP_RESIDUAL_REQUANT_I8 = 8'h3a;
    // Bounded Matrix-A layout bridge. aux0[1:0]: Q dense (0), K-major (1),
    // V Matrix-B (2); aux0[3:2]: head index. length is valid rows, m_size
    // padded rows, and n_size source channels split into three equal heads.
    localparam [7:0] OP_TENSOR_REPACK = 8'h3b;

    localparam [3:0] ERR_CONFIG     = 4'd1;
    localparam [3:0] ERR_OP         = 4'd2;
    localparam [3:0] ERR_ABORT      = 4'd3;
    localparam [3:0] ERR_WATCHDOG   = 4'd4;
    localparam [3:0] ERR_PARITY     = 4'd5;
    localparam [3:0] ERR_PROTECTION = 4'd6;
    localparam [3:0] ERR_NUMERIC    = 4'd8;

    // Each memory request state has an explicit response wait state.  The
    // divider and square-root start/wait pairs keep their iterative latency
    // outside the scratchpad request path.
    localparam [5:0] ST_IDLE               = 6'd0;
    localparam [5:0] ST_SM_MAX_REQ         = 6'd1;
    localparam [5:0] ST_SM_MAX_WAIT        = 6'd2;
    localparam [5:0] ST_SM_SUM_REQ         = 6'd3;
    localparam [5:0] ST_SM_SUM_WAIT        = 6'd4;
    localparam [5:0] ST_SM_OUT_REQ         = 6'd5;
    localparam [5:0] ST_SM_OUT_WAIT        = 6'd6;
    localparam [5:0] ST_SM_DIV_START       = 6'd7;
    localparam [5:0] ST_SM_DIV_WAIT        = 6'd8;
    localparam [5:0] ST_SM_WRITE           = 6'd9;
    localparam [5:0] ST_RMS_SUM_REQ        = 6'd10;
    localparam [5:0] ST_RMS_SUM_WAIT       = 6'd11;
    localparam [5:0] ST_RMS_MEAN_DIV_START = 6'd12;
    localparam [5:0] ST_RMS_MEAN_DIV_WAIT  = 6'd13;
    localparam [5:0] ST_RMS_SQRT_START     = 6'd14;
    localparam [5:0] ST_RMS_SQRT_WAIT      = 6'd15;
    localparam [5:0] ST_RMS_INV_START      = 6'd16;
    localparam [5:0] ST_RMS_INV_WAIT       = 6'd17;
    localparam [5:0] ST_RMS_X_REQ          = 6'd18;
    localparam [5:0] ST_RMS_X_WAIT         = 6'd19;
    localparam [5:0] ST_RMS_G_REQ          = 6'd20;
    localparam [5:0] ST_RMS_G_WAIT         = 6'd21;
    localparam [5:0] ST_RMS_WRITE          = 6'd22;
    localparam [5:0] ST_VEC_A_REQ          = 6'd23;
    localparam [5:0] ST_VEC_A_WAIT         = 6'd24;
    localparam [5:0] ST_VEC_B_REQ          = 6'd25;
    localparam [5:0] ST_VEC_B_WAIT         = 6'd26;
    localparam [5:0] ST_VEC_WRITE          = 6'd27;
    localparam [5:0] ST_DONE               = 6'd28;
    localparam [5:0] ST_ERROR              = 6'd29;
    localparam [5:0] ST_VEC_PREP           = 6'd30;
    localparam [5:0] ST_VEC_POST           = 6'd31;
    localparam [5:0] ST_LN_SUM_REQ         = 6'd32;
    localparam [5:0] ST_LN_SUM_WAIT        = 6'd33;
    localparam [5:0] ST_LN_MEAN_START      = 6'd34;
    localparam [5:0] ST_LN_MEAN_WAIT       = 6'd35;
    localparam [5:0] ST_LN_VAR_REQ         = 6'd36;
    localparam [5:0] ST_LN_VAR_WAIT        = 6'd37;
    localparam [5:0] ST_LN_VAR_ACC         = 6'd38;
    localparam [5:0] ST_LN_B_REQ           = 6'd39;
    localparam [5:0] ST_LN_B_WAIT          = 6'd40;
    localparam [5:0] ST_RP_REQ             = 6'd41;
    localparam [5:0] ST_RP_WAIT            = 6'd42;
    localparam [5:0] ST_RP_WRITE           = 6'd43;
    // One cycle between the command snapshot and the first repack request,
    // so the registered repack geometry below is valid when it is used.
    localparam [5:0] ST_RP_SETUP           = 6'd44;
    localparam [15:0] LN_SMALL_FAST_MAX    = 16'd16;

    reg [5:0] state_r;
    reg [7:0] op_r;
    reg [31:0] src0_r, src1_r, beta_base_r, dst_r, epsilon_r, watchdog_limit_r;
    reg [15:0] length_r, index_r;
    reg [4:0] scale_shift_r;
    reg signed [31:0] max_r, x_r, gamma_r, beta_r, mean_r;
    reg [31:0] exp_r, output_word_r;
    reg [63:0] sum_exp_r, sum_sq_r, mean_sq_r;
    reg signed [63:0] sum_x_r;
    reg signed [63:0] vector_product_r;
    reg [31:0] rms_root_r, inv_rms_r;
    reg rms_normalize_phase_r, beta_enable_r, pack_enable_r, pack_tile_a_r;
    reg input_tile_a_r;
    reg [31:0] input_row_r;
    reg [15:0] m_size_r, n_size_r, pack_row_r, pack_k_group_r;
    reg [31:0] pack_tile_group_base_r;
    reg [31:0] pack_word_r;
    reg ln_small_fast_r;
    reg signed [31:0] ln_input_cache [0:15];
    integer ln_cache_i;
    reg [15:0] rp_row_r, rp_feature_r;
    reg [1:0] rp_lane_r, rp_write_lane_r;
    reg [31:0] rp_words [0:3];

    reg div_start_r, sqrt_start_r;
    // Legacy divide/sqrt in flight. The shared units ignore start while busy
    // and have no abort, so a terminated command must wait for them before it
    // completes; otherwise the next command consumes the stale result.
    reg l_div_busy_r, l_sqrt_busy_r;
    reg l_busy, l_done, l_error;
    reg [3:0] l_error_code;
    reg [31:0] l_result, l_cycle_count, l_element_count;
    reg [63:0] div_dividend_r, div_divisor_r;
    wire div_busy, div_done, div_error;
    wire [63:0] div_quotient, div_remainder;
    wire sqrt_busy, sqrt_done;
    wire [31:0] sqrt_root;

    // Tile-A input mapping is intentionally limited by the descriptor
    // validator to the 208x192 physical DeiT embedding tensor. Each 16x16
    // tile occupies 256 bytes; within it, Matrix-A stores 4x4 K groups with
    // row lanes contiguous, matching the existing packer.
    wire [31:0] tile_a_index =
        ({16'd0,input_row_r[15:4]} * 32'd12) + {28'd0,index_r[15:4]};
    wire [31:0] tile_a_row_lane = {28'd0,input_row_r[3:0]};
    wire [31:0] tile_a_col_lane = {28'd0,index_r[3:0]};
    wire [31:0] tile_a_word_index =
        (tile_a_row_lane[3:2] << 4) +
        (tile_a_col_lane[3:2] << 2) + tile_a_row_lane[1:0];
    wire [31:0] src0_linear_addr = src0_r + ({16'd0,index_r}<<2);
    wire [31:0] src0_tile_a_addr = src0_r + (tile_a_index << 8) +
                                    (tile_a_word_index << 2);
    wire [31:0] src0_addr = input_tile_a_r ? src0_tile_a_addr : src0_linear_addr;
    wire [31:0] src1_addr = src1_r + ({16'd0,index_r}<<2);
    wire [31:0] beta_addr = beta_base_r + ({16'd0,index_r}<<2);
    // For a 16-element LayerNorm vector, the contract's two truncating
    // divisions by N=16 are exactly magnitude shifts. The signed mean is
    // restored after truncation toward zero; the nonnegative variance uses
    // floor division. Other vector lengths keep the iterative divider path.
    wire [63:0] ln_sum_magnitude = sum_x_r[63] ? (~sum_x_r + 64'd1) : sum_x_r;
    wire packed_requant = ((op_r == OP_REQUANT_I8) ||
                           (op_r == OP_RESIDUAL_REQUANT_I8)) && pack_enable_r;
    wire [31:0] pack_tile_word_index = pack_tile_group_base_r +
        ({16'd0,pack_k_group_r} << 2) + {30'd0,pack_row_r[1:0]};
    wire [31:0] packed_word_index = pack_tile_a_r ? pack_tile_word_index :
                                    {18'd0,index_r[15:2]};
    wire [31:0] dst_addr = dst_r +
                           (packed_requant ?
                            (packed_word_index << 2) :
                            ({16'd0,index_r} << 2));
    wire [31:0] tile_a_lane_shift = {27'd0,index_r[1:0],3'b000};
    wire [31:0] tile_a_shifted = spad_rdata >> tile_a_lane_shift;
    wire signed [7:0] tile_a_signed_byte = tile_a_shifted[7:0];
    // Tile-A unpacking applies only to the LayerNorm source-vector reads.
    // Gamma and beta remain full signed INT32 SPAD operands; applying the
    // byte extraction globally silently truncated their affine parameters.
    wire tile_a_source_read = input_tile_a_r &&
        ((state_r == ST_LN_SUM_WAIT) || (state_r == ST_LN_VAR_WAIT) ||
         (state_r == ST_RMS_X_WAIT));
    wire signed [31:0] spad_signed = tile_a_source_read ?
                                      {{24{tile_a_signed_byte[7]}},tile_a_signed_byte} :
                                      $signed(spad_rdata);
    wire causal_masked = (op_r == OP_CAUSAL_SOFTMAX_Q15) &&
                         (index_r > epsilon_r[15:0]);
    wire valid_operation = (op_mode == OP_SOFTMAX_Q15) ||
                           (op_mode == OP_CAUSAL_SOFTMAX_Q15) ||
                           (op_mode == OP_RMSNORM_Q15) ||
                           (op_mode == OP_LAYERNORM_Q15) ||
                           (op_mode == OP_RESIDUAL_I32) ||
                           (op_mode == OP_RESIDUAL_REQUANT_I8) ||
                           (op_mode == OP_GELU_Q8_8) ||
                           (op_mode == OP_REQUANT_I8) ||
                           (op_mode == OP_SILU_Q8_8) ||
                           (op_mode == OP_TENSOR_REPACK);
    // Admission-time checks deliberately use live inputs; all execution-time
    // decisions below use the latched *_r command snapshot.
    wire input_alignment_error = (|src0_base[1:0]) || (|dst_base[1:0]) ||
                                 (((op_mode == OP_RESIDUAL_I32) ||
                                   (op_mode == OP_RMSNORM_Q15) ||
                                   (op_mode == OP_LAYERNORM_Q15) ||
                                   (op_mode == OP_RESIDUAL_REQUANT_I8)) &&
                                  (src1_base != 0) && (|src1_base[1:0])) ||
                                 ((op_mode == OP_LAYERNORM_Q15) && beta_enable &&
                                  (|beta_base[1:0]));
    wire [31:0] pack_tile_expected_length =
        {16'd0,m_size} * {16'd0,n_size};
    // Repack reuses the existing SFU aux/epsilon descriptor field. Keep this
    // control in the command snapshot just like other SFU auxiliary modes.
    wire [1:0] rp_mode = epsilon_r[1:0];
    wire [1:0] rp_head = epsilon_r[3:2];
    // Repack geometry depends only on the command snapshot. It is registered
    // so the n_size/3 division and the head offset product stay off the SPAD
    // address path; ST_RP_SETUP gives it the cycle it needs after the snapshot.
    reg  [15:0] rp_head_dim_r;
    reg  [15:0] rp_head_col_base_r;
    reg  [31:0] rp_v_panel_stride_r;
    wire [15:0] rp_head_dim = rp_head_dim_r;
    wire [15:0] rp_source_row = (rp_mode == 2'd0) ? rp_row_r :
                                (rp_row_r + {14'd0,rp_lane_r});
    wire [15:0] rp_source_col = rp_head_col_base_r + rp_feature_r;
    wire [31:0] rp_tile_index =
        ({16'd0,rp_source_row[15:4]} * ({16'd0,n_size_r} >> 4)) +
        {28'd0,rp_source_col[15:4]};
    wire [31:0] rp_word_index =
        ({28'd0,rp_source_row[3:2]} << 4) +
        ({28'd0,rp_source_col[3:2]} << 2) +
        {30'd0,rp_source_row[1:0]};
    // Raw Matrix-A words use 1 KiB per tile; packed INT8 0x53 tiles use
    // 256 bytes. aux0/epsilon[4] selects the latter while preserving the
    // existing sparse-source layout when clear.
    wire [31:0] rp_source_addr = src0_r +
                                 (rp_tile_index << (epsilon_r[4] ? 8 : 10)) +
                                 (rp_word_index << 2);
    wire [31:0] rp_k_tile_stride = {16'd0,rp_head_dim} << 4;
    wire [15:0] rp_k_feature = rp_feature_r + rp_write_lane_r;
    wire [31:0] rp_k_dst_addr = dst_r +
        (({16'd0,rp_row_r} >> 4) * rp_k_tile_stride) +
        ({16'd0,rp_k_feature} << 4) + {28'd0,rp_row_r[3:0]};
    wire [31:0] rp_v_panel_stride = rp_v_panel_stride_r;
    wire [15:0] rp_head_dim_next = n_size_r / 16'd3;
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            rp_head_dim_r <= 16'd0;
            rp_head_col_base_r <= 16'd0;
            rp_v_panel_stride_r <= 32'd0;
        end else begin
            rp_head_dim_r <= rp_head_dim_next;
            rp_head_col_base_r <= rp_head * rp_head_dim_next;
            rp_v_panel_stride_r <=
                (({16'd0,m_size_r} << 4) + 32'd4095) & 32'hffff_f000;
        end
    end
    wire [15:0] rp_v_col = rp_feature_r + rp_write_lane_r;
    wire [15:0] rp_v_col_in_panel = rp_v_col[3:0];
    wire [15:0] rp_v_col_group = {rp_v_col_in_panel[3:2],2'b00};
    wire [31:0] rp_v_word_index =
        (({16'd0,rp_v_col_group} >> 2) * ({16'd0,m_size_r} >> 2) * 4) +
        (({16'd0,rp_row_r} >> 2) * 4) +
        {30'd0,rp_v_col_in_panel[1:0]};
    wire [31:0] rp_v_dst_addr = dst_r +
        (({16'd0,rp_v_col} >> 4) * rp_v_panel_stride) +
        (rp_v_word_index << 2);
    wire [31:0] rp_dst_addr = (rp_mode == 2'd0) ?
        (dst_r + ({16'd0,rp_row_r} * {16'd0,rp_head_dim}) +
         {16'd0,rp_feature_r}) :
        ((rp_mode == 2'd1) ? rp_k_dst_addr : rp_v_dst_addr);
    wire [31:0] rp_transposed_word = {
        rp_words[3][rp_write_lane_r*8 +: 8],
        rp_words[2][rp_write_lane_r*8 +: 8],
        rp_words[1][rp_write_lane_r*8 +: 8],
        rp_words[0][rp_write_lane_r*8 +: 8]};
    wire lut_act_mode = (op_mode == OP_GELU_Q8_8) && act_flag;
    wire pack_tile_config_error = (pack_tile_a &&
        ((op_mode != OP_REQUANT_I8 && !lut_act_mode) || !pack_enable ||
         (m_size == 0) || (n_size == 0) ||
         (m_size[1:0] != 0) || (n_size[1:0] != 0) ||
         (pack_tile_expected_length != {16'd0,length}))) ||
        (pack_enable && !pack_tile_a && (op_mode == OP_GELU_Q8_8) && !act_flag);
    wire repack_config_error = (op_mode == OP_TENSOR_REPACK) &&
        ((epsilon[31:5] != 0) || (epsilon[1:0] == 2'd3) ||
         (epsilon[3:2] > 2'd2) || (length == 0) || (m_size < 16) ||
         (m_size > 256) || (m_size[3:0] != 0) || (length > m_size) ||
         (n_size < 48) || (n_size > 384) || ((n_size % 16'd48) != 0) ||
         (src0_stride != 0) || (src1_base != 0) ||
         (beta_base != 0) || beta_enable || (scale_shift != 0) ||
         pack_enable || pack_tile_a || input_tile_a);
    wire last_element = (index_r == length_r - 1'b1);
    wire is_layernorm = (op_r == OP_LAYERNORM_Q15);
    wire is_normalization = (op_r == OP_RMSNORM_Q15) || is_layernorm;
    wire watchdog_expired = l_busy && (watchdog_limit_r != 0) &&
                              (l_cycle_count >= watchdog_limit_r);

    // ---------------------------------------------------------------
    // Round 34 streaming fast path.  Eligibility uses the same live command
    // inputs as legacy admission; any configuration error, unsupported mode
    // or operand aliasing that the stream ordering could observe differently
    // stays on the legacy FSM.
    wire        s_busy, s_done, s_error;
    wire [3:0]  s_error_code;
    wire [31:0] s_result, s_cycle_count, s_element_count;
    wire        s_spad_valid, s_spad_write;
    wire [31:0] s_spad_addr, s_spad_wdata;
    wire        s_div_start, s_div_accelerate, s_sqrt_start;
    wire [63:0] s_div_dividend, s_div_divisor, s_sqrt_radicand;
    reg         last_stream_r;

    wire [33:0] fp_len_bytes = {16'd0, length, 2'b00};
    wire fp_packed = pack_enable && ((op_mode == OP_REQUANT_I8) || lut_act_mode);
    wire [33:0] fp_dst_bytes = fp_packed ?
                               {18'd0, (length + 16'd3) & 16'hfffc} : fp_len_bytes;
    function fp_disjoint;
        input [31:0] a_base; input [33:0] a_bytes;
        input [31:0] b_base; input [33:0] b_bytes;
        begin
            fp_disjoint = ({2'd0, a_base} + a_bytes <= {2'd0, b_base}) ||
                          ({2'd0, b_base} + b_bytes <= {2'd0, a_base});
        end
    endfunction
    wire fp_dst_src0_ok = (dst_base == src0_base && !fp_packed) ||
                          fp_disjoint(dst_base, fp_dst_bytes, src0_base, fp_len_bytes);
    wire fp_dst_src1_ok = (dst_base == src1_base) ||
                          fp_disjoint(dst_base, fp_dst_bytes, src1_base, fp_len_bytes);
    wire fp_row_fits = (length <= FAST_CACHE_DEPTH);
    wire fp_softmax_fits = (length <= FAST_SOFTMAX_MAX);
    wire fp_common_ok = (FAST_PATH_ENABLE != 0) && (length != 0) &&
                        !input_alignment_error && !pack_tile_config_error &&
                        !repack_config_error && !input_tile_a;
    wire fused_request = ENABLE_SFU_GELU_RQ != 0 && op_mode == 8'h3c;
    wire fused_fields_ok = length != 0 && length[1:0] == 0 &&
        length <= 16'd1024 && pack_enable && act_flag && !pack_tile_a &&
        !beta_enable && !input_tile_a && src1_base == 0 && beta_base == 0 &&
        src0_stride == 0 && epsilon == 0 && m_size == 1 && n_size == 1 &&
        src0_base[1:0] == 0 && dst_base[1:0] == 0 &&
        ({2'd0,src0_base}+fp_len_bytes <= 34'd524288) &&
        ({2'd0,dst_base}+{18'd0,length} <= 34'd524288) &&
        fp_disjoint(src0_base,fp_len_bytes,dst_base,{18'd0,length});
    wire stream_eligible = fp_common_ok && (
        (fused_request && fused_fields_ok) ||
        ((op_mode == OP_RESIDUAL_I32) && fp_dst_src0_ok && fp_dst_src1_ok) ||
        ((op_mode == OP_GELU_Q8_8) && fp_dst_src0_ok &&
         (!act_flag || ((src1_base[1:0] == 2'b00) &&
                        fp_disjoint(dst_base, fp_dst_bytes, src1_base, 34'd256)))) ||
        ((op_mode == OP_REQUANT_I8) && fp_dst_src0_ok) ||
        ((op_mode == OP_LAYERNORM_Q15) && fp_row_fits && fp_dst_src0_ok &&
         ((src1_base == 0) || fp_disjoint(dst_base, fp_len_bytes, src1_base, fp_len_bytes)) &&
         (!beta_enable || fp_disjoint(dst_base, fp_len_bytes, beta_base, fp_len_bytes))) ||
        (((op_mode == OP_SOFTMAX_Q15) || (op_mode == OP_CAUSAL_SOFTMAX_Q15)) &&
         fp_softmax_fits && fp_dst_src0_ok));
    wire stream_start = start && (state_r == ST_IDLE) && !s_busy && stream_eligible;

    ai_tensor_sfu_stream #(.CACHE_DEPTH(FAST_CACHE_DEPTH), .CACHE_AW(10), .ENABLE_SFU_GELU_RQ(ENABLE_SFU_GELU_RQ)) stream_u(
        .clk(clk), .resetn(resetn), .start(stream_start), .abort(abort),
        .op_mode(op_mode), .src0_base(src0_base), .src1_base(src1_base),
        .beta_base(beta_base), .beta_enable(beta_enable), .pack_enable(pack_enable),
        .pack_tile_a(pack_tile_a), .act_flag(act_flag),
        .dst_base(dst_base), .length(length),
        .n_size(n_size), .scale_shift(scale_shift), .epsilon(epsilon),
        .watchdog_limit(watchdog_limit),
        .spad_valid(s_spad_valid), .spad_write(s_spad_write), .spad_addr(s_spad_addr),
        .spad_wdata(s_spad_wdata), .spad_ready(spad_ready), .spad_rsp_valid(spad_rsp_valid),
        .spad_rdata(spad_rdata), .spad_parity_error(spad_parity_error),
        .spad_protection_error(spad_protection_error),
        .div_start(s_div_start), .div_accelerate(s_div_accelerate),
        .div_dividend(s_div_dividend), .div_divisor(s_div_divisor),
        .div_done(div_done), .div_error(div_error), .div_quotient(div_quotient),
        .sqrt_start(s_sqrt_start), .sqrt_radicand(s_sqrt_radicand),
        .sqrt_done(sqrt_done), .sqrt_root(sqrt_root),
        .busy(s_busy), .done(s_done), .error(s_error), .error_code(s_error_code),
        .result(s_result), .cycle_count(s_cycle_count), .element_count(s_element_count)
    );

    always @(posedge clk or negedge resetn) begin
        if (!resetn) last_stream_r <= 1'b0;
        else if (start && state_r == ST_IDLE && !s_busy) last_stream_r <= stream_eligible;
    end
    assign busy          = l_busy || s_busy;
    assign done          = l_done || s_done;
    assign error         = l_error || s_error;
    assign error_code    = (s_busy || s_done) ? s_error_code : l_error_code;
    assign result        = last_stream_r ? s_result : l_result;
    assign cycle_count   = last_stream_r ? s_cycle_count : l_cycle_count;
    assign element_count = last_stream_r ? s_element_count : l_element_count;

    ai_unsigned_divider #(.WIDTH(64)) divider_u(
        .clk(clk), .resetn(resetn), .start(div_start_r || s_div_start),
        .accelerate(s_busy ? s_div_accelerate :
                    (op_r == OP_SOFTMAX_Q15) ||
                    (op_r == OP_CAUSAL_SOFTMAX_Q15) ||
                    // Exact reciprocal dividend is 2^30; reuse bounded skip.
                    (is_layernorm && state_r == ST_RMS_INV_WAIT)),
        .dividend(s_busy ? s_div_dividend : div_dividend_r),
        .divisor(s_busy ? s_div_divisor : div_divisor_r),
        .done(div_done), .error(div_error),
        .quotient(div_quotient)
    );

    ai_integer_sqrt sqrt_u(
        .clk(clk), .resetn(resetn), .start(sqrt_start_r || s_sqrt_start),
        .radicand(s_busy ? s_sqrt_radicand : mean_sq_r+epsilon_r),
        .done(sqrt_done), .root(sqrt_root)
    );

    // All fixed-point arithmetic remains combinational.  The surrounding
    // FSM still samples these results at the original SPAD/divider boundaries.
    wire [31:0] softmax_exp_q15;
    wire [31:0] requant_spad;
    wire [31:0] residual_output;
    wire [31:0] gamma_scaled_output;
    wire [31:0] gelu_output;
    // SiLU: x * (x + 768) / 1536 is used only for -768 < x < 768, where the
    // product fits in 22 bits. Computing it from a 12-bit x keeps the
    // constant divider at 24 bits instead of 64 (400 MHz); for every x the
    // result equals clamp_i32(vector_product_r / 1536) of the math block.
    wire signed [11:0] silu_x = x_r[11:0];
    wire signed [23:0] silu_num = silu_x * (silu_x + 12'sd768);
    wire signed [23:0] silu_div = silu_num / 24'sd1536;
    wire [31:0] silu_output = {{8{silu_div[23]}}, silu_div};
    wire [31:0] gelu_piecewise_output =
        (x_r <= -32'sd512) ? 32'd0 :
        (x_r >= 32'sd512) ? x_r : gelu_output;
    wire [31:0] silu_piecewise_output =
        (x_r <= -32'sd768) ? 32'd0 :
        (x_r >= 32'sd768) ? x_r : silu_output;

    ai_tensor_sfu_math math_u(
        .softmax_delta_q8_8(spad_signed - max_r),
        .requant_value(((op_r == OP_RESIDUAL_REQUANT_I8) &&
                        (state_r == ST_VEC_B_WAIT)) ?
                       $signed(residual_output) : spad_signed),
        .requant_shift(scale_shift_r),
        .residual_x(x_r),
        // During the B response, reuse the existing residual datapath.
        .residual_y(((op_r == OP_RESIDUAL_I32 ||
                      op_r == OP_RESIDUAL_REQUANT_I8) &&
                     state_r == ST_VEC_B_WAIT) ?
                    spad_signed : gamma_r),
        .residual_shift((op_r == OP_RESIDUAL_REQUANT_I8) ? 5'd0 :
                        scale_shift_r),
        .gamma_x(x_r), .gamma(gamma_r), .norm_x(32'sd0),
        .norm_inv_rms(32'd0), .norm_beta(32'sd0),
        .norm_add_beta(1'b0), .gelu_product(vector_product_r),
        .silu_product(64'sd0), .softmax_exp_q15(softmax_exp_q15),
        .requant_i8_value(requant_spad), .residual_value(residual_output),
        .gamma_scaled_value(gamma_scaled_output),
        .normalization_value(),  // pipelined below
        .gelu_q8_8_value(gelu_output), .silu_q8_8_value()
    );

    // GELU/SiLU (64-bit product, divide by a constant) and the normalization
    // multiply are registered before output_word_r (400 MHz). ST_VEC_POST
    // spends one settle cycle per GELU/SiLU word and two per normalization
    // word: x * inv_rms is registered first, then shift, beta and saturation.
    // The arithmetic is the same as ai_tensor_sfu_math normalization_value.
    reg [31:0] gelu_post_r, silu_post_r, norm_post_r;
    reg signed [63:0] norm_product_r;
    reg [1:0] post_count_r;
    wire post_needs_wait = !(is_normalization && !rms_normalize_phase_r);
    wire [1:0] post_cycles = is_normalization ? 2'd2 : 2'd1;
    wire post_done = (post_count_r == post_cycles);
    wire signed [63:0] norm_product = x_r * $signed(inv_rms_r);
    wire signed [63:0] norm_scaled = norm_product_r >>> 30;
    wire signed [63:0] norm_biased = is_layernorm ? (norm_scaled + beta_r) : norm_scaled;
    wire [31:0] norm_clamped =
        (norm_biased > 64'sh0000_0000_7fff_ffff) ? 32'h7fff_ffff :
        (norm_biased < -64'sd2147483648) ? 32'h8000_0000 : norm_biased[31:0];
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            gelu_post_r <= 32'd0; silu_post_r <= 32'd0; norm_post_r <= 32'd0;
            norm_product_r <= 64'sd0; post_count_r <= 2'd0;
        end else begin
            gelu_post_r <= gelu_piecewise_output;
            silu_post_r <= silu_piecewise_output;
            norm_product_r <= norm_product;
            norm_post_r <= norm_clamped;
            post_count_r <= ((state_r == ST_VEC_POST) && post_needs_wait && !post_done) ?
                            post_count_r + 2'd1 : 2'd0;
        end
    end

    // Legacy FSM: one read can be in flight. A failed command retires only
    // after it returned (SPEC: accepted reads drain before a failed task
    // completes). Only reads the legacy FSM issued are counted.
    reg  l_rd_pending_r;
    wire l_rd_accept  = !s_busy && spad_valid && !spad_write && spad_ready;
    wire l_rd_drained = !l_rd_accept && (!l_rd_pending_r || spad_rsp_valid);

    always @(*) begin
        spad_valid=1'b0; spad_write=1'b0; spad_addr=0; spad_wdata=output_word_r;
        if (s_busy) begin
            spad_valid=s_spad_valid; spad_write=s_spad_write;
            spad_addr=s_spad_addr; spad_wdata=s_spad_wdata;
        end else begin
            case (state_r)
                ST_SM_MAX_REQ,ST_SM_SUM_REQ,ST_SM_OUT_REQ,ST_RMS_SUM_REQ,
                ST_VEC_A_REQ,ST_LN_SUM_REQ:
                    begin spad_valid=1; spad_addr=src0_addr; end
                ST_RMS_X_REQ: if (!(is_layernorm && ln_small_fast_r)) begin
                    spad_valid=1; spad_addr=src0_addr;
                end
                ST_LN_VAR_REQ: if (!ln_small_fast_r) begin
                    spad_valid=1; spad_addr=src0_addr;
                end
                ST_RMS_G_REQ,ST_VEC_B_REQ: begin spad_valid=1; spad_addr=src1_addr; end
                ST_LN_B_REQ: begin spad_valid=1; spad_addr=beta_addr; end
                ST_SM_WRITE,ST_VEC_WRITE: begin
                    spad_valid=1; spad_write=1; spad_addr=dst_addr; spad_wdata=output_word_r;
                end
                ST_RP_REQ: if (rp_source_row < length_r) begin
                    spad_valid=1; spad_addr=rp_source_addr;
                end
                ST_RP_WRITE: begin
                    spad_valid=1; spad_write=1; spad_addr=rp_dst_addr;
                    spad_wdata=(rp_mode == 2'd0) ? output_word_r : rp_transposed_word;
                end
                default: begin end
            endcase
        end
    end

    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            state_r<=ST_IDLE; op_r<=0; src0_r<=0; src1_r<=0; beta_base_r<=0; dst_r<=0;
            epsilon_r<=1; watchdog_limit_r<=0; length_r<=0; index_r<=0;
            scale_shift_r<=0; max_r<=32'sh8000_0000; x_r<=0; gamma_r<=0; beta_r<=0; mean_r<=0;
            exp_r<=0; output_word_r<=0; sum_exp_r<=0; sum_sq_r<=0;
            mean_sq_r<=0; vector_product_r<=0; rms_root_r<=0; inv_rms_r<=0;
            sum_x_r<=0; rms_normalize_phase_r<=0; beta_enable_r<=0;
            pack_enable_r<=0; pack_word_r<=0; pack_tile_a_r<=0;
            input_tile_a_r<=0; input_row_r<=0;
            m_size_r<=0; n_size_r<=0; pack_row_r<=0; pack_k_group_r<=0;
            pack_tile_group_base_r<=0;
            ln_small_fast_r<=0;
            for (ln_cache_i=0; ln_cache_i<16; ln_cache_i=ln_cache_i+1)
                ln_input_cache[ln_cache_i]<=32'sd0;
            rp_row_r<=0; rp_feature_r<=0; rp_lane_r<=0; rp_write_lane_r<=0;
            rp_words[0]<=0; rp_words[1]<=0; rp_words[2]<=0; rp_words[3]<=0;
            div_start_r<=0; sqrt_start_r<=0; div_dividend_r<=0; div_divisor_r<=0;
            l_busy<=0; l_done<=0; l_error<=0; l_error_code<=0; l_result<=0;
            l_rd_pending_r<=1'b0;
            l_div_busy_r<=1'b0; l_sqrt_busy_r<=1'b0;
            l_cycle_count<=0; l_element_count<=0;
        end else begin
            l_done<=0; div_start_r<=0; sqrt_start_r<=0;
            if (div_start_r) l_div_busy_r<=1'b1; else if (div_done) l_div_busy_r<=1'b0;
            if (sqrt_start_r) l_sqrt_busy_r<=1'b1; else if (sqrt_done) l_sqrt_busy_r<=1'b0;
            if (l_rd_accept) l_rd_pending_r<=1'b1;
            else if (spad_rsp_valid) l_rd_pending_r<=1'b0;
            if (state_r==ST_IDLE && start) l_cycle_count<=0;
            else if (l_busy) l_cycle_count<=l_cycle_count+1'b1;

            if (state_r != ST_ERROR && l_busy && abort) begin l_error_code<=ERR_ABORT; state_r<=ST_ERROR; end
            else if (state_r != ST_ERROR && watchdog_expired) begin
                l_error_code<=ERR_WATCHDOG; state_r<=ST_ERROR;
            end else case (state_r)
                ST_IDLE: begin
                    l_busy<=0; l_error<=0; l_error_code<=0;
                    if (start && !stream_eligible && !s_busy) begin
                        op_r<=op_mode; src0_r<=src0_base; src1_r<=src1_base;
                        beta_base_r<=beta_base; beta_enable_r<=beta_enable;
                        pack_enable_r<=pack_enable; pack_tile_a_r<=pack_tile_a;
                        input_tile_a_r<=input_tile_a;
                        input_row_r<=src0_stride;
                        m_size_r<=m_size; n_size_r<=n_size;
                        ln_small_fast_r <= (op_mode == OP_LAYERNORM_Q15) &&
                                           (length <= LN_SMALL_FAST_MAX);
                        pack_row_r<=0; pack_k_group_r<=0;
                        pack_tile_group_base_r<=0; dst_r<=dst_base;
                        rp_row_r<=0; rp_feature_r<=0; rp_lane_r<=0;
                        rp_write_lane_r<=0;
                        length_r<=length; scale_shift_r<=scale_shift;
                        // For causal Softmax this field is a zero-based query
                        // token index, so zero must remain a valid boundary.
                        // Other SFU operators retain the nonzero epsilon
                        // default used by their normalization arithmetic.
                        epsilon_r <= ((op_mode == OP_CAUSAL_SOFTMAX_Q15) ||
                                      (op_mode == OP_TENSOR_REPACK)) ? epsilon :
                                     (epsilon == 0 ? 32'd1 : epsilon);
                        watchdog_limit_r<=watchdog_limit; index_r<=0;
                        l_element_count<=0; l_busy<=1;
                        max_r<=32'sh8000_0000; sum_exp_r<=0; sum_sq_r<=0; sum_x_r<=0;
                        mean_r<=0; beta_r<=0; pack_word_r<=0;
                        rms_normalize_phase_r<=0;
                        if ((fused_request && !fused_fields_ok) || length==0 || input_alignment_error ||
                            (act_flag && ((op_mode == OP_GELU_Q8_8) ||
                                          (op_mode == OP_REQUANT_I8))) ||
                            (op_mode == OP_RESIDUAL_REQUANT_I8 &&
                             (!pack_enable || length[1:0] != 0)) ||
                            pack_tile_config_error || repack_config_error) begin
                            l_error_code<=ERR_CONFIG; state_r<=ST_ERROR;
                        end else if (!valid_operation) begin
                            l_error_code<=ERR_OP; state_r<=ST_ERROR;
                        end else case (op_mode)
                            OP_SOFTMAX_Q15,OP_CAUSAL_SOFTMAX_Q15: state_r<=ST_SM_MAX_REQ;
                            OP_RMSNORM_Q15: state_r<=ST_RMS_SUM_REQ;
                            OP_LAYERNORM_Q15: state_r<=ST_LN_SUM_REQ;
                            OP_RESIDUAL_I32,OP_RESIDUAL_REQUANT_I8,
                            OP_GELU_Q8_8,OP_REQUANT_I8,OP_SILU_Q8_8:
                                state_r<=ST_VEC_A_REQ;
                            OP_TENSOR_REPACK: state_r<=ST_RP_SETUP;
                            default: begin l_error_code<=ERR_OP; state_r<=ST_ERROR; end
                        endcase
                    end
                end

                ST_SM_MAX_REQ: if (spad_ready) begin
                    if (spad_protection_error) begin l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR; end
                    else state_r<=ST_SM_MAX_WAIT;
                end
                ST_SM_MAX_WAIT: if (spad_rsp_valid) begin
                    if (spad_parity_error) begin l_error_code<=ERR_PARITY; state_r<=ST_ERROR; end
                    else begin
                        if (!causal_masked && spad_signed>max_r) max_r<=spad_signed;
                        if (last_element) begin index_r<=0; sum_exp_r<=0; state_r<=ST_SM_SUM_REQ; end
                        else begin index_r<=index_r+1'b1; state_r<=ST_SM_MAX_REQ; end
                    end
                end
                ST_SM_SUM_REQ: if (spad_ready) begin
                    if (spad_protection_error) begin l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR; end
                    else state_r<=ST_SM_SUM_WAIT;
                end
                ST_SM_SUM_WAIT: if (spad_rsp_valid) begin
                    if (spad_parity_error) begin l_error_code<=ERR_PARITY; state_r<=ST_ERROR; end
                    else begin
                        if (!causal_masked)
                            sum_exp_r <= sum_exp_r + softmax_exp_q15;
                        if (last_element) begin index_r<=0; state_r<=ST_SM_OUT_REQ; end
                        else begin index_r<=index_r+1'b1; state_r<=ST_SM_SUM_REQ; end
                    end
                end
                ST_SM_OUT_REQ: if (spad_ready) begin
                    if (spad_protection_error) begin l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR; end
                    else state_r<=ST_SM_OUT_WAIT;
                end
                ST_SM_OUT_WAIT: if (spad_rsp_valid) begin
                    if (spad_parity_error) begin l_error_code<=ERR_PARITY; state_r<=ST_ERROR; end
                    else if (causal_masked) begin output_word_r<=32'd0; state_r<=ST_SM_WRITE; end
                    else begin exp_r <= softmax_exp_q15; state_r <= ST_SM_DIV_START; end
                end
                ST_SM_DIV_START: begin
                    if (sum_exp_r==0) begin l_error_code<=ERR_NUMERIC; state_r<=ST_ERROR; end
                    else begin
                        div_dividend_r<={17'd0,exp_r,15'd0}; div_divisor_r<=sum_exp_r;
                        div_start_r<=1; state_r<=ST_SM_DIV_WAIT;
                    end
                end
                ST_SM_DIV_WAIT: if (div_done) begin
                    if (div_error) begin l_error_code<=ERR_NUMERIC; state_r<=ST_ERROR; end
                    else begin
                        output_word_r<=div_quotient>64'd32768 ? 32'd32768 : div_quotient[31:0];
                        state_r<=ST_SM_WRITE;
                    end
                end
                ST_SM_WRITE: if (spad_ready) begin
                    if (spad_protection_error) begin l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR; end
                    else begin
                        l_result<=output_word_r; l_element_count<=l_element_count+1'b1;
                        if (last_element) state_r<=ST_DONE;
                        else begin index_r<=index_r+1'b1; state_r<=ST_SM_OUT_REQ; end
                    end
                end

                ST_RMS_SUM_REQ: if (spad_ready) begin
                    if (spad_protection_error) begin l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR; end
                    else state_r<=ST_RMS_SUM_WAIT;
                end
                ST_RMS_SUM_WAIT: if (spad_rsp_valid) begin
                    if (spad_parity_error) begin l_error_code<=ERR_PARITY; state_r<=ST_ERROR; end
                    else begin
                        x_r<=spad_signed;
                        state_r<=ST_RMS_WRITE;
                    end
                end
                ST_RMS_MEAN_DIV_START: begin
                    if (is_layernorm && ((length_r == 16) ||
                                         (length_r == 32))) begin
                        // Exact unsigned power-of-two division; retain the
                        // full accumulator width and all later sqrt checks.
                        mean_sq_r <= (length_r == 32) ?
                                     (sum_sq_r >> 5) : (sum_sq_r >> 4);
                        state_r <= ST_RMS_SQRT_START;
                    end else begin
                        div_dividend_r<=sum_sq_r; div_divisor_r<={48'd0,length_r};
                        div_start_r<=1; state_r<=ST_RMS_MEAN_DIV_WAIT;
                    end
                end
                ST_RMS_MEAN_DIV_WAIT: if (div_done) begin
                    if (div_error) begin l_error_code<=ERR_NUMERIC; state_r<=ST_ERROR; end
                    else begin mean_sq_r<=div_quotient; state_r<=ST_RMS_SQRT_START; end
                end
                ST_RMS_SQRT_START: begin sqrt_start_r<=1; state_r<=ST_RMS_SQRT_WAIT; end
                ST_RMS_SQRT_WAIT: if (sqrt_done) begin
                    if (sqrt_root==0) begin l_error_code<=ERR_NUMERIC; state_r<=ST_ERROR; end
                    else begin rms_root_r<=sqrt_root; state_r<=ST_RMS_INV_START; end
                end
                ST_RMS_INV_START: begin
                    div_dividend_r<=64'h0000_0000_4000_0000;
                    div_divisor_r<={32'd0,rms_root_r}; div_start_r<=1; state_r<=ST_RMS_INV_WAIT;
                end
                ST_RMS_INV_WAIT: if (div_done) begin
                    if (div_error) begin l_error_code<=ERR_NUMERIC; state_r<=ST_ERROR; end
                    else begin
                        inv_rms_r<=div_quotient[31:0]; index_r<=0;
                        rms_normalize_phase_r<=1; state_r<=ST_RMS_X_REQ;
                    end
                end
                ST_RMS_X_REQ: begin
                    if (is_layernorm && ln_small_fast_r) begin
                        x_r <= ln_input_cache[index_r] - mean_r;
                        if (src1_r==0) begin
                            gamma_r<=32'sd32768;
                            state_r<=beta_enable_r ? ST_LN_B_REQ : ST_RMS_WRITE;
                        end else state_r<=ST_RMS_G_REQ;
                    end else if (spad_ready) begin
                        if (spad_protection_error) begin l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR; end
                        else state_r<=ST_RMS_X_WAIT;
                    end
                end
                ST_RMS_X_WAIT: if (spad_rsp_valid) begin
                    if (spad_parity_error) begin l_error_code<=ERR_PARITY; state_r<=ST_ERROR; end
                    else begin
                        x_r<=is_layernorm ? spad_signed-mean_r : spad_signed;
                        if (src1_r==0) begin
                            gamma_r<=32'sd32768;
                            state_r<=(is_layernorm && beta_enable_r) ?
                                    ST_LN_B_REQ : ST_RMS_WRITE;
                        end
                        else state_r<=ST_RMS_G_REQ;
                    end
                end
                ST_RMS_G_REQ: if (spad_ready) begin
                    if (spad_protection_error) begin l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR; end
                    else state_r<=ST_RMS_G_WAIT;
                end
                ST_RMS_G_WAIT: if (spad_rsp_valid) begin
                    if (spad_parity_error) begin l_error_code<=ERR_PARITY; state_r<=ST_ERROR; end
                    else begin
                        gamma_r<=spad_signed;
                        state_r<=(is_layernorm && beta_enable_r) ?
                                ST_LN_B_REQ : ST_RMS_WRITE;
                    end
                end
                ST_RMS_WRITE: begin
                    if (op_r==OP_RESIDUAL_I32) begin
                        output_word_r <= residual_output;
                        state_r<=ST_VEC_WRITE;
                    end else if (!rms_normalize_phase_r) begin
                        vector_product_r<=x_r*x_r;
                        state_r<=ST_VEC_POST;
                    end else begin
                        // Saturating the post-gamma intermediate to INT32 is
                        // both the A3 numeric contract and a clean pipeline
                        // cut before reciprocal scaling.
                        x_r <= gamma_scaled_output;
                        state_r<=ST_VEC_POST;
                    end
                end

                ST_VEC_A_REQ: if (spad_ready) begin
                    if (spad_protection_error) begin l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR; end
                    else state_r<=ST_VEC_A_WAIT;
                end
                ST_VEC_A_WAIT: if (spad_rsp_valid) begin
                    if (spad_parity_error) begin l_error_code<=ERR_PARITY; state_r<=ST_ERROR; end
                    else begin
                        x_r<=spad_signed;
                        if (op_r==OP_RESIDUAL_I32 ||
                            op_r==OP_RESIDUAL_REQUANT_I8) state_r<=ST_VEC_B_REQ;
                        else if (op_r==OP_REQUANT_I8) begin
                            if (!pack_enable_r) begin
                                output_word_r<=requant_spad;
                                state_r<=ST_VEC_WRITE;
                            end else begin
                                case (index_r[1:0])
                                  2'd0: begin
                                    pack_word_r[7:0]<=requant_spad[7:0];
                                    output_word_r<={24'd0,requant_spad[7:0]};
                                  end
                                  2'd1: begin
                                    pack_word_r[15:8]<=requant_spad[7:0];
                                    output_word_r<={16'd0,requant_spad[7:0],
                                                   pack_word_r[7:0]};
                                  end
                                  2'd2: begin
                                    pack_word_r[23:16]<=requant_spad[7:0];
                                    output_word_r<={8'd0,requant_spad[7:0],
                                                   pack_word_r[15:0]};
                                  end
                                  default: begin
                                    pack_word_r[31:24]<=requant_spad[7:0];
                                    output_word_r<={requant_spad[7:0],
                                                   pack_word_r[23:0]};
                                  end
                                endcase
                                if (index_r[1:0]==2'd3 ||
                                    last_element)
                                    state_r<=ST_VEC_WRITE;
                                else begin
                                    index_r<=index_r+1'b1;
                                    state_r<=ST_VEC_A_REQ;
                                end
                            end
                        end else begin
                            state_r<=ST_VEC_PREP;
                        end
                    end
                end
                ST_VEC_B_REQ: if (spad_ready) begin
                    if (spad_protection_error) begin l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR; end
                    else state_r<=ST_VEC_B_WAIT;
                end
                ST_VEC_B_WAIT: if (spad_rsp_valid) begin
                    if (spad_parity_error) begin l_error_code<=ERR_PARITY; state_r<=ST_ERROR; end
                    else begin
                        gamma_r<=spad_signed;
                        if (op_r == OP_RESIDUAL_REQUANT_I8) begin
                            case (index_r[1:0])
                              2'd0: begin
                                pack_word_r[7:0]<=requant_spad[7:0];
                                output_word_r<={24'd0,requant_spad[7:0]};
                              end
                              2'd1: begin
                                pack_word_r[15:8]<=requant_spad[7:0];
                                output_word_r<={16'd0,requant_spad[7:0],
                                               pack_word_r[7:0]};
                              end
                              2'd2: begin
                                pack_word_r[23:16]<=requant_spad[7:0];
                                output_word_r<={8'd0,requant_spad[7:0],
                                               pack_word_r[15:0]};
                              end
                              default: begin
                                pack_word_r[31:24]<=requant_spad[7:0];
                                output_word_r<={requant_spad[7:0],
                                               pack_word_r[23:0]};
                              end
                            endcase
                            if (index_r[1:0] == 2'd3 || last_element)
                                state_r<=ST_VEC_WRITE;
                            else begin
                                index_r<=index_r+1'b1;
                                state_r<=ST_VEC_A_REQ;
                            end
                        end else begin
                            output_word_r<=residual_output;
                            state_r<=ST_VEC_WRITE;
                        end
                    end
                end
                ST_VEC_PREP: begin
                    vector_product_r <= (op_r==OP_GELU_Q8_8) ?
                        (x_r*(x_r+32'sd512)) :
                        (x_r*(x_r+32'sd768));
                    state_r<=ST_VEC_POST;
                end
                ST_VEC_POST: if (!post_needs_wait || post_done) begin
                    if (is_normalization) begin
                        if (!rms_normalize_phase_r) begin
                            sum_sq_r<=sum_sq_r+vector_product_r;
                            if (last_element) begin
                                index_r<=0; state_r<=ST_RMS_MEAN_DIV_START;
                            end else begin
                                index_r<=index_r+1'b1;
                                state_r<=is_layernorm ?
                                        ST_LN_VAR_REQ : ST_RMS_SUM_REQ;
                            end
                        end else begin
                            output_word_r <= norm_post_r;
                            state_r<=ST_VEC_WRITE;
                        end
                    end else begin
                        output_word_r <= (op_r == OP_GELU_Q8_8) ?
                                         gelu_post_r : silu_post_r;
                        state_r<=ST_VEC_WRITE;
                    end
                end
                ST_VEC_WRITE: if (spad_ready) begin
                    if (spad_protection_error) begin l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR; end
                    else begin
                        l_result<=output_word_r;
                        l_element_count<=l_element_count+
                            (packed_requant ?
                             ({30'd0,index_r[1:0]} + 32'd1) : 32'd1);
                        if (packed_requant)
                            pack_word_r<=0;
                        if (packed_requant && pack_tile_a_r) begin
                            if (pack_k_group_r == (n_size_r[15:2] - 1'b1)) begin
                                pack_k_group_r<=0;
                                pack_row_r<=pack_row_r+1'b1;
                                if (pack_row_r[1:0] == 2'd3)
                                    pack_tile_group_base_r<=pack_tile_group_base_r +
                                                            {16'd0,n_size_r};
                            end else begin
                                pack_k_group_r<=pack_k_group_r+1'b1;
                            end
                        end
                        if (last_element) state_r<=ST_DONE;
                        else begin
                            index_r<=index_r+1'b1;
                            if (is_layernorm && ln_small_fast_r) begin
                                // The accepted output uses output_word_r, so
                                // prepare the next cached X without another
                                // SPAD request or a separate setup cycle.
                                x_r <= ln_input_cache[index_r[3:0] + 4'd1] - mean_r;
                                if (src1_r == 0) begin
                                    gamma_r <= 32'sd32768;
                                    state_r <= beta_enable_r ?
                                               ST_LN_B_REQ : ST_RMS_WRITE;
                                end else state_r <= ST_RMS_G_REQ;
                            end else begin
                                state_r<=is_normalization ? ST_RMS_X_REQ : ST_VEC_A_REQ;
                            end
                        end
                    end
                end

                ST_LN_SUM_REQ: if (spad_ready) begin
                    if (spad_protection_error) begin l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR; end
                    else state_r<=ST_LN_SUM_WAIT;
                end
                ST_LN_SUM_WAIT: if (spad_rsp_valid) begin
                    if (spad_parity_error) begin l_error_code<=ERR_PARITY; state_r<=ST_ERROR; end
                    else begin
                        if (ln_small_fast_r)
                            ln_input_cache[index_r] <= spad_signed;
                        sum_x_r<=sum_x_r+{{32{spad_signed[31]}},spad_signed};
                        if (last_element) begin index_r<=0; state_r<=ST_LN_MEAN_START; end
                        else begin index_r<=index_r+1'b1; state_r<=ST_LN_SUM_REQ; end
                    end
                end
                ST_LN_MEAN_START: begin
                    if (length_r == 16) begin
                        if (ln_sum_magnitude[63:4] > 60'd2147483648) begin
                            l_error_code <= ERR_NUMERIC;
                            state_r <= ST_ERROR;
                        end else begin
                            mean_r <= sum_x_r[63] ?
                                -$signed({1'b0, ln_sum_magnitude[35:4]}) :
                                 $signed({1'b0, ln_sum_magnitude[35:4]});
                            sum_sq_r <= 0;
                            index_r <= 0;
                            state_r <= ST_LN_VAR_REQ;
                        end
                    end else if (length_r == 32) begin
                        // Divide the unsigned magnitude, then restore sign:
                        // a signed arithmetic shift would round negatives down.
                        // Match the generic divider's >2^31 l_error threshold,
                        // including its existing quotient==2^31 cast behavior.
                        if (ln_sum_magnitude[63:5] > 59'd2147483648) begin
                            l_error_code <= ERR_NUMERIC;
                            state_r <= ST_ERROR;
                        end else begin
                            mean_r <= sum_x_r[63] ?
                                -$signed(ln_sum_magnitude[36:5]) :
                                 $signed(ln_sum_magnitude[36:5]);
                            sum_sq_r <= 0;
                            index_r <= 0;
                            state_r <= ST_LN_VAR_REQ;
                        end
                    end else begin
                        div_dividend_r<=sum_x_r[63] ? -sum_x_r : sum_x_r;
                        div_divisor_r<={48'd0,length_r}; div_start_r<=1;
                        state_r<=ST_LN_MEAN_WAIT;
                    end
                end
                ST_LN_MEAN_WAIT: if (div_done) begin
                    if (div_error || div_quotient>64'h0000_0000_8000_0000) begin
                        l_error_code<=ERR_NUMERIC; state_r<=ST_ERROR;
                    end else begin
                        mean_r<=sum_x_r[63] ? -$signed(div_quotient[31:0]) :
                                             $signed(div_quotient[31:0]);
                        sum_sq_r<=0; index_r<=0; state_r<=ST_LN_VAR_REQ;
                    end
                end
                ST_LN_VAR_REQ: begin
                    if (ln_small_fast_r) begin
                        x_r <= ln_input_cache[index_r] - mean_r;
                        state_r <= ST_LN_VAR_ACC;
                    end else if (spad_ready) begin
                        if (spad_protection_error) begin l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR; end
                        else state_r<=ST_LN_VAR_WAIT;
                    end
                end
                ST_LN_VAR_WAIT: if (spad_rsp_valid) begin
                    if (spad_parity_error) begin l_error_code<=ERR_PARITY; state_r<=ST_ERROR; end
                    else begin x_r<=spad_signed-mean_r; state_r<=ST_LN_VAR_ACC; end
                end
                ST_LN_VAR_ACC: begin
                    vector_product_r<=x_r*x_r;
                    state_r<=ST_VEC_POST;
                end
                ST_LN_B_REQ: begin
                    // Reuse the output register as the post-gamma staging
                    // register while Beta is fetched. x_r/gamma_r stay stable
                    // under backpressure; repeated captures are idempotent.
                    // Preserve the required INT32 saturation between the two
                    // multipliers; no SPAD-response-to-multiplier bypass.
                    output_word_r <= gamma_scaled_output;
                    if (spad_ready) begin
                        if (spad_protection_error) begin l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR; end
                        else state_r<=ST_LN_B_WAIT;
                    end
                end
                ST_LN_B_WAIT: if (spad_rsp_valid) begin
                    if (spad_parity_error) begin l_error_code<=ERR_PARITY; state_r<=ST_ERROR; end
                    else begin
                        beta_r<=spad_signed;
                        x_r<=output_word_r;
                        state_r<=ST_VEC_POST;
                    end
                end

                // Matrix-A source rows are read through the same scheduler
                // SPAD port as all other SFU operations. K/V repacking gathers
                // a 4x4 INT8 block, then emits four words with token lanes
                // packed in little-endian byte order.
                ST_RP_SETUP: state_r <= ST_RP_REQ;
                ST_RP_REQ: begin
                    if (rp_source_row >= length_r) begin
                        rp_words[rp_lane_r] <= 32'd0;
                        if ((rp_mode == 2'd0) || (rp_lane_r == 2'd3)) begin
                            rp_write_lane_r <= 0;
                            if (rp_mode == 2'd0) output_word_r <= 0;
                            state_r <= ST_RP_WRITE;
                        end else rp_lane_r <= rp_lane_r + 1'b1;
                    end else if (spad_ready) begin
                        if (spad_protection_error) begin
                            l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR;
                        end else state_r<=ST_RP_WAIT;
                    end
                end
                ST_RP_WAIT: if (spad_rsp_valid) begin
                    if (spad_parity_error) begin
                        l_error_code<=ERR_PARITY; state_r<=ST_ERROR;
                    end else begin
                        rp_words[rp_lane_r] <= spad_rdata;
                        if ((rp_mode == 2'd0) || (rp_lane_r == 2'd3)) begin
                            output_word_r <= spad_rdata;
                            rp_write_lane_r <= 0;
                            state_r <= ST_RP_WRITE;
                        end else begin
                            rp_lane_r <= rp_lane_r + 1'b1;
                            state_r <= ST_RP_REQ;
                        end
                    end
                end
                ST_RP_WRITE: if (spad_ready) begin
                    if (spad_protection_error) begin
                        l_error_code<=ERR_PROTECTION; state_r<=ST_ERROR;
                    end else begin
                        l_result <= (rp_mode == 2'd0) ? output_word_r :
                                  rp_transposed_word;
                        l_element_count <= l_element_count + 32'd4;
                        if ((rp_mode == 2'd0) || (rp_write_lane_r == 2'd3)) begin
                            rp_lane_r <= 0;
                            rp_write_lane_r <= 0;
                            if ((rp_feature_r + 16'd4) >= rp_head_dim) begin
                                rp_feature_r <= 0;
                                if ((rp_row_r + ((rp_mode == 2'd0) ? 16'd1 : 16'd4))
                                    >= m_size_r) state_r<=ST_DONE;
                                else begin
                                    rp_row_r <= rp_row_r +
                                        ((rp_mode == 2'd0) ? 16'd1 : 16'd4);
                                    state_r<=ST_RP_REQ;
                                end
                            end else begin
                                rp_feature_r <= rp_feature_r + 16'd4;
                                state_r<=ST_RP_REQ;
                            end
                        end else begin
                            rp_write_lane_r <= rp_write_lane_r + 1'b1;
                        end
                    end
                end

                ST_DONE: begin l_busy<=0; l_done<=1; l_error<=0; state_r<=ST_IDLE; end
                ST_ERROR: if (l_rd_drained && !l_div_busy_r && !l_sqrt_busy_r) begin l_busy<=0; l_done<=1; l_error<=1; state_r<=ST_IDLE; end
                default: state_r<=ST_IDLE;
            endcase
        end
    end
endmodule
