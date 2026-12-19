#ifndef NMA_RUNTIME_H
#define NMA_RUNTIME_H

#include <stddef.h>
#include <stdint.h>
#include "nma_driver.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    NMA_DTYPE_INT8 = 0,
    NMA_DTYPE_INT32 = 1,
    NMA_DTYPE_FP16 = 2,
    NMA_DTYPE_BF16 = 3,
    NMA_DTYPE_FP32 = 4,
    NMA_DTYPE_Q15 = 5,
    NMA_DTYPE_Q8_8 = 6
} nma_dtype_t;

typedef enum {
    NMA_LAYOUT_LINEAR = 0,
    NMA_LAYOUT_MATRIX_A_4X4 = 1,
    NMA_LAYOUT_MATRIX_B_4X4 = 2,
    NMA_LAYOUT_GEMV_PAD16 = 3
} nma_layout_t;

typedef enum {
    NMA_POLICY_HW_ONLY = 0,
    NMA_POLICY_HW_OR_CPU_FALLBACK = 1,
    NMA_POLICY_CPU_ONLY = 2
} nma_exec_policy_t;

typedef struct {
    void        *host_ptr;
    uint64_t     ddr_addr;
    uint32_t     spad_addr;
    uint32_t     rows;
    uint32_t     cols;
    nma_dtype_t  dtype;
    nma_layout_t layout;
    uint8_t      in_spad;
    uint8_t      in_ddr;
} nma_tensor_t;

typedef enum {
    NMA_RT_M0 = 0, NMA_RT_M1, NMA_RT_M2, NMA_RT_M3, NMA_RT_M4
} nma_rt_mode_t;

/* Opt-in V2.1 GEMM policies. Zero preserves the V1.11 Runtime path. */
typedef enum {
    NMA_GEMM_LEGACY = 0,
    NMA_GEMM_EXACT,
    NMA_GEMM_K64,
    NMA_GEMM_ROLL,
    NMA_GEMM_ROLL_K64,
    NMA_GEMM_K256,
    NMA_GEMM_AUTO
} nma_gemm_policy_t;


#define NMA_SPAD_MAX_OBJECTS 64u
typedef struct {
    uint32_t start, bytes, logical_bytes, previous_cursor;
} nma_spad_object_t;

typedef struct {
    uint32_t base;
    uint32_t limit;
    uint32_t cursor;
    uint32_t highwater, layer_highwater;
    void (*trace)(void *ctx, int allocated, uint32_t addr, uint32_t bytes);
    void *trace_ctx;
    nma_dev_t *dev;
    uint32_t generation, count, total_allocations, guard_checks;
    uint8_t guards, fault;
    uint64_t validation_ticks;
    nma_spad_object_t objects[NMA_SPAD_MAX_OBJECTS];
} nma_spad_alloc_t;

typedef struct {
    uint32_t hw_ops;
    uint32_t cpu_fallback_ops;
    uint32_t tiles_executed;
    uint64_t gemm_hw_macs; /* Shape-based count of successfully completed GEMM operations. */
    uint64_t gemm_cpu_macs; /* Shape-based count of CPU GEMM fallback operations. */
    uint64_t mmio_bytes_in; /* Payload bytes staged by AXI-Lite. */
    uint64_t ddr_host_bytes_in, ddr_host_bytes_out, ddr_host_ticks;
    uint64_t resident_reuses, intermediate_bytes_saved;
    uint64_t descriptors, completions;
    uint32_t ddr_highwater;
    uint64_t mmio_bytes_out; /* Payload bytes retrieved by AXI-Lite. */
    uint32_t gemm_mode_calls[5]; /* Successfully completed optimized GEMMs by selected mode. */
} nma_rt_stats_t;

#define NMA_RT_MAX_GRAPH_NODES 64u

typedef struct {
    nma_desc_t descs[NMA_RT_MAX_GRAPH_NODES];
    uint32_t   count;
    uint16_t   next_event_bit;
} nma_rt_graph_t;

typedef struct {
    nma_dev_t        *dev;
    nma_spad_alloc_t  spad;
    nma_exec_policy_t policy;
    uint32_t          timeout_ticks;
    nma_rt_mode_t     mode;
    uint32_t          dma_threshold, batch_size;
    uint64_t          ddr_base;
    uint32_t          ddr_size, ddr_cursor;
    uint32_t          layer_index;
    uint64_t          layer_ticks[16], layer_validation_ticks[16], layer_ddr_ticks[16];
    uint32_t          layer_spad_highwater[16], layer_allocations[16];
    uint64_t          layer_reuses[16], layer_intermediate_saved[16];
    void             (*trace_map)(void *ctx, const char *role, uint32_t addr, uint32_t bytes);
    uint8_t           check_alloc_bounds; /* Verify MMIO staging is inside the active arena. */
    nma_rt_stats_t    stats;
    nma_gemm_policy_t gemm_policy;
} nma_rt_ctx_t;

