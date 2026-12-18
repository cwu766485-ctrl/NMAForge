#ifndef NMA_BENCHMARK_H
#define NMA_BENCHMARK_H

#include <stdint.h>
#include "nma_runtime.h"
#include "nma_models.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint32_t cycles;
    uint32_t perf_total;
    uint32_t perf_dma;
    uint32_t perf_compute;
    uint32_t perf_overlap;
    uint32_t perf_stall;
    uint32_t matrix_cycles;
    uint32_t matrix_mac_cycles;
    uint32_t matrix_banked_stall;
    uint32_t dma_read_bytes;
    uint32_t dma_write_bytes;
    uint32_t dma_ar_count;
    uint32_t dma_aw_count;
    uint32_t dma_r_stall;
} nma_hw_perf_t;

typedef struct {
    char     name[48];
    uint64_t mac_ops;
    uint64_t dma_bytes;
    uint64_t npu_kernel_cycles;
    uint64_t npu_total_ticks;
    uint64_t cpu_kernel_ticks;
    uint64_t cpu_total_ticks;
    double   mac_per_cycle;
    double   gops;
    double   array_util_pct;
    double   dma_bw_mb_s;
    double   dma_compute_overlap_pct;
    double   spad_bank_conflict_pct;
    double   cmd_latency_us;
    double   kernel_speedup;
    double   e2e_speedup;
    double   tokens_per_sec;
    double   images_per_sec;
    double   hw_op_ratio_pct;
    double   hw_mac_ratio_pct;
    int32_t  max_abs_err;
    nma_hw_perf_t hw_perf;
} nma_bench_result_t;

/* Optimized CPU baseline kernels (4x4 blocked, -O3 NEON auto-vectorization friendly) */
void nma_cpu_gemm_i8(const int8_t *a, const int8_t *b, const int32_t *bias,
                     int32_t *c, uint32_t m, uint32_t n, uint32_t k_elems,
                     uint8_t shift, uint8_t activation,
                     int accumulate, const int32_t *c_old);

void nma_cpu_gemv_i8(const int8_t *a_mat, const int8_t *x_vec, const int32_t *bias,
                     int32_t *y, uint32_t m, uint32_t k_elems,
                     uint8_t shift, uint8_t activation);

/* Hardware performance counter helpers */
void nma_bench_perf_reset(nma_dev_t *dev);
void nma_bench_perf_read(nma_dev_t *dev, nma_hw_perf_t *out);

/* Phase 7 benchmark runners */
nma_status_t nma_bench_gemm(nma_rt_ctx_t *rt, uint32_t m, uint32_t n, uint32_t k,
                            uint64_t timer_hz, uint64_t npu_freq_hz,
                            nma_bench_result_t *out);

nma_status_t nma_bench_dma(nma_rt_ctx_t *rt, uint64_t ddr_addr, uint32_t bytes,
                           uint64_t timer_hz, uint64_t npu_freq_hz,
                           nma_bench_result_t *out);

nma_status_t nma_bench_tiny_gpt2(nma_rt_ctx_t *rt, const nma_gpt2_cfg_t *cfg,
                                 uint64_t timer_hz, uint64_t npu_freq_hz,
                                 nma_bench_result_t *out);

nma_status_t nma_bench_tiny_vit(nma_rt_ctx_t *rt, const nma_vit_cfg_t *cfg,
                                uint64_t timer_hz, uint64_t npu_freq_hz,
                                nma_bench_result_t *out);

/* Output formatters (human table + machine-parseable NMA_BENCH_CSV) */
void nma_bench_print_table(const nma_bench_result_t *results, uint32_t count);
void nma_bench_print_csv(const nma_bench_result_t *results, uint32_t count);

#ifdef __cplusplus
}
#endif

#endif /* NMA_BENCHMARK_H */
