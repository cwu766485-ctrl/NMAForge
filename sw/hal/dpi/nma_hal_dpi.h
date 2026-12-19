#ifndef NMA_HAL_DPI_H
#define NMA_HAL_DPI_H

#include <stdint.h>
#include "nma_hal.h"

#ifdef __cplusplus
extern "C" {
#endif

/* SV-exported DPI-C tasks (vc_hdrs.h declares exported SV tasks as void) */
extern void nma_dpi_sv_reg_read(uint32_t offset, uint32_t *val, uint32_t *resp);
extern void nma_dpi_sv_reg_write(uint32_t offset, uint32_t val, uint32_t *resp);
extern void nma_dpi_sv_ddr_write32(uint32_t word_addr, uint32_t val);
extern void nma_dpi_sv_ddr_read32(uint32_t word_addr, uint32_t *val);
extern void nma_dpi_sv_wait_cycles(uint32_t cycles);
extern void nma_dpi_sv_hw_reset(uint32_t hold_cycles, uint32_t reset_ddr);
extern void nma_dpi_sv_get_irq(uint32_t *irq_val);
extern void nma_dpi_sv_get_cycles(uint64_t *cycles);
extern void nma_dpi_sv_obs_start(void);
extern void nma_dpi_sv_obs_stop(uint64_t *overlap, uint64_t *matrix_overlap);
extern void nma_dpi_sv_cfg_axi_slave(uint32_t ar_gap, uint32_t aw_gap,
                                     uint32_t r_gap, uint32_t w_gap,
                                     uint32_t jitter_en, uint32_t ooo_en,
                                     int32_t err_rd_word, int32_t err_wr_word,
                                     int32_t err_rd_id,
                                     uint32_t rd_resp, uint32_t wr_resp);
extern void nma_dpi_sv_set_test_ctrl(uint32_t allow_axil_err,
                                     uint32_t allow_axi4_err,
                                     uint32_t require_mem_traffic);

typedef struct {
    uint32_t last_resp;
    uint64_t mmio_reads, mmio_writes, poll_delay_cycles;
} nma_dpi_ctx_t;

void nma_hal_dpi_init(nma_dpi_ctx_t *ctx, nma_hal_t *hal);

#ifdef __cplusplus
}
#endif

#endif /* NMA_HAL_DPI_H */
