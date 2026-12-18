#include "nma_runtime.h"

nma_status_t nma_spad_alloc_init(nma_spad_alloc_t *alloc, const nma_dev_t *dev)
{
    uint32_t reserved_end = 0u;
    uint32_t cpl_end;
    if (!alloc || !dev || !dev->initialized)
        return NMA_ERR_INVAL;

    if (!dev->cfg.cmdq_external) {
        uint32_t cmd_end = (uint32_t)dev->cfg.cmdq_base +
                           dev->cfg.cmdq_size * NMA_DESC_BYTES;
        if (cmd_end > reserved_end)
            reserved_end = cmd_end;
    }
    cpl_end = dev->cfg.cplq_base + dev->cfg.cplq_size * NMA_COMPLETION_BYTES;
    if (cpl_end > reserved_end)
        reserved_end = cpl_end;

    /* Align arena start to 64 bytes */
    reserved_end = (reserved_end + 63u) & ~63u;
    if (reserved_end >= dev->caps.spad_bytes)
        return NMA_ERR_RANGE;

    alloc->base      = reserved_end;
    alloc->limit     = dev->caps.spad_bytes;
    alloc->cursor    = reserved_end;
    alloc->highwater = reserved_end;
    return NMA_OK;
}

nma_status_t nma_spad_alloc_bytes(nma_spad_alloc_t *alloc, uint32_t bytes,
                                  uint32_t align, uint32_t *out_addr)
{
    uint32_t aligned;
    uint32_t eff_align = (align < 4u) ? 4u : align;
    if (!alloc || !out_addr || bytes == 0u)
        return NMA_ERR_INVAL;
    if ((eff_align & (eff_align - 1u)) != 0u)
        return NMA_ERR_INVAL;

    aligned = (alloc->cursor + eff_align - 1u) & ~(eff_align - 1u);
    if (aligned < alloc->cursor || (uint64_t)aligned + (uint64_t)bytes > (uint64_t)alloc->limit)
        return NMA_ERR_RANGE;

    *out_addr = aligned;
    alloc->cursor = aligned + bytes;
    if (alloc->cursor > alloc->highwater)
        alloc->highwater = alloc->cursor;
    return NMA_OK;
}

uint32_t nma_spad_alloc_mark(const nma_spad_alloc_t *alloc)
{
    return alloc ? alloc->cursor : 0u;
}

void nma_spad_alloc_release(nma_spad_alloc_t *alloc, uint32_t mark)
{
    if (!alloc)
        return;
    if (mark >= alloc->base && mark <= alloc->cursor)
        alloc->cursor = mark;
}

uint32_t nma_spad_alloc_free_bytes(const nma_spad_alloc_t *alloc)
{
    if (!alloc || alloc->cursor >= alloc->limit)
        return 0u;
    return alloc->limit - alloc->cursor;
}
