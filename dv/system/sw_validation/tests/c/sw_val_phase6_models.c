#include <stdlib.h>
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

static uint32_t r6_fnv1a_bytes(const void *data, size_t nbytes)
{
    const uint8_t *p = (const uint8_t *)data;
    uint32_t h = 2166136261u;
    for (size_t i = 0; i < nbytes; ++i) {
        h ^= (uint32_t)p[i];
        h *= 16777619u;
    }
    return h;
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
        printf("[R6_INPUT_DIGEST] model=0 seed=%u digest=0x%08x\n", seed, r6_fnv1a_bytes(tokens, sizeof(tokens)));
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
        printf("[R6_INPUT_DIGEST] model=1 seed=%u digest=0x%08x\n", seed, r6_fnv1a_bytes(img, sizeof(img)));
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

static _Thread_local int r3_ext_requested;
void sw_val_set_r3_ext(int enable) { r3_ext_requested = enable ? 1 : 0; }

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
    if(nma_r3_strategy()==9||r3_ext_requested){cfg.cmdq_external=1;cfg.cmdq_base=0x8000u;}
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
        printf("[R6_INPUT_DIGEST] model=0 seed=%u digest=0x%08x\n", seed, r6_fnv1a_bytes(tokens, sizeof(tokens)));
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
        printf("[R6_INPUT_DIGEST] model=1 seed=%u digest=0x%08x\n", seed, r6_fnv1a_bytes(img, sizeof(img)));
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

/* Target the second direct transfer (gamma), or a published batch. */
static nma_rt_ctx_t *r2_context;
static unsigned r2_mode, r2_loads, r2_hit;
static void r2_fault(void *ctx,uint32_t off,uint32_t val)
{
    if (r2_mode==1 && off==NMA_REG_DMA_CTRL && (val & NMA_DMA_CTRL_START) && ++r2_loads==2) {
        nma_dpi_sv_cfg_axi_slave(2,2,4,2,1,0,0x4000,-1,-1,2,0);
        ++r2_hit;
    }
    if (r2_mode==2 && off==NMA_REG_DOORBELL && !r2_hit) {
        r2_context->timeout_ticks=1;
        ++r2_hit;
    }
    phase21_saved_write(ctx,off,val);
}

int sw_val_run_r2(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;
    int32_t x[17*64],y[17*64],ref[17*64],g[64],b[64];
    SW_CHECK(test<=3);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,test==3 ? 5u : 65u,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    nma_dpi_sv_cfg_axi_slave(2,3,3,2,1,1,-1,-1,-1,0,0);
    for (int j=0;j<17*64;j++) x[j]=sw_rand_range(&seed,-127,127);
    for (int j=0;j<64;j++) {g[j]=23000+j; b[j]=j-17;}
    if (test==1 || test==2) {
        uint32_t old=dev->generation, tmp;
        nma_rt_ctx_t stale=rt;
        const nma_hal_t *orig=dev->hal;
        nma_hal_t proxy=*orig;
        r2_context=&rt;
        r2_mode=test;
        r2_loads=r2_hit=0;
        phase21_saved_write=proxy.write32;
        proxy.write32=r2_fault;
        dev->hal=&proxy;
        nma_dpi_sv_set_test_ctrl(0,test==1,0);
        nma_status_t st=nma_ln_rows(&rt,x,g,b,y,16,64,1);
        dev->hal=orig;
        printf("[R2_INJECT] test=%u hit=%u status=%d fault=%u count=%u ddr=%u\n",test,r2_hit,st,rt.spad.fault,rt.spad.count,rt.ddr_cursor);
        SW_CHECK(r2_hit==1 && st==(test==1 ? NMA_ERR_DMA_ERROR : NMA_ERR_TIMEOUT));
        SW_CHECK(rt.spad.fault && rt.spad.count==4 && (test!=1 || rt.ddr_cursor>0));
        SW_CHECK(nma_spad_alloc_bytes(&rt.spad,16,16,&tmp)==NMA_ERR_STATE);
        nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
        SW_CHECK_OK(nma_recover(dev,50000));
        SW_CHECK(dev->generation!=old);
        SW_CHECK(nma_ln_rows(&stale,x,g,b,y,16,64,1)==NMA_ERR_STATE);
        SW_CHECK(nma_ln_rows(&rt,x,g,b,y,16,64,1)==NMA_ERR_STATE);
        SW_CHECK_OK(nma_reset(dev,1));
        SW_CHECK(nma_ln_rows(&stale,x,g,b,y,16,64,1)==NMA_ERR_STATE);
        SW_CHECK_OK(nma_rt_init(&rt,dev,NMA_POLICY_HW_ONLY));
        SW_CHECK_OK(nma_rt_configure(&rt,NMA_RT_M3,256,64,0x10000,0x60000));
        rt.spad.guards=1;
        rt.spad.limit-=4;
        SW_CHECK_OK(nma_spad_write32(dev,rt.spad.limit,0x519aca7eu));
        nma_dpi_sv_set_test_ctrl(0,0,1);
        printf("[R2_RECOVER] old=%u new=%u stale_rejected=1\n",old,dev->generation);
    }
    const unsigned shapes[]={16,2,17,15,1,16};
    for (unsigned z=0;z<6;z++) {
        unsigned n=shapes[z];
        if (z) {g[2]+=440; b[4]-=80;}
        const int32_t *beta=z==3 ? NULL : b;
        for (unsigned j=0;j<n;j++) nma_golden_layernorm_q15(x+j*64,g,beta,ref+j*64,64,1);
        SW_CHECK_OK(nma_ln_rows(&rt,x,g,beta,y,n,64,1));
        SW_CHECK(!memcmp(y,ref,n*256u));
        SW_CHECK(phase21_clean(&rt)==0);
        printf("[R2_DOT] rows=%u words=%u version=%u beta=%d\n",n,n*64u,z,beta!=NULL);
    }
    printf("[R2_DIRECTED_PASS] test=%u\n",test);
    return 0;
}

int sw_val_run_r3(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;
    int32_t x[17*20],p[17*20],ref[17*20];
    int8_t q[17*20], qr[17*20];
    SW_CHECK(test<=1);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,test?5:65,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    nma_dpi_sv_cfg_axi_slave(2,3,3,2,1,1,-1,-1,-1,0,0);
    unsigned shapes[]={1,2,15,16,17,16};
    for(unsigned z=0;z<6;z++){
        unsigned rows=shapes[z],cols=20;
        for(unsigned j=0;j<rows*cols;j++)x[j]=z==0?0:z==1?-127:sw_rand_range(&seed,-10000,10000);
        for(unsigned r=0;r<rows;r++)nma_golden_causal_softmax_q15(x+r*cols,ref+r*cols,cols,r);
        nma_golden_requant_i8(ref,qr,rows*cols,9,1);
        SW_CHECK_OK(nma_r3_softmax(&rt,x,p,q,rows,cols,1));
        SW_CHECK(!memcmp(q,qr,rows*cols));
        SW_CHECK(phase21_clean(&rt)==0);
    }
    SW_CHECK(nma_r3_softmax(&rt,x,p,q,17,16,1)==NMA_ERR_INVAL);
    SW_CHECK(nma_r3_softmax(&rt,x,p,q,1,0,0)==NMA_ERR_INVAL);
    printf("[R3_DIRECTED_PASS] test=%u\n",test);
    return 0;
}

#include "nma_golden.h"
int sw_val_run_r4_weight(nma_dev_t *dev, uint32_t seed, uint32_t test)
{
    uint32_t mode=test%3u;
    unsigned count=test<3u?9u:1u<<((test-3u)/3u);
    const int session=test>=3u;
    nma_config_t cfg;
    nma_rt_ctx_t rt;
    nma_hw_perf_t perf;
    int8_t a[1024], b[1024];
    uint32_t ap[256], bp[256];
    int32_t c[256], ref[256];
    uint32_t sa,sb,sc,guard_word;
    uint64_t ddr=0,start,previous;
    uint32_t rng=seed;
    SW_CHECK(test<15u);
    nma_config_default(&cfg);
    cfg.cmdq_size=65;cfg.cplq_size=65;cfg.event_on_complete=1;
    cfg.cmdq_external=1;cfg.cmdq_base=0x8000u;
    SW_CHECK_OK(nma_init(dev,dev->hal,&cfg));
    nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
    SW_CHECK_OK(nma_rt_init(&rt,dev,NMA_POLICY_HW_ONLY));
    SW_CHECK_OK(nma_rt_configure(&rt,NMA_RT_M3,256,64,0x10000,0x60000));
    SW_CHECK_OK(nma_rt_set_gemm_policy(&rt,NMA_GEMM_K256));
    rt.spad.guards=1;rt.check_alloc_bounds=1;
    rt.spad.limit-=4;
    SW_CHECK_OK(nma_spad_write32(dev,rt.spad.limit,0x519aca7eu));
    nma_bench_perf_reset(dev);
    start=dev->hal->get_time(dev->hal->ctx);previous=start;
    uint32_t mark=rt.spad.cursor, generation=dev->generation;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,16,&sb));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,16,&sa));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,16,&sc));
    if(mode==1)SW_CHECK_OK(nma_rt_ddr_alloc(&rt,1024,&ddr));
    for(unsigned i=0;i<1024;i++)b[i]=(int8_t)sw_rand_range(&rng,-16,15);
    for(unsigned n=1;n<=count;n++){
        /* Ninth request replaces weights at identical addresses. */
        if(n==9)for(unsigned i=0;i<1024;i++)b[i]=(int8_t)sw_rand_range(&rng,-16,15);
        SW_CHECK(dev->generation==generation);
        SW_CHECK(nma_spad_alloc_contains(&rt.spad,sb,1024));
        for(unsigned i=0;i<1024;i++)a[i]=(int8_t)sw_rand_range(&rng,-16,15);
        nma_layout_pack_matrix_a(a,16,64,ap);
        if(mode==0||n==1||n==9){
            nma_layout_pack_matrix_b(b,64,16,bp);
            if(mode==1)SW_CHECK_OK(nma_rt_ddr_write(&rt,ddr,bp,1024));
            else SW_CHECK_OK(nma_rt_stage_to_spad(&rt,bp,sb,1024));
        }
        if(mode==1)SW_CHECK_OK(nma_dma_load(dev,ddr,sb,256,rt.timeout_ticks));
        SW_CHECK_OK(nma_rt_stage_to_spad(&rt,ap,sa,1024));
        nma_desc_t d;
        nma_desc_init_compute(&d,NMA_OP_TENSOR_GEMM,0,sa,sb,0,sc,16,16,16,0,0,0,0,0,0,0,0,0,0,0,0);
        SW_CHECK_OK(nma_rt_submit_wait(&rt,&d,1));
        SW_CHECK_OK(nma_rt_read_from_spad(&rt,sc,c,1024));
        nma_golden_gemm_i8(a,b,NULL,ref,16,16,64,0,0,0,NULL);
        SW_CHECK(memcmp(c,ref,sizeof(c))==0);
        uint64_t end=dev->hal->get_time(dev->hal->ctx);
        if(!session){
        nma_bench_perf_read(dev,&perf);
        printf("[R4_WEIGHT] mode=%u request=%u version=%u cycles=%llu cumulative=%llu dma_in=%u dma_out=%u highwater=%u ddr_high=%u\n",
            mode,n,n==9?2u:1u,(unsigned long long)(end-previous),(unsigned long long)(end-start),
            perf.dma_read_bytes,perf.dma_write_bytes,rt.spad.highwater,rt.ddr_cursor);
        }
        previous=end;
    }
    nma_spad_alloc_release(&rt.spad,mark);
    SW_CHECK(rt.spad.cursor==mark&&!rt.spad.fault);
    SW_CHECK_OK(nma_spad_read32(dev,rt.spad.limit,&guard_word));
    SW_CHECK(guard_word==0x519aca7eu);
    if(session){
        uint64_t end=dev->hal->get_time(dev->hal->ctx);
        nma_bench_perf_read(dev,&perf);
        printf("[R4_WEIGHT_SESSION] mode=%u requests=%u total=%llu through_last=%llu cleanup=%llu dma_in=%u dma_out=%u highwater=%u ddr_high=%u\n",
            mode,count,(unsigned long long)(end-start),(unsigned long long)(previous-start),
            (unsigned long long)(end-previous),perf.dma_read_bytes,perf.dma_write_bytes,rt.spad.highwater,rt.stats.ddr_highwater);
    }
    printf("[R4_DIRECT_PASS] weight mode=%u version_change=%u requests=%u\n",mode,!session,count);
    return 0;
}

