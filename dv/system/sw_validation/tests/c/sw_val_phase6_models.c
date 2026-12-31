#include "sw_val_common.h"
#include "nma_runtime.h"
#include "nma_models.h"
#include "nma_operators.h"
#include "nma_benchmark.h"
#ifdef NMA_PHASE13
#include "nma_resident.h"
#endif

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

static void trace_object(void *ctx, int allocated, uint32_t addr, uint32_t bytes)
{
    nma_rt_ctx_t *rt = ctx;
    printf("[SPAD_OBJECT] layer=%u alloc=%d addr=%u bytes=%u\n", rt->layer_index, allocated, addr, bytes);
}

static void trace_map(void *ctx, const char *role, uint32_t addr, uint32_t bytes)
{
    nma_rt_ctx_t *rt = ctx;
    printf("[SPAD_MAP] layer=%u role=%s addr=%u bytes=%u\n", rt->layer_index, role, addr, bytes);
}

int sw_val_run_phase10(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    nma_rt_ctx_t rt;
    nma_config_t cfg;
    nma_rt_mode_t mode = (nma_rt_mode_t)((case_id % 10u) / 2u);
    int guarded = case_id < 20u || case_id >= 30u;
    uint32_t threshold = case_id >= 30u ? 128u : 256u;
    uint64_t overlap, matrix_overlap;
    case_id %= 2u;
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
    nma_config_default(&cfg);
    cfg.cmdq_size = 65;
    cfg.cplq_size = 65;
    cfg.event_on_complete = 1;
    SW_CHECK_OK(nma_init(dev, dev->hal, &cfg));
    nma_dpi_sv_cfg_axi_slave(0, 0, 1, 0, 0, 0, -1, -1, -1, 0, 0);
    nma_dpi_sv_set_test_ctrl(0, 0, 1);
    SW_CHECK_OK(nma_rt_init(&rt, dev, NMA_POLICY_HW_ONLY));
    SW_CHECK_OK(nma_rt_configure(&rt, mode, threshold, 64u, 0x10000u, 0x60000u));
    rt.spad.guards = (uint8_t)guarded;
    if (guarded) {
        rt.spad.trace = trace_object;
        rt.spad.trace_ctx = &rt;
        rt.trace_map = trace_map;
    }
    rt.check_alloc_bounds = 1u;
    guard_addr = rt.spad.limit - 4u;
    rt.spad.limit = guard_addr;
    SW_CHECK_OK(nma_spad_write32(dev, guard_addr, guard));
#ifdef NMA_PHASE13
    SW_CHECK(mode == NMA_RT_M3 && guarded);
    nma_model_whole_gemm = 1;
    nma_rows_mode = NMA_PHASE13_MODE;
    nma_ln_groups = nma_sm_groups = nma_ffn_groups = 0;
    nma_attn_groups = nma_pack_hits = nma_model_direct_calls = 0;
#endif
    nma_bench_perf_reset(dev);
    reads = dpi->mmio_reads;
    writes = dpi->mmio_writes;
    delay = dpi->poll_delay_cycles;
    wait = dev->wait_ticks;
    nma_dpi_sv_obs_start();
    start = dev->hal->get_time(dev->hal->ctx);
    if (case_id == 0u) {
        nma_gpt2_cfg_t cfg = nma_gpt2_default_cfg();
        nma_gpt2_weights_t w;
        uint32_t tokens[16];
        SW_CHECK(nma_gpt2_weights_init(&w, &cfg, seed) == 0);
        for (i = 0; i < 16; ++i) tokens[i] = sw_prng(&rng) % cfg.vocab_size;
        nma_model_tiny_gpt2_cpu_ref_layers(&w, tokens, ref, &ref_layers[0][0]);
#ifdef NMA_PHASE13
        if (nma_rows_mode == 5) SW_CHECK_OK(nma_prepare_weights(&w, NULL));
#endif
        SW_CHECK_OK(nma_model_tiny_gpt2_forward_layers(&rt, &w, tokens, hw, &report, &hw_layers[0][0]));
#ifdef NMA_PHASE13
        nma_release_weights();
#endif
        nma_gpt2_weights_free(&w);
        output_count = 4096;
    } else if (case_id == 1u) {
        nma_vit_cfg_t cfg = nma_vit_default_cfg();
        nma_vit_weights_t w;
        int8_t img[1024];
        SW_CHECK(nma_vit_weights_init(&w, &cfg, seed) == 0);
        for (i = 0; i < sizeof(img); ++i) img[i] = (int8_t)sw_rand_range(&rng, -16, 15);
        nma_model_tiny_vit_cpu_ref_layers(&w, img, ref, &ref_layers[0][0]);
#ifdef NMA_PHASE13
        if (nma_rows_mode == 5) SW_CHECK_OK(nma_prepare_weights(NULL, &w));
#endif
        SW_CHECK_OK(nma_model_tiny_vit_forward_layers(&rt, &w, img, hw, &report, &hw_layers[0][0]));
#ifdef NMA_PHASE13
        nma_release_weights();
#endif
        nma_vit_weights_free(&w);
        output_count = 16;
    } else return 1;
    elapsed = dev->hal->get_time(dev->hal->ctx) - start;
    nma_dpi_sv_obs_stop(&overlap, &matrix_overlap);
    reads = dpi->mmio_reads - reads;
    writes = dpi->mmio_writes - writes;
    delay = dpi->poll_delay_cycles - delay;
    wait = dev->wait_ticks - wait;
    nma_bench_perf_read(dev, &perf);
    for (layer = 0; layer < 4; ++layer) {
        SW_CHECK(memcmp(hw_layers[layer], ref_layers[layer], sizeof(hw_layers[layer])) == 0);
        printf("[PHASE10_LAYER_PASS] model=%u layer=%u elements=1024 cycles=%llu validation=%llu ddr_host_ticks=%llu spad_highwater=%u allocations=%u reuses=%llu intermediate_saved=%llu\n",
               case_id, layer + 1, (unsigned long long)rt.layer_ticks[layer],
               (unsigned long long)rt.layer_validation_ticks[layer], (unsigned long long)rt.layer_ddr_ticks[layer],
               rt.layer_spad_highwater[layer], rt.layer_allocations[layer],
               (unsigned long long)rt.layer_reuses[layer], (unsigned long long)rt.layer_intermediate_saved[layer]);
    }
    SW_CHECK(memcmp(hw, ref, output_count * sizeof(int32_t)) == 0);
    SW_CHECK_OK(nma_spad_read32(dev, guard_addr, &val));
    SW_CHECK(val == guard);
    SW_CHECK(rt.spad.cursor == rt.spad.base && rt.spad.count == 0 && !rt.spad.fault);
#ifdef NMA_PHASE13
    SW_CHECK(report.cpu_macs == 0 && report.hw_macs == (case_id ? 3343360u : 3538944u));
    SW_CHECK(!dev->recovery_required && rt.spad.guard_checks &&
             rt.spad.guard_checks == 2u * rt.spad.total_allocations);
    SW_CHECK(nma_model_direct_calls == 57 && nma_ln_groups == 9);
    SW_CHECK(nma_sm_groups == (nma_rows_mode >= 2 ? 16u : 0u));
    SW_CHECK(nma_ffn_groups == (nma_rows_mode >= 3 ? 4u : 0u));
    SW_CHECK(nma_attn_groups == (nma_rows_mode >= 4 ? 16u : 0u));
    SW_CHECK(nma_pack_hits == (nma_rows_mode == 5 ? 24u : 0u));
    printf("[PHASE13_ROWS_PASS] experiment=%d ln_groups=%u sm_groups=%u direct_calls=%u\n",
           nma_rows_mode, nma_ln_groups, nma_sm_groups, nma_model_direct_calls);
#endif
    if (mode == NMA_RT_M4) SW_CHECK(matrix_overlap > 0);
    SW_CHECK(rt.stats.cpu_fallback_ops == 0u && perf.matrix_mac_cycles > 0u);
    printf("[PHASE10_BASELINE] mode=%u guarded=%d threshold=%u model=%s seed=%u mmio_reads=%llu mmio_writes=%llu poll_delay_cycles=%llu cpu_wait_cycles=%llu total_cycles=%llu dma_read_bytes=%u dma_write_bytes=%u matrix_busy=%u matrix_mac_cycles=%u sw_useful_macs=%llu sw_issued_macs=%llu sw_cpu_macs=%llu spad_highwater=%u outputs=%u\n",
           (unsigned)mode, guarded, threshold, case_id == 0u ? "TinyGPT2" : "TinyViT", seed,
           (unsigned long long)reads, (unsigned long long)writes,
           (unsigned long long)delay, (unsigned long long)wait, (unsigned long long)elapsed,
           perf.dma_read_bytes, perf.dma_write_bytes, perf.matrix_cycles, perf.matrix_mac_cycles,
           (unsigned long long)report.hw_macs, (unsigned long long)rt.stats.gemm_hw_macs,
           (unsigned long long)report.cpu_macs, rt.spad.highwater, output_count);
    printf("[PHASE10_RUNTIME] validation_ticks=%llu ddr_host_ticks=%llu ddr_host_in=%llu ddr_host_out=%llu resident_reuses=%llu intermediate_saved=%llu guards=%u ddr_highwater=%u mmio_payload_in=%llu mmio_payload_out=%llu\n",
           (unsigned long long)rt.spad.validation_ticks, (unsigned long long)rt.stats.ddr_host_ticks,
           (unsigned long long)rt.stats.ddr_host_bytes_in, (unsigned long long)rt.stats.ddr_host_bytes_out,
           (unsigned long long)rt.stats.resident_reuses, (unsigned long long)rt.stats.intermediate_bytes_saved,
           rt.spad.guard_checks, rt.stats.ddr_highwater,
           (unsigned long long)rt.stats.mmio_bytes_in, (unsigned long long)rt.stats.mmio_bytes_out);
    return 0;
}

