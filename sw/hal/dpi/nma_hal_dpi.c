#include "nma_hal_dpi.h"
#include <string.h>

static int dpi_read32_checked(void *vctx, uint32_t offset, uint32_t *val)
{
    nma_dpi_ctx_t *c = (nma_dpi_ctx_t *)vctx;
    uint32_t resp = 0u;
    if (c) c->mmio_reads++;
    nma_dpi_sv_reg_read(offset, val, &resp);
    if (c)
        c->last_resp = resp;
    return (resp != 0u) ? -1 : 0;
}

static uint32_t dpi_read32(void *vctx, uint32_t offset)
{
    uint32_t val = 0u;
    (void)dpi_read32_checked(vctx, offset, &val);
    return val;
}

static int dpi_write32_checked(void *vctx, uint32_t offset, uint32_t val)
{
    nma_dpi_ctx_t *c = (nma_dpi_ctx_t *)vctx;
    uint32_t resp = 0u;
    if (c) c->mmio_writes++;
    nma_dpi_sv_reg_write(offset, val, &resp);
    if (c)
        c->last_resp = resp;
    return (resp != 0u) ? -1 : 0;
}

static void dpi_write32(void *vctx, uint32_t offset, uint32_t val)
{
    (void)dpi_write32_checked(vctx, offset, val);
}

static uint64_t dpi_get_time(void *vctx)
{
    uint64_t cyc = 0u;
    (void)vctx;
    nma_dpi_sv_get_cycles(&cyc);
    return cyc;
}

static void dpi_delay_ticks(void *vctx, uint32_t ticks)
{
    nma_dpi_ctx_t *c = (nma_dpi_ctx_t *)vctx;
    if (c) c->poll_delay_cycles += ticks ? ticks : 1u;
    nma_dpi_sv_wait_cycles(ticks ? ticks : 1u);
}

/* Note: axi_memory_model aliases high 64-bit addresses onto its low word array. */
static int dpi_ddr_map(void *ctx, uint64_t addr, uint64_t bytes, uint64_t *canonical)
{
    uint64_t off = (uint32_t)addr;
    (void)ctx;
    if (!canonical || (addr >> 32) > 1u || off > 0x80000u ||
        !bytes || bytes > 0x80000u - off) return -1;
    *canonical = off;
    return 0;
}

static int dpi_ddr_write(void *vctx, uint64_t addr, const void *src, size_t bytes)
{
    const uint8_t *p = (const uint8_t *)src;
    size_t i;
    (void)vctx;
    if ((addr & 3u) != 0u || (bytes & 3u) != 0u ||
        (addr >> 32) > 1u || (uint32_t)addr > 0x80000u ||
        bytes > 0x80000u - (uint32_t)addr)
        return -1;
    for (i = 0u; i < bytes; i += 4u) {
        uint32_t w = (uint32_t)p[i] |
                     ((uint32_t)p[i + 1u] << 8) |
                     ((uint32_t)p[i + 2u] << 16) |
                     ((uint32_t)p[i + 3u] << 24);
        uint32_t word_addr = (uint32_t)(((addr + i) & 0x0007ffffULL) >> 2);
        nma_dpi_sv_ddr_write32(word_addr, w);
    }
    return 0;
}

static int dpi_ddr_read(void *vctx, uint64_t addr, void *dst, size_t bytes)
{
    uint8_t *p = (uint8_t *)dst;
    size_t i;
    (void)vctx;
    if ((addr & 3u) != 0u || (bytes & 3u) != 0u ||
        (addr >> 32) > 1u || (uint32_t)addr > 0x80000u ||
        bytes > 0x80000u - (uint32_t)addr)
        return -1;
    for (i = 0u; i < bytes; i += 4u) {
        uint32_t w = 0u;
        uint32_t word_addr = (uint32_t)(((addr + i) & 0x0007ffffULL) >> 2);
        nma_dpi_sv_ddr_read32(word_addr, &w);
        p[i]      = (uint8_t)(w & 0xffu);
        p[i + 1u] = (uint8_t)((w >> 8) & 0xffu);
        p[i + 2u] = (uint8_t)((w >> 16) & 0xffu);
        p[i + 3u] = (uint8_t)((w >> 24) & 0xffu);
    }
    return 0;
}

static int dpi_hw_reset(void *vctx, uint32_t hold_cycles, int reset_ddr)
{
    (void)vctx;
    nma_dpi_sv_hw_reset(hold_cycles ? hold_cycles : 8u, reset_ddr ? 1u : 0u);
    return 0;
}

void nma_hal_dpi_init(nma_dpi_ctx_t *ctx, nma_hal_t *hal)
{
    if (ctx)
        memset(ctx, 0, sizeof(*ctx));
    memset(hal, 0, sizeof(*hal));
    hal->ctx             = ctx;
    hal->read32          = dpi_read32;
    hal->write32         = dpi_write32;
    hal->read32_checked  = dpi_read32_checked;
    hal->write32_checked = dpi_write32_checked;
    hal->get_time        = dpi_get_time;
    hal->delay_ticks     = dpi_delay_ticks;
    hal->ddr_map = dpi_ddr_map;
    hal->ddr_write       = dpi_ddr_write;
    hal->ddr_read        = dpi_ddr_read;
    hal->hw_reset        = dpi_hw_reset;
}
