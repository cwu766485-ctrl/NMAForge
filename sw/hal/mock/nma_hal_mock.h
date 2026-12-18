#ifndef NMA_HAL_MOCK_H
#define NMA_HAL_MOCK_H

#include <stdint.h>
#include "nma_hal.h"

#ifdef __cplusplus
extern "C" {
#endif

#define NMA_MOCK_SPAD_MAX_BYTES (512u * 1024u)
#define NMA_MOCK_DDR_MAX_BYTES  (1024u * 1024u)

typedef struct {
    uint32_t spad_bytes;
    uint8_t  enable_cnm;
    uint8_t  inject_bus_err;
    uint8_t  inject_dma_err;
    uint8_t  inject_hw_err;
    uint8_t  inject_timeout;
    uint64_t ticks;
    uint32_t regs[0x200u / 4u];
    uint8_t  spad[NMA_MOCK_SPAD_MAX_BYTES];
    uint8_t  ddr[NMA_MOCK_DDR_MAX_BYTES];
    uint32_t hw_cmd_head;
    uint32_t hw_cpl_tail;
    uint16_t hw_events;
    uint8_t  last_reset_ddr;
    uint32_t reset_count;
} nma_mock_ctx_t;

void nma_hal_mock_init(nma_mock_ctx_t *ctx, nma_hal_t *hal,
                       uint32_t spad_bytes, uint8_t enable_cnm);

#ifdef __cplusplus
}
#endif

#endif /* NMA_HAL_MOCK_H */