int sw_val_run_phase10_scan(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    static const uint32_t sizes[] = {64, 128, 256, 512, 1024, 4096};
    static const uint32_t batches[] = {1, 4, 8, 16, 32, 64};
    nma_rt_ctx_t rt;
    nma_config_t cfg;
    nma_dpi_ctx_t *dpi = dev->hal->ctx;
    uint32_t i, r, addr, mark, val;
    uint64_t t0, rd0, wr0, overlap, matrix_overlap;
    nma_config_default(&cfg);
    cfg.cmdq_size = 65;
    cfg.cplq_size = 65;
    cfg.event_on_complete = 1;
    SW_CHECK_OK(nma_init(dev, dev->hal, &cfg));
    SW_CHECK_OK(nma_rt_init(&rt, dev, NMA_POLICY_HW_ONLY));
    rt.check_alloc_bounds = 1;
    rt.spad.guards = 1;
    nma_dpi_sv_cfg_axi_slave(0, 0, 1, 0, 0, 0, -1, -1, -1, 0, 0);
    if (case_id < 6) {
        uint8_t src[4096], dst[4096];
        nma_hw_perf_t perf;
        SW_CHECK_OK(nma_rt_configure(&rt, NMA_RT_M1, sizes[case_id], 1, 0x10000, 0x60000));
        for (i = 0; i < sizeof(src); ++i) src[i] = (uint8_t)sw_prng(&seed);
        for (i = 0; i < 7; ++i) {
            uint32_t bytes = i == 6 ? 65u : sizes[i];
            uint64_t host0 = rt.stats.ddr_host_ticks;
            mark = rt.spad.cursor;
            SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad, bytes, 16, &addr));
            nma_bench_perf_reset(dev);
            rd0 = dpi->mmio_reads; wr0 = dpi->mmio_writes;
            nma_dpi_sv_obs_start();
            t0 = dev->hal->get_time(dev->hal->ctx);
            SW_CHECK_OK(nma_rt_stage_to_spad(&rt, src, addr, bytes));
            SW_CHECK_OK(nma_rt_read_from_spad(&rt, addr, dst, bytes));
            t0 = dev->hal->get_time(dev->hal->ctx) - t0;
            rd0 = dpi->mmio_reads - rd0; wr0 = dpi->mmio_writes - wr0;
            nma_dpi_sv_obs_stop(&overlap, &matrix_overlap);
            nma_bench_perf_read(dev, &perf);
            SW_CHECK(memcmp(src, dst, bytes) == 0);
            printf("[PHASE10_THRESHOLD] threshold=%u bytes=%u cycles=%llu mmio_reads=%llu mmio_writes=%llu dma_read=%u dma_write=%u ddr_host_ticks=%llu\n",
                   sizes[case_id], bytes, (unsigned long long)t0, (unsigned long long)rd0,
                   (unsigned long long)wr0, perf.dma_read_bytes, perf.dma_write_bytes,
                   (unsigned long long)(rt.stats.ddr_host_ticks - host0));
            nma_spad_alloc_release(&rt.spad, mark);
            SW_CHECK(!rt.spad.fault);
        }
    } else if (case_id < 12) {
        nma_desc_t ds[64];
        uint32_t batch = batches[case_id - 6];
        uint32_t a, b;
        SW_CHECK_OK(nma_rt_configure(&rt, NMA_RT_M2, 256, batch, 0x10000, 0x60000));
        mark = rt.spad.cursor;
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad, 4, 16, &a));
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad, 4, 16, &b));
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad, 64 * 4, 16, &addr));
        SW_CHECK_OK(nma_spad_write32(dev, a, 0x01010101));
        SW_CHECK_OK(nma_spad_write32(dev, b, 0x02020202));
        nma_dpi_sv_set_test_ctrl(0, 0, 1);
        for (i = 0; i < 64; ++i)
            nma_desc_init_compute(&ds[i], NMA_OP_VDOT_INT8, 0, a, b, 0, addr + i * 4u,
                                  1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
        rd0 = dpi->mmio_reads; wr0 = dpi->mmio_writes;
        nma_dpi_sv_obs_start();
        t0 = dev->hal->get_time(dev->hal->ctx);
        for (r = 0; r < 2; ++r)
            for (i = 0; i < 64; i += batch)
                SW_CHECK_OK(nma_rt_submit_wait(&rt, ds + i, batch));
        t0 = dev->hal->get_time(dev->hal->ctx) - t0;
        nma_dpi_sv_obs_stop(&overlap, &matrix_overlap);
        printf("[PHASE10_BATCH] batch=%u descriptors=%llu completions=%llu cycles=%llu mmio_reads=%llu mmio_writes=%llu\n",
               batch, (unsigned long long)rt.stats.descriptors, (unsigned long long)rt.stats.completions,
               (unsigned long long)t0, (unsigned long long)(dpi->mmio_reads - rd0),
               (unsigned long long)(dpi->mmio_writes - wr0));
        for (i = 0; i < 64; ++i) {
            SW_CHECK_OK(nma_spad_read32(dev, addr + i * 4u, &val));
            SW_CHECK(val == 8);
        }
        nma_spad_alloc_release(&rt.spad, mark);
        SW_CHECK(!rt.spad.fault);
    } else if (case_id == 12) {
        nma_desc_t ds[2];
        uint16_t ids[2];
        nma_completion_t cpl;
        SW_CHECK(nma_dma_load(dev, UINT64_MAX - 3u, 0x4000, 2, 1000) == NMA_ERR_RANGE);
        SW_CHECK(nma_dma_load_2d(dev, UINT64_MAX - 15u, 0x4000, 4, 2, 16, 16, 1000) == NMA_ERR_RANGE);
        nma_desc_init_qdma_1d(&ds[0], 0, UINT64_MAX - 3u, 0x4000, 2, 0, 0, 0, 0, 0);
        SW_CHECK(nma_submit(dev, ds, NULL) == NMA_ERR_RANGE);
        SW_CHECK_OK(nma_spad_write32(dev, 0x5000, 0x7fffcu));
        SW_CHECK(nma_dma_gather(dev, 0, 0x4000, 0x5000, 2, 1, 8, 1000) == NMA_ERR_RANGE);
        SW_CHECK_OK(nma_spad_write32(dev, 0x5000, 0x1001u));
        SW_CHECK(nma_dma_gather(dev, 0, 0x4000, 0x5000, 2, 1, 8, 1000) == NMA_ERR_ALIGN);
        SW_CHECK_OK(nma_spad_write32(dev, 0x4000, 0x01010101));
        SW_CHECK_OK(nma_spad_write32(dev, 0x4040, 0x02020202));
        nma_desc_init_compute(&ds[0], NMA_OP_VDOT_INT8, 0, 0x4000, 0x4040, 0, 0x4080,
                              1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
        ds[1] = ds[0];
        SW_CHECK_OK(nma_submit_batch(dev, ds, 2, ids));
        SW_CHECK(nma_wait(dev, ids[1], &cpl, 20000) == NMA_ERR_BUSY);
        SW_CHECK(dev->sw_cplq_head == 0);
        SW_CHECK_OK(nma_wait(dev, ids[0], &cpl, 20000)); SW_CHECK(cpl.task_id == ids[0] && cpl.result == 8);
        SW_CHECK_OK(nma_wait(dev, ids[1], &cpl, 20000)); SW_CHECK(cpl.task_id == ids[1] && cpl.result == 8);
        printf("[PHASE10_FIFO_RANGES_PASS]\n");
    } else if (case_id == 13) {
        int8_t a[32 * 32], b[32 * 32];
        int32_t c[32 * 32], ref[32 * 32];
        for (i = 0; i < sizeof(a); ++i) {
            a[i] = (int8_t)sw_rand_range(&seed, -8, 7);
            b[i] = (int8_t)sw_rand_range(&seed, -8, 7);
        }
        nma_golden_gemm_i8(a, b, NULL, ref, 32, 32, 32, 0, 0, 0, NULL);
        SW_CHECK_OK(nma_rt_configure(&rt, NMA_RT_M4, 4096, 64, 0x10000, 0x60000));
        nma_dpi_sv_set_test_ctrl(0, 0, 1);
        nma_dpi_sv_cfg_axi_slave(3, 3, 3, 3, 1, 1, -1, -1, -1, 0, 0);
        nma_dpi_sv_obs_start();
        SW_CHECK_OK(nma_op_int8_gemm(&rt, a, b, NULL, c, 32, 32, 32, 0, 0, 0));
        nma_dpi_sv_obs_stop(&overlap, &matrix_overlap);
        SW_CHECK(matrix_overlap > 0 && memcmp(c, ref, sizeof(c)) == 0);
        /* The A operand uses MMIO at this threshold. Inject the error into
         * queued B-buffer DMA, then require recovery before reusing either buffer. */
        nma_dpi_sv_set_test_ctrl(0, 1, 0);
        nma_dpi_sv_cfg_axi_slave(3, 3, 3, 3, 1, 1, 0x10000 / 4, -1, -1, 2, 0);
        SW_CHECK(nma_op_int8_gemm(&rt, a, b, NULL, c, 32, 32, 32, 0, 0, 0) != NMA_OK);
        SW_CHECK(rt.spad.fault);
        nma_dpi_sv_cfg_axi_slave(0, 0, 1, 0, 0, 0, -1, -1, -1, 0, 0);
        SW_CHECK_OK(nma_recover(dev, 200000));
        SW_CHECK_OK(nma_reset(dev, 1));
        SW_CHECK_OK(nma_rt_init(&rt, dev, NMA_POLICY_HW_ONLY));
        SW_CHECK_OK(nma_rt_configure(&rt, NMA_RT_M4, 4096, 64, 0x10000, 0x60000));
        nma_dpi_sv_set_test_ctrl(0, 0, 1);
        SW_CHECK_OK(nma_op_int8_gemm(&rt, a, b, NULL, c, 32, 32, 32, 0, 0, 0));
        SW_CHECK(memcmp(c, ref, sizeof(c)) == 0);
        printf("[PHASE10_M4_RECOVERY_PASS]\n");
    } else return 1;
    return 0;
}
