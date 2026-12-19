#include "nma_hal_xilinx.h"
#include "nma_regs.h"
#include <string.h>

#if defined(__aarch64__) && !defined(NMA_XILINX_HOST_STUB)
#include "xil_cache.h"
#ifdef SDT
#include "xiltimer.h"
#include "xtimer_config.h"
#else
#include "xtime_l.h"
#endif
#define NMA_DMB() __asm__ volatile("dmb sy" ::: "memory")
#else
#define NMA_DMB() do { } while (0)
#endif

static uint32_t xil_read32(void *vctx, uint32_t offset)
{
    const nma_xilinx_ctx_t *c = (const nma_xilinx_ctx_t *)vctx;
    uint32_t v = *(volatile uint32_t *)(c->base_addr + (uintptr_t)offset);
    NMA_DMB();
    return v;
}

static void xil_write32(void *vctx, uint32_t offset, uint32_t value)
{
    const nma_xilinx_ctx_t *c = (const nma_xilinx_ctx_t *)vctx;
    *(volatile uint32_t *)(c->base_addr + (uintptr_t)offset) = value;
    NMA_DMB();
}

static uint64_t xil_get_time(void *vctx)
{
#if defined(__aarch64__) && !defined(NMA_XILINX_HOST_STUB)
    XTime t = 0;
    (void)vctx;
    XTime_GetTime(&t);
    return (uint64_t)t;
#else
    nma_xilinx_ctx_t *c = (nma_xilinx_ctx_t *)vctx;
    return c->tick_counter++;
#endif
}

static void xil_delay_ticks(void *vctx, uint32_t ticks)
{
    nma_xilinx_ctx_t *c = (nma_xilinx_ctx_t *)vctx;
    volatile uint32_t i;
    for (i = 0u; i < ticks; ++i)
        c->tick_counter++;
}

static void xil_cache_flush(void *vctx, uint64_t addr, size_t bytes)
{
    (void)vctx;
#if defined(__aarch64__) && !defined(NMA_XILINX_HOST_STUB)
    Xil_DCacheFlushRange((INTPTR)addr, (unsigned int)bytes);
#else
    (void)addr;
    (void)bytes;
#endif
}

static void xil_cache_invalidate(void *vctx, uint64_t addr, size_t bytes)
{
    (void)vctx;
#if defined(__aarch64__) && !defined(NMA_XILINX_HOST_STUB)
    Xil_DCacheInvalidateRange((INTPTR)addr, (unsigned int)bytes);
#else
    (void)addr;
    (void)bytes;
#endif
}

static int xil_ddr_write(void *vctx, uint64_t addr, const void *src, size_t bytes)
{
    (void)vctx;
    memcpy((void *)(uintptr_t)addr, src, bytes);
    xil_cache_flush(vctx, addr, bytes);
    return 0;
}

static int xil_ddr_read(void *vctx, uint64_t addr, void *dst, size_t bytes)
{
    (void)vctx;
    xil_cache_invalidate(vctx, addr, bytes);
    memcpy(dst, (const void *)(uintptr_t)addr, bytes);
    return 0;
}

void nma_hal_xilinx_init(nma_xilinx_ctx_t *ctx, nma_hal_t *hal, uintptr_t base_addr)
{
    memset(ctx, 0, sizeof(*ctx));
    ctx->base_addr = base_addr ? base_addr : (uintptr_t)NMA_BASE_ADDR_DEFAULT;

    memset(hal, 0, sizeof(*hal));
    hal->ctx              = ctx;
    hal->read32           = xil_read32;
    hal->write32          = xil_write32;
    hal->get_time         = xil_get_time;
    hal->delay_ticks      = xil_delay_ticks;
    hal->ddr_write        = xil_ddr_write;
    hal->ddr_read         = xil_ddr_read;
    hal->cache_flush      = xil_cache_flush;
    hal->cache_invalidate = xil_cache_invalidate;
}

uint64_t nma_hal_xilinx_timer_hz(void)
{
#if defined(__aarch64__) && !defined(NMA_XILINX_HOST_STUB)
#ifdef COUNTS_PER_SECOND
    return (uint64_t)COUNTS_PER_SECOND;
#else
    return 0u;
#endif
#else
    return 1000000000ULL;
#endif
}

uint64_t nma_hal_xilinx_ticks_to_us(uint64_t ticks)
{
    uint64_t hz = nma_hal_xilinx_timer_hz();
    return (hz != 0ULL) ? ((ticks * 1000000ULL) / hz) : 0ULL;
}