int sw_val_run_r4_ln(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;
    int32_t x[17*64],y[17*64],ref[17*64],g[64],b[64];
    int8_t q[17*64],qr[17*64];
    SW_CHECK(test<=3);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,test==3?5u:65u,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    nma_dpi_sv_cfg_axi_slave(2,3,3,2,1,1,-1,-1,-1,0,0);
    for(unsigned j=0;j<17*64;j++)x[j]=sw_rand_range(&seed,-127,127);
    for(unsigned j=0;j<64;j++){g[j]=23000+(int32_t)j;b[j]=(int32_t)j-17;}
    if(test==1||test==2){
        uint32_t old=dev->generation;
        const nma_hal_t *orig=dev->hal;
        nma_hal_t proxy=*orig;
        r2_context=&rt;r2_mode=test;r2_loads=r2_hit=0;
        phase21_saved_write=proxy.write32;proxy.write32=r2_fault;dev->hal=&proxy;
        nma_dpi_sv_set_test_ctrl(0,test==1,0);
        nma_status_t st=nma_ln_rows_requant_i8(&rt,x,g,b,y,q,16,64,1);
        dev->hal=orig;
        printf("[R4_LN_FAULT] test=%u hit=%u status=%d fault=%u count=%u\n",test,r2_hit,st,rt.spad.fault,rt.spad.count);
        SW_CHECK(r2_hit==1&&st==(test==1?NMA_ERR_DMA_ERROR:NMA_ERR_TIMEOUT)&&rt.spad.fault);
        nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
        SW_CHECK_OK(nma_recover(dev,50000));SW_CHECK(dev->generation!=old);
        SW_CHECK(nma_ln_rows_requant_i8(&rt,x,g,b,y,q,16,64,1)==NMA_ERR_STATE);
        SW_CHECK_OK(nma_reset(dev,1));
        SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,65,1)==0);
        nma_dpi_sv_set_test_ctrl(0,0,1);
    }
    const unsigned shapes[]={1,2,15,16,17,16};
    for(unsigned z=0;z<6;z++){
        unsigned n=shapes[z];
        g[2]+=441;b[4]-=71;
        const int32_t *beta=z==3?NULL:b;
        for(unsigned j=0;j<n;j++)nma_golden_layernorm_q15(x+j*64,g,beta,ref+j*64,64,1);
        nma_golden_requant_i8(ref,qr,n*64u,1,1);
        SW_CHECK_OK(nma_ln_rows_requant_i8(&rt,x,g,beta,y,q,n,64,1));
        SW_CHECK(!memcmp(q,qr,n*64u));
        SW_CHECK(phase21_clean(&rt)==0);
        printf("[R4_LN_DIRECT] rows=%u beta=%u version=%u\n",n,beta!=NULL,z);
    }
    printf("[R4_DIRECT_PASS] ln test=%u\n",test);
    return 0;
}

