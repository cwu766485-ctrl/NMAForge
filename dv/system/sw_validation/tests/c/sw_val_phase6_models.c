#include "sw_val_common.h"
#include "nma_runtime.h"
#include "nma_operators.h"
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

static int phase10_model(nma_dev_t *dev, uint32_t seed, uint32_t case_id,
                         nma_gemm_policy_t policy, uint32_t budget, int expect_range)
{
    nma_rt_ctx_t rt;
    nma_config_t cfg;
    nma_rt_mode_t mode = (nma_rt_mode_t)((case_id % 10u) / 2u);
    int guarded = case_id < 20u || case_id >= 30u;
    uint32_t threshold = case_id >= 30u ? 128u : 256u;
    uint64_t overlap, matrix_overlap;
    nma_status_t forward_status;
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
    SW_CHECK_OK(nma_rt_set_gemm_policy(&rt, policy));
    rt.spad.guards = (uint8_t)guarded;
    if (guarded) {
        rt.spad.trace = trace_object;
        rt.spad.trace_ctx = &rt;
        rt.trace_map = trace_map;
    }
    rt.check_alloc_bounds = 1u;
    SW_CHECK(!budget || (budget <= rt.spad.limit && budget >= rt.spad.base + 4u));
    guard_addr = (budget ? budget : rt.spad.limit) - 4u;
    rt.spad.limit = guard_addr;
    SW_CHECK_OK(nma_spad_write32(dev, guard_addr, guard));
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
        forward_status = nma_model_tiny_gpt2_forward_layers(&rt, &w, tokens, hw, &report, &hw_layers[0][0]);
        nma_gpt2_weights_free(&w);
        output_count = 4096;
    } else if (case_id == 1u) {
        nma_vit_cfg_t cfg = nma_vit_default_cfg();
        nma_vit_weights_t w;
        int8_t img[1024];
        SW_CHECK(nma_vit_weights_init(&w, &cfg, seed) == 0);
        for (i = 0; i < sizeof(img); ++i) img[i] = (int8_t)sw_rand_range(&rng, -16, 15);
        nma_model_tiny_vit_cpu_ref_layers(&w, img, ref, &ref_layers[0][0]);
        forward_status = nma_model_tiny_vit_forward_layers(&rt, &w, img, hw, &report, &hw_layers[0][0]);
        nma_vit_weights_free(&w);
        output_count = 16;
    } else return 1;
    elapsed = dev->hal->get_time(dev->hal->ctx) - start;
    nma_dpi_sv_obs_stop(&overlap, &matrix_overlap);
    if (expect_range) {
        SW_CHECK(forward_status == NMA_ERR_RANGE);
        SW_CHECK_OK(nma_spad_read32(dev, guard_addr, &val));
        SW_CHECK(val == guard && rt.spad.cursor == rt.spad.base && !rt.spad.count && !rt.spad.fault);
        SW_CHECK(rt.stats.descriptors == rt.stats.completions && !rt.stats.cpu_fallback_ops);
        for (i = 0; i < sizeof(dev->pending_ids); ++i) SW_CHECK(!dev->pending_ids[i]);
        printf("[V21_BUDGET_REJECT] policy=%u mode=%u model=%u budget=%u highwater=%u\n",
               (unsigned)policy, (unsigned)mode, case_id, budget, rt.spad.highwater);
        return 0;
    }
    SW_CHECK_OK(forward_status);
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
    if (mode == NMA_RT_M4) SW_CHECK(matrix_overlap > 0);
    SW_CHECK(rt.stats.cpu_fallback_ops == 0u && perf.matrix_mac_cycles > 0u);
    printf("[PHASE10_BASELINE] mode=%u guarded=%d threshold=%u model=%s seed=%u mmio_reads=%llu mmio_writes=%llu poll_delay_cycles=%llu cpu_wait_cycles=%llu total_cycles=%llu dma_read_bytes=%u dma_write_bytes=%u matrix_busy=%u matrix_mac_cycles=%u sw_useful_macs=%llu sw_issued_macs=%llu sw_cpu_macs=%llu spad_highwater=%u outputs=%u\n",
           (unsigned)mode, guarded, threshold, case_id == 0u ? "TinyGPT2" : "TinyViT", seed,
           (unsigned long long)reads, (unsigned long long)writes,
           (unsigned long long)delay, (unsigned long long)wait, (unsigned long long)elapsed,
           perf.dma_read_bytes, perf.dma_write_bytes, perf.matrix_cycles, perf.matrix_mac_cycles,
           (unsigned long long)report.hw_macs, (unsigned long long)rt.stats.gemm_hw_macs,
           (unsigned long long)report.cpu_macs, rt.spad.highwater, output_count);
    if (policy != NMA_GEMM_LEGACY)
        printf("[V21_POLICY] policy=%u budget=%u M2=%u M3=%u M4=%u\n",
               (unsigned)policy, budget, rt.stats.gemm_mode_calls[2],
               rt.stats.gemm_mode_calls[3], rt.stats.gemm_mode_calls[4]);
    printf("[PHASE10_RUNTIME] validation_ticks=%llu ddr_host_ticks=%llu ddr_host_in=%llu ddr_host_out=%llu resident_reuses=%llu intermediate_saved=%llu guards=%u ddr_highwater=%u mmio_payload_in=%llu mmio_payload_out=%llu\n",
           (unsigned long long)rt.spad.validation_ticks, (unsigned long long)rt.stats.ddr_host_ticks,
           (unsigned long long)rt.stats.ddr_host_bytes_in, (unsigned long long)rt.stats.ddr_host_bytes_out,
           (unsigned long long)rt.stats.resident_reuses, (unsigned long long)rt.stats.intermediate_bytes_saved,
           rt.spad.guard_checks, rt.stats.ddr_highwater,
           (unsigned long long)rt.stats.mmio_bytes_in, (unsigned long long)rt.stats.mmio_bytes_out);
    return 0;
}

