#include "nma_benchmark.h"
#include "nma_operators.h"
#include "nma_regs.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint32_t reg_rd(nma_dev_t *dev, uint32_t off)
{
    uint32_t v = 0u;
    (void)nma_reg_read(dev, off, &v);
    return v;
}

void nma_bench_perf_reset(nma_dev_t *dev)
{
    if (!dev)
        return;
    (void)nma_reg_write(dev, NMA_REG_PERF_CTRL, 1u);
}

void nma_bench_perf_read(nma_dev_t *dev, nma_hw_perf_t *out)
{
    if (!dev || !out)
        return;
    memset(out, 0, sizeof(*out));
    out->cycles              = reg_rd(dev, NMA_REG_CYCLES);
    out->perf_total          = reg_rd(dev, NMA_REG_PERF_TOTAL);
    out->perf_dma            = reg_rd(dev, NMA_REG_PERF_DMA);
    out->perf_compute        = reg_rd(dev, NMA_REG_PERF_COMPUTE);
    out->perf_overlap        = reg_rd(dev, NMA_REG_PERF_OVERLAP);
    out->perf_stall          = reg_rd(dev, NMA_REG_PERF_STALL);
    out->matrix_cycles       = reg_rd(dev, NMA_REG_PERF_MATRIX_CYCLES);
    out->matrix_mac_cycles   = reg_rd(dev, NMA_REG_PERF_MATRIX_MAC_CYCLES);
    out->matrix_banked_stall = reg_rd(dev, NMA_REG_PERF_MATRIX_BANKED_STALL);
    out->dma_read_bytes      = reg_rd(dev, NMA_REG_PERF_DMA_READ_BYTES);
    out->dma_write_bytes     = reg_rd(dev, NMA_REG_PERF_DMA_WRITE_BYTES);
    out->dma_ar_count        = reg_rd(dev, NMA_REG_PERF_DMA_AR_COUNT);
    out->dma_aw_count        = reg_rd(dev, NMA_REG_PERF_DMA_AW_COUNT);
    out->dma_r_stall         = reg_rd(dev, NMA_REG_PERF_DMA_R_STALL);
}

static double ticks_to_sec(uint64_t ticks, uint64_t timer_hz)
{
    return (timer_hz > 0ULL && ticks > 0ULL) ? ((double)ticks / (double)timer_hz) : 0.0;
}

static double ticks_to_us(uint64_t ticks, uint64_t timer_hz)
{
    return (timer_hz > 0ULL) ? (1e6 * (double)ticks / (double)timer_hz) : 0.0;
}

static void populate_hw_ratios(nma_bench_result_t *r, uint64_t npu_freq_hz)
{
    uint64_t k_cyc = (r->hw_perf.matrix_cycles > 0u)
                         ? (uint64_t)r->hw_perf.matrix_cycles
                         : (uint64_t)r->hw_perf.perf_compute;
    if (k_cyc == 0ULL)
        k_cyc = (uint64_t)r->hw_perf.cycles;
    r->npu_kernel_cycles = k_cyc;

    if (k_cyc > 0ULL && r->mac_ops > 0ULL) {
        r->mac_per_cycle = (double)r->mac_ops / (double)k_cyc;
        /* Product Matrix is 16x16 INT8 MACs. Utilization uses useful MACs
         * over matrix-busy cycles; matrix_mac_cycles separately measures duty. */
        if (r->hw_perf.matrix_cycles > 0u) {
            r->array_util_pct = 100.0 * r->mac_per_cycle / 256.0;
        }
        if (npu_freq_hz > 0ULL) {
            double k_sec = (double)k_cyc / (double)npu_freq_hz;
            r->gops = (2.0 * (double)r->mac_ops) / (k_sec * 1e9);
        }
    }

    if (r->hw_perf.perf_total > 0u) {
        r->dma_compute_overlap_pct = 100.0 * (double)r->hw_perf.perf_overlap /
                                     (double)r->hw_perf.perf_total;
    }
    if (r->hw_perf.matrix_cycles > 0u) {
        r->spad_bank_conflict_pct = 100.0 * (double)r->hw_perf.matrix_banked_stall /
                                    (double)r->hw_perf.matrix_cycles;
    }
}