int sw_val_run_r4_fusion(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;
    nma_desc_t d;
    nma_completion_t cpl;
    uint16_t tid;
    uint32_t xaddr,yaddr,mark,val,event;
    int32_t x[256],g[256];
    int8_t out[256],ref[256];
    SW_CHECK(test<=8);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,5,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    nma_dpi_sv_cfg_axi_slave(2,3,3,2,1,1,-1,-1,-1,0,0);
    mark=rt.spad.cursor;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,16,&xaddr));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,256,16,&yaddr));
    SW_CHECK_OK(nma_spad_write32(dev,yaddr,0xd0c0b0a0u));
    int supported=(dev->caps.cap2&NMA_CAP2_EXPERIMENT_GELU_RQ)!=0;
    if(test||!supported){
        uint32_t src=xaddr,dst=yaddr;uint16_t len=256;uint8_t flags=0x90;
        for(unsigned i=0;i<256;i++)x[i]=(int32_t)i*13-1000;
        SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,xaddr,sizeof(x)));
        if(test==1)len=255;
        if(test==2)flags=0x10;
        if(test==3)dst=xaddr;
        if(test==4)src=0xfffffffcu;
        if(test==5)len=0;
        nma_desc_init_compute(&d,NMA_OP_EXPERIMENT_GELU_RQ,0,src,0,0,dst,1,1,len,flags,2,0,0,
            0,0,0,0,0,0,0x8000,0);
        if(test==6)d.word[8]=1;
        if(test==7)d.word[13]=1;
        nma_dpi_sv_set_test_ctrl(0,0,0);
        if(test==8&&supported)SW_CHECK_OK(nma_reg_write(dev,NMA_REG_WATCHDOG,30));
        SW_CHECK_OK(nma_submit_raw(dev,&d,&tid));
        SW_CHECK(nma_wait(dev,tid,&cpl,50000)==NMA_ERR_HW_ERROR);
        SW_CHECK(cpl.status==NMA_CPL_STATUS_ERROR);
        SW_CHECK(cpl.error_code==(test==8&&supported?NMA_HW_ERR_WATCHDOG:NMA_HW_ERR_DESC));
        SW_CHECK_OK(nma_reg_read(dev,NMA_REG_EVENT_STATUS,&event));
        SW_CHECK(!(event&0x8000u));
        if(test!=8||!supported){SW_CHECK_OK(nma_spad_read32(dev,yaddr,&val));SW_CHECK(val==0xd0c0b0a0u);}
        printf("[R4_FUSION_FAULT] test=%u cap=%d error=%u event=%u\n",test,supported,cpl.error_code,event);
        SW_CHECK_OK(nma_recover(dev,50000));
        SW_CHECK_OK(nma_reg_write(dev,NMA_REG_WATCHDOG,0));
        SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,5,1)==0);
        mark=rt.spad.cursor;
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,16,&xaddr));
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,256,16,&yaddr));
        nma_dpi_sv_set_test_ctrl(0,0,1);
    }
    for(unsigned j=0;j<13;j++){
        for(unsigned i=0;i<256;i++)x[i]=sw_rand_range(&seed,-64000,64000);
        nma_golden_gelu_q8_8(x,g,256);
        nma_golden_requant_i8(g,ref,256,2,1);
        SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,xaddr,sizeof(x)));
        if(supported){
            nma_desc_init_compute(&d,NMA_OP_EXPERIMENT_GELU_RQ,0,xaddr,0,0,yaddr,1,1,256,0x90,2,0,0,
                0,0,0,0,0,0,0,0);
            SW_CHECK_OK(nma_rt_submit_wait(&rt,&d,1));
        }else{
            nma_desc_init_compute(&d,NMA_OP_GELU_Q8_8,0,xaddr,0,0,xaddr,1,1,256,0,0,0,0,
                0,0,0,0,0,0,0,0);
            SW_CHECK_OK(nma_rt_submit_wait(&rt,&d,1));
            nma_desc_init_compute(&d,NMA_OP_REQUANT_I8,0,xaddr,0,0,yaddr,1,1,256,0x90,2,0,0,
                0,0,0,0,0,0,0,0);
            SW_CHECK_OK(nma_rt_submit_wait(&rt,&d,1));
        }
        SW_CHECK_OK(nma_rt_read_from_spad(&rt,yaddr,out,sizeof(out)));
        SW_CHECK(!memcmp(out,ref,sizeof(out)));
    }
    nma_spad_alloc_release(&rt.spad,mark);
    SW_CHECK(phase21_clean(&rt)==0);
    printf("[R4_DIRECT_PASS] fusion test=%u cap=%d wrap=13\n",test,supported);
    return 0;
}

int sw_val_run_r4_weight_life(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;
    int8_t a[1024],b[1024];
    uint32_t ap[256],bp[256],sa,sb,sc,old,unused;
    int32_t out[256],ref[256];
    SW_CHECK(test<=1);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,65,1)==0);
    nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    old=dev->generation;
    uint32_t mark=rt.spad.cursor;
    uint32_t impossible=rt.spad.limit-rt.spad.base;
    SW_CHECK(nma_spad_alloc_preflight(&rt.spad,&impossible,1,16)==NMA_ERR_RANGE);
    SW_CHECK(rt.spad.cursor==mark);
    for(unsigned i=0;i<1024;i++){
        a[i]=(int8_t)sw_rand_range(&seed,-16,15);
        b[i]=(int8_t)sw_rand_range(&seed,-16,15);
    }
    nma_layout_pack_matrix_a(a,16,64,ap);
    nma_layout_pack_matrix_b(b,64,16,bp);
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(bp),16,&sb));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(ap),16,&sa));
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,bp,sb,sizeof(bp)));
    if(test){
        nma_dpi_sv_set_test_ctrl(0,1,0);
        nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,0x4000,-1,-1,2,0);
        SW_CHECK(nma_rt_stage_to_spad(&rt,ap,sa,sizeof(ap))==NMA_ERR_DMA_ERROR);
        SW_CHECK(rt.spad.fault);
        SW_CHECK(nma_spad_alloc_bytes(&rt.spad,16,16,&unused)==NMA_ERR_STATE);
        SW_CHECK(nma_rt_stage_to_spad(&rt,bp,sb,sizeof(bp))==NMA_ERR_RANGE);
        nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
        SW_CHECK_OK(nma_recover(dev,50000));
    }else SW_CHECK_OK(nma_reset(dev,1));
    SW_CHECK(dev->generation!=old);
    uint32_t recovered_generation=dev->generation;
    SW_CHECK(nma_spad_alloc_bytes(&rt.spad,16,16,&unused)==NMA_ERR_STATE);
    SW_CHECK(nma_rt_stage_to_spad(&rt,bp,sb,sizeof(bp))==NMA_ERR_RANGE);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,65,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    mark=rt.spad.cursor;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(bp),16,&sb));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(ap),16,&sa));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(out),16,&sc));
    for(unsigned i=0;i<1024;i++)b[i]=(int8_t)sw_rand_range(&seed,-16,15);
    nma_layout_pack_matrix_b(b,64,16,bp);
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,bp,sb,sizeof(bp)));
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,ap,sa,sizeof(ap)));
    nma_desc_t d;
    nma_desc_init_compute(&d,NMA_OP_TENSOR_GEMM,0,sa,sb,0,sc,16,16,16,0,0,0,0,0,0,0,0,0,0,0,0);
    SW_CHECK_OK(nma_rt_submit_wait(&rt,&d,1));
    SW_CHECK_OK(nma_rt_read_from_spad(&rt,sc,out,sizeof(out)));
    nma_golden_gemm_i8(a,b,NULL,ref,16,16,64,0,0,0,NULL);
    SW_CHECK(memcmp(out,ref,sizeof(out))==0);
    nma_spad_alloc_release(&rt.spad,mark);
    SW_CHECK(phase21_clean(&rt)==0);
    printf("[R4_DIRECT_PASS] weight_lifecycle fault=%u generation_old=%u new=%u\n",test,old,recovered_generation);
    return 0;
}

