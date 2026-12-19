#include "nma_runtime.h"
#include <string.h>

#define SPAD_GUARD 0xc0de51adu

static uint64_t now(const nma_spad_alloc_t *a)
{
    return a->dev->hal->get_time ? a->dev->hal->get_time(a->dev->hal->ctx) : 0u;
}

nma_status_t nma_spad_alloc_init(nma_spad_alloc_t *alloc, nma_dev_t *dev)
{
    uint64_t reserved_end = 0u, cpl_end;
    if (!alloc || !dev || !dev->initialized)
        return NMA_ERR_INVAL;
    if (!dev->cfg.cmdq_external)
        reserved_end = dev->cfg.cmdq_base + (uint64_t)dev->cfg.cmdq_size * NMA_DESC_BYTES;
    cpl_end = dev->cfg.cplq_base + (uint64_t)dev->cfg.cplq_size * NMA_COMPLETION_BYTES;
    if (cpl_end > reserved_end) reserved_end = cpl_end;
    reserved_end = (reserved_end + 63u) & ~UINT64_C(63);
    if (reserved_end >= dev->caps.spad_bytes) return NMA_ERR_RANGE;
    memset(alloc, 0, sizeof(*alloc));
    alloc->dev = dev;
    alloc->generation = dev->generation;
    alloc->base = (uint32_t)reserved_end;
    alloc->limit = dev->caps.spad_bytes;
    alloc->cursor = alloc->base;
    alloc->highwater = alloc->base;
    return NMA_OK;
}

/* Shared address calculation for allocation and side-effect-free admission. */
static uint64_t allocation_end(uint64_t cursor, uint32_t bytes, uint32_t align,
                               uint32_t guard, uint64_t *aligned)
{
    *aligned = (cursor + guard + align - 1u) & ~((uint64_t)align - 1u);
    return *aligned + (((uint64_t)bytes + 3u) & ~UINT64_C(3)) + guard;
}

nma_status_t nma_spad_alloc_preflight(const nma_spad_alloc_t *a,
                                     const uint32_t *sizes, uint32_t count, uint32_t align)
{
    uint64_t cursor, aligned;
    uint32_t guard, eff_align = align < 4u ? 4u : align;
    if (!a || !a->dev || !sizes || !count || (eff_align & (eff_align - 1u)))
        return NMA_ERR_INVAL;
    if (a->fault || a->generation != a->dev->generation || a->dev->recovery_required)
        return NMA_ERR_STATE;
    if (a->count > NMA_SPAD_MAX_OBJECTS || count > NMA_SPAD_MAX_OBJECTS - a->count)
        return NMA_ERR_RANGE;
    cursor = a->cursor;
    guard = a->guards ? 4u : 0u;
    for (uint32_t i = 0; i < count; ++i) {
        if (!sizes[i]) return NMA_ERR_INVAL;
        cursor = allocation_end(cursor, sizes[i], eff_align, guard, &aligned);
        if (cursor > a->limit) return NMA_ERR_RANGE;
    }
    return NMA_OK;
}

nma_status_t nma_spad_alloc_bytes(nma_spad_alloc_t *a, uint32_t bytes,
                                  uint32_t align, uint32_t *out_addr)
{
    uint64_t aligned, end, padded;
    uint32_t guard = a && a->guards ? 4u : 0u;
    uint32_t eff_align = align < 4u ? 4u : align;
    if (!a || !out_addr || !bytes || (eff_align & (eff_align - 1u)))
        return NMA_ERR_INVAL;
    if (a->fault || a->generation != a->dev->generation)
        return NMA_ERR_STATE;
    if (a->count == NMA_SPAD_MAX_OBJECTS) return NMA_ERR_RANGE;
    padded = ((uint64_t)bytes + 3u) & ~UINT64_C(3);
    end = allocation_end(a->cursor, bytes, eff_align, guard, &aligned);
    if (end > a->limit) return NMA_ERR_RANGE;
    if (guard) {
        uint64_t t = now(a);
        nma_status_t st = nma_spad_write32(a->dev, (uint32_t)aligned - 4u, SPAD_GUARD);
        if (st == NMA_OK) st = nma_spad_write32(a->dev, (uint32_t)(end - guard), SPAD_GUARD);
        a->validation_ticks += now(a) - t;
        if (st != NMA_OK) { a->fault = 1; return st; }
    }
    a->objects[a->count++] = (nma_spad_object_t){(uint32_t)aligned, (uint32_t)padded, bytes, a->cursor};
    *out_addr = (uint32_t)aligned;
    a->cursor = (uint32_t)end;
    if (a->cursor > a->highwater) a->highwater = a->cursor;
    if (a->cursor > a->layer_highwater) a->layer_highwater = a->cursor;
    a->total_allocations++;
    if (a->trace) a->trace(a->trace_ctx, 1, *out_addr, (uint32_t)padded);
    return NMA_OK;
}

uint32_t nma_spad_alloc_mark(const nma_spad_alloc_t *a)
{
    return a ? a->cursor : 0u;
}

int nma_spad_alloc_contains(const nma_spad_alloc_t *a, uint32_t addr, uint32_t bytes)
{
    uint32_t i;
    if (!a || a->fault || a->generation != a->dev->generation) return 0;
    for (i = 0; i < a->count; ++i) {
        const nma_spad_object_t *obj = &a->objects[i];
        if (addr >= obj->start && (uint64_t)addr + bytes <= (uint64_t)obj->start + obj->logical_bytes)
            return 1;
    }
    return 0;
}

void nma_spad_alloc_release(nma_spad_alloc_t *a, uint32_t mark)
{
    uint32_t n;
    if (!a || a->fault) return;
    if (a->generation != a->dev->generation) { a->fault = 1; return; }
    if (mark == a->cursor) return;
    n = a->count;
    while (n && a->objects[n - 1u].previous_cursor >= mark) --n;
    if (n == a->count || a->objects[n].previous_cursor != mark) {
        a->fault = 1; return;
    }
    if (a->guards) {
        uint64_t t = now(a);
        uint32_t status, dma, i;
        if (nma_reg_read(a->dev, NMA_REG_STATUS, &status) != NMA_OK ||
            nma_reg_read(a->dev, NMA_REG_DMA_STATUS, &dma) != NMA_OK ||
            (status & NMA_STATUS_BUSY) || (dma & NMA_DMA_STATUS_BUSY)) {
            a->fault = 1;
        } else for (i = n; i < a->count; ++i) {
            uint32_t lo, hi;
            const nma_spad_object_t *obj = &a->objects[i];
            if (nma_spad_read32(a->dev, obj->start - 4u, &lo) != NMA_OK ||
                nma_spad_read32(a->dev, obj->start + obj->bytes, &hi) != NMA_OK ||
                lo != SPAD_GUARD || hi != SPAD_GUARD) {
                a->fault = 1;
                break;
            }
            a->guard_checks += 2u;
        }
        a->validation_ticks += now(a) - t;
        if (a->fault) return;
    }
    if (a->trace) {
        for (uint32_t i = n; i < a->count; ++i)
            a->trace(a->trace_ctx, 0, a->objects[i].start, a->objects[i].bytes);
    }
    a->count = n;
    a->cursor = mark;
}

uint32_t nma_spad_alloc_free_bytes(const nma_spad_alloc_t *a)
{
    if (!a || a->fault || a->cursor >= a->limit) return 0u;
    return a->limit - a->cursor;
}
