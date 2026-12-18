#include "sw_val_common.h"

static int run_single_desc(nma_dev_t *dev, const nma_desc_t *desc, nma_completion_t *cpl)
{
    uint16_t tid = 0u;
    nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);
    SW_CHECK_OK(nma_submit(dev, desc, &tid));
    SW_CHECK_OK(nma_wait(dev, tid, cpl, 100000u));
    return 0;
}

int sw_val_run_gate3(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    nma_desc_t d;
    nma_completion_t cpl;
    uint32_t i, r, c;
    (void)seed;

    switch (case_id % 30u) {
    case 0: {
        /* 0x10 VDOT_INT8 */
        int8_t a[16], b[16];
        for (i = 0u; i < 16u; ++i) { a[i] = (int8_t)(i + 1u); b[i] = (int8_t)(16u - i); }
        int32_t exp = nma_golden_vdot_i8(a, b, 16u, 1u, NMA_ACT_RELU);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, a, 16u));
        SW_CHECK_OK(nma_spad_write(dev, 0x4040u, b, 16u));
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 4u, 0u, 1u, NMA_ACT_RELU, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK((int32_t)cpl.result == exp);
        break;
    }
    case 1: {
        /* 0x11 GEMV_INT8: RTL uses src0=vector, src1=matrix[m,k] */
        int8_t a[4 * 8], b[8];
        int32_t exp[4], got[4];
        for (i = 0u; i < 32u; ++i) a[i] = (int8_t)((int32_t)(i % 7u) - 3);
        for (i = 0u; i < 8u; ++i) b[i] = (int8_t)(i + 1u);
        nma_golden_gemv_i8(a, b, NULL, exp, 4u, 8u, 0u, 0u);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, b, sizeof(b)));
        SW_CHECK_OK(nma_spad_write(dev, 0x4100u, a, sizeof(a)));
        nma_desc_init_compute(&d, NMA_OP_GEMV_INT8, 0u, 0x4000u, 0x4100u, 0u, 0x4200u,
                              4u, 1u, 2u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK_OK(nma_spad_read(dev, 0x4200u, got, sizeof(got)));
        SW_CHECK(memcmp(exp, got, sizeof(exp)) == 0);
        break;
    }
    case 2: case 3: case 4: case 5: {
        /* 0x12 GEMM_INT8, 0x13 CONV1X1, 0x14 CONV3X3, 0x15 DWCONV3X3 */
        uint8_t ops[4] = { NMA_OP_GEMM_INT8, NMA_OP_CONV1X1_INT8, NMA_OP_CONV3X3_INT8, NMA_OP_DWCONV3X3_INT8 };
        uint8_t op = ops[case_id - 2u];
        int8_t a[16], b[16];
        int32_t exp[4], got[4];
        for (i = 0u; i < 16u; ++i) { a[i] = (int8_t)(i + 1u); b[i] = (int8_t)((i & 3u) + 1u); }
        nma_golden_gemm_i8(a, b, NULL, exp, 2u, 2u, 8u, 0u, 0u, 0, NULL);
        /* For scalar 0x12..0x14: B is stored [col * k_words + k] */
        if (op == NMA_OP_DWCONV3X3_INT8) {
            for (r = 0u; r < 2u; ++r)
                for (c = 0u; c < 2u; ++c)
                    exp[r * 2u + c] = nma_golden_vdot_i8(&a[(r * 2u + c) * 4u], &b[c * 4u], 4u, 0u, 0u);
            SW_CHECK_OK(nma_spad_write(dev, 0x4000u, a, 16u));
            SW_CHECK_OK(nma_spad_write(dev, 0x4100u, b, 16u));
            nma_desc_init_compute(&d, op, 0u, 0x4000u, 0x4100u, 0u, 0x4200u,
                                  2u, 2u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        } else {
            int8_t b_t[16];
            for (r = 0u; r < 2u; ++r)
                for (c = 0u; c < 8u; ++c)
                    b_t[r * 8u + c] = (int8_t)((c & 3u) + 1u);
            nma_golden_gemm_i8(a, b_t, NULL, exp, 2u, 2u, 8u, 0u, 0u, 0, NULL);
            /* Pack B as [col][k] = b_t^T */
            {
                int8_t b_col[16];
                for (c = 0u; c < 2u; ++c)
                    for (i = 0u; i < 8u; ++i)
                        b_col[c * 8u + i] = b_t[i * 2u + c];
                SW_CHECK_OK(nma_spad_write(dev, 0x4000u, a, 16u));
                SW_CHECK_OK(nma_spad_write(dev, 0x4100u, b_col, 16u));
            }
            nma_desc_init_compute(&d, op, 0u, 0x4000u, 0x4100u, 0u, 0x4200u,
                                  2u, 2u, 2u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        }
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK_OK(nma_spad_read(dev, 0x4200u, got, sizeof(got)));
        SW_CHECK(memcmp(exp, got, sizeof(exp)) == 0);
        break;
    }
    case 6: case 7: {
        /* 0x16 CONV3X3_LINEBUF & 0x17 DWCONV3X3_LINEBUF */
        int8_t img[5 * 5], wt[9];
        uint32_t img_w[25], wt_w[9];
        int32_t exp[9], got[9];
        uint8_t op = (case_id == 6u) ? NMA_OP_CONV3X3_LINEBUF : NMA_OP_DWCONV3X3_LINEBUF;
        for (i = 0u; i < 25u; ++i) { img[i] = (int8_t)((int32_t)(i % 9u) - 4); img_w[i] = (uint32_t)(int32_t)img[i]; }
        for (i = 0u; i < 9u; ++i) { wt[i] = (int8_t)(i - 4); wt_w[i] = (uint32_t)(int32_t)wt[i]; }
        nma_golden_conv3x3_i8(img, wt, exp, 5u, 5u);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, img_w, sizeof(img_w)));
        SW_CHECK_OK(nma_spad_write(dev, 0x4100u, wt_w, sizeof(wt_w)));
        nma_desc_init_compute(&d, op, 0u, 0x4000u, 0x4100u, 0u, 0x4200u,
                              5u, 5u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK_OK(nma_spad_read(dev, 0x4200u, got, sizeof(got)));
        SW_CHECK(memcmp(exp, got, sizeof(exp)) == 0);
        break;
    }
    case 8: {
        /* 0x20 BANKED_VDOT (CNM) */
        int8_t a[16], b[16];
        for (i = 0u; i < 16u; ++i) { a[i] = (int8_t)(i + 1u); b[i] = (int8_t)(16u - i); }
        int32_t exp = nma_golden_vdot_i8(a, b, 16u, 0u, 0u);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, a, 16u));
        SW_CHECK_OK(nma_spad_write(dev, 0x4040u, b, 16u));
        nma_desc_init_compute(&d, NMA_OP_BANKED_VDOT, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK((int32_t)cpl.result == exp);
        break;
    }
    case 9: {
        /* 0x21 BANKED_GEMV (CNM) */
        int8_t a[16], b[4 * 16];
        int32_t exp[4], got[4];
        for (i = 0u; i < 16u; ++i) a[i] = (int8_t)(i + 1u);
        for (i = 0u; i < 64u; ++i) b[i] = (int8_t)((int32_t)(i % 5u) - 2);
        nma_golden_gemv_i8(b, a, NULL, exp, 4u, 16u, 0u, 0u);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, a, 16u));
        SW_CHECK_OK(nma_spad_write(dev, 0x4100u, b, 64u));
        nma_desc_init_compute(&d, NMA_OP_BANKED_GEMV, 0u, 0x4000u, 0x4100u, 0u, 0x4200u,
                              4u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK_OK(nma_spad_read(dev, 0x4200u, got, sizeof(got)));
        SW_CHECK(memcmp(exp, got, sizeof(exp)) == 0);
        break;
    }
    case 10: case 11: case 12: {
        /* 0x30 TENSOR_GEMM: 4x4, 16x16, and 20x20 macro-tile + bias + acc */
        uint32_t dim = (case_id == 10u) ? 4u : (case_id == 11u) ? 16u : 20u;
        int acc_en = (case_id == 12u) ? 1 : 0;
        int8_t a[400], b[400];
        uint32_t a_tile[100], b_tile[100];
        int32_t bias[20], c_old[400], exp[400], got[400];
        for (i = 0u; i < dim * dim; ++i) {
            a[i] = (int8_t)((int32_t)(i % 9u) - 4);
            b[i] = (int8_t)((int32_t)((i * 3u) % 7u) - 3);
            c_old[i] = acc_en ? (int32_t)(i + 10u) : 0;
        }
        for (i = 0u; i < dim; ++i) bias[i] = (int32_t)(i * 2u - 5);
        nma_golden_gemm_i8(a, b, bias, exp, dim, dim, dim, 1u, NMA_ACT_NONE, acc_en, c_old);
        sw_pack_matrix_a_tile(a, dim, dim, a_tile);
        sw_pack_matrix_b_tile(b, dim, dim, b_tile);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, a_tile, dim * dim));
        SW_CHECK_OK(nma_spad_write(dev, 0x5000u, b_tile, dim * dim));
        SW_CHECK_OK(nma_spad_write(dev, 0x6000u, bias, dim * 4u));
        if (acc_en)
            SW_CHECK_OK(nma_spad_write(dev, 0x7000u, c_old, dim * dim * 4u));
        nma_desc_init_compute(&d, NMA_OP_TENSOR_GEMM, 0u, 0x4000u, 0x5000u, 0x6000u, 0x7000u,
                              (uint16_t)dim, (uint16_t)dim, (uint16_t)(dim / 4u),
                              (uint8_t)(NMA_DESC_F_BIAS | (acc_en ? NMA_DESC_F_GEMM_ACC : 0u)),
                              1u, NMA_ACT_NONE, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK_OK(nma_spad_read(dev, 0x7000u, got, dim * dim * 4u));
        SW_CHECK(memcmp(exp, got, dim * dim * 4u) == 0);
        break;
    }
    case 13: {
        /* 0x31 BATCH_GEMM (2 batches of 4x4x8) */
        int8_t a[2 * 32], b[2 * 32];
        uint32_t a_tile[16], b_tile[16];
        int32_t exp[2 * 16], got[2 * 16];
        uint32_t batch;
        for (i = 0u; i < 64u; ++i) {
            a[i] = (int8_t)((int32_t)(i % 5u) - 2);
            b[i] = (int8_t)((int32_t)((i * 2u) % 7u) - 3);
        }
        for (batch = 0u; batch < 2u; ++batch) {
            nma_golden_gemm_i8(&a[batch * 32u], &b[batch * 32u], NULL,
                               &exp[batch * 16u], 4u, 4u, 8u, 0u, 0u, 0, NULL);
            sw_pack_matrix_a_tile(&a[batch * 32u], 4u, 8u, &a_tile[batch * 8u]);
            sw_pack_matrix_b_tile(&b[batch * 32u], 8u, 4u, &b_tile[batch * 8u]);
        }
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, a_tile, sizeof(a_tile)));
        SW_CHECK_OK(nma_spad_write(dev, 0x5000u, b_tile, sizeof(b_tile)));
        nma_desc_init_compute(&d, NMA_OP_BATCH_GEMM, 0u, 0x4000u, 0x5000u, 0u, 0x7000u,
                              4u, 4u, 2u, 0u, 0u, 0u, 0u, 32u, 32u, 64u, 2u, 1u, 0u, 0u, 0u);
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK_OK(nma_spad_read(dev, 0x7000u, got, sizeof(got)));
        SW_CHECK(memcmp(exp, got, sizeof(exp)) == 0);
        break;
    }
    case 14: case 15: {
        /* 0x52 TENSOR_GEMV_KFOLD (narrow N=4 and wide N=32) */
        uint32_t m = 2u, k = 8u;
        uint32_t n = (case_id == 14u) ? 4u : 32u;
        uint32_t a_stride = 16u;
        uint32_t b_stride = (n + 15u) & ~15u;
        int8_t a_lin[2 * 8], b_lin[8 * 32], a_pad[2 * 16], b_pad[8 * 32];
        int32_t exp[2 * 32], got[2 * 32];
        memset(a_pad, 0, sizeof(a_pad));
        memset(b_pad, 0, sizeof(b_pad));
        for (r = 0u; r < m; ++r)
            for (c = 0u; c < k; ++c) {
                a_lin[r * k + c] = (int8_t)(r + c + 1u);
                a_pad[r * a_stride + c] = a_lin[r * k + c];
            }
        for (r = 0u; r < k; ++r)
            for (c = 0u; c < n; ++c) {
                b_lin[r * n + c] = (int8_t)((int32_t)((r + c) % 5u) - 2);
                b_pad[r * b_stride + c] = b_lin[r * n + c];
            }
        nma_golden_gemm_i8(a_lin, b_lin, NULL, exp, m, n, k, 0u, 0u, 0, NULL);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, a_pad, m * a_stride));
        SW_CHECK_OK(nma_spad_write(dev, 0x5000u, b_pad, k * b_stride));
        nma_desc_init_compute(&d, NMA_OP_TENSOR_GEMV_KFOLD, 0u, 0x4000u, 0x5000u, 0u, 0x7000u,
                              (uint16_t)m, (uint16_t)n, (uint16_t)k,
                              0u, 0u, 0u, 0u, 0u, 0u, 0u, 1u, 0u, 0u, 0u, 0u);
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK_OK(nma_spad_read(dev, 0x7000u, got, m * n * 4u));
        SW_CHECK(memcmp(exp, got, m * n * 4u) == 0);
        break;
    }
    case 16: case 17: {
        /* 0x32 SOFTMAX_Q15 & 0x39 CAUSAL_SOFTMAX_Q15 */
        int32_t x[8] = { 256, 512, 0, -256, 128, -512, 384, -128 };
        int32_t exp[8], got[8];
        uint8_t op = (case_id == 16u) ? NMA_OP_SOFTMAX_Q15 : NMA_OP_CAUSAL_SOFTMAX_Q15;
        uint32_t qidx = (case_id == 16u) ? 0u : 3u;
        if (case_id == 16u) nma_golden_softmax_q15(x, exp, 8u);
        else nma_golden_causal_softmax_q15(x, exp, 8u, qidx);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, x, sizeof(x)));
        nma_desc_init_compute(&d, op, 0u, 0x4000u, 0u, 0u, 0x4100u,
                              1u, 1u, 8u, 0u, 0u, 0u, qidx, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK_OK(nma_spad_read(dev, 0x4100u, got, sizeof(got)));
        SW_CHECK(memcmp(exp, got, sizeof(exp)) == 0);
        break;
    }
    case 18: case 19: {
        /* 0x33 RMSNORM_Q15 & 0x38 LAYERNORM_Q15 */
        int32_t x[8] = { 100, -200, 300, -400, 150, 250, -50, 50 };
        int32_t g[8] = { 32768, 32768, 16384, 32768, 32768, 16384, 32768, 32768 };
        int32_t b[8] = { 1, 2, 3, 4, -1, -2, -3, -4 };
        int32_t exp[8], got[8];
        if (case_id == 18u) {
            nma_golden_rmsnorm_q15(x, g, exp, 8u, 1);
            SW_CHECK_OK(nma_spad_write(dev, 0x4000u, x, sizeof(x)));
            SW_CHECK_OK(nma_spad_write(dev, 0x4100u, g, sizeof(g)));
            nma_desc_init_compute(&d, NMA_OP_RMSNORM_Q15, 0u, 0x4000u, 0x4100u, 0u, 0x4300u,
                                  1u, 1u, 8u, 0u, 0u, 0u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        } else {
            nma_golden_layernorm_q15(x, g, b, exp, 8u, 1);
            SW_CHECK_OK(nma_spad_write(dev, 0x4000u, x, sizeof(x)));
            SW_CHECK_OK(nma_spad_write(dev, 0x4100u, g, sizeof(g)));
            SW_CHECK_OK(nma_spad_write(dev, 0x4200u, b, sizeof(b)));
            nma_desc_init_compute(&d, NMA_OP_LAYERNORM_Q15, 0u, 0x4000u, 0x4100u, 0x4200u, 0x4300u,
                                  1u, 1u, 8u, NMA_DESC_F_BIAS, 0u, 0u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        }
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK_OK(nma_spad_read(dev, 0x4300u, got, sizeof(got)));
        SW_CHECK(memcmp(exp, got, sizeof(exp)) == 0);
        break;
    }
    case 20: case 21: case 22: {
        /* 0x34 RESIDUAL_I32, 0x35 GELU_Q8_8, 0x37 SILU_Q8_8 */
        int32_t x[8] = { -800, -512, -256, 0, 128, 256, 512, 900 };
        int32_t y[8] = { 10, 20, 30, 40, -10, -20, -30, -40 };
        int32_t exp[8], got[8];
        uint8_t op = (case_id == 20u) ? NMA_OP_RESIDUAL_I32 :
                     (case_id == 21u) ? NMA_OP_GELU_Q8_8 : NMA_OP_SILU_Q8_8;
        if (case_id == 20u) nma_golden_residual_i32(x, y, exp, 8u, 1u);
        else if (case_id == 21u) nma_golden_gelu_q8_8(x, exp, 8u);
        else nma_golden_silu_q8_8(x, exp, 8u);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, x, sizeof(x)));
        SW_CHECK_OK(nma_spad_write(dev, 0x4100u, y, sizeof(y)));
        nma_desc_init_compute(&d, op, 0u, 0x4000u, (case_id == 20u) ? 0x4100u : 0u, 0u, 0x4200u,
                              1u, 1u, 8u, 0u, (case_id == 20u) ? 1u : 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK_OK(nma_spad_read(dev, 0x4200u, got, sizeof(got)));
        SW_CHECK(memcmp(exp, got, sizeof(exp)) == 0);
        break;
    }
    case 23: {
        /* 0x35 GELU LUT activation (flags[7] + flags[4] packed) */
        int32_t x[8] = { -200, -100, -4, 0, 4, 50, 200, 1000 };
        int8_t lut[256];
        int32_t exp32[8];
        int8_t exp8[8], got8[8];
        for (i = 0u; i < 256u; ++i) lut[i] = (int8_t)(((int32_t)i - 128) / 2);
        nma_golden_lut_act(x, lut, exp32, 8u, 2u);
        for (i = 0u; i < 8u; ++i) exp8[i] = (int8_t)exp32[i];
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, x, sizeof(x)));
        SW_CHECK_OK(nma_spad_write(dev, 0x4100u, lut, sizeof(lut)));
        nma_desc_init_compute(&d, NMA_OP_GELU_Q8_8, 0u, 0x4000u, 0x4100u, 0u, 0x4300u,
                              1u, 1u, 8u, NMA_DESC_F_SFU_LUT_OR_RND | NMA_DESC_F_PACK_I8,
                              2u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK_OK(nma_spad_read(dev, 0x4300u, got8, sizeof(got8)));
        SW_CHECK(memcmp(exp8, got8, sizeof(exp8)) == 0);
        break;
    }
    case 24: {
        /* 0x36 REQUANT_I8 (round-nearest flags[7] + Tile-A pack flags[4]|flags[5]) */
        int32_t x[16];
        int8_t exp8[16];
        uint32_t exp_tile[4], got_tile[4];
        for (i = 0u; i < 16u; ++i) x[i] = (int32_t)(i * 7u - 40);
        nma_golden_requant_i8(x, exp8, 16u, 2u, 1);
        sw_pack_matrix_a_tile(exp8, 4u, 4u, exp_tile);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, x, sizeof(x)));
        nma_desc_init_compute(&d, NMA_OP_REQUANT_I8, 0u, 0x4000u, 0u, 0u, 0x4200u,
                              4u, 4u, 16u,
                              NMA_DESC_F_SFU_LUT_OR_RND | NMA_DESC_F_PACK_I8 | NMA_DESC_F_PACK_I8_TILE_A,
                              2u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK_OK(nma_spad_read(dev, 0x4200u, got_tile, sizeof(got_tile)));
        SW_CHECK(memcmp(exp_tile, got_tile, sizeof(exp_tile)) == 0);
        break;
    }
    case 25: case 26: {
        /* 0x50 BF16_DOT_ACC_FP32 & 0x51 FP16_DOT_ACC_FP32 (odd K=5) */
        uint16_t fa[6] = { 0x3c00u, 0x4000u, 0x4200u, 0xc000u, 0x3800u, 0u };
        uint16_t fb[6] = { 0x4000u, 0x4200u, 0x3c00u, 0x3c00u, 0x4400u, 0u };
        uint16_t ba[6] = { 0x3f80u, 0x4000u, 0x4040u, 0xc000u, 0x3f00u, 0u };
        uint16_t bb[6] = { 0x4000u, 0x4040u, 0x3f80u, 0x3f80u, 0x4080u, 0u };
        uint8_t op = (case_id == 25u) ? NMA_OP_BF16_DOT_ACC_FP32 : NMA_OP_FP16_DOT_ACC_FP32;
        uint32_t exp = (case_id == 25u) ? nma_golden_bf16_dot_fp32(ba, bb, 5u)
                                        : nma_golden_fp16_dot_fp32(fa, fb, 5u);
        uint32_t got = 0u;
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, (case_id == 25u) ? (const void *)ba : (const void *)fa, 12u));
        SW_CHECK_OK(nma_spad_write(dev, 0x4100u, (case_id == 25u) ? (const void *)bb : (const void *)fb, 12u));
        nma_desc_init_fp_dot(&d, op, 0u, 0x4000u, 0x4100u, 0x4200u, 5u, 0u, 0u, 0u);
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK_OK(nma_spad_read32(dev, 0x4200u, &got));
        SW_CHECK(got == exp && cpl.result == exp);
        break;
    }
    case 27: {
        /* 0x43 KV_WRITE & 0x44 KV_READ (legacy mode) */
        uint32_t src[4] = { 0x11112222u, 0x33334444u, 0x55556666u, 0x77778888u };
        uint32_t dst[4] = { 0u };
        nma_desc_t d2;
        nma_completion_t cpls[2];
        uint16_t tids[2];
        nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, src, sizeof(src)));
        /* token=1, head=0, token_stride=16, head_stride=64 */
        nma_desc_init_compute(&d, NMA_OP_KV_WRITE, 0u, 0x4000u, 0u, 0u, 0x5000u,
                              1u, 1u, 4u, 0u, 0u, 0u, 0x00000001u,
                              16u, 64u, 0u, 1u, 1u, 0u, 1u, 0u);
        nma_desc_init_compute(&d2, NMA_OP_KV_READ, 0u, 0x5000u, 0u, 0u, 0x6000u,
                              1u, 1u, 4u, 0u, 0u, 0u, 0x00000001u,
                              16u, 64u, 0u, 1u, 1u, 1u, 0u, 1u);
        {
            nma_desc_t batch[2] = { d, d2 };
            SW_CHECK_OK(nma_submit_batch(dev, batch, 2u, tids));
            SW_CHECK_OK(nma_wait_all(dev, 2u, cpls, 100000u));
        }
        SW_CHECK_OK(nma_spad_read(dev, 0x6000u, dst, sizeof(dst)));
        SW_CHECK(memcmp(src, dst, sizeof(src)) == 0);
        break;
    }
    case 28: case 29: {
        /* 0x40/0x41 Macro (SPAD child list in case 28, External DDR 64-bit child list in case 29) */
        nma_desc_t children[3];
        uint32_t res = 0u;
        int ext = (case_id == 29u) ? 1 : 0;
        uint64_t child_base = ext ? 0x100001000ULL : 0x4000u;
        nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);
        SW_CHECK_OK(nma_spad_write32(dev, 0x5000u, 0x01010101u));
        SW_CHECK_OK(nma_spad_write32(dev, 0x5040u, 0x02020202u));
        for (i = 0u; i < 3u; ++i) {
            nma_desc_init_compute(&children[i], NMA_OP_VDOT_INT8, (uint16_t)(0x100u + i),
                                  0x5000u, 0x5040u, 0u, 0x5100u + i * 4u,
                                  1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u,
                                  0u, 0u, 0u);
        }
        if (ext) {
            SW_CHECK(dev->hal->ddr_write(dev->hal->ctx, child_base, children, sizeof(children)) == 0);
        } else {
            SW_CHECK_OK(nma_spad_write(dev, (uint32_t)child_base, children, sizeof(children)));
        }
        nma_desc_init_macro_v7(&d, NMA_OP_QKV_PROJ, 0u, child_base, 3u, ext, 0u, 0u, 0u);
        if (run_single_desc(dev, &d, &cpl) != 0) return 1;
        SW_CHECK_OK(nma_spad_read32(dev, 0x5108u, &res));
        SW_CHECK(res == 8u);
        break;
    }
    }
    return 0;
}