extern nma_status_t nma_r4_weight_begin(nma_rt_ctx_t *,unsigned,uint32_t);
extern nma_status_t nma_r4_weight_register(const int8_t *,uint32_t,uint32_t);
extern nma_status_t nma_r4_weight_end(nma_rt_ctx_t *);
static int r4_register_layer(const int8_t *q,const int8_t *k,const int8_t *v,const int8_t *o,
                            const int8_t *up,const int8_t *down,uint32_t dm,uint32_t dff)
{
    SW_CHECK_OK(nma_r4_weight_register(q,dm,dm));SW_CHECK_OK(nma_r4_weight_register(k,dm,dm));
    SW_CHECK_OK(nma_r4_weight_register(v,dm,dm));SW_CHECK_OK(nma_r4_weight_register(o,dm,dm));
    SW_CHECK_OK(nma_r4_weight_register(up,dff,dm));SW_CHECK_OK(nma_r4_weight_register(down,dm,dff));
    return 0;
}
int sw_val_run_r4_weight_model(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    unsigned mode=test%3u,model=test/3u;
    nma_rt_ctx_t rt;
    nma_config_t cfg;
    nma_model_report_t report;
    nma_hw_perf_t perf;
    nma_gpt2_cfg_t gc=nma_gpt2_default_cfg();
    nma_vit_cfg_t vc=nma_vit_default_cfg();
    nma_gpt2_weights_t gw;
    nma_vit_weights_t vw;
    int32_t hw[4096],ref[4096],hl[4][1024],rl[4][1024];
    uint32_t rng=seed,initial,valid,ddr,guard;
    uint64_t start,last;
    SW_CHECK(model<2);
    nma_config_default(&cfg);cfg.cmdq_size=65;cfg.cplq_size=65;cfg.event_on_complete=1;
    cfg.cmdq_external=1;cfg.cmdq_base=0x8000u;
    SW_CHECK_OK(nma_init(dev,dev->hal,&cfg));
    nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    SW_CHECK_OK(nma_rt_init(&rt,dev,NMA_POLICY_HW_ONLY));
    SW_CHECK_OK(nma_rt_configure(&rt,NMA_RT_M3,256,64,0x10000,0x60000));
    SW_CHECK_OK(nma_rt_set_gemm_policy(&rt,NMA_GEMM_K256));
    rt.spad.guards=1;rt.spad.limit-=4;
    SW_CHECK_OK(nma_spad_write32(dev,rt.spad.limit,0x519aca7eu));
    initial=rt.spad.cursor;
    nma_bench_perf_reset(dev);
    start=dev->hal->get_time(dev->hal->ctx);last=start;
    if(model==0){
        SW_CHECK(nma_gpt2_weights_init(&gw,&gc,seed)==0);
        uint32_t dm=gc.d_model,dff=gc.d_ff;
        SW_CHECK_OK(nma_r4_weight_begin(&rt,mode,gc.n_layers*(4u*dm*dm+2u*dm*dff)+dm*gc.vocab_size));
        for(unsigned l=0;l<gc.n_layers;l++)
            SW_CHECK(r4_register_layer(gw.layers.wq+l*dm*dm,gw.layers.wk+l*dm*dm,gw.layers.wv+l*dm*dm,gw.layers.wo+l*dm*dm,
                gw.layers.w_up+l*dm*dff,gw.layers.w_down+l*dm*dff,dm,dff)==0);
        SW_CHECK_OK(nma_r4_weight_register(gw.lm_head,gc.vocab_size,dm));
    }else{
        SW_CHECK(nma_vit_weights_init(&vw,&vc,seed)==0);
        uint32_t dm=vc.d_model,dff=vc.d_ff,pd=vc.patch_size*vc.patch_size*vc.in_channels;
        SW_CHECK_OK(nma_r4_weight_begin(&rt,mode,vc.n_layers*(4u*dm*dm+2u*dm*dff)+dm*(pd+vc.num_classes)));
        SW_CHECK_OK(nma_r4_weight_register(vw.patch_proj,dm,pd));
        for(unsigned l=0;l<vc.n_layers;l++)
            SW_CHECK(r4_register_layer(vw.wq+l*dm*dm,vw.wk+l*dm*dm,vw.wv+l*dm*dm,vw.wo+l*dm*dm,
                vw.w_up+l*dm*dff,vw.w_down+l*dm*dff,dm,dff)==0);
        SW_CHECK_OK(nma_r4_weight_register(vw.cls_head,vc.num_classes,dm));
    }
    valid=rt.spad.cursor;ddr=rt.ddr_cursor;
    for(unsigned n=1;n<=(mode?9u:8u);n++){
        if(n==9){
            int8_t *changed=model?vw.wq:gw.layers.wq;
            uint32_t dm=model?vc.d_model:gc.d_model;
            unsigned layers=model?vc.n_layers:gc.n_layers;
            for(unsigned layer=0;layer<layers;layer++)
                changed[layer*dm*dm]=(int8_t)(changed[layer*dm*dm]^0x5a);
        }
        if(model==0){
            uint32_t tokens[16];for(unsigned i=0;i<16;i++)tokens[i]=sw_prng(&rng)%gc.vocab_size;
            nma_model_tiny_gpt2_cpu_ref_layers(&gw,tokens,ref,&rl[0][0]);
            SW_CHECK_OK(nma_model_tiny_gpt2_forward_layers(&rt,&gw,tokens,hw,&report,&hl[0][0]));
            SW_CHECK(memcmp(hw,ref,4096*sizeof(int32_t))==0);
        }else{
            int8_t img[1024];for(unsigned i=0;i<sizeof(img);i++)img[i]=(int8_t)sw_rand_range(&rng,-16,15);
            nma_model_tiny_vit_cpu_ref_layers(&vw,img,ref,&rl[0][0]);
            SW_CHECK_OK(nma_model_tiny_vit_forward_layers(&rt,&vw,img,hw,&report,&hl[0][0]));
            SW_CHECK(memcmp(hw,ref,16*sizeof(int32_t))==0);
        }
        SW_CHECK(memcmp(hl,rl,sizeof(hl))==0);
        SW_CHECK(report.cpu_macs==0&&!rt.stats.cpu_fallback_ops);
        SW_CHECK(rt.spad.cursor==valid&&rt.ddr_cursor==ddr&&!rt.spad.fault);
        uint64_t end=dev->hal->get_time(dev->hal->ctx);
        printf("[R4_WEIGHT_MODEL] model=%u mode=%u request=%u cycles=%llu cumulative=%llu highwater=%u ddr_high=%u elements=%u\n",
            model,mode,n,(unsigned long long)(end-last),(unsigned long long)(end-start),rt.spad.highwater,
            rt.stats.ddr_highwater,model?16u:4096u);
        last=end;
        if(n==8){
            nma_bench_perf_read(dev,&perf);
            printf("[R4_WEIGHT_MODEL_PREFIX] model=%u mode=%u count=8 cycles=%llu dma_in=%u dma_out=%u host_ddr_in=%llu host_ddr_out=%llu\n",
                model,mode,(unsigned long long)(end-start),perf.dma_read_bytes,perf.dma_write_bytes,
                (unsigned long long)rt.stats.ddr_host_bytes_in,(unsigned long long)rt.stats.ddr_host_bytes_out);
        }
    }
    SW_CHECK_OK(nma_r4_weight_end(&rt));
    if(model==0)nma_gpt2_weights_free(&gw);else nma_vit_weights_free(&vw);
    SW_CHECK(rt.spad.cursor==initial&&!rt.spad.fault&&rt.ddr_cursor==0);
    SW_CHECK_OK(nma_spad_read32(dev,rt.spad.limit,&guard));SW_CHECK(guard==0x519aca7eu);
    uint64_t end=dev->hal->get_time(dev->hal->ctx);
    nma_bench_perf_read(dev,&perf);
    printf("[R4_WEIGHT_MODEL_END] model=%u mode=%u total=%llu cleanup=%llu dma_in=%u dma_out=%u host_ddr_in=%llu host_ddr_out=%llu\n",
        model,mode,(unsigned long long)(end-start),(unsigned long long)(end-last),perf.dma_read_bytes,perf.dma_write_bytes,
        (unsigned long long)rt.stats.ddr_host_bytes_in,(unsigned long long)rt.stats.ddr_host_bytes_out);
    printf("[R4_DIRECT_PASS] weight_model model=%u mode=%u requests=8 version_recheck=%u\n",model,mode,mode!=0u);
    return 0;
}

int sw_val_run_r4_chain_fault(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;
    nma_desc_t ds[2];
    uint32_t sa,sy,sq,mark,event,val,old,status;
    int32_t x[1024],gelu[1024];
    int8_t q[1024],ref[1024];
    uint16_t ids[2];
    nma_error_info_t info;
    SW_CHECK(test<=1);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,5,1)==0);
    nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
    nma_dpi_sv_set_test_ctrl(0,0,0);
    mark=rt.spad.cursor;old=dev->generation;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(x),16,&sa));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(x),16,&sy));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(q),16,&sq));
    for(unsigned i=0;i<1024;i++)x[i]=sw_rand_range(&seed,-64000,64000);
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,sa,sizeof(x)));
    SW_CHECK_OK(nma_spad_write32(dev,sq,0xdeadbeefu));
    if(test==0){
        /* Illegal producer must not signal success to a dependent RQ. */
        nma_desc_init_compute(ds,NMA_OP_GELU_Q8_8,0,sa,0,0,sy,1,1,256,NMA_DESC_F_PACK_I8,0,0,0,
            0,0,0,0,0,0,0x8000,0);
        nma_desc_init_compute(ds+1,NMA_OP_REQUANT_I8,0,sy,0,0,sq,1,1,256,0x90,2,0,0,
            0,0,0,0,0,0x8000,0,0x8000);
        SW_CHECK_OK(nma_submit_batch(dev,ds,2,ids));
        nma_dpi_sv_wait_cycles(300);
        SW_CHECK_OK(nma_get_error(dev,&info));
        SW_CHECK(info.error_code==NMA_HW_ERR_DESC);
        SW_CHECK_OK(nma_reg_read(dev,NMA_REG_EVENT_STATUS,&event));
        SW_CHECK(!(event&0x8000u));
        SW_CHECK_OK(nma_spad_read32(dev,sq,&val));
        SW_CHECK(val==0xdeadbeefu);
        printf("[R4_CHAIN_FAULT] producer_error=%u blocked_consumer=1 event=%u\n",info.error_code,event);
    }else{
        SW_CHECK(dev->caps.cap2&NMA_CAP2_EXPERIMENT_GELU_RQ);
        nma_desc_init_compute(ds,NMA_OP_EXPERIMENT_GELU_RQ,0,sa,0,0,sq,1,1,1024,0x90,2,0,0,
            0,0,0,0,0,0,0x8000,0);
        SW_CHECK_OK(nma_submit(dev,ds,ids));
        nma_dpi_sv_wait_cycles(100);
        SW_CHECK_OK(nma_reg_read(dev,NMA_REG_STATUS,&status));
        SW_CHECK(status&NMA_STATUS_BUSY);
        printf("[R4_CHAIN_ABORT] busy=%u task=%u\n",status,ids[0]);
    }
    SW_CHECK_OK(nma_recover(dev,50000));
    SW_CHECK(dev->generation!=old);
    SW_CHECK_OK(nma_reg_read(dev,NMA_REG_EVENT_STATUS,&event));
    SW_CHECK(!(event&0x8000u));
    SW_CHECK(nma_spad_alloc_bytes(&rt.spad,16,16,&val)==NMA_ERR_STATE);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,5,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    mark=rt.spad.cursor;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(x),16,&sa));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(q),16,&sq));
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,sa,sizeof(x)));
    nma_desc_init_compute(ds,NMA_OP_EXPERIMENT_GELU_RQ,0,sa,0,0,sq,1,1,1024,0x90,2,0,0,
        0,0,0,0,0,0,0,0);
    SW_CHECK_OK(nma_rt_submit_wait(&rt,ds,1));
    SW_CHECK_OK(nma_rt_read_from_spad(&rt,sq,q,sizeof(q)));
    nma_golden_gelu_q8_8(x,gelu,1024);nma_golden_requant_i8(gelu,ref,1024,2,1);
    SW_CHECK(!memcmp(q,ref,sizeof(q)));
    nma_spad_alloc_release(&rt.spad,mark);
    SW_CHECK(phase21_clean(&rt)==0);
    printf("[R4_DIRECT_PASS] chain_fault test=%u old=%u new=%u\n",test,old,dev->generation);
    return 0;
}