static double measure_cmd_latency_us(nma_rt_ctx_t *rt, uint64_t timer_hz)
{
    uint32_t mark = nma_spad_alloc_mark(&rt->spad);
    uint32_t sp_a = 0u, sp_b = 0u, sp_c = 0u;
    uint32_t zeros[4] = {0u, 0u, 0u, 0u};
    nma_desc_t desc;
    nma_completion_t cpl;
    uint16_t tid = 0u;
    uint64_t t0, t1;

    if (nma_spad_alloc_bytes(&rt->spad, 16u, 16u, &sp_a) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, 16u, 16u, &sp_b) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, 64u, 16u, &sp_c) != NMA_OK) {
        nma_spad_alloc_release(&rt->spad, mark);
        return 0.0;
    }
    (void)nma_rt_stage_to_spad(rt, zeros, sp_a, 16u);
    (void)nma_rt_stage_to_spad(rt, zeros, sp_b, 16u);
    nma_desc_init_compute(&desc, NMA_OP_TENSOR_GEMM, 0u,
                          sp_a, sp_b, 0u, sp_c,
                          4u, 4u, 1u, 0u, 0u, NMA_ACT_NONE, 0u,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    t0 = rt->dev->hal->get_time(rt->dev->hal->ctx);
    if (nma_submit(rt->dev, &desc, &tid) == NMA_OK)
        (void)nma_wait(rt->dev, tid, &cpl, rt->timeout_ticks);
    t1 = rt->dev->hal->get_time(rt->dev->hal->ctx);
    nma_spad_alloc_release(&rt->spad, mark);
    return ticks_to_us(t1 - t0, timer_hz);
}

nma_status_t nma_bench_gemm(nma_rt_ctx_t *rt, uint32_t m, uint32_t n, uint32_t k,
                            uint64_t timer_hz, uint64_t npu_freq_hz,
                            nma_bench_result_t *out)
{
    int8_t *a = NULL, *b = NULL;
    int32_t *c_hw = NULL, *c_cpu = NULL;
    uint32_t i;
    uint64_t t0, t1, ct0, ct1, hw_start, cpu_start, hw_macs, cpu_macs;
    nma_status_t st;

    if (!rt || !out || m == 0u || n == 0u || k == 0u)
        return NMA_ERR_INVAL;
    memset(out, 0, sizeof(*out));
    snprintf(out->name, sizeof(out->name), "GEMM_%ux%ux%u", m, n, k);

    a     = (int8_t *)calloc((size_t)m * k, sizeof(int8_t));
    b     = (int8_t *)calloc((size_t)k * n, sizeof(int8_t));
    c_hw  = (int32_t *)calloc((size_t)m * n, sizeof(int32_t));
    c_cpu = (int32_t *)calloc((size_t)m * n, sizeof(int32_t));
    if (!a || !b || !c_hw || !c_cpu) {
        free(a); free(b); free(c_hw); free(c_cpu);
        return NMA_ERR_INVAL;
    }

    for (i = 0u; i < m * k; ++i) a[i] = (int8_t)((int32_t)(i % 15u) - 7);
    for (i = 0u; i < k * n; ++i) b[i] = (int8_t)((int32_t)(i % 13u) - 6);

    out->cmd_latency_us = measure_cmd_latency_us(rt, timer_hz);

    nma_bench_perf_reset(rt->dev);
    t0 = rt->dev->hal->get_time(rt->dev->hal->ctx);
    hw_start = rt->stats.gemm_hw_macs;
    cpu_start = rt->stats.gemm_cpu_macs;
    st = nma_op_int8_gemm(rt, a, b, NULL, c_hw, m, n, k, 0u, NMA_ACT_NONE, 0);
    t1 = rt->dev->hal->get_time(rt->dev->hal->ctx);
    if (st != NMA_OK) {
        free(a); free(b); free(c_hw); free(c_cpu);
        return st;
    }
    nma_bench_perf_read(rt->dev, &out->hw_perf);

    ct0 = rt->dev->hal->get_time(rt->dev->hal->ctx);
    nma_cpu_gemm_i8(a, b, NULL, c_cpu, m, n, k, 0u, NMA_ACT_NONE, 0, NULL);
    ct1 = rt->dev->hal->get_time(rt->dev->hal->ctx);

    for (i = 0u; i < m * n; ++i) {
        int32_t d = c_hw[i] - c_cpu[i];
        int32_t ad = (d < 0) ? -d : d;
        if (ad > out->max_abs_err)
            out->max_abs_err = ad;
    }

    out->mac_ops           = (uint64_t)m * n * k;
    out->npu_total_ticks   = t1 - t0;
    out->cpu_kernel_ticks  = ct1 - ct0;
    out->cpu_total_ticks   = ct1 - ct0;
    hw_macs = rt->stats.gemm_hw_macs - hw_start;
    cpu_macs = rt->stats.gemm_cpu_macs - cpu_start;
    out->mac_ops = hw_macs;
    out->hw_op_ratio_pct = hw_macs ? 100.0 : 0.0;
    out->hw_mac_ratio_pct = (hw_macs + cpu_macs) ?
        100.0 * (double)hw_macs / (double)(hw_macs + cpu_macs) : 0.0;
    populate_hw_ratios(out, npu_freq_hz);

    if (out->npu_kernel_cycles > 0ULL && npu_freq_hz > 0ULL) {
        double k_sec   = (double)out->npu_kernel_cycles / (double)npu_freq_hz;
        double cpu_sec = ticks_to_sec(out->cpu_kernel_ticks, timer_hz);
        if (k_sec > 0.0 && cpu_sec > 0.0)
            out->kernel_speedup = cpu_sec / k_sec;
    }
    if (out->npu_total_ticks > 0ULL && out->cpu_total_ticks > 0ULL) {
        out->e2e_speedup = (double)out->cpu_total_ticks / (double)out->npu_total_ticks;
    }

    free(a); free(b); free(c_hw); free(c_cpu);
    return NMA_OK;
}

