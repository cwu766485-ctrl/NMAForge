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

/* Full-size configurations; layer outputs compared element by element. */
int sw_val_run_phase9(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    nma_rt_ctx_t rt;
    nma_model_report_t report;
    nma_hw_perf_t perf;
    nma_dpi_ctx_t *dpi = dev->hal->ctx;
    uint32_t rng = seed;
    uint32_t i, layer;
    int32_t hw_layers[4][1024], ref_layers[4][1024];
    int32_t hw[4096], ref[4096];
    uint32_t output_count, guard_addr, val;
    uint64_t reads, writes, delay, wait, start, elapsed;
    const uint32_t guard = 0x519aca7eu;
    SW_CHECK_OK(nma_rt_init(&rt, dev, NMA_POLICY_HW_ONLY));
    rt.check_alloc_bounds = 1u;
    guard_addr = rt.spad.limit - 4u;
    rt.spad.limit = guard_addr;
    SW_CHECK_OK(nma_spad_write32(dev, guard_addr, guard));
    nma_bench_perf_reset(dev);
    reads = dpi->mmio_reads;
    writes = dpi->mmio_writes;
    delay = dpi->poll_delay_cycles;
    wait = dev->wait_ticks;
    start = dev->hal->get_time(dev->hal->ctx);
    if (case_id == 0u) {
        nma_gpt2_cfg_t cfg = nma_gpt2_default_cfg();
        nma_gpt2_weights_t w;
        uint32_t tokens[16];
        SW_CHECK(nma_gpt2_weights_init(&w, &cfg, seed) == 0);
        for (i = 0; i < 16; ++i) tokens[i] = sw_prng(&rng) % cfg.vocab_size;
        nma_model_tiny_gpt2_cpu_ref_layers(&w, tokens, ref, &ref_layers[0][0]);
        SW_CHECK_OK(nma_model_tiny_gpt2_forward_layers(&rt, &w, tokens, hw, &report, &hw_layers[0][0]));
        nma_gpt2_weights_free(&w);
        output_count = 4096;
    } else if (case_id == 1u) {
        nma_vit_cfg_t cfg = nma_vit_default_cfg();
        nma_vit_weights_t w;
        int8_t img[1024];
        SW_CHECK(nma_vit_weights_init(&w, &cfg, seed) == 0);
        for (i = 0; i < sizeof(img); ++i) img[i] = (int8_t)sw_rand_range(&rng, -16, 15);
        nma_model_tiny_vit_cpu_ref_layers(&w, img, ref, &ref_layers[0][0]);
        SW_CHECK_OK(nma_model_tiny_vit_forward_layers(&rt, &w, img, hw, &report, &hw_layers[0][0]));
        nma_vit_weights_free(&w);
        output_count = 16;
    } else return 1;
    elapsed = dev->hal->get_time(dev->hal->ctx) - start;
    reads = dpi->mmio_reads - reads;
    writes = dpi->mmio_writes - writes;
    delay = dpi->poll_delay_cycles - delay;
    wait = dev->wait_ticks - wait;
    nma_bench_perf_read(dev, &perf);
    for (layer = 0; layer < 4; ++layer) {
        SW_CHECK(memcmp(hw_layers[layer], ref_layers[layer], sizeof(hw_layers[layer])) == 0);
        printf("[PHASE9_LAYER_PASS] model=%u layer=%u elements=1024\n", case_id, layer + 1);
    }
    SW_CHECK(memcmp(hw, ref, output_count * sizeof(int32_t)) == 0);
    SW_CHECK_OK(nma_spad_read32(dev, guard_addr, &val));
    SW_CHECK(val == guard);
    SW_CHECK(rt.spad.cursor == rt.spad.base);
    SW_CHECK(rt.stats.cpu_fallback_ops == 0u && perf.matrix_mac_cycles > 0u);
    printf("[PHASE9_BASELINE] model=%s seed=%u mmio_reads=%llu mmio_writes=%llu poll_delay_cycles=%llu cpu_wait_cycles=%llu total_cycles=%llu dma_read_bytes=%u dma_write_bytes=%u matrix_busy=%u matrix_mac_cycles=%u sw_useful_macs=%llu sw_issued_macs=%llu sw_cpu_macs=%llu spad_highwater=%u outputs=%u\n",
           case_id == 0u ? "TinyGPT2" : "TinyViT", seed,
           (unsigned long long)reads, (unsigned long long)writes,
           (unsigned long long)delay, (unsigned long long)wait, (unsigned long long)elapsed,
           perf.dma_read_bytes, perf.dma_write_bytes, perf.matrix_cycles, perf.matrix_mac_cycles,
           (unsigned long long)report.hw_macs, (unsigned long long)rt.stats.gemm_hw_macs,
           (unsigned long long)report.cpu_macs, rt.spad.highwater, output_count);
    return 0;
}