int sw_val_run_r4_cpl_full(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_config_t cfg;
    nma_rt_ctx_t rt;
    nma_desc_t d;
    nma_completion_t cpl;
    uint16_t tid;
    uint32_t sa,sq,qs,old,mark;
    int32_t x[256],g[256];int8_t q[256],ref[256];
    (void)test;
    nma_config_default(&cfg);cfg.cmdq_size=5;cfg.cplq_size=2;cfg.event_on_complete=1;
    SW_CHECK_OK(nma_init(dev,dev->hal,&cfg));
    SW_CHECK_OK(nma_rt_init(&rt,dev,NMA_POLICY_HW_ONLY));
    SW_CHECK_OK(nma_rt_configure(&rt,NMA_RT_M3,256,4,0x10000,0x60000));
    SW_CHECK(dev->caps.cap2&NMA_CAP2_EXPERIMENT_GELU_RQ);
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(x),16,&sa));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(q),16,&sq));
    for(unsigned i=0;i<256;i++)x[i]=sw_rand_range(&seed,-4096,4096);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,sa,sizeof(x)));
    nma_desc_init_compute(&d,NMA_OP_EXPERIMENT_GELU_RQ,0,sa,0,0,sq,1,1,256,0x90,2,0,0,
        0,0,0,0,0,0,0,0);
    SW_CHECK_OK(nma_submit(dev,&d,&tid));SW_CHECK_OK(nma_wait(dev,tid,&cpl,50000));
    /* One available entry, deliberately do not consume. */
    SW_CHECK_OK(nma_submit(dev,&d,&tid));
    nma_dpi_sv_wait_cycles(600);
    SW_CHECK_OK(nma_reg_read(dev,NMA_REG_QUEUE_STATUS,&qs));
    SW_CHECK(qs&NMA_QUEUE_STATUS_CPL_FULL);
    nma_dpi_sv_set_test_ctrl(0,0,0);
    SW_CHECK_OK(nma_submit(dev,&d,&tid));
    nma_dpi_sv_wait_cycles(600);
    SW_CHECK_OK(nma_reg_read(dev,NMA_REG_QUEUE_STATUS,&qs));
    SW_CHECK(qs&NMA_QUEUE_STATUS_CPL_FULL);
    nma_error_info_t info;SW_CHECK_OK(nma_get_error(dev,&info));
    printf("[R4_CPL_FULL] actual=1 error=%u queue_status=%u\n",info.error_code,qs);
    old=dev->generation;
    SW_CHECK_OK(nma_recover(dev,50000));SW_CHECK(dev->generation!=old);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,5,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    mark=rt.spad.cursor;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(x),16,&sa));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(q),16,&sq));
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,sa,sizeof(x)));
    nma_desc_init_compute(&d,NMA_OP_EXPERIMENT_GELU_RQ,0,sa,0,0,sq,1,1,256,0x90,2,0,0,
        0,0,0,0,0,0,0,0);
    SW_CHECK_OK(nma_rt_submit_wait(&rt,&d,1));
    SW_CHECK_OK(nma_rt_read_from_spad(&rt,sq,q,sizeof(q)));
    nma_golden_gelu_q8_8(x,g,256);nma_golden_requant_i8(g,ref,256,2,1);
    SW_CHECK(!memcmp(q,ref,sizeof(q)));
    nma_spad_alloc_release(&rt.spad,mark);
    SW_CHECK(phase21_clean(&rt)==0);
    printf("[R4_DIRECT_PASS] cpl_full recovered=1\n");
    return 0;
}

static int r4_cache_check(nma_rt_ctx_t *rt,int8_t *a,int8_t *b)
{
    int32_t hw[256],ref[256];
    nma_golden_gemm_i8(a,b,NULL,ref,16,16,64,0,0,0,NULL);
    SW_CHECK_OK(nma_op_int8_gemm(rt,a,b,NULL,hw,16,16,64,0,0,0));
    SW_CHECK(memcmp(hw,ref,sizeof(hw))==0);
    return 0;
}
int sw_val_run_r4_cache_life(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;int8_t a[1024],b[1024],other[1024];uint32_t mark,old;
    SW_CHECK(test<=1);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,65,1)==0);
    nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    for(unsigned i=0;i<1024;i++){
        a[i]=(int8_t)sw_rand_range(&seed,-16,15);b[i]=(int8_t)sw_rand_range(&seed,-16,15);
        other[i]=(int8_t)sw_rand_range(&seed,-16,15);
    }
    mark=rt.spad.cursor;
    SW_CHECK(nma_r4_weight_begin(&rt,2,rt.spad.limit-rt.spad.base)==NMA_ERR_RANGE);
    SW_CHECK(rt.spad.cursor==mark);
    SW_CHECK(r4_cache_check(&rt,a,b)==0);
    SW_CHECK_OK(nma_r4_weight_begin(&rt,2,1024));
    SW_CHECK_OK(nma_r4_weight_register(b,16,64));
    SW_CHECK(r4_cache_check(&rt,a,b)==0);
    a[0]^=7;SW_CHECK(r4_cache_check(&rt,a,b)==0);
    b[0]^=15;SW_CHECK(r4_cache_check(&rt,a,b)==0);
    SW_CHECK_OK(nma_r4_weight_end(&rt));SW_CHECK(rt.spad.cursor==mark);
    /* Another model's weight object may lease exactly the same arena address. */
    SW_CHECK_OK(nma_r4_weight_begin(&rt,2,1024));
    SW_CHECK_OK(nma_r4_weight_register(other,16,64));
    SW_CHECK(r4_cache_check(&rt,a,other)==0);
    SW_CHECK_OK(nma_r4_weight_end(&rt));SW_CHECK(phase21_clean(&rt)==0);
    old=dev->generation;
    SW_CHECK_OK(nma_r4_weight_begin(&rt,test?1u:2u,1024));
    SW_CHECK_OK(nma_r4_weight_register(b,16,64));
    if(test){
        int32_t hw[256];
        nma_dpi_sv_set_test_ctrl(0,1,0);
        nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,0x4000,-1,-1,2,0);
        SW_CHECK(nma_op_int8_gemm(&rt,a,b,NULL,hw,16,16,64,0,0,0)==NMA_ERR_DMA_ERROR);
        SW_CHECK(rt.spad.fault&&dev->recovery_required);
        nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
        SW_CHECK(nma_r4_weight_end(&rt)==NMA_ERR_STATE);
        SW_CHECK_OK(nma_recover(dev,50000));
    }else{
        SW_CHECK(r4_cache_check(&rt,a,b)==0);
        SW_CHECK_OK(nma_reset(dev,1));
        SW_CHECK(nma_r4_weight_end(&rt)==NMA_ERR_STATE);
    }
    SW_CHECK(dev->generation!=old);
    uint32_t recovered_generation=dev->generation;
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,65,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    SW_CHECK_OK(nma_r4_weight_begin(&rt,2,1024));
    SW_CHECK_OK(nma_r4_weight_register(other,16,64));
    SW_CHECK(r4_cache_check(&rt,a,other)==0);
    SW_CHECK_OK(nma_r4_weight_end(&rt));
    SW_CHECK(phase21_clean(&rt)==0);
    printf("[R4_DIRECT_PASS] cache_life test=%u switch=1 capacity_fallback=1 version=1 old=%u new=%u\n",test,old,recovered_generation);
    return 0;
}

/* Three independent comparisons: host Golden, old tiled runtime and wide
 * descriptor, then direct 0x34 and row LN from the actual row-major bytes. */
