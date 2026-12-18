#ifndef NMA_HAL_XILINX_H
#define NMA_HAL_XILINX_H

#include <stdint.h>
#include "nma_hal.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uintptr_t base_addr;
    uint64_t  tick_counter;
} nma_xilinx_ctx_t;

void nma_hal_xilinx_init(nma_xilinx_ctx_t *ctx, nma_hal_t *hal, uintptr_t base_addr);
uint64_t nma_hal_xilinx_timer_hz(void);
uint64_t nma_hal_xilinx_ticks_to_us(uint64_t ticks);

#ifdef __cplusplus
}
#endif

#endif /* NMA_HAL_XILINX_H */