/* Runtime lifecycle & stats */
nma_status_t nma_rt_init(nma_rt_ctx_t *rt, nma_dev_t *dev, nma_exec_policy_t policy);
nma_status_t nma_rt_configure(nma_rt_ctx_t *rt, nma_rt_mode_t mode,
                              uint32_t threshold, uint32_t batch_size,
                              uint64_t ddr_base, uint32_t ddr_size);
nma_status_t nma_rt_set_gemm_policy(nma_rt_ctx_t *rt, nma_gemm_policy_t policy);
nma_status_t nma_rt_ddr_alloc(nma_rt_ctx_t *rt, uint32_t bytes, uint64_t *addr);
nma_status_t nma_rt_ddr_write(nma_rt_ctx_t *rt, uint64_t addr, const void *src, uint32_t bytes);
nma_status_t nma_rt_ddr_read(nma_rt_ctx_t *rt, uint64_t addr, void *dst, uint32_t bytes);
nma_status_t nma_rt_submit_wait(nma_rt_ctx_t *rt, const nma_desc_t *descs, uint32_t count);
void         nma_rt_reset_stats(nma_rt_ctx_t *rt);

/* Capacity-aware SPAD arena allocator (reserves CMDQ + CPLQ) */
nma_status_t nma_spad_alloc_init(nma_spad_alloc_t *alloc, nma_dev_t *dev);
nma_status_t nma_spad_alloc_bytes(nma_spad_alloc_t *alloc, uint32_t bytes,
                                  uint32_t align, uint32_t *out_addr);
nma_status_t nma_spad_alloc_preflight(const nma_spad_alloc_t *alloc,
                                     const uint32_t *sizes, uint32_t count, uint32_t align);
uint32_t     nma_spad_alloc_mark(const nma_spad_alloc_t *alloc);
void         nma_spad_alloc_release(nma_spad_alloc_t *alloc, uint32_t mark);
int          nma_spad_alloc_contains(const nma_spad_alloc_t *alloc, uint32_t addr, uint32_t bytes);
uint32_t     nma_spad_alloc_free_bytes(const nma_spad_alloc_t *alloc);

/* Tensor staging (Host -> SPAD, SPAD -> Host) */
nma_status_t nma_rt_stage_to_spad(nma_rt_ctx_t *rt, const void *src,
                                  uint32_t spad_addr, uint32_t bytes);
nma_status_t nma_rt_read_from_spad(nma_rt_ctx_t *rt, uint32_t spad_addr,
                                   void *dst, uint32_t bytes);

/* Multi-op DAG builder & executor */
void         nma_rt_graph_init(nma_rt_graph_t *g);
uint16_t     nma_rt_graph_alloc_event(nma_rt_graph_t *g);
nma_status_t nma_rt_graph_add(nma_rt_graph_t *g, const nma_desc_t *desc,
                              uint16_t wait_mask, uint16_t signal_mask,
                              uint16_t clear_mask);
nma_status_t nma_rt_graph_run(nma_rt_ctx_t *rt, const nma_rt_graph_t *g);

/* Tensor Layout Helpers */
size_t nma_layout_matrix_a_bytes(uint32_t rows, uint32_t k_elems);
size_t nma_layout_matrix_b_bytes(uint32_t k_elems, uint32_t cols);
void   nma_layout_pack_matrix_a(const int8_t *src_rm, uint32_t rows,
                                uint32_t k_elems, uint32_t *dst_words);
void   nma_layout_pack_matrix_b(const int8_t *src_rm, uint32_t k_elems,
                                uint32_t cols, uint32_t *dst_words);
void   nma_layout_pack_gemv_a_pad16(const int8_t *src_rm, uint32_t rows,
                                    uint32_t k_elems, int8_t *dst_pad);
void   nma_layout_pack_gemv_b_pad16(const int8_t *src_rm, uint32_t k_elems,
                                    uint32_t cols, int8_t *dst_pad);

#ifdef __cplusplus
}
#endif

#endif /* NMA_RUNTIME_H */