int sw_val_run_r5_wide(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;
    unsigned mutation=test/8u;
    test%=8u;
    uint32_t k=test&1u?256:64, pattern=test/2u;
    int8_t a[16*256],b[256*64],q[1024],qr[1024];
    int32_t c[1024],old[1024],ref[1024],x[1024],r[1024],rr[1024],ln[1024],lr[1024],g[64],bias[64];
    uint32_t sc,sx,sy,mark;
    SW_CHECK(mutation<=2);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,5,1)==0);
    nma_dpi_sv_cfg_axi_slave(2,3,3,2,1,1,-1,-1,-1,0,0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    for(uint32_t i=0;i<16*k;i++){
        if(pattern==0)a[i]=(int8_t)((i/k+1)*(int)(i%k%3)-14);
        else if(pattern==1)a[i]=(i%k==k-1)?(int8_t)(i/k+1):0;
        else if(pattern==2)a[i]=(i&1)?-128:127;
        else a[i]=(int8_t)sw_rand_range(&seed,-128,127);
    }
    for(uint32_t i=0;i<k*64;i++){
        if(pattern<2)b[i]=(int8_t)((int)(i%64)-32);
        else if(pattern==2)b[i]=(i/64&1)?127:-128;
        else b[i]=(int8_t)sw_rand_range(&seed,-128,127);
    }
    for(unsigned i=0;i<1024;i++)x[i]=sw_rand_range(&seed,-100000,100000);
    for(unsigned i=0;i<64;i++){g[i]=32768+i;bias[i]=(int32_t)i-32;}
    nma_golden_gemm_i8(a,b,NULL,ref,16,64,k,0,NMA_ACT_NONE,0,NULL);
    SW_CHECK_OK(nma_op_int8_gemm(&rt,a,b,NULL,old,16,64,k,0,NMA_ACT_NONE,0));
    SW_CHECK(!memcmp(old,ref,sizeof(ref)));
    mark=rt.spad.cursor;
    /* Padding deliberately starts output close to a 4 KiB boundary. */
    uint32_t pad;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,3072,16,&pad));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,4096,16,&sc));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,4096,16,&sx));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,4096,16,&sy));
    if(mutation==1){
        /* Legal, intentionally incorrect input column. Original reference
         * and old tiled result remain unchanged; real compare must reject. */
        for(uint32_t i=0;i<k;i++){int8_t t=b[i*64+15];b[i*64+15]=b[i*64+16];b[i*64+16]=t;}
        printf("[R5_NEGATIVE_ARM] wrong_column=15_16\n");
    }
    SW_CHECK_OK(nma_r5_wide(&rt,a,b,k,sc));
    SW_CHECK_OK(nma_rt_read_from_spad(&rt,sc,c,sizeof(c)));
    for(unsigned i=0;i<1024;i++){
        if(c[i]!=ref[i])printf("[R5_WIDE_MISMATCH] index=%u got=%d ref=%d\n",i,c[i],ref[i]);
        SW_CHECK(c[i]==ref[i]);
    }
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,sx,sizeof(x)));
    if(mutation==2)printf("[R5_NEGATIVE_ARM] wrong_shift=4 expected=3\n");
    SW_CHECK_OK(nma_r5_residual_spad(&rt,sx,sc,sy,mutation==2?4:3));
    SW_CHECK_OK(nma_rt_read_from_spad(&rt,sy,r,sizeof(r)));
    nma_golden_residual_i32(x,ref,rr,1024,3);
    SW_CHECK(!memcmp(r,rr,sizeof(r)));
    nma_r5_state_t rs={.mode=4,.valid=1,.generation=dev->generation,.x={sy,0}};
    SW_CHECK_OK(nma_r5_ln(&rt,&rs,r,g,bias,ln,NULL,16,64,1));
    for(unsigned i=0;i<16;i++)nma_golden_layernorm_q15(rr+i*64,g,bias,lr+i*64,64,1);
    SW_CHECK(!memcmp(ln,lr,sizeof(ln)));
    /* Exercise R5 resident LN again, with R4 quantization when the queue permits. */
    if(dev->cfg.cmdq_size>17){
        SW_CHECK_OK(nma_r5_ln(&rt,&rs,r,g,bias,ln,q,16,64,1));
        nma_golden_requant_i8(lr,qr,1024,1,1);
        SW_CHECK(!memcmp(q,qr,sizeof(q)));
    }
    nma_spad_alloc_release(&rt.spad,mark);
    SW_CHECK(phase21_clean(&rt)==0);
    printf("[R4_DIRECT_PASS] R5_WIDE k=%u pattern=%u matrix=1024 residual=1024 ln=1024\n",k,pattern);
    return 0;
}

