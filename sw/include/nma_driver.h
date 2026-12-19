#ifndef NMA_DRIVER_H
#define NMA_DRIVER_H

#include <stddef.h>
#include <stdint.h>
#include "nma_hal.h"
#include "nma_regs.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    NMA_OK = 0,
    NMA_ERR_INVAL = -1,
    NMA_ERR_ALIGN = -2,
    NMA_ERR_RANGE = -3,
    NMA_ERR_BUSY = -4,
    NMA_ERR_TIMEOUT = -5,
    NMA_ERR_QUEUE_FULL = -6,
    NMA_ERR_HW_ERROR = -7,
    NMA_ERR_DMA_ERROR = -8,
    NMA_ERR_UNSUPPORTED = -9,
    NMA_ERR_BUS = -10,
    NMA_ERR_STATE = -11
} nma_status_t;

typedef struct {
    uint32_t version;
    uint32_t cap;
    uint32_t cap2;
    uint32_t abi_info;
    uint32_t spad_bytes;
    uint8_t  abi_major;
    uint8_t  abi_minor;
    uint8_t  desc_bytes;
    uint8_t  cpl_bytes;
    uint8_t  has_cnm;
    uint8_t  has_qdma;
    uint8_t  has_gemm_acc;
    uint8_t  has_int4_expand;
    uint8_t  has_bf16;
    uint8_t  has_fp16;
    uint8_t  has_addr64;
    uint8_t  has_tensor_matrix;
    uint8_t  has_tensor_sfu;
} nma_caps_t;

typedef struct {
    uint64_t cmdq_base;
    uint32_t cmdq_size;
    uint32_t cplq_base;
    uint32_t cplq_size;
    uint32_t watchdog_limit;
    uint8_t  cmdq_external;
    uint8_t  event_on_complete;
    uint8_t  irq_enable;
    uint8_t  dma_read_outstanding;
} nma_config_t;

typedef struct {
    uint32_t status;
    uint32_t error_reg;
    uint32_t error_info;
    uint8_t  error_code;
    uint8_t  error_source;
    uint32_t dma_status;
    uint8_t  dma_error_code;
    uint32_t queue_status;
    uint32_t event_status;
} nma_error_info_t;

typedef struct {
    uint32_t matrix_cycles;
    uint32_t matrix_mac_cycles;
    uint32_t matrix_banked_stall;
    uint32_t dma_read_bytes;
    uint32_t dma_write_bytes;
    uint32_t dma_ar_count;
    uint32_t dma_aw_count;
    uint32_t dma_rd_state;
    uint32_t dma_r_stall;
    uint32_t last_cmd_cycles;
    uint32_t last_cmd_elements;
} nma_perf_counters_t;

typedef struct {
    const nma_hal_t *hal;
    nma_caps_t       caps;
    nma_config_t     cfg;
    uint32_t         sw_cmdq_tail;
    uint32_t         sw_cplq_head;
    uint16_t         next_task_id;
    uint64_t         wait_ticks; /* Time inside command and DMA wait/poll calls. */
    uint8_t          initialized;
    uint8_t          recovery_required; /* Explicit abort has invalidated outstanding owners. */
    uint8_t          pending_ids[65536u / 8u];
    uint32_t         last_wait_count; /* FIFO records consumed by the last wait. */
    uint32_t         generation; /* Changes after recovery/reset; invalidates runtime allocations. */
} nma_dev_t;

const char *nma_status_str(nma_status_t st);

void nma_config_default(nma_config_t *cfg);

nma_status_t nma_init(nma_dev_t *dev, const nma_hal_t *hal, const nma_config_t *cfg);
nma_status_t nma_probe(nma_dev_t *dev, nma_caps_t *caps);
nma_status_t nma_reset(nma_dev_t *dev, int hard_reset);

/* Low-level CSR and SPAD helpers */
nma_status_t nma_reg_read(nma_dev_t *dev, uint32_t offset, uint32_t *val);
nma_status_t nma_reg_write(nma_dev_t *dev, uint32_t offset, uint32_t val);
nma_status_t nma_spad_write32(nma_dev_t *dev, uint32_t spad_addr, uint32_t val);
nma_status_t nma_spad_read32(nma_dev_t *dev, uint32_t spad_addr, uint32_t *val);
nma_status_t nma_spad_write(nma_dev_t *dev, uint32_t spad_addr, const void *src, size_t bytes);
nma_status_t nma_spad_read(nma_dev_t *dev, uint32_t spad_addr, void *dst, size_t bytes);

/* SPAD Protection Regions (R0..R3) */
nma_status_t nma_set_spad_region(nma_dev_t *dev, uint32_t region_idx,
                                 uint32_t base, uint32_t limit, uint8_t perm);

/* Register DMA transfers */
nma_status_t nma_dma_load(nma_dev_t *dev, uint64_t ext_addr, uint32_t spad_addr,
                          uint32_t words, uint32_t timeout_ticks);
