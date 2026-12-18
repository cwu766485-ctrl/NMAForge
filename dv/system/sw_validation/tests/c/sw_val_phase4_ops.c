#include "sw_val_common.h"
#include "nma_runtime.h"
#include "nma_operators.h"

static void fill_i8(uint32_t *rng, int8_t *dst, uint32_t n, int32_t lo, int32_t hi)
{
    uint32_t i;
    for (i = 0u; i < n; ++i)
        dst[i] = (int8_t)sw_rand_range(rng, lo, hi);
}

static void fill_i32(uint32_t *rng, int32_t *dst, uint32_t n, int32_t lo, int32_t hi)
{
    uint32_t i;
    for (i = 0u; i < n; ++i)
        dst[i] = sw_rand_range(rng, lo, hi);
}

static int check_p0(nma_rt_ctx_t *rt, uint32_t *rng)
{
    /* 1. INT8 GEMM (8x8x8) */
    {
        enum { M = 8, N = 8, K = 8 };
        int8_t a[M * K], b[K * N];
        int32_t bias[N], c_hw[M * N], c_ref[M * N];
        uint32_t i;
        fill_i8(rng, a, M * K, -12, 12);
        fill_i8(rng, b, K * N, -12, 12);
        fill_i32(rng, bias, N, -50, 50);
        SW_CHECK_OK(nma_op_int8_gemm(rt, a, b, bias, c_hw, M, N, K, 1u, NMA_ACT_RELU, 0));
        nma_golden_gemm_i8(a, b, bias, c_ref, M, N, K, 1u, NMA_ACT_RELU, 0, NULL);
        for (i = 0u; i < M * N; ++i)
            SW_CHECK(c_hw[i] == c_ref[i]);
    }

    /* 2. Tiled INT8 GEMM (20x20x20 > 16x16 hardware tile) */
    {
        enum { M = 20, N = 20, K = 20 };
        int8_t a[M * K], b[K * N];
        int32_t bias[N], c_hw[M * N], c_ref[M * N];
        uint32_t i;
        fill_i8(rng, a, M * K, -8, 8);
        fill_i8(rng, b, K * N, -8, 8);
        fill_i32(rng, bias, N, -30, 30);
        SW_CHECK_OK(nma_op_int8_gemm(rt, a, b, bias, c_hw, M, N, K, 0u, NMA_ACT_NONE, 0));
        nma_golden_gemm_i8(a, b, bias, c_ref, M, N, K, 0u, NMA_ACT_NONE, 0, NULL);
        for (i = 0u; i < M * N; ++i)
            SW_CHECK(c_hw[i] == c_ref[i]);
    }

    /* 3. INT8 GEMV (6x20) */
    {
        enum { M = 6, K = 20 };
        int8_t a[M * K], x[K];
        int32_t bias[M], y_hw[M], y_ref[M];
        uint32_t i;
        fill_i8(rng, a, M * K, -10, 10);
        fill_i8(rng, x, K, -10, 10);
        fill_i32(rng, bias, M, -40, 40);
        SW_CHECK_OK(nma_op_int8_gemv(rt, a, x, bias, y_hw, M, K, 1u, NMA_ACT_NONE));
        nma_golden_gemv_i8(a, x, bias, y_ref, M, K, 1u, NMA_ACT_NONE);
        for (i = 0u; i < M; ++i)
            SW_CHECK(y_hw[i] == y_ref[i]);
    }

    /* 4. INT8 VDOT */
    {
        enum { LEN = 32 };
        int8_t a[LEN], b[LEN];
        int32_t out_hw = 0, out_ref = 0;
        fill_i8(rng, a, LEN, -15, 15);
        fill_i8(rng, b, LEN, -15, 15);
        SW_CHECK_OK(nma_op_int8_vdot(rt, a, b, LEN, 1u, NMA_ACT_RELU, &out_hw));
        out_ref = nma_golden_vdot_i8(a, b, LEN, 1u, NMA_ACT_RELU);
        SW_CHECK(out_hw == out_ref);
    }

    /* 5. FP16 & BF16 DOT */
    {
        static const uint16_t fp16_a[8] = {
            0x3c00u, 0x4000u, 0xbc00u, 0x3800u, 0x4200u, 0x3c00u, 0xc000u, 0x3400u
        };
        static const uint16_t fp16_b[8] = {
            0x4000u, 0x3c00u, 0x3c00u, 0x4000u, 0x3800u, 0x4200u, 0x3c00u, 0x4400u
        };
        static const uint16_t bf16_a[8] = {
            0x3f80u, 0x4000u, 0xbf80u, 0x3f00u, 0x4040u, 0x3f80u, 0xc000u, 0x3e80u
        };
        static const uint16_t bf16_b[8] = {
            0x4000u, 0x3f80u, 0x3f80u, 0x4000u, 0x3f00u, 0x4040u, 0x3f80u, 0x4080u
        };
        uint32_t hw_bits = 0u, ref_bits = 0u;
        SW_CHECK_OK(nma_op_fp16_dot(rt, fp16_a, fp16_b, 8u, &hw_bits));
        ref_bits = nma_golden_fp16_dot_fp32(fp16_a, fp16_b, 8u);
        SW_CHECK(hw_bits == ref_bits);

        SW_CHECK_OK(nma_op_bf16_dot(rt, bf16_a, bf16_b, 8u, &hw_bits));
        ref_bits = nma_golden_bf16_dot_fp32(bf16_a, bf16_b, 8u);
        SW_CHECK(hw_bits == ref_bits);
    }

    return 0;
}