int sw_val_run_r5_weight_model(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    unsigned observe=test>=18u;
    unsigned version=test>=12u&&!observe;
    unsigned count=(version||observe)?2u:(test>=6u?1u:8u);
    test%=6u;
    unsigned mode=test%3u,model=test/3u;
    nma_rt_ctx_t rt;
    nma_config_t cfg;
    nma_model_report_t report;
    nma_hw_perf_t perf;
    nma_gpt2_cfg_t gc=nma_gpt2_default_cfg();
    nma_vit_cfg_t vc=nma_vit_default_cfg();
    nma_gpt2_weights_t gw;
    nma_vit_weights_t vw;
    int32_t hw[4096],ref[4096],hl[4][1024],rl[4][1024];
    uint32_t rng=seed,initial,valid,ddr,guard;
    uint64_t start,last;
    SW_CHECK(model<2);
    nma_config_default(&cfg);cfg.cmdq_size=65;cfg.cplq_size=65;cfg.event_on_complete=1;
    cfg.cmdq_external=1;cfg.cmdq_base=0x8000u;
    SW_CHECK_OK(nma_init(dev,dev->hal,&cfg));
    nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    SW_CHECK_OK(nma_rt_init(&rt,dev,NMA_POLICY_HW_ONLY));
    SW_CHECK_OK(nma_rt_configure(&rt,NMA_RT_M3,256,64,0x10000,0x60000));
    SW_CHECK_OK(nma_rt_set_gemm_policy(&rt,NMA_GEMM_K256));
    rt.spad.guards=1;rt.spad.limit-=4;
    SW_CHECK_OK(nma_spad_write32(dev,rt.spad.limit,0x519aca7eu));
    initial=rt.spad.cursor;
    nma_bench_perf_reset(dev);
    start=dev->hal->get_time(dev->hal->ctx);last=start;
    if(model==0){
        SW_CHECK(nma_gpt2_weights_init(&gw,&gc,seed)==0);
        uint32_t dm=gc.d_model,dff=gc.d_ff;
        SW_CHECK_OK(nma_r4_weight_begin(&rt,mode,gc.n_layers*(4u*dm*dm+2u*dm*dff)+dm*gc.vocab_size));
        for(unsigned l=0;l<gc.n_layers;l++)
            SW_CHECK(r4_register_layer(gw.layers.wq+l*dm*dm,gw.layers.wk+l*dm*dm,gw.layers.wv+l*dm*dm,gw.layers.wo+l*dm*dm,
                gw.layers.w_up+l*dm*dff,gw.layers.w_down+l*dm*dff,dm,dff)==0);
        SW_CHECK_OK(nma_r4_weight_register(gw.lm_head,gc.vocab_size,dm));
    }else{
        SW_CHECK(nma_vit_weights_init(&vw,&vc,seed)==0);
        uint32_t dm=vc.d_model,dff=vc.d_ff,pd=vc.patch_size*vc.patch_size*vc.in_channels;
        SW_CHECK_OK(nma_r4_weight_begin(&rt,mode,vc.n_layers*(4u*dm*dm+2u*dm*dff)+dm*(pd+vc.num_classes)));
        SW_CHECK_OK(nma_r4_weight_register(vw.patch_proj,dm,pd));
        for(unsigned l=0;l<vc.n_layers;l++)
            SW_CHECK(r4_register_layer(vw.wq+l*dm*dm,vw.wk+l*dm*dm,vw.wv+l*dm*dm,vw.wo+l*dm*dm,
                vw.w_up+l*dm*dff,vw.w_down+l*dm*dff,dm,dff)==0);
        SW_CHECK_OK(nma_r4_weight_register(vw.cls_head,vc.num_classes,dm));
    }
    valid=rt.spad.cursor;ddr=rt.ddr_cursor;
    for(unsigned n=1;n<=count;n++){
        if(version&&mode&&n==2){
            int8_t *changed=model?vw.wq:gw.layers.wq;
            uint32_t dm=model?vc.d_model:gc.d_model;
            unsigned layers=model?vc.n_layers:gc.n_layers;
            for(unsigned layer=0;layer<layers;layer++)
                changed[layer*dm*dm]=(int8_t)(changed[layer*dm*dm]^0x5a);
        }
        if(model==0){
            uint32_t tokens[16];for(unsigned i=0;i<16;i++)tokens[i]=sw_prng(&rng)%gc.vocab_size;
            nma_model_tiny_gpt2_cpu_ref_layers(&gw,tokens,ref,&rl[0][0]);
            if(observe)nma_dpi_sv_obs_start();
            SW_CHECK_OK(nma_model_tiny_gpt2_forward_layers(&rt,&gw,tokens,hw,&report,&hl[0][0]));
            if(observe){uint64_t ov,mov;nma_dpi_sv_obs_stop(&ov,&mov);}
            SW_CHECK(memcmp(hw,ref,4096*sizeof(int32_t))==0);
        }else{
            int8_t img[1024];for(unsigned i=0;i<sizeof(img);i++)img[i]=(int8_t)sw_rand_range(&rng,-16,15);
            nma_model_tiny_vit_cpu_ref_layers(&vw,img,ref,&rl[0][0]);
            if(observe)nma_dpi_sv_obs_start();
            SW_CHECK_OK(nma_model_tiny_vit_forward_layers(&rt,&vw,img,hw,&report,&hl[0][0]));
            if(observe){uint64_t ov,mov;nma_dpi_sv_obs_stop(&ov,&mov);}
            SW_CHECK(memcmp(hw,ref,16*sizeof(int32_t))==0);
        }
        SW_CHECK(memcmp(hl,rl,sizeof(hl))==0);
        if(observe)for(unsigned l=0;l<4;l++)
            printf("[R5_WARM_LAYER] request=%u layer=%u cycles=%llu validation=%llu ddr_host_ticks=%llu highwater=%u\n",
                 n,l+1,(unsigned long long)rt.layer_ticks[l],(unsigned long long)rt.layer_validation_ticks[l],
                 (unsigned long long)rt.layer_ddr_ticks[l],rt.layer_spad_highwater[l]);
        SW_CHECK(report.cpu_macs==0&&!rt.stats.cpu_fallback_ops);
        SW_CHECK(rt.spad.cursor==valid&&rt.ddr_cursor==ddr&&!rt.spad.fault);
        uint64_t end=dev->hal->get_time(dev->hal->ctx);
        printf("[R4_WEIGHT_MODEL] model=%u mode=%u request=%u cycles=%llu cumulative=%llu highwater=%u ddr_high=%u elements=%u\n",
            model,mode,n,(unsigned long long)(end-last),(unsigned long long)(end-start),rt.spad.highwater,
            rt.stats.ddr_highwater,model?16u:4096u);
        last=end;
        if(n==count){
            nma_bench_perf_read(dev,&perf);
            printf("[R4_WEIGHT_MODEL_PREFIX] model=%u mode=%u count=%u cycles=%llu dma_in=%u dma_out=%u host_ddr_in=%llu host_ddr_out=%llu\n",
                model,mode,count,(unsigned long long)(end-start),perf.dma_read_bytes,perf.dma_write_bytes,
                (unsigned long long)rt.stats.ddr_host_bytes_in,(unsigned long long)rt.stats.ddr_host_bytes_out);
        }
    }
    SW_CHECK_OK(nma_r4_weight_end(&rt));
    if(model==0)nma_gpt2_weights_free(&gw);else nma_vit_weights_free(&vw);
    SW_CHECK(rt.spad.cursor==initial&&!rt.spad.fault&&rt.ddr_cursor==0);
    SW_CHECK_OK(nma_spad_read32(dev,rt.spad.limit,&guard));SW_CHECK(guard==0x519aca7eu);
    uint64_t end=dev->hal->get_time(dev->hal->ctx);
    nma_bench_perf_read(dev,&perf);
    printf("[R4_WEIGHT_MODEL_END] model=%u mode=%u total=%llu cleanup=%llu dma_in=%u dma_out=%u host_ddr_in=%llu host_ddr_out=%llu\n",
        model,mode,(unsigned long long)(end-start),(unsigned long long)(end-last),perf.dma_read_bytes,perf.dma_write_bytes,
        (unsigned long long)rt.stats.ddr_host_bytes_in,(unsigned long long)rt.stats.ddr_host_bytes_out);
    printf("[R4_DIRECT_PASS] weight_model model=%u mode=%u requests=%u version_recheck=%u\n",model,mode,count,version&&mode!=0u);
    return 0;
}

extern void nma_dpi_sv_r5_wait_phase(uint32_t kind,uint32_t *hit);
static unsigned r5_fault_doorbells;
static void r5_fault_write(void *ctx,uint32_t offset,uint32_t val)
{
    if(offset==NMA_REG_DOORBELL&&++r5_fault_doorbells==2)
        phase21_fault_rt->timeout_ticks=1;
    phase21_saved_write(ctx,offset,val);
}
/* The SV hook observes only accepted work. Abort/reset is issued through the
 * same driver interface as production; old generation is then rejected. */
int sw_val_run_r5_fault(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;
    nma_r5_state_t rs={0};
    uint32_t p0,p1,p2,hit=0,old,v;
    int32_t x[1024],y[1024],g[64],bias[64];
    int8_t a[16*256],b[256*64],q[1024];
    uint32_t ap[16*256/4],bp[256*64/4];
    nma_desc_t d;
    uint16_t tid;
    nma_status_t st;
    SW_CHECK(test<6);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,65,1)==0);
    nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
    nma_dpi_sv_set_test_ctrl(0,0,0);
    old=dev->generation;
    for(unsigned i=0;i<1024;i++)x[i]=sw_rand_range(&seed,-32768,32767);
    for(unsigned i=0;i<64;i++){g[i]=32768;bias[i]=0;}
    for(unsigned i=0;i<sizeof(a);i++)a[i]=(int8_t)sw_rand_range(&seed,-128,127);
    for(unsigned i=0;i<sizeof(b);i++)b[i]=(int8_t)sw_rand_range(&seed,-128,127);
    if(test<3){
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,4096,16,&p0));
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,16384,16,&p1));
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,4096,16,&p2));
        if(test==0){
            nma_layout_pack_matrix_a(a,16,256,ap);nma_layout_pack_matrix_b(b,256,64,bp);
            SW_CHECK_OK(nma_rt_stage_to_spad(&rt,ap,p0,sizeof(ap)));
            SW_CHECK_OK(nma_rt_stage_to_spad(&rt,bp,p1,sizeof(bp)));
            nma_desc_init_compute(&d,NMA_OP_TENSOR_GEMM,0,p0,p1,0,p2,16,64,64,0,0,0,0,0,0,0,0,0,0,0,0);
        }else if(test==1){
            SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,p0,sizeof(x)));
            SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,p1,sizeof(x)));
            nma_desc_init_compute(&d,NMA_OP_RESIDUAL_I32,0,p0,p1,0,p2,1,1,1024,0,3,0,0,0,0,0,0,0,0,0,0);
        }else{
            SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,p0,sizeof(x)));
            SW_CHECK_OK(nma_rt_stage_to_spad(&rt,g,p1,sizeof(g)));
            SW_CHECK_OK(nma_rt_stage_to_spad(&rt,bias,p1+256,sizeof(bias)));
            nma_desc_init_compute(&d,NMA_OP_LAYERNORM_Q15,0,p0,p1,p1+256,p2,1,1,64,NMA_DESC_F_BIAS,0,0,1,0,0,0,0,0,0,0,0);
        }
        SW_CHECK_OK(nma_submit(dev,&d,&tid));
        nma_dpi_sv_r5_wait_phase(test,&hit);
        SW_CHECK(hit==1);
    }else{
        nma_r5_select(6);
        SW_CHECK_OK(nma_r5_begin(&rt,&rs,x,16,64,256,64));
        SW_CHECK(rs.mode==6&&rs.valid&&rs.active==0);
        if(test==3){
            nma_hal_t fault_hal=*dev->hal;
            const nma_hal_t *orig=dev->hal;
            phase21_fault_rt=&rt;phase21_saved_write=fault_hal.write32;
            r5_fault_doorbells=0;fault_hal.write32=r5_fault_write;dev->hal=&fault_hal;
            st=nma_r5_projection(&rt,&rs,a,b,y,x,16,64,256,3,0);
            dev->hal=orig;
            SW_CHECK(st!=NMA_OK&&r5_fault_doorbells>=2&&rs.active==0&&!rs.valid);
            SW_CHECK(rt.spad.fault&&dev->recovery_required);
        }else{
            SW_CHECK_OK(nma_r5_projection(&rt,&rs,a,b,y,x,16,64,256,3,0));
            SW_CHECK(rs.active==1&&rs.valid);
        }
    }
    if(test==5)SW_CHECK_OK(nma_reset(dev,1));
    else SW_CHECK_OK(nma_recover(dev,50000));
    SW_CHECK(dev->generation!=old);
    SW_CHECK(nma_spad_alloc_bytes(&rt.spad,16,16,&v)==NMA_ERR_STATE);
    if(test>=4)SW_CHECK(nma_r5_ln(&rt,&rs,x,g,bias,y,q,16,64,1)==NMA_ERR_STATE);
    printf("[R5_FAULT_RECOVERY] test=%u phase_hit=%u old_generation=%u new_generation=%u active=%u valid=%u\n",
           test,hit,old,dev->generation,rs.active,rs.valid);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    nma_r5_select(6);
    SW_CHECK(sw_val_run_phase10(dev,seed,506)==0);
    printf("[R4_DIRECT_PASS] R5_FAULT test=%u recovered_full_model=1\n",test);
    return 0;
}