nma_status_t nma_bench_dma(nma_rt_ctx_t *rt, uint64_t ddr_addr, uint32_t bytes,
                           uint64_t timer_hz, uint64_t npu_freq_hz,
                           nma_bench_result_t *out)
{
    uint32_t mark, sp_buf = 0u, words, i;
    uint32_t *src = NULL, *dst = NULL;
    uint64_t t0, t1;
    nma_status_t st;
    (void)npu_freq_hz;

    if (!rt || !out || bytes == 0u || (bytes & 15u) != 0u)
        return NMA_ERR_INVAL;
    memset(out, 0, sizeof(*out));
    snprintf(out->name, sizeof(out->name), "DMA_%uB", bytes);
    words = bytes / 4u;

    mark = nma_spad_alloc_mark(&rt->spad);
    if (nma_spad_alloc_bytes(&rt->spad, bytes, 16u, &sp_buf) != NMA_OK) {
        nma_spad_alloc_release(&rt->spad, mark);
        return NMA_ERR_RANGE;
    }
    src = (uint32_t *)calloc(words, sizeof(uint32_t));
    dst = (uint32_t *)calloc(words, sizeof(uint32_t));
    if (!src || !dst) {
        free(src); free(dst);
        nma_spad_alloc_release(&rt->spad, mark);
        return NMA_ERR_INVAL;
    }
    for (i = 0u; i < words; ++i)
        src[i] = 0x5a000000u ^ (i * 0x0101u);

    if (rt->dev->hal->ddr_write)
        (void)rt->dev->hal->ddr_write(rt->dev->hal->ctx, ddr_addr, src, bytes);

    nma_bench_perf_reset(rt->dev);
    t0 = rt->dev->hal->get_time(rt->dev->hal->ctx);
    st = nma_dma_load(rt->dev, ddr_addr, sp_buf, words, rt->timeout_ticks);
    if (st == NMA_OK)
        st = nma_dma_store(rt->dev, sp_buf, ddr_addr + bytes, words, rt->timeout_ticks);
    t1 = rt->dev->hal->get_time(rt->dev->hal->ctx);
    if (st != NMA_OK) {
        free(src); free(dst);
        nma_spad_alloc_release(&rt->spad, mark);
        return st;
    }
    nma_bench_perf_read(rt->dev, &out->hw_perf);

    if (rt->dev->hal->ddr_read) {
        (void)rt->dev->hal->ddr_read(rt->dev->hal->ctx, ddr_addr + bytes, dst, bytes);
        for (i = 0u; i < words; ++i) {
            if (dst[i] != src[i])
                out->max_abs_err++;
        }
    }

    out->dma_bytes       = (uint64_t)bytes * 2ULL;
    out->npu_total_ticks = t1 - t0;
    out->hw_op_ratio_pct = 100.0;
    {
        double sec = ticks_to_sec(out->npu_total_ticks, timer_hz);
        if (sec > 0.0)
            out->dma_bw_mb_s = ((double)out->dma_bytes / (1024.0 * 1024.0)) / sec;
    }

    free(src); free(dst);
    nma_spad_alloc_release(&rt->spad, mark);
    return NMA_OK;
}

