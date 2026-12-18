#include "sw_val_common.h"

int sw_val_run_gate5(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    uint32_t rng = seed ^ (case_id * 0x9e3779b9u) ^ 0x5a5a5a5au;
    uint32_t family = case_id % 9u;
    int use_ext_cmdq = (case_id % 3u) == 1u;
    nma_config_t cfg;
    nma_desc_t d;
    nma_completion_t cpl;
    uint16_t tid = 0u;
    uint32_t i;

    if (use_ext_cmdq) {
        nma_config_default(&cfg);
        cfg.cmdq_external = 1u;
        cfg.cmdq_base = 0x100008000ULL;
        cfg.cmdq_size = 16u;
        SW_CHECK_OK(nma_init(dev, dev->hal, &cfg));
    }

    nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);

    switch (family) {
    case 0: {
        /* Random INT8 VDOT (0x10) or CNM Banked VDOT (0x20) */
        int use_cnm = (sw_prng(&rng) & 1u) != 0u;
        uint32_t k_words = (uint32_t)sw_rand_range(&rng, 1, 8);
        uint32_t n_words = use_cnm ? (k_words * 4u) : k_words;
        uint8_t shift = (uint8_t)sw_rand_range(&rng, 0, 5);
        uint8_t act = (uint8_t)sw_rand_range(&rng, 0, 2);
        int8_t a[128], b[128];
        if (use_cnm && act == 2u) act = 1u; /* CNM supports NONE/RELU */
        for (i = 0u; i < n_words * 4u; ++i) {
            a[i] = (int8_t)sw_rand_range(&rng, -64, 63);
            b[i] = (int8_t)sw_rand_range(&rng, -64, 63);
        }
        int32_t exp = nma_golden_vdot_i8(a, b, n_words * 4u, shift, act);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, a, n_words * 4u));
        SW_CHECK_OK(nma_spad_write(dev, 0x5000u, b, n_words * 4u));
        nma_desc_init_compute(&d, use_cnm ? NMA_OP_BANKED_VDOT : NMA_OP_VDOT_INT8, 0u,
                              0x4000u, 0x5000u, 0u, 0x6000u, 1u, 1u, (uint16_t)k_words,
                              0u, shift, act, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK_OK(nma_wait(dev, tid, &cpl, 100000u));
        SW_CHECK((int32_t)cpl.result == exp);
        break;
    }
    case 1: {
        /* Random Tensor GEMM (0x30) */
        static const uint16_t dims[3] = { 4u, 8u, 16u };
        uint16_t m = dims[sw_prng(&rng) % 3u];
        uint16_t n = dims[sw_prng(&rng) % 3u];
        uint16_t k_w = (uint16_t)sw_rand_range(&rng, 1, 4);
        uint16_t k_el = (uint16_t)(k_w * 4u);
        uint8_t shift = (uint8_t)sw_rand_range(&rng, 0, 4);
        uint8_t act = (uint8_t)sw_rand_range(&rng, 0, 2);
        int has_bias = (sw_prng(&rng) & 1u) != 0u;
        int8_t a[256], b[256];
        uint32_t at[64], bt[64];
        int32_t bias[16], exp[256], got[256];
        for (i = 0u; i < (uint32_t)m * k_el; ++i) a[i] = (int8_t)sw_rand_range(&rng, -32, 31);
        for (i = 0u; i < (uint32_t)k_el * n; ++i) b[i] = (int8_t)sw_rand_range(&rng, -32, 31);
        for (i = 0u; i < n; ++i) bias[i] = sw_rand_range(&rng, -100, 100);
        nma_golden_gemm_i8(a, b, has_bias ? bias : NULL, exp, m, n, k_el, shift, act, 0, NULL);
        sw_pack_matrix_a_tile(a, m, k_el, at);
        sw_pack_matrix_b_tile(b, k_el, n, bt);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, at, (uint32_t)m * k_el));
        SW_CHECK_OK(nma_spad_write(dev, 0x5000u, bt, (uint32_t)k_el * n));
        if (has_bias) SW_CHECK_OK(nma_spad_write(dev, 0x6000u, bias, (uint32_t)n * 4u));
        nma_desc_init_compute(&d, NMA_OP_TENSOR_GEMM, 0u,
                              0x4000u, 0x5000u, has_bias ? 0x6000u : 0u, 0x7000u,
                              m, n, k_w, has_bias ? NMA_DESC_F_BIAS : 0u, shift, act,
                              0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK_OK(nma_wait(dev, tid, &cpl, 100000u));
        SW_CHECK_OK(nma_spad_read(dev, 0x7000u, got, (uint32_t)m * n * 4u));
        SW_CHECK(memcmp(exp, got, (uint32_t)m * n * 4u) == 0);
        break;
    }
    case 2: {
        /* Random FP16 or BF16 Dot (0x50/0x51) */
        static const uint16_t fp16_vals[8] = { 0x3c00u, 0x4000u, 0x4200u, 0xbc00u, 0xc000u, 0x3800u, 0x0000u, 0x4400u };
        static const uint16_t bf16_vals[8] = { 0x3f80u, 0x4000u, 0x4040u, 0xbf80u, 0xc000u, 0x3f00u, 0x0000u, 0x4080u };
        int is_fp16 = (sw_prng(&rng) & 1u) != 0u;
        uint16_t len = (uint16_t)sw_rand_range(&rng, 1, 16);
        uint16_t a[16], b[16];
        uint32_t exp, got = 0u;
        memset(a, 0, sizeof(a));
        memset(b, 0, sizeof(b));
        for (i = 0u; i < len; ++i) {
            a[i] = is_fp16 ? fp16_vals[sw_prng(&rng) & 7u] : bf16_vals[sw_prng(&rng) & 7u];
            b[i] = is_fp16 ? fp16_vals[sw_prng(&rng) & 7u] : bf16_vals[sw_prng(&rng) & 7u];
        }
        exp = is_fp16 ? nma_golden_fp16_dot_fp32(a, b, len) : nma_golden_bf16_dot_fp32(a, b, len);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, a, ((uint32_t)(len + 1u) / 2u) * 4u));
        SW_CHECK_OK(nma_spad_write(dev, 0x5000u, b, ((uint32_t)(len + 1u) / 2u) * 4u));
        nma_desc_init_fp_dot(&d, is_fp16 ? NMA_OP_FP16_DOT_ACC_FP32 : NMA_OP_BF16_DOT_ACC_FP32,
                             0u, 0x4000u, 0x5000u, 0x6000u, len, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK_OK(nma_wait(dev, tid, &cpl, 100000u));
        SW_CHECK_OK(nma_spad_read32(dev, 0x6000u, &got));
        SW_CHECK(got == exp && cpl.result == exp);
        break;
    }
    case 3: {
        /* Random Softmax / Causal Softmax (0x32 / 0x39) */
        int is_causal = (sw_prng(&rng) & 1u) != 0u;
        uint16_t len = (uint16_t)sw_rand_range(&rng, 4, 16);
        uint32_t qidx = is_causal ? (uint32_t)sw_rand_range(&rng, 0, (int32_t)len - 1) : 0u;
        int32_t x[16], exp[16], got[16];
        for (i = 0u; i < len; ++i) x[i] = sw_rand_range(&rng, -1024, 1024);
        if (is_causal) nma_golden_causal_softmax_q15(x, exp, len, qidx);
        else nma_golden_softmax_q15(x, exp, len);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, x, len * 4u));
        nma_desc_init_compute(&d, is_causal ? NMA_OP_CAUSAL_SOFTMAX_Q15 : NMA_OP_SOFTMAX_Q15, 0u,
                              0x4000u, 0u, 0u, 0x5000u, 1u, 1u, len, 0u, 0u, 0u, qidx,
                              0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK_OK(nma_wait(dev, tid, &cpl, 100000u));
        SW_CHECK_OK(nma_spad_read(dev, 0x5000u, got, len * 4u));
        SW_CHECK(memcmp(exp, got, len * 4u) == 0);
        break;
    }
    case 4: {
        /* Random Residual / GELU / SiLU / Requant (0x34..0x37) */
        uint32_t sub = sw_prng(&rng) % 4u;
        uint16_t len = (uint16_t)(sw_rand_range(&rng, 1, 8) * 4);
        int32_t x[32], y[32], exp[32], got[32];
        uint8_t shift = (uint8_t)sw_rand_range(&rng, 0, 3);
        for (i = 0u; i < len; ++i) {
            x[i] = sw_rand_range(&rng, -1000, 1000);
            y[i] = sw_rand_range(&rng, -1000, 1000);
        }
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, x, len * 4u));
        SW_CHECK_OK(nma_spad_write(dev, 0x5000u, y, len * 4u));
        if (sub == 0u) {
            nma_golden_residual_i32(x, y, exp, len, shift);
            nma_desc_init_compute(&d, NMA_OP_RESIDUAL_I32, 0u, 0x4000u, 0x5000u, 0u, 0x6000u,
                                  1u, 1u, len, 0u, shift, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        } else if (sub == 1u) {
            nma_golden_gelu_q8_8(x, exp, len);
            nma_desc_init_compute(&d, NMA_OP_GELU_Q8_8, 0u, 0x4000u, 0u, 0u, 0x6000u,
                                  1u, 1u, len, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        } else if (sub == 2u) {
            nma_golden_silu_q8_8(x, exp, len);
            nma_desc_init_compute(&d, NMA_OP_SILU_Q8_8, 0u, 0x4000u, 0u, 0u, 0x6000u,
                                  1u, 1u, len, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        } else {
            int8_t exp8[32];
            nma_golden_requant_i8(x, exp8, len, shift, 1);
            for (i = 0u; i < len; ++i) exp[i] = (int32_t)exp8[i];
            nma_desc_init_compute(&d, NMA_OP_REQUANT_I8, 0u, 0x4000u, 0u, 0u, 0x6000u,
                                  1u, 1u, len, NMA_DESC_F_SFU_LUT_OR_RND, shift, 0u, 0u,
                                  0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        }
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK_OK(nma_wait(dev, tid, &cpl, 100000u));
        SW_CHECK_OK(nma_spad_read(dev, 0x6000u, got, len * 4u));
        SW_CHECK(memcmp(exp, got, len * 4u) == 0);
        break;
    }
    case 5: {
        /* Random RMSNorm / LayerNorm (0x33 / 0x38) */
        int is_ln = (sw_prng(&rng) & 1u) != 0u;
        uint16_t len = (uint16_t)sw_rand_range(&rng, 4, 16);
        int32_t x[16], g[16], b[16], exp[16], got[16];
        for (i = 0u; i < len; ++i) {
            x[i] = sw_rand_range(&rng, -500, 500);
            g[i] = sw_rand_range(&rng, 16384, 32768);
            b[i] = sw_rand_range(&rng, -50, 50);
        }
        if (is_ln) nma_golden_layernorm_q15(x, g, b, exp, len, 1);
        else nma_golden_rmsnorm_q15(x, g, exp, len, 1);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, x, len * 4u));
        SW_CHECK_OK(nma_spad_write(dev, 0x5000u, g, len * 4u));
        if (is_ln) SW_CHECK_OK(nma_spad_write(dev, 0x5400u, b, len * 4u));
        nma_desc_init_compute(&d, is_ln ? NMA_OP_LAYERNORM_Q15 : NMA_OP_RMSNORM_Q15, 0u,
                              0x4000u, 0x5000u, is_ln ? 0x5400u : 0u, 0x6000u,
                              1u, 1u, len, is_ln ? NMA_DESC_F_BIAS : 0u, 0u, 0u, 1u,
                              0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK_OK(nma_wait(dev, tid, &cpl, 100000u));
        SW_CHECK_OK(nma_spad_read(dev, 0x6000u, got, len * 4u));
        SW_CHECK(memcmp(exp, got, len * 4u) == 0);
        break;
    }
    case 6: {
        /* Random Conv3x3 Linebuffer (0x16 / 0x17) */
        uint16_t h = (uint16_t)sw_rand_range(&rng, 4, 8);
        uint16_t w = (uint16_t)sw_rand_range(&rng, 4, 8);
        int8_t img[64], wt[9];
        uint32_t img_w[64], wt_w[9];
        int32_t exp[64], got[64];
        uint32_t out_n = (uint32_t)(h - 2u) * (uint32_t)(w - 2u);
        for (i = 0u; i < (uint32_t)h * w; ++i) { img[i] = (int8_t)sw_rand_range(&rng, -16, 15); img_w[i] = (uint32_t)(int32_t)img[i]; }
        for (i = 0u; i < 9u; ++i) { wt[i] = (int8_t)sw_rand_range(&rng, -8, 7); wt_w[i] = (uint32_t)(int32_t)wt[i]; }
        nma_golden_conv3x3_i8(img, wt, exp, h, w);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, img_w, (uint32_t)h * w * 4u));
        SW_CHECK_OK(nma_spad_write(dev, 0x5000u, wt_w, sizeof(wt_w)));
        nma_desc_init_compute(&d, (sw_prng(&rng) & 1u) ? NMA_OP_DWCONV3X3_LINEBUF : NMA_OP_CONV3X3_LINEBUF,
                              0u, 0x4000u, 0x5000u, 0u, 0x6000u, h, w, 0u, 0u, 0u, 0u, 0u,
                              0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK_OK(nma_wait(dev, tid, &cpl, 100000u));
        SW_CHECK_OK(nma_spad_read(dev, 0x6000u, got, out_n * 4u));
        SW_CHECK(memcmp(exp, got, out_n * 4u) == 0);
        break;
    }
    case 7: {
        /* Random 0x52 TENSOR_GEMV_KFOLD */
        uint16_t m = (uint16_t)sw_rand_range(&rng, 1, 8);
        uint16_t n = (uint16_t)(sw_rand_range(&rng, 1, 4) * 16);
        uint16_t k = (uint16_t)sw_rand_range(&rng, 4, 16);
        uint32_t a_str = ((uint32_t)k + 15u) & ~15u;
        uint32_t b_str = ((uint32_t)n + 15u) & ~15u;
        int8_t a_lin[8 * 16], b_lin[16 * 64], a_pad[8 * 16], b_pad[16 * 64];
        int32_t exp[8 * 64], got[8 * 64];
        uint32_t r, c;
        memset(a_pad, 0, sizeof(a_pad));
        memset(b_pad, 0, sizeof(b_pad));
        for (r = 0u; r < m; ++r)
            for (c = 0u; c < k; ++c) {
                a_lin[r * k + c] = (int8_t)sw_rand_range(&rng, -16, 15);
                a_pad[r * a_str + c] = a_lin[r * k + c];
            }
        for (r = 0u; r < k; ++r)
            for (c = 0u; c < n; ++c) {
                b_lin[r * n + c] = (int8_t)sw_rand_range(&rng, -16, 15);
                b_pad[r * b_str + c] = b_lin[r * n + c];
            }
        nma_golden_gemm_i8(a_lin, b_lin, NULL, exp, m, n, k, 0u, 0u, 0, NULL);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, a_pad, m * a_str));
        SW_CHECK_OK(nma_spad_write(dev, 0x5000u, b_pad, k * b_str));
        nma_desc_init_compute(&d, NMA_OP_TENSOR_GEMV_KFOLD, 0u, 0x4000u, 0x5000u, 0u, 0x7000u,
                              m, n, k, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 1u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK_OK(nma_wait(dev, tid, &cpl, 100000u));
        SW_CHECK_OK(nma_spad_read(dev, 0x7000u, got, (uint32_t)m * n * 4u));
        SW_CHECK(memcmp(exp, got, (uint32_t)m * n * 4u) == 0);
        break;
    }
    case 8: {
        /* Random Queued DMA 0x60 round-trip */
        uint16_t words = (uint16_t)sw_rand_range(&rng, 4, 64);
        uint32_t src[64], dst[64];
        nma_desc_t d2;
        nma_completion_t cpls[2];
        uint16_t tids[2];
        for (i = 0u; i < words; ++i) { src[i] = sw_prng(&rng); dst[i] = 0u; }
        SW_CHECK(dev->hal->ddr_write(dev->hal->ctx, 0x1000u, src, words * 4u) == 0);
        nma_desc_init_qdma_1d(&d, 0u, 0x1000u, 0x8000u, words, 0, 0, 0u, 1u, 0u);
        nma_desc_init_qdma_1d(&d2, 0u, 0x2000u, 0x8000u, words, 1, 0, 1u, 0u, 1u);
        {
            nma_desc_t batch[2] = { d, d2 };
            SW_CHECK_OK(nma_submit_batch(dev, batch, 2u, tids));
            SW_CHECK_OK(nma_wait_all(dev, 2u, cpls, 100000u));
        }
        SW_CHECK(dev->hal->ddr_read(dev->hal->ctx, 0x2000u, dst, words * 4u) == 0);
        SW_CHECK(memcmp(src, dst, words * 4u) == 0);
        break;
    }
    }

    if (use_ext_cmdq) {
        nma_config_default(&cfg);
        SW_CHECK_OK(nma_init(dev, dev->hal, &cfg));
    }
    return 0;
}
