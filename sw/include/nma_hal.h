#ifndef NMA_HAL_H
#define NMA_HAL_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Unified Hardware Abstraction Layer (HAL) for NMAForge.
 * Shared across Mock, DPI-C + UVM simulation, and ARM bare-metal backends.
 */
typedef struct nma_hal {
    void *ctx;
    uint32_t (*read32)(void *ctx, uint32_t offset);
    void (*write32)(void *ctx, uint32_t offset, uint32_t value);
    /* Optional checked AXI-Lite accessors (return 0 on OKAY, non-zero on SLVERR/DECERR) */
    int (*read32_checked)(void *ctx, uint32_t offset, uint32_t *value);
    int (*write32_checked)(void *ctx, uint32_t offset, uint32_t value);
    /* Monotonic cycle or tick counter */
    uint64_t (*get_time)(void *ctx);
    /* Optional yield/delay used inside polling loops */
    void (*delay_ticks)(void *ctx, uint32_t ticks);
    /* Optional external DDR memory accessors */
    int (*ddr_write)(void *ctx, uint64_t addr, const void *src, size_t bytes);
    int (*ddr_read)(void *ctx, uint64_t addr, void *dst, size_t bytes);
    /* Optional hardware reset pulse (hold_cycles, reset_ddr) */
    int (*hw_reset)(void *ctx, uint32_t hold_cycles, int reset_ddr);
    /* Optional platform external-window validation and alias normalization. */
    int (*ddr_map)(void *ctx, uint64_t addr, uint64_t bytes, uint64_t *canonical);
    /* Optional cache maintenance hooks (required on coherent/non-coherent ARM) */
    void (*cache_flush)(void *ctx, uint64_t addr, size_t bytes);
    void (*cache_invalidate)(void *ctx, uint64_t addr, size_t bytes);
} nma_hal_t;

#ifdef __cplusplus
}
#endif

#endif /* NMA_HAL_H */