nma_status_t nma_dma_store(nma_dev_t *dev, uint32_t spad_addr, uint64_t ext_addr,
                           uint32_t words, uint32_t timeout_ticks);
nma_status_t nma_dma_load_2d(nma_dev_t *dev, uint64_t ext_addr, uint32_t spad_addr,
                             uint16_t row_words, uint16_t row_count,
                             uint32_t ext_stride, uint32_t spad_stride,
                             uint32_t timeout_ticks);
nma_status_t nma_dma_store_2d(nma_dev_t *dev, uint32_t spad_addr, uint64_t ext_addr,
                              uint16_t row_words, uint16_t row_count,
                              uint32_t ext_stride, uint32_t spad_stride,
                              uint32_t timeout_ticks);
nma_status_t nma_dma_gather(nma_dev_t *dev, uint64_t ext_base, uint32_t spad_addr,
                            uint32_t index_spad_addr, uint16_t row_words,
                            uint16_t row_count, uint32_t spad_stride,
                            uint32_t timeout_ticks);

/* Command Queue Submission, Polling, Waiting, Recovery */
nma_status_t nma_submit(nma_dev_t *dev, const nma_desc_t *desc, uint16_t *out_task_id);
nma_status_t nma_submit_batch(nma_dev_t *dev, const nma_desc_t *descs, uint32_t count,
                              uint16_t *out_task_ids);
/* Diagnostic raw descriptor submission deliberately allows RTL rejection tests. */
nma_status_t nma_submit_raw(nma_dev_t *dev, const nma_desc_t *desc, uint16_t *out_task_id);
nma_status_t nma_poll(nma_dev_t *dev, nma_completion_t *cpl, int *completed);
/* FIFO wait: a different head task returns NMA_ERR_BUSY without consuming it. */
nma_status_t nma_wait(nma_dev_t *dev, uint16_t task_id, nma_completion_t *cpl,
                      uint32_t timeout_ticks);
nma_status_t nma_wait_all(nma_dev_t *dev, uint32_t count, nma_completion_t *cpls,
                          uint32_t timeout_ticks);

nma_status_t nma_get_error(nma_dev_t *dev, nma_error_info_t *info);
nma_status_t nma_recover(nma_dev_t *dev, uint32_t timeout_ticks);

/* Perf & IRQ helpers */
nma_status_t nma_perf_clear(nma_dev_t *dev);
nma_status_t nma_perf_read(nma_dev_t *dev, nma_perf_counters_t *perf);
nma_status_t nma_irq_ack(nma_dev_t *dev);

/* Descriptor Initialization Helpers (ABI v7.4) */
void nma_desc_zero(nma_desc_t *desc);
void nma_desc_set_task_id(nma_desc_t *desc, uint16_t task_id);
void nma_desc_set_events(nma_desc_t *desc, uint16_t wait_mask,
                         uint16_t signal_mask, uint16_t clear_mask);

void nma_desc_init_compute(
    nma_desc_t *desc, uint8_t op, uint16_t task_id,
    uint32_t src0, uint32_t src1, uint32_t bias_base, uint32_t dst,
    uint16_t m, uint16_t n, uint16_t k_or_length, uint8_t flags,
    uint8_t shift, uint8_t activation, uint32_t aux0,
    uint32_t src0_stride, uint32_t src1_stride, uint32_t dst_stride,
    uint16_t batch_count, uint16_t head_count,
    uint16_t wait_mask, uint16_t signal_mask, uint16_t clear_mask);

void nma_desc_init_fp_dot(
    nma_desc_t *desc, uint8_t op, uint16_t task_id,
    uint32_t src0, uint32_t src1, uint32_t dst, uint16_t length,
    uint16_t wait_mask, uint16_t signal_mask, uint16_t clear_mask);

void nma_desc_init_qdma_1d(
    nma_desc_t *desc, uint16_t task_id,
    uint64_t ext_addr, uint32_t spad_addr, uint16_t words, int is_store,
    int expand_i4, uint16_t wait_mask, uint16_t signal_mask, uint16_t clear_mask);

void nma_desc_init_qdma_2d(
    nma_desc_t *desc, uint16_t task_id,
    uint64_t ext_addr, uint32_t spad_addr, uint16_t row_words, uint16_t row_count,
    uint32_t ext_stride, uint32_t spad_stride, int is_store,
    uint16_t wait_mask, uint16_t signal_mask, uint16_t clear_mask);

void nma_desc_init_macro_v7(
    nma_desc_t *desc, uint8_t op, uint16_t task_id,
    uint64_t child_desc_base, uint16_t child_count, int child_external,
    uint16_t wait_mask, uint16_t signal_mask, uint16_t clear_mask);

#ifdef __cplusplus
}
#endif

#endif /* NMA_DRIVER_H */