static int check_p1(nma_rt_ctx_t *rt, uint32_t *rng)
{
    /* 1. CNN 3x3 & DWConv3x3 (valid padding -> (H-2)*(W-2)) */
    {
        enum { H = 6, W = 6, C = 2, OH = 4, OW = 4 };
        int8_t in_hw[H * W], w[9];
        int32_t out_hw[OH * OW], out_ref[OH * OW];
        int8_t in_chw[C * H * W], dw_w[C * 9];
        int32_t dw_hw[C * OH * OW], dw_ref[C * OH * OW];
        uint32_t i;

        fill_i8(rng, in_hw, H * W, -16, 16);
        fill_i8(rng, w, 9, -8, 8);
        SW_CHECK_OK(nma_op_conv3x3(rt, in_hw, w, out_hw, H, W));
        nma_golden_conv3x3_i8(in_hw, w, out_ref, H, W);
        for (i = 0u; i < OH * OW; ++i)
            SW_CHECK(out_hw[i] == out_ref[i]);

        fill_i8(rng, in_chw, C * H * W, -16, 16);
        fill_i8(rng, dw_w, C * 9, -8, 8);
        SW_CHECK_OK(nma_op_dwconv3x3(rt, in_chw, dw_w, dw_hw, C, H, W));
        for (i = 0u; i < C; ++i)
            nma_golden_conv3x3_i8(&in_chw[i * H * W], &dw_w[i * 9u],
                                  &dw_ref[i * OH * OW], H, W);
        for (i = 0u; i < C * OH * OW; ++i)
            SW_CHECK(dw_hw[i] == dw_ref[i]);
    }

    /* 2. All SFU operators */
    {
        enum { LEN = 16 };
        int32_t x[LEN], y[LEN], gamma[LEN], beta[LEN];
        int32_t out_hw[LEN], out_ref[LEN];
        int8_t req_hw[LEN], req_ref[LEN];
        uint32_t i;

        fill_i32(rng, x, LEN, -256, 256);
        fill_i32(rng, y, LEN, -128, 128);
        fill_i32(rng, gamma, LEN, 16384, 32768);
        fill_i32(rng, beta, LEN, -32, 32);

        SW_CHECK_OK(nma_op_sfu_softmax(rt, x, out_hw, LEN));
        nma_golden_softmax_q15(x, out_ref, LEN);
        for (i = 0u; i < LEN; ++i) SW_CHECK(out_hw[i] == out_ref[i]);

        SW_CHECK_OK(nma_op_sfu_causal_softmax(rt, x, out_hw, LEN, 5u));
        nma_golden_causal_softmax_q15(x, out_ref, LEN, 5u);
        for (i = 0u; i < LEN; ++i) SW_CHECK(out_hw[i] == out_ref[i]);

        SW_CHECK_OK(nma_op_sfu_rmsnorm(rt, x, gamma, out_hw, LEN, 1));
        nma_golden_rmsnorm_q15(x, gamma, out_ref, LEN, 1);
        for (i = 0u; i < LEN; ++i) SW_CHECK(out_hw[i] == out_ref[i]);

        SW_CHECK_OK(nma_op_sfu_layernorm(rt, x, gamma, beta, out_hw, LEN, 1));
        nma_golden_layernorm_q15(x, gamma, beta, out_ref, LEN, 1);
        for (i = 0u; i < LEN; ++i) SW_CHECK(out_hw[i] == out_ref[i]);

        SW_CHECK_OK(nma_op_sfu_residual(rt, x, y, out_hw, LEN, 1u));
        nma_golden_residual_i32(x, y, out_ref, LEN, 1u);
        for (i = 0u; i < LEN; ++i) SW_CHECK(out_hw[i] == out_ref[i]);

        SW_CHECK_OK(nma_op_sfu_gelu(rt, x, out_hw, LEN));
        nma_golden_gelu_q8_8(x, out_ref, LEN);
        for (i = 0u; i < LEN; ++i) SW_CHECK(out_hw[i] == out_ref[i]);

        SW_CHECK_OK(nma_op_sfu_silu(rt, x, out_hw, LEN));
        nma_golden_silu_q8_8(x, out_ref, LEN);
        for (i = 0u; i < LEN; ++i) SW_CHECK(out_hw[i] == out_ref[i]);

        SW_CHECK_OK(nma_op_sfu_requant(rt, x, req_hw, LEN, 2u, 1));
        nma_golden_requant_i8(x, req_ref, LEN, 2u, 1);
        for (i = 0u; i < LEN; ++i) SW_CHECK(req_hw[i] == req_ref[i]);
    }

    /* 3. KV Cache Write & Read */
    {
        uint32_t kv_base = 0u;
        uint32_t src_w[8], dst_w[8];
        uint32_t i;
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt->spad, 256u, 16u, &kv_base));
        for (i = 0u; i < 8u; ++i)
            src_w[i] = 0xa5000000u + (i * 0x0101u) + (sw_prng(rng) & 0xffu);
        SW_CHECK_OK(nma_op_kv_write(rt, src_w, kv_base, 1u, 2u, 8u, 32u, 128u));
        memset(dst_w, 0, sizeof(dst_w));
        SW_CHECK_OK(nma_op_kv_read(rt, kv_base, dst_w, 1u, 2u, 8u, 32u, 128u));
        for (i = 0u; i < 8u; ++i)
            SW_CHECK(dst_w[i] == src_w[i]);
    }

    return 0;
}

