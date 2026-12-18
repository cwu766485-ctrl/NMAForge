#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "nma_driver.h"
#include "nma_golden.h"
#include "nma_hal_mock.h"
#include "nma_runtime.h"
#include "nma_models.h"
#include "nma_benchmark.h"

static void test_cpu_baseline_equivalence(void)
{
    enum { M = 19, N = 21, K = 17 };
    int8_t a[M * K], b[K * N], x[K];
    int32_t bias[N], c_old[M * N], c_opt[M * N], c_ref[M * N];
    int32_t y_opt[M], y_ref[M];
    uint32_t i;

    for (i = 0u; i < M * K; ++i) a[i] = (int8_t)((int32_t)(i % 23u) - 11);
    for (i = 0u; i < K * N; ++i) b[i] = (int8_t)((int32_t)(i % 19u) - 9);
    for (i = 0u; i < K; ++i)     x[i] = (int8_t)((int32_t)(i % 13u) - 6);
    for (i = 0u; i < N; ++i)     bias[i] = (int32_t)(i * 3u) - 20;
    for (i = 0u; i < M * N; ++i) c_old[i] = (int32_t)(i % 50u) - 25;

    nma_cpu_gemm_i8(a, b, bias, c_opt, M, N, K, 2u, NMA_ACT_RELU, 1, c_old);
    nma_golden_gemm_i8(a, b, bias, c_ref, M, N, K, 2u, NMA_ACT_RELU, 1, c_old);
    for (i = 0u; i < M * N; ++i)
        assert(c_opt[i] == c_ref[i]);

    nma_cpu_gemv_i8(a, x, bias, y_opt, M, K, 1u, NMA_ACT_NONE);
    nma_golden_gemv_i8(a, x, bias, y_ref, M, K, 1u, NMA_ACT_NONE);
    for (i = 0u; i < M; ++i)
        assert(y_opt[i] == y_ref[i]);

    printf("[PASS] test_cpu_baseline_equivalence (19x21x17 GEMM + 19x17 GEMV)\n");
}