nma_status_t nma_bench_tiny_gpt2(nma_rt_ctx_t *rt, const nma_gpt2_cfg_t *cfg,
                                 uint64_t timer_hz, uint64_t npu_freq_hz,
                                 nma_bench_result_t *out)
{
    nma_gpt2_weights_t w;
    nma_model_report_t rep;
    uint32_t *tokens = NULL;
    int32_t *logits_hw = NULL, *logits_ref = NULL;
    uint32_t i;
    uint64_t ct0, ct1;
    nma_status_t st;

    if (!rt || !cfg || !out)
        return NMA_ERR_INVAL;
    memset(out, 0, sizeof(*out));
    snprintf(out->name, sizeof(out->name), "TinyGPT2_L%u_H%u_S%u",
             cfg->n_layers, cfg->d_model, cfg->seq_len);

    if (nma_gpt2_weights_init(&w, cfg, 20261218u) != 0)
        return NMA_ERR_INVAL;
    tokens     = (uint32_t *)calloc(cfg->seq_len, sizeof(uint32_t));
    logits_hw  = (int32_t *)calloc((size_t)cfg->seq_len * cfg->vocab_size, sizeof(int32_t));
    logits_ref = (int32_t *)calloc((size_t)cfg->seq_len * cfg->vocab_size, sizeof(int32_t));
    if (!tokens || !logits_hw || !logits_ref) {
        free(tokens); free(logits_hw); free(logits_ref);
        nma_gpt2_weights_free(&w);
        return NMA_ERR_INVAL;
    }
    for (i = 0u; i < cfg->seq_len; ++i)
        tokens[i] = (i * 7u + 3u) % cfg->vocab_size;

    nma_bench_perf_reset(rt->dev);
    st = nma_model_tiny_gpt2_forward(rt, &w, tokens, logits_hw, &rep);
    if (st != NMA_OK) {
        free(tokens); free(logits_hw); free(logits_ref);
        nma_gpt2_weights_free(&w);
        return st;
    }
    nma_bench_perf_read(rt->dev, &out->hw_perf);

    ct0 = rt->dev->hal->get_time(rt->dev->hal->ctx);
    nma_model_tiny_gpt2_cpu_ref(&w, tokens, logits_ref);
    ct1 = rt->dev->hal->get_time(rt->dev->hal->ctx);

    nma_model_compare_logits(logits_hw, logits_ref, cfg->seq_len, cfg->vocab_size,
                             cfg->seq_len - 1u, &rep);

    out->mac_ops          = rep.hw_macs;
    out->dma_bytes        = (uint64_t)out->hw_perf.dma_read_bytes + out->hw_perf.dma_write_bytes;
    out->npu_total_ticks  = rep.npu_total_ticks;
    out->cpu_total_ticks  = ct1 - ct0;
    out->cpu_kernel_ticks = ct1 - ct0;
    out->hw_op_ratio_pct  = rep.hw_op_ratio_pct;
    out->hw_mac_ratio_pct = rep.hw_mac_ratio_pct;
    out->max_abs_err      = rep.max_abs_err;
    populate_hw_ratios(out, npu_freq_hz);

    {
        double npu_sec = ticks_to_sec(out->npu_total_ticks, timer_hz);
        double cpu_sec = ticks_to_sec(out->cpu_total_ticks, timer_hz);
        if (npu_sec > 0.0)
            out->tokens_per_sec = (double)cfg->seq_len / npu_sec;
        if (npu_sec > 0.0 && cpu_sec > 0.0)
            out->e2e_speedup = cpu_sec / npu_sec;
        if (out->npu_kernel_cycles > 0ULL && npu_freq_hz > 0ULL && cpu_sec > 0.0)
            out->kernel_speedup = cpu_sec / ((double)out->npu_kernel_cycles / (double)npu_freq_hz);
    }

    free(tokens); free(logits_hw); free(logits_ref);
    nma_gpt2_weights_free(&w);
    return NMA_OK;
}

