#include "sw_val_common.h"
#include "nma_runtime.h"
#include "nma_models.h"
#include "nma_benchmark.h"

int sw_val_run_phase6_models(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    nma_rt_ctx_t rt;
    nma_bench_result_t res[4];
    nma_gpt2_cfg_t gcfg = nma_gpt2_sim_cfg();
    nma_vit_cfg_t  vcfg = nma_vit_sim_cfg();
    const uint64_t sim_hz = 100000000ULL;
    uint32_t i;
    (void)seed;
    (void)case_id;

    SW_CHECK_OK(nma_rt_init(&rt, dev, NMA_POLICY_HW_OR_CPU_FALLBACK));

    /* 1. Phase 7 GEMM 20x20x20 on real RTL */
    SW_CHECK_OK(nma_bench_gemm(&rt, 20u, 20u, 20u, sim_hz, sim_hz, &res[0]));
    SW_CHECK(res[0].max_abs_err == 0);
    SW_CHECK(res[0].hw_perf.matrix_cycles > 0u);
    SW_CHECK(res[0].hw_perf.matrix_mac_cycles > 0u);

    /* 2. Phase 7 DMA 1024B load + store on real RTL (UVM AXI4 slave window 0x10000) */
    SW_CHECK_OK(nma_bench_dma(&rt, 0x00010000ULL, 1024u, sim_hz, sim_hz, &res[1]));
    SW_CHECK(res[1].max_abs_err == 0);
    SW_CHECK(res[1].hw_perf.dma_read_bytes == 1024u);
    SW_CHECK(res[1].hw_perf.dma_write_bytes == 1024u);

    /* 3. Phase 6 Tiny GPT-2 (sim cfg) bit-exact on real RTL */
    SW_CHECK_OK(nma_bench_tiny_gpt2(&rt, &gcfg, sim_hz, sim_hz, &res[2]));
    SW_CHECK(res[2].max_abs_err == 0);
    SW_CHECK(res[2].hw_perf.matrix_cycles > 0u);

    /* 4. Phase 6 Tiny ViT (sim cfg) bit-exact on real RTL */
    SW_CHECK_OK(nma_bench_tiny_vit(&rt, &vcfg, sim_hz, sim_hz, &res[3]));
    SW_CHECK(res[3].max_abs_err == 0);
    SW_CHECK(res[3].hw_perf.matrix_cycles > 0u);

    SW_CHECK(rt.stats.cpu_fallback_ops == 0u);
    for (i = 0u; i < 4u; ++i)
        SW_CHECK(res[i].max_abs_err == 0);

    nma_bench_print_table(res, 4u);
    nma_bench_print_csv(res, 4u);
    printf("[SW_VAL_PHASE6_MODELS_PASS] hw_ops=%u tiles=%u fallback=%u\n",
           rt.stats.hw_ops, rt.stats.tiles_executed, rt.stats.cpu_fallback_ops);
    return 0;
}