static void test_full_models_and_bench(void)
{
    nma_mock_ctx_t mock;
    nma_hal_t hal;
    nma_dev_t dev;
    nma_rt_ctx_t rt;
    nma_bench_result_t res[4];

    nma_hal_mock_init(&mock, &hal, NMA_SPAD_BYTES_512K, 1);
    assert(nma_init(&dev, &hal, 0u) == NMA_OK);
    assert(nma_rt_init(&rt, &dev, NMA_POLICY_HW_OR_CPU_FALLBACK) == NMA_OK);

    /* 1. Full-scale Tiny GPT-2 (L=4, H=64, Heads=4, FFN=256, Seq=16, Vocab=256) */
    {
        nma_gpt2_cfg_t cfg = nma_gpt2_default_cfg();
        nma_gpt2_weights_t w;
        nma_model_report_t rep;
        uint32_t tokens[16];
        int32_t *logits_hw  = (int32_t *)calloc((size_t)cfg.seq_len * cfg.vocab_size, sizeof(int32_t));
        int32_t *logits_ref = (int32_t *)calloc((size_t)cfg.seq_len * cfg.vocab_size, sizeof(int32_t));
        uint32_t i;
        assert(logits_hw && logits_ref);
        assert(nma_gpt2_weights_init(&w, &cfg, 12345u) == 0);
        for (i = 0u; i < cfg.seq_len; ++i)
            tokens[i] = (i * 11u + 5u) % cfg.vocab_size;

        assert(nma_model_tiny_gpt2_forward(&rt, &w, tokens, logits_hw, &rep) == NMA_OK);
        nma_model_tiny_gpt2_cpu_ref(&w, tokens, logits_ref);
        nma_model_compare_logits(logits_hw, logits_ref, cfg.seq_len, cfg.vocab_size,
                                 cfg.seq_len - 1u, &rep);
        assert(rep.max_abs_err == 0);
        assert(rep.top1_match == 1);
        assert(rt.stats.cpu_fallback_ops == 0u);
        printf("[PASS] TinyGPT2 (L=%u H=%u FFN=%u S=%u V=%u) max_err=%d hw_ops=%.1f%% hw_macs=%.1f%%\n",
               cfg.n_layers, cfg.d_model, cfg.d_ff, cfg.seq_len, cfg.vocab_size,
               rep.max_abs_err, rep.hw_op_ratio_pct, rep.hw_mac_ratio_pct);
        free(logits_hw);
        free(logits_ref);
        nma_gpt2_weights_free(&w);
    }

    /* 2. Full-scale Tiny ViT (16x16, P=4, L=4, H=64, Heads=4, FFN=256, Classes=16) */
    {
        nma_vit_cfg_t cfg = nma_vit_default_cfg();
        nma_vit_weights_t w;
        nma_model_report_t rep;
        size_t img_bytes = (size_t)cfg.in_channels * cfg.img_h * cfg.img_w;
        int8_t *img = (int8_t *)calloc(img_bytes, sizeof(int8_t));
        int32_t *logits_hw  = (int32_t *)calloc(cfg.num_classes, sizeof(int32_t));
        int32_t *logits_ref = (int32_t *)calloc(cfg.num_classes, sizeof(int32_t));
        size_t i;
        assert(img && logits_hw && logits_ref);
        assert(nma_vit_weights_init(&w, &cfg, 54321u) == 0);
        for (i = 0u; i < img_bytes; ++i)
            img[i] = (int8_t)((int32_t)(i % 25u) - 12);

        assert(nma_model_tiny_vit_forward(&rt, &w, img, logits_hw, &rep) == NMA_OK);
        nma_model_tiny_vit_cpu_ref(&w, img, logits_ref);
        nma_model_compare_logits(logits_hw, logits_ref, 1u, cfg.num_classes, 0u, &rep);
        assert(rep.max_abs_err == 0);
        assert(rep.top1_match == 1);
        assert(rt.stats.cpu_fallback_ops == 0u);
        printf("[PASS] TinyViT (%ux%u P=%u L=%u H=%u C=%u) max_err=%d hw_ops=%.1f%% hw_macs=%.1f%%\n",
               cfg.img_h, cfg.img_w, cfg.patch_size, cfg.n_layers, cfg.d_model, cfg.num_classes,
               rep.max_abs_err, rep.hw_op_ratio_pct, rep.hw_mac_ratio_pct);
        free(img);
        free(logits_hw);
        free(logits_ref);
        nma_vit_weights_free(&w);
    }

    /* 3. Phase 7 Benchmark suite on mock */
    {
        nma_gpt2_cfg_t gcfg = nma_gpt2_sim_cfg();
        nma_vit_cfg_t  vcfg = nma_vit_sim_cfg();
        assert(nma_bench_gemm(&rt, 32u, 32u, 32u, 1000000000ULL, 200000000ULL, &res[0]) == NMA_OK);
        assert(nma_bench_dma(&rt, 0x01000000ULL, 4096u, 1000000000ULL, 200000000ULL, &res[1]) == NMA_OK);
        assert(nma_bench_tiny_gpt2(&rt, &gcfg, 1000000000ULL, 200000000ULL, &res[2]) == NMA_OK);
        assert(nma_bench_tiny_vit(&rt, &vcfg, 1000000000ULL, 200000000ULL, &res[3]) == NMA_OK);
        assert(res[0].hw_perf.matrix_cycles > 0u);
        assert(res[1].hw_perf.dma_read_bytes == 4096u);
        assert(res[1].hw_perf.dma_write_bytes == 4096u);
        nma_bench_print_table(res, 4u);
        nma_bench_print_csv(res, 4u);
    }
}

int main(void)
{
    test_cpu_baseline_equivalence();
    test_full_models_and_bench();
    printf("[ALL_PASS] test_models_bench\n");
    return 0;
}