nma_status_t nma_bench_tiny_vit(nma_rt_ctx_t *rt, const nma_vit_cfg_t *cfg,
                                uint64_t timer_hz, uint64_t npu_freq_hz,
                                nma_bench_result_t *out)
{
    nma_vit_weights_t w;
    nma_model_report_t rep;
    int8_t *img = NULL;
    int32_t *logits_hw = NULL, *logits_ref = NULL;
    size_t img_bytes, i;
    uint64_t ct0, ct1;
    nma_status_t st;

    if (!rt || !cfg || !out)
        return NMA_ERR_INVAL;
    memset(out, 0, sizeof(*out));
    snprintf(out->name, sizeof(out->name), "TinyViT_%ux%u_L%u_H%u",
             cfg->img_h, cfg->img_w, cfg->n_layers, cfg->d_model);

    if (nma_vit_weights_init(&w, cfg, 20261218u) != 0)
        return NMA_ERR_INVAL;
    img_bytes  = (size_t)cfg->in_channels * cfg->img_h * cfg->img_w;
    img        = (int8_t *)calloc(img_bytes, sizeof(int8_t));
    logits_hw  = (int32_t *)calloc(cfg->num_classes, sizeof(int32_t));
    logits_ref = (int32_t *)calloc(cfg->num_classes, sizeof(int32_t));
    if (!img || !logits_hw || !logits_ref) {
        free(img); free(logits_hw); free(logits_ref);
        nma_vit_weights_free(&w);
        return NMA_ERR_INVAL;
    }
    for (i = 0u; i < img_bytes; ++i)
        img[i] = (int8_t)((int32_t)(i % 29u) - 14);

    nma_bench_perf_reset(rt->dev);
    st = nma_model_tiny_vit_forward(rt, &w, img, logits_hw, &rep);
    if (st != NMA_OK) {
        free(img); free(logits_hw); free(logits_ref);
        nma_vit_weights_free(&w);
        return st;
    }
    nma_bench_perf_read(rt->dev, &out->hw_perf);

    ct0 = rt->dev->hal->get_time(rt->dev->hal->ctx);
    nma_model_tiny_vit_cpu_ref(&w, img, logits_ref);
    ct1 = rt->dev->hal->get_time(rt->dev->hal->ctx);

    nma_model_compare_logits(logits_hw, logits_ref, 1u, cfg->num_classes, 0u, &rep);

    out->mac_ops          = rep.hw_macs;
    out->dma_bytes        = (uint64_t)out->hw_perf.dma_read_bytes + out->hw_perf.dma_write_bytes;
    out->npu_total_ticks  = rep.npu_total_ticks;
    out->cpu_total_ticks  = ct1 - ct0;
    out->cpu_kernel_ticks = ct1 - ct0;
    out->hw_op_ratio_pct  = rep.hw_op_ratio_pct;
    out->hw_mac_ratio_pct = rep.hw_mac_ratio_pct;
    out->max_abs_err      = rep.max_abs_err;
    populate_hw_ratios(out, npu_freq_hz);

    {
        double npu_sec = ticks_to_sec(out->npu_total_ticks, timer_hz);
        double cpu_sec = ticks_to_sec(out->cpu_total_ticks, timer_hz);
        if (npu_sec > 0.0)
            out->images_per_sec = 1.0 / npu_sec;
        if (npu_sec > 0.0 && cpu_sec > 0.0)
            out->e2e_speedup = cpu_sec / npu_sec;
        if (out->npu_kernel_cycles > 0ULL && npu_freq_hz > 0ULL && cpu_sec > 0.0)
            out->kernel_speedup = cpu_sec / ((double)out->npu_kernel_cycles / (double)npu_freq_hz);
    }

    free(img); free(logits_hw); free(logits_ref);
    nma_vit_weights_free(&w);
    return NMA_OK;
}