static int check_p2(nma_rt_ctx_t *rt, uint32_t *rng)
{
    /* 1. Multi-head/self Attention composite operator */
    {
        enum { SEQ = 8, D = 8 };
        int8_t x[SEQ * D], wq[D * D], wk[D * D], wv[D * D], wo[D * D];
        int32_t out_hw[SEQ * D], out_ref[SEQ * D];
        uint32_t i;

        fill_i8(rng, x, SEQ * D, -6, 6);
        fill_i8(rng, wq, D * D, -4, 4);
        fill_i8(rng, wk, D * D, -4, 4);
        fill_i8(rng, wv, D * D, -4, 4);
        fill_i8(rng, wo, D * D, -4, 4);

        SW_CHECK_OK(nma_op_attention(rt, x, wq, wk, wv, wo,
                                     SEQ, D, 2u, 2u, 14u, 2u, out_hw));
        nma_golden_attention_i8(x, wq, wk, wv, wo,
                                SEQ, D, 2u, 2u, 14u, 2u, out_ref);
        for (i = 0u; i < SEQ * D; ++i)
            SW_CHECK(out_hw[i] == out_ref[i]);
    }

    /* 2. FFN composite operator (SiLU + Residual + LayerNorm) */
    {
        enum { SEQ = 8, D = 8, DFF = 12 };
        int8_t x[SEQ * D], w_up[D * DFF], w_down[DFF * D];
        int32_t res[SEQ * D], gamma[D], beta[D];
        int32_t out_hw[SEQ * D], out_ref[SEQ * D];
        uint32_t i;

        fill_i8(rng, x, SEQ * D, -6, 6);
        fill_i8(rng, w_up, D * DFF, -4, 4);
        fill_i8(rng, w_down, DFF * D, -4, 4);
        fill_i32(rng, res, SEQ * D, -32, 32);
        fill_i32(rng, gamma, D, 16384, 32768);
        fill_i32(rng, beta, D, -16, 16);

        SW_CHECK_OK(nma_op_ffn(rt, x, w_up, w_down, res, gamma, beta,
                               SEQ, D, DFF, 1u, 3u, 1u, 1, out_hw));
        nma_golden_ffn_i8(x, w_up, w_down, res, gamma, beta,
                          SEQ, D, DFF, 1u, 3u, 1u, 1, out_ref);
        for (i = 0u; i < SEQ * D; ++i)
            SW_CHECK(out_hw[i] == out_ref[i]);
    }

    return 0;
}

int sw_val_run_phase4_ops(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    uint32_t rng = seed ^ (case_id * 0x9e3779b9u) ^ 0x5034u;
    nma_rt_ctx_t rt;
    (void)case_id;

    SW_CHECK_OK(nma_rt_init(&rt, dev, NMA_POLICY_HW_OR_CPU_FALLBACK));

    if (check_p0(&rt, &rng) != 0)
        return 1;
    if (check_p1(&rt, &rng) != 0)
        return 1;
    if (check_p2(&rt, &rng) != 0)
        return 1;

    SW_CHECK(rt.stats.hw_ops > 0u);
    SW_CHECK(rt.stats.cpu_fallback_ops == 0u);

    /* Explicit unaligned shape -> CPU fallback check */
    {
        int8_t a[25], b[25];
        int32_t c_hw[25], c_ref[25];
        uint32_t i;
        fill_i8(&rng, a, 25u, -5, 5);
        fill_i8(&rng, b, 25u, -5, 5);
        SW_CHECK_OK(nma_op_int8_gemm(&rt, a, b, NULL, c_hw, 5u, 5u, 5u, 0u, NMA_ACT_NONE, 0));
        nma_golden_gemm_i8(a, b, NULL, c_ref, 5u, 5u, 5u, 0u, NMA_ACT_NONE, 0, NULL);
        for (i = 0u; i < 25u; ++i)
            SW_CHECK(c_hw[i] == c_ref[i]);
        SW_CHECK(rt.stats.cpu_fallback_ops == 1u);
    }

    printf("[SW_VAL_PHASE4_OPS_PASS] hw_ops=%u tiles=%u fallback=%u\n",
           rt.stats.hw_ops, rt.stats.tiles_executed, rt.stats.cpu_fallback_ops);
    return 0;
}