int sw_val_run_phase10(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    /* Original IDs still select the legacy path. Hundreds digit opts into a
     * V2.1 policy while preserving the original model/guard/threshold mapping. */
    return phase10_model(dev, seed, case_id % 100u, (nma_gemm_policy_t)(case_id / 100u), 0u, 0);
}

int sw_val_run_phase21_budget(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    static const struct {
        uint32_t model_case, budget;
        nma_gemm_policy_t policy;
        int reject;
    } tests[] = {
        {8, 32768, NMA_GEMM_LEGACY, 1}, {9, 32768, NMA_GEMM_LEGACY, 1},
        {8, 32768, NMA_GEMM_EXACT, 0}, {9, 32768, NMA_GEMM_EXACT, 0},
        {6, 32768, NMA_GEMM_ROLL_K64, 0}, {7, 32768, NMA_GEMM_ROLL_K64, 0},
        {8, 24576, NMA_GEMM_ROLL_K64, 0}, {9, 24576, NMA_GEMM_ROLL_K64, 0},
        {4, 24576, NMA_GEMM_K64, 0}, {5, 24576, NMA_GEMM_K64, 0},
        {6, 24576, NMA_GEMM_AUTO, 0}, {7, 24576, NMA_GEMM_AUTO, 0},
        {6, 24576, NMA_GEMM_ROLL_K64, 1}, {7, 24576, NMA_GEMM_ROLL_K64, 1},
        {6, 31140, NMA_GEMM_ROLL_K64, 1}, {6, 31144, NMA_GEMM_ROLL_K64, 0},
        {7, 30836, NMA_GEMM_ROLL_K64, 1}, {7, 30840, NMA_GEMM_ROLL_K64, 0},
        {8, 23972, NMA_GEMM_ROLL_K64, 1}, {8, 23976, NMA_GEMM_ROLL_K64, 0},
        {9, 23668, NMA_GEMM_ROLL_K64, 1}, {9, 23672, NMA_GEMM_ROLL_K64, 0},
    };
    SW_CHECK(case_id < sizeof(tests) / sizeof(tests[0]));
    return phase10_model(dev, seed, tests[case_id].model_case, tests[case_id].policy,
                         tests[case_id].budget, tests[case_id].reject);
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

/* V2.1 scoped Runtime stress cases. Every successful GEMM is checked against
 * an independent scalar dot product, including all rolling output tiles. */
static int phase21_init(nma_dev_t *dev, nma_rt_ctx_t *rt, nma_rt_mode_t mode,
                        nma_gemm_policy_t policy, uint32_t queue_size, int guarded)
{
    nma_config_t cfg;
    nma_config_default(&cfg);
    cfg.cmdq_size = queue_size;
    cfg.cplq_size = queue_size;
    cfg.event_on_complete = 1;
    SW_CHECK_OK(nma_init(dev, dev->hal, &cfg));
    SW_CHECK_OK(nma_rt_init(rt, dev, NMA_POLICY_HW_ONLY));
    SW_CHECK_OK(nma_rt_configure(rt, mode, 256u, queue_size - 1u, 0x10000u, 0x60000u));
    SW_CHECK_OK(nma_rt_set_gemm_policy(rt, policy));
    rt->spad.guards = (uint8_t)guarded;
    rt->spad.limit -= 4u;
    SW_CHECK_OK(nma_spad_write32(dev, rt->spad.limit, 0x519aca7eu));
    return 0;
}

static int phase21_clean(nma_rt_ctx_t *rt)
{
    uint32_t sentinel, events;
    SW_CHECK_OK(nma_spad_read32(rt->dev, rt->spad.limit, &sentinel));
    SW_CHECK(sentinel == 0x519aca7eu);
    SW_CHECK(rt->spad.cursor == rt->spad.base && !rt->spad.count && !rt->spad.fault);
    SW_CHECK(rt->ddr_cursor == 0 && rt->stats.descriptors == rt->stats.completions);
    SW_CHECK(!rt->stats.cpu_fallback_ops);
    for (size_t i = 0; i < sizeof(rt->dev->pending_ids); ++i) SW_CHECK(!rt->dev->pending_ids[i]);
    SW_CHECK_OK(nma_reg_read(rt->dev, NMA_REG_EVENT_STATUS, &events));
    SW_CHECK(!(events & 3u));
    return 0;
}

static void phase21_inputs(int8_t *a, int8_t *b, uint32_t k, uint32_t seed)
{
    for (uint32_t i = 0; i < 20u * k; ++i) a[i] = (int8_t)sw_rand_range(&seed, -128, 127);
    for (uint32_t i = 0; i < 48u * k; ++i) b[i] = (int8_t)sw_rand_range(&seed, -128, 127);
}

static int phase21_check_gemm(nma_rt_ctx_t *rt, uint32_t k, uint32_t seed)
{
    int8_t a[20 * 260], b[48 * 260], quant[20 * 48], quant_ref[20 * 48];
    int32_t output[20 * 48], reference[20 * 48];
    uint64_t start = rt->dev->hal->get_time(rt->dev->hal->ctx);
    uint64_t old_desc = rt->stats.descriptors;
    phase21_inputs(a, b, k, seed);
    SW_CHECK_OK(nma_op_int8_gemm(rt, a, b, NULL, output, 20, 48, k, 0, NMA_ACT_NONE, 0));
    for (uint32_t row = 0; row < 20; ++row)
        for (uint32_t col = 0; col < 48; ++col) {
            int32_t sum = 0;
            for (uint32_t i = 0; i < k; ++i) sum += (int32_t)a[row*k+i] * (int32_t)b[i*48+col];
            reference[row*48+col] = sum;
            SW_CHECK(output[row*48+col] == sum);
        }
    printf("[V21_GEMM_PASS] policy=%u mode=%u K=%u cycles=%llu descriptors=%llu elements=960\n",
           (unsigned)rt->gemm_policy, (unsigned)rt->mode, k,
           (unsigned long long)(rt->dev->hal->get_time(rt->dev->hal->ctx) - start),
           (unsigned long long)(rt->stats.descriptors - old_desc));
    SW_CHECK(phase21_clean(rt) == 0);
    nma_golden_gelu_q8_8(reference, reference, 960);
    nma_golden_requant_i8(reference, quant_ref, 960, 5, 1);
    SW_CHECK_OK(nma_op_int8_gemm_post(rt, a, b, quant, 20, 48, k, 5, 1));
    SW_CHECK(memcmp(quant, quant_ref, sizeof(quant)) == 0);
    SW_CHECK(phase21_clean(rt) == 0);
    return 0;
}

/* Arm the fault only at the first CMDQ doorbell, after the initial resident
 * A DMA completed, so the test exercises queued B/Matrix ownership. */
static nma_rt_ctx_t *phase21_fault_rt;
static void (*phase21_saved_write)(void *, uint32_t, uint32_t);
static unsigned phase21_fault_kind, phase21_fault_hit;

static void phase21_fault_write(void *ctx, uint32_t offset, uint32_t value)
{
    if (offset == NMA_REG_DOORBELL && !phase21_fault_hit) {
        phase21_fault_hit = 1;
        if (phase21_fault_kind == 2u) {
            nma_dpi_sv_cfg_axi_slave(2, 2, 4, 2, 1, 0, 0x4000, -1, -1, 2, 0);
        } else {
            phase21_fault_rt->timeout_ticks = 1u;
        }
    }
    phase21_saved_write(ctx, offset, value);
}

int sw_val_run_phase21_gemm(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    nma_rt_ctx_t rt;
    static const uint32_t ks[] = {60, 64, 68, 252, 256, 260};
    static const nma_gemm_policy_t policies[] = {NMA_GEMM_K64, NMA_GEMM_K256, NMA_GEMM_ROLL_K64};
    nma_dpi_sv_cfg_axi_slave(2, 3, 3, 2, 1, 1, -1, -1, -1, 0, 0);
    nma_dpi_sv_set_test_ctrl(0, 0, 1);
    if (case_id < 6u) {
        nma_rt_mode_t mode = case_id % 2u ? NMA_RT_M4 : NMA_RT_M3;
        SW_CHECK(phase21_init(dev, &rt, mode, policies[case_id / 2u], 5u, 1) == 0);
        for (size_t i = 0; i < sizeof(ks) / sizeof(ks[0]); ++i)
            SW_CHECK(phase21_check_gemm(&rt, ks[i], seed + (uint32_t)i) == 0);
        SW_CHECK(rt.stats.descriptors > dev->cfg.cmdq_size);
        printf("[V21_BOUNDARY_PASS] policy=%u mode=%u descriptors=%llu\n",
               (unsigned)rt.gemm_policy, (unsigned)mode, (unsigned long long)rt.stats.descriptors);
        return 0;
    }
    if (case_id < 9u) {
        int8_t a[20 * 64], b[48 * 64];
        int32_t output[20 * 48];
        nma_hal_t fault_hal;
        const nma_hal_t *original_hal;
        uint32_t old_generation, addr;
        nma_rt_ctx_t stale;
        nma_status_t st;
        SW_CHECK(phase21_init(dev, &rt, NMA_RT_M4, NMA_GEMM_ROLL_K64, 65u, case_id != 7u) == 0);
        stale = rt; /* A healthy, idle context from the old device generation. */
        phase21_inputs(a, b, 64u, seed);
        phase21_fault_rt = &rt;
        phase21_fault_kind = case_id - 6u;
        phase21_fault_hit = 0;
        original_hal = dev->hal;
        fault_hal = *original_hal;
        phase21_saved_write = fault_hal.write32;
        fault_hal.write32 = phase21_fault_write;
        dev->hal = &fault_hal;
        nma_dpi_sv_set_test_ctrl(0, case_id == 8u, 0);
        st = nma_op_int8_gemm(&rt, a, b, NULL, output, 20, 48, 64, 0, NMA_ACT_NONE, 0);
        dev->hal = original_hal;
        SW_CHECK(phase21_fault_hit && st == (case_id == 8u ? NMA_ERR_HW_ERROR : NMA_ERR_TIMEOUT));
        SW_CHECK(rt.spad.fault && rt.spad.count > 0 && rt.ddr_cursor > 0);
        SW_CHECK(nma_spad_alloc_bytes(&rt.spad, 16, 16, &addr) == NMA_ERR_STATE);
        SW_CHECK(nma_rt_set_gemm_policy(&rt, NMA_GEMM_LEGACY) == NMA_ERR_STATE);
        old_generation = dev->generation;
        nma_dpi_sv_cfg_axi_slave(0, 0, 1, 0, 0, 0, -1, -1, -1, 0, 0);
        if (case_id == 7u) SW_CHECK_OK(nma_reset(dev, 1));
        else SW_CHECK_OK(nma_recover(dev, 50000u));
        SW_CHECK(dev->generation != old_generation);
        SW_CHECK(nma_op_int8_gemm(&rt, a, b, NULL, output, 20, 48, 64, 0, NMA_ACT_NONE, 0) == NMA_ERR_STATE);
        nma_dpi_sv_set_test_ctrl(0, 0, 1);
        /* Recover/reset already programmed the queues. Recreate only the
         * Runtime, preserving the driver's incremented generation. */
        SW_CHECK_OK(nma_rt_init(&rt, dev, NMA_POLICY_HW_ONLY));
        SW_CHECK_OK(nma_rt_configure(&rt, NMA_RT_M4, 256u, 64u, 0x10000u, 0x60000u));
        SW_CHECK_OK(nma_rt_set_gemm_policy(&rt, NMA_GEMM_ROLL_K64));
        rt.spad.guards = 1u;
        rt.spad.limit -= 4u;
        SW_CHECK_OK(nma_spad_write32(dev, rt.spad.limit, 0x519aca7eu));
        SW_CHECK(nma_op_int8_gemm(&stale, a, b, NULL, output, 20, 48, 64, 0, NMA_ACT_NONE, 0) == NMA_ERR_STATE);
        SW_CHECK(phase21_check_gemm(&rt, 64, seed + 1u) == 0);
        printf("[V21_RECOVERY_PASS] case=%u status=%s old_generation=%u generation=%u\n",
               case_id, nma_status_str(st), old_generation, dev->generation);
        return 0;
    }
    return 1;
}