void nma_bench_print_table(const nma_bench_result_t *results, uint32_t count)
{
    uint32_t i;
    if (!results)
        return;
    printf("\n=== NMAForge Phase 7 Benchmark Summary ===\n");
    printf("%-22s | %7s | %6s | %6s | %8s | %6s | %6s | %6s | %7s | %7s | %7s | %5s\n",
           "Workload", "MAC/cyc", "GOPS", "Util%", "DMA_MB/s", "Ovlp%", "Cnfl%", "Lat_us", "K_Spd", "E2E_Spd", "Tok/Img", "Err");
    for (i = 0u; i < count; ++i) {
        const nma_bench_result_t *r = &results[i];
        double thr = (r->tokens_per_sec > 0.0) ? r->tokens_per_sec : r->images_per_sec;
        printf("%-22s | %7.2f | %6.2f | %5.1f%% | %8.1f | %5.1f%% | %5.1f%% | %6.1f | %6.2fx | %6.2fx | %7.1f | %5d\n",
               r->name, r->mac_per_cycle, r->gops, r->array_util_pct,
               r->dma_bw_mb_s, r->dma_compute_overlap_pct, r->spad_bank_conflict_pct,
               r->cmd_latency_us, r->kernel_speedup, r->e2e_speedup, thr, r->max_abs_err);
    }
}

void nma_bench_print_csv(const nma_bench_result_t *results, uint32_t count)
{
    uint32_t i;
    if (!results)
        return;
    printf("NMA_BENCH_CSV_HEADER,name,mac_ops,dma_bytes,npu_kernel_cycles,npu_total_ticks,"
           "cpu_total_ticks,mac_per_cycle,gops,array_util_pct,dma_bw_mb_s,"
           "overlap_pct,bank_conflict_pct,cmd_latency_us,kernel_speedup,e2e_speedup,"
           "tokens_per_sec,images_per_sec,hw_op_ratio_pct,hw_mac_ratio_pct,max_abs_err\n");
    for (i = 0u; i < count; ++i) {
        const nma_bench_result_t *r = &results[i];
        printf("NMA_BENCH_CSV,%s,%llu,%llu,%llu,%llu,%llu,%.4f,%.4f,%.2f,%.2f,%.2f,%.2f,%.2f,%.4f,%.4f,%.2f,%.2f,%.2f,%.2f,%d\n",
               r->name,
               (unsigned long long)r->mac_ops,
               (unsigned long long)r->dma_bytes,
               (unsigned long long)r->npu_kernel_cycles,
               (unsigned long long)r->npu_total_ticks,
               (unsigned long long)r->cpu_total_ticks,
               r->mac_per_cycle, r->gops, r->array_util_pct, r->dma_bw_mb_s,
               r->dma_compute_overlap_pct, r->spad_bank_conflict_pct,
               r->cmd_latency_us, r->kernel_speedup, r->e2e_speedup,
               r->tokens_per_sec, r->images_per_sec,
               r->hw_op_ratio_pct, r->hw_mac_ratio_pct, r->max_abs_err);
    }
}