static uint32_t r6_alloc_chain_end(uint32_t cursor, const uint32_t *sizes, uint32_t count, uint32_t guard)
{
    uint64_t cur = cursor;
    for (uint32_t i = 0; i < count; ++i) {
        uint64_t aligned = (cur + guard + 15u) & ~UINT64_C(15);
        cur = aligned + (((uint64_t)sizes[i] + 3u) & ~UINT64_C(3)) + guard;
    }
    return (uint32_t)cur;
}

static int r6_exec_vdot_sanity(nma_rt_ctx_t *rt)
{
    uint32_t mark = rt->spad.cursor;
    uint32_t a = 0u, b = 0u, c = 0u, val = 0u;
    nma_desc_t d;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt->spad, 4u, 16u, &a));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt->spad, 4u, 16u, &b));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt->spad, 4u, 16u, &c));
    SW_CHECK_OK(nma_spad_write32(rt->dev, a, 0x04030201u));
    SW_CHECK_OK(nma_spad_write32(rt->dev, b, 0x08070605u));
    nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, a, b, 0u, c,
                          1u, 1u, 1u, 0u, 0u, NMA_ACT_NONE, 0u,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    SW_CHECK_OK(nma_rt_submit_wait(rt, &d, 1u));
    SW_CHECK_OK(nma_spad_read32(rt->dev, c, &val));
    SW_CHECK(val == 70u);
    nma_spad_alloc_release(&rt->spad, mark);
    return 0;
}

/* Verify exact capacity boundary vs minus-one-alignment-unit (16 B) fallback
 * for both full R5_X (effective 6 -> 4) and transient_L (effective 4 -> 0). */
int sw_val_run_r6_budget_boundary(nma_dev_t *dev, uint32_t seed, uint32_t test)
{
    (void)seed;
    nma_rt_ctx_t rt;
    nma_r5_state_t rs;
    int32_t x[1024];
    uint32_t is_vit = test & 1u;
    uint32_t is_transient = (test >> 1) & 1u;
    uint32_t minus_one_unit = (test >> 2) & 1u;
    uint32_t ff = is_vit ? 256u : 256u;
    uint32_t head = is_vit ? 16u : 64u;
    uint32_t maxn = ff > head ? ff : head;
    uint32_t maxk = ff > 64u ? ff : 64u;
    uint32_t scratch = 16u * maxk + maxn * maxk + 64u * maxn + 4096u;
    uint32_t sizes[5] = {4096u, 4096u, 4096u, 4096u, scratch};
    SW_CHECK(test < 8u);
    for (unsigned i = 0; i < 1024u; ++i) x[i] = (int32_t)(i * 3u) - 512;
    SW_CHECK(phase21_init(dev, &rt, NMA_RT_M3, NMA_GEMM_K256, 65u, 1) == 0);
    nma_dpi_sv_cfg_axi_slave(0, 0, 1, 0, 0, 0, -1, -1, -1, 0, 0);
    nma_dpi_sv_set_test_ctrl(0, 0, 1);
    uint32_t need_full = r6_alloc_chain_end(rt.spad.cursor, sizes, 5u, 4u);
    uint32_t need_trans = r6_alloc_chain_end(rt.spad.cursor, sizes, 3u, 4u);
    uint32_t target = is_transient ? need_trans : need_full;
    uint32_t budget = minus_one_unit ? (target - 16u) : target;
    SW_CHECK(budget + 4u <= dev->caps.spad_bytes);
    rt.spad.limit = budget;
    SW_CHECK_OK(nma_spad_write32(dev, rt.spad.limit, 0x519aca7eu));
    nma_v22_rc_select(1u, 1);
    SW_CHECK_OK(nma_r5_begin(&rt, &rs, x, 16u, 64u, ff, head));
    unsigned expected_mode = is_transient ? (minus_one_unit ? 0u : 4u) : (minus_one_unit ? 4u : 6u);
    unsigned expected_trans = expected_mode == 4u ? 1u : 0u;
    SW_CHECK(rs.mode == expected_mode && rs.transient == expected_trans);
    printf("[R6_BUDGET_BOUNDARY] test=%u model=%u kind=%s delta=%d budget=%u free=%u need_full=%u need_trans=%u effective=%u transient=%u highwater=%u\n",
           test, is_vit, is_transient ? "transient_L" : "full_X", minus_one_unit ? -16 : 0,
           budget, budget - rt.spad.base, need_full - rt.spad.base, need_trans - rt.spad.base,
           rs.mode, rs.transient, rt.spad.highwater);
    SW_CHECK_OK(nma_r5_end(&rt, &rs, NMA_OK));
    SW_CHECK(phase21_clean(&rt) == 0);
    SW_CHECK(r6_exec_vdot_sanity(&rt) == 0);
    SW_CHECK(phase21_clean(&rt) == 0);
    printf("[R4_DIRECT_PASS] r6_budget_boundary test=%u effective=%u\n", test, expected_mode);
    return 0;
}

/* Isolated negative tests proving resident X lifetime checks reject stale
 * generations (test=0) and uncontained/corrupted SPAD addresses (test=1). */
int sw_val_run_r6_neg_stale_x(nma_dev_t *dev, uint32_t seed, uint32_t test)
{
    (void)seed;
    nma_rt_ctx_t rt;
    nma_r5_state_t rs;
    int32_t x[1024], y[1024], g[64], b[64];
    int8_t q[1024];
    SW_CHECK(test < 2u);
    for (unsigned i = 0; i < 1024u; ++i) x[i] = (int32_t)i - 512;
    for (unsigned i = 0; i < 64u; ++i) { g[i] = 32768; b[i] = 0; }
    SW_CHECK(phase21_init(dev, &rt, NMA_RT_M3, NMA_GEMM_K256, 65u, 1) == 0);
    nma_dpi_sv_cfg_axi_slave(0, 0, 1, 0, 0, 0, -1, -1, -1, 0, 0);
    nma_dpi_sv_set_test_ctrl(0, 0, 1);
    nma_v22_rc_select(1u, 1);
    SW_CHECK_OK(nma_r5_begin(&rt, &rs, x, 16u, 64u, 256u, 64u));
    SW_CHECK(rs.mode == 6u && rs.valid == 1u);
    if (test == 0u) {
        nma_r5_state_t stale = rs;
        SW_CHECK_OK(nma_r5_end(&rt, &rs, NMA_OK));
        dev->generation++;
        rt.spad.generation = dev->generation;
        printf("[R6_NEGATIVE_ARM] stale_x_generation old=%u new=%u\n", stale.generation, dev->generation);
        nma_status_t st = nma_r5_ln(&rt, &stale, x, g, b, y, q, 16u, 64u, 1);
        SW_CHECK(st == NMA_ERR_STATE);
        printf("[R6_NEG_REJECTED] test=0 status=%s\n", nma_status_str(st));
        SW_CHECK_OK(nma_reset(dev, 1));
        SW_CHECK(phase21_init(dev, &rt, NMA_RT_M3, NMA_GEMM_K256, 65u, 1) == 0);
        nma_dpi_sv_set_test_ctrl(0, 0, 1);
        SW_CHECK(r6_exec_vdot_sanity(&rt) == 0);
        SW_CHECK(phase21_clean(&rt) == 0);
    } else {
        rs.x[rs.active] += 4096u;
        printf("[R6_NEGATIVE_ARM] stale_x_uncontained addr=%u\n", rs.x[rs.active]);
        nma_status_t st = nma_r5_ln(&rt, &rs, x, g, b, y, q, 16u, 64u, 1);
        SW_CHECK(st == NMA_ERR_STATE);
        printf("[R6_NEG_REJECTED] test=1 status=%s\n", nma_status_str(st));
        rs.x[rs.active] -= 4096u;
        SW_CHECK_OK(nma_r5_end(&rt, &rs, NMA_OK));
        SW_CHECK(r6_exec_vdot_sanity(&rt) == 0);
        SW_CHECK(phase21_clean(&rt) == 0);
    }
    return 0;
}
