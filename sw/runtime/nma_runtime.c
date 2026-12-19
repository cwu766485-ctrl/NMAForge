#include "nma_runtime.h"
#include <string.h>
#include <stdlib.h>

nma_status_t nma_rt_init(nma_rt_ctx_t *rt, nma_dev_t *dev, nma_exec_policy_t policy)
{
    nma_status_t st;
    if (!rt || !dev || !dev->initialized)
        return NMA_ERR_INVAL;
    memset(rt, 0, sizeof(*rt));
    rt->dev           = dev;
    rt->policy        = policy;
    rt->timeout_ticks = 200000u;
    rt->batch_size = 1u;
    rt->check_alloc_bounds = 1u;
    st = nma_spad_alloc_init(&rt->spad, dev);
    return st;
}

nma_status_t nma_rt_configure(nma_rt_ctx_t *rt, nma_rt_mode_t mode,
                             uint32_t threshold, uint32_t batch_size,
                             uint64_t ddr_base, uint32_t ddr_size)
{
    if (!rt || !rt->dev || mode > NMA_RT_M4 || !batch_size || batch_size > 64u ||
        rt->spad.count || rt->spad.fault || rt->spad.generation != rt->dev->generation) return NMA_ERR_INVAL;
    if (mode != NMA_RT_M0 && (!threshold || !ddr_size || (ddr_base & 15u) ||
        (ddr_size & 15u) || ddr_base > UINT64_MAX - ddr_size ||
        !rt->dev->hal->ddr_write || !rt->dev->hal->ddr_read)) return NMA_ERR_INVAL;
    if (mode != NMA_RT_M0) {
        uint64_t workspace = ddr_base, cmdq = rt->dev->cfg.cmdq_base;
        uint64_t len = (uint64_t)rt->dev->cfg.cmdq_size * NMA_DESC_BYTES;
        if (rt->dev->hal->ddr_map) {
            if (rt->dev->hal->ddr_map(rt->dev->hal->ctx, ddr_base, ddr_size, &workspace) != 0)
                return NMA_ERR_RANGE;
            if (rt->dev->cfg.cmdq_external &&
                rt->dev->hal->ddr_map(rt->dev->hal->ctx, cmdq, len, &cmdq) != 0)
                return NMA_ERR_RANGE;
        }
        if (rt->dev->cfg.cmdq_external &&
            (workspace <= cmdq ? cmdq - workspace < ddr_size : workspace - cmdq < len))
            return NMA_ERR_RANGE;
    }
    rt->mode = mode;
    rt->dma_threshold = threshold;
    rt->batch_size = batch_size;
    rt->ddr_base = ddr_base;
    rt->ddr_size = ddr_size;
    rt->ddr_cursor = 0;
    return NMA_OK;
}

nma_status_t nma_rt_set_gemm_policy(nma_rt_ctx_t *rt, nma_gemm_policy_t policy)
{
    if (!rt || !rt->dev || (unsigned)policy > NMA_GEMM_AUTO)
        return NMA_ERR_INVAL;
    if (rt->spad.count || rt->spad.fault || rt->dev->recovery_required ||
        rt->spad.generation != rt->dev->generation)
        return NMA_ERR_STATE;
    for (size_t i = 0; i < sizeof(rt->dev->pending_ids); ++i)
        if (rt->dev->pending_ids[i]) return NMA_ERR_BUSY;
    rt->gemm_policy = policy;
    return NMA_OK;
}

static uint64_t rt_now(const nma_rt_ctx_t *rt)
{
    return rt->dev->hal->get_time ? rt->dev->hal->get_time(rt->dev->hal->ctx) : 0u;
}

nma_status_t nma_rt_ddr_alloc(nma_rt_ctx_t *rt, uint32_t bytes, uint64_t *addr)
{
    uint64_t end;
    if (!rt || !rt->dev || !bytes || !addr) return NMA_ERR_INVAL;
    if (rt->spad.fault || rt->spad.generation != rt->dev->generation) return NMA_ERR_STATE;
    end = (uint64_t)rt->ddr_cursor + (((uint64_t)bytes + 15u) & ~UINT64_C(15));
    if (end > rt->ddr_size) return NMA_ERR_RANGE;
    *addr = rt->ddr_base + rt->ddr_cursor;
    rt->ddr_cursor = (uint32_t)end;
    if (end > rt->stats.ddr_highwater) rt->stats.ddr_highwater = (uint32_t)end;
    return NMA_OK;
}

nma_status_t nma_rt_ddr_write(nma_rt_ctx_t *rt, uint64_t addr, const void *src, uint32_t bytes)
{
    uint64_t t;
    int rc;
    if (!rt || !rt->dev || !src || !bytes || !rt->dev->hal->ddr_write) return NMA_ERR_INVAL;
    if (rt->spad.fault || rt->spad.generation != rt->dev->generation) return NMA_ERR_STATE;
    t = rt_now(rt);
    if (addr < rt->ddr_base || addr - rt->ddr_base > rt->ddr_cursor ||
        bytes > rt->ddr_cursor - (addr - rt->ddr_base)) return NMA_ERR_RANGE;
    rc = rt->dev->hal->ddr_write(rt->dev->hal->ctx, addr, src, bytes);
    if (!rc && rt->dev->hal->cache_flush)
        rt->dev->hal->cache_flush(rt->dev->hal->ctx, addr, bytes);
    rt->stats.ddr_host_ticks += rt_now(rt) - t;
    if (rc) return NMA_ERR_BUS;
    rt->stats.ddr_host_bytes_in += bytes;
    return NMA_OK;
}

nma_status_t nma_rt_ddr_read(nma_rt_ctx_t *rt, uint64_t addr, void *dst, uint32_t bytes)
{
    uint64_t t;
    int rc;
    if (!rt || !rt->dev || !dst || !bytes || !rt->dev->hal->ddr_read) return NMA_ERR_INVAL;
    if (rt->spad.fault || rt->spad.generation != rt->dev->generation) return NMA_ERR_STATE;
    t = rt_now(rt);
    if (addr < rt->ddr_base || addr - rt->ddr_base > rt->ddr_cursor ||
        bytes > rt->ddr_cursor - (addr - rt->ddr_base)) return NMA_ERR_RANGE;
    if (rt->dev->hal->cache_invalidate)
        rt->dev->hal->cache_invalidate(rt->dev->hal->ctx, addr, bytes);
    rc = rt->dev->hal->ddr_read(rt->dev->hal->ctx, addr, dst, bytes);
    rt->stats.ddr_host_ticks += rt_now(rt) - t;
    if (rc) return NMA_ERR_BUS;
    rt->stats.ddr_host_bytes_out += bytes;
    return NMA_OK;
}

static nma_status_t dma_stage(nma_rt_ctx_t *rt, void *data, uint32_t spad, uint32_t bytes, int store)
{
    uint32_t mark = rt->ddr_cursor;
    uint32_t padded = (bytes + 3u) & ~3u;
    uint32_t ext_bytes = (padded + 15u) & ~15u;
    uint64_t addr;
    nma_status_t st;
    uint8_t *buf = calloc(ext_bytes, 1u);
    if (!buf) return NMA_ERR_RANGE;
    st = nma_rt_ddr_alloc(rt, ext_bytes, &addr);
    if (st == NMA_OK && !store) {
        memcpy(buf, data, bytes);
        st = nma_rt_ddr_write(rt, addr, buf, ext_bytes);
    }
    if (st == NMA_OK && store && rt->dev->hal->cache_flush)
        rt->dev->hal->cache_flush(rt->dev->hal->ctx, addr, ext_bytes);
    if (st == NMA_OK)
        st = store ? nma_dma_store(rt->dev, spad, addr, padded / 4u, rt->timeout_ticks) :
                     nma_dma_load(rt->dev, addr, spad, padded / 4u, rt->timeout_ticks);
    if (st == NMA_OK && store) {
        st = nma_rt_ddr_read(rt, addr, buf, padded);
        if (st == NMA_OK) memcpy(data, buf, bytes);
    }
    if (st == NMA_OK) rt->ddr_cursor = mark;
    else rt->spad.fault = 1; /* Quarantine both buffers until device recovery. */
    free(buf);
    return st;
}

nma_status_t nma_rt_submit_wait(nma_rt_ctx_t *rt, const nma_desc_t *descs, uint32_t count)
{
    uint16_t ids[64];
    nma_completion_t cpls[64];
    uint32_t i;
    nma_status_t st;
    if (!rt || !rt->dev || !descs || !count || count > 64u) return NMA_ERR_INVAL;
    if (rt->spad.fault || rt->spad.generation != rt->dev->generation) return NMA_ERR_STATE;
    for (i = 0; i < sizeof(rt->dev->pending_ids); ++i)
        if (rt->dev->pending_ids[i]) return NMA_ERR_BUSY;
    st = nma_submit_batch(rt->dev, descs, count, ids);
    if (st != NMA_OK) {
        if (rt->dev->recovery_required) rt->spad.fault = 1;
        return st;
    }
    rt->stats.descriptors += count;
    st = nma_wait_all(rt->dev, count, cpls, rt->timeout_ticks);
    rt->stats.completions += rt->dev->last_wait_count;
    for (i = 0; i < rt->dev->last_wait_count; ++i)
        if (cpls[i].task_id != ids[i]) st = NMA_ERR_HW_ERROR;
    if (st != NMA_OK) rt->spad.fault = 1;
    return st;
}

void nma_rt_reset_stats(nma_rt_ctx_t *rt)
{
    if (rt)
        memset(&rt->stats, 0, sizeof(rt->stats));
}

nma_status_t nma_rt_stage_to_spad(nma_rt_ctx_t *rt, const void *src,
                                  uint32_t spad_addr, uint32_t bytes)
{
    nma_status_t st;
    uint32_t padded = (bytes + 3u) & ~3u;
    if (!rt || !rt->dev || !src || bytes == 0u)
        return NMA_ERR_INVAL;
    if (padded < bytes || rt->spad.fault || rt->spad.generation != rt->dev->generation ||
        (rt->check_alloc_bounds && !nma_spad_alloc_contains(&rt->spad, spad_addr, bytes)))
        return NMA_ERR_RANGE;
    if (rt->mode != NMA_RT_M0 && bytes >= rt->dma_threshold && padded / 4u <= 65535u)
        return dma_stage(rt, (void *)src, spad_addr, bytes, 0);
    if (padded == bytes) {
        st = nma_spad_write(rt->dev, spad_addr, src, bytes);
    } else {
        uint8_t tail[4] = { 0u, 0u, 0u, 0u };
        uint32_t full = bytes & ~3u;
        uint32_t rem  = bytes & 3u;
        st = NMA_OK;
        if (full > 0u)
            st = nma_spad_write(rt->dev, spad_addr, src, full);
        if (st == NMA_OK && rem > 0u) {
            memcpy(tail, (const uint8_t *)src + full, rem);
            st = nma_spad_write(rt->dev, spad_addr + full, tail, 4u);
        }
    }
    if (st == NMA_OK)
        rt->stats.mmio_bytes_in += bytes;
    return st;
}

nma_status_t nma_rt_read_from_spad(nma_rt_ctx_t *rt, uint32_t spad_addr,
                                   void *dst, uint32_t bytes)
{
    nma_status_t st;
    uint32_t full = bytes & ~3u;
    uint32_t rem  = bytes & 3u;
    if (!rt || !rt->dev || !dst || bytes == 0u)
        return NMA_ERR_INVAL;
    if (rt->spad.fault || rt->spad.generation != rt->dev->generation ||
        (rt->check_alloc_bounds && !nma_spad_alloc_contains(&rt->spad, spad_addr, bytes)))
        return NMA_ERR_RANGE;
    if (rt->mode != NMA_RT_M0 && bytes >= rt->dma_threshold && bytes <= 65535u * 4u)
        return dma_stage(rt, dst, spad_addr, bytes, 1);
    st = NMA_OK;
    if (full > 0u)
        st = nma_spad_read(rt->dev, spad_addr, dst, full);
    if (st == NMA_OK && rem > 0u) {
        uint8_t tail[4] = { 0u, 0u, 0u, 0u };
        st = nma_spad_read(rt->dev, spad_addr + full, tail, 4u);
        if (st == NMA_OK)
            memcpy((uint8_t *)dst + full, tail, rem);
    }
    if (st == NMA_OK)
        rt->stats.mmio_bytes_out += bytes;
    return st;
}

void nma_rt_graph_init(nma_rt_graph_t *g)
{
    if (!g)
        return;
    memset(g, 0, sizeof(*g));
    g->next_event_bit = 0u;
}

uint16_t nma_rt_graph_alloc_event(nma_rt_graph_t *g)
{
    uint16_t bit;
    if (!g || g->next_event_bit >= 16u)
        return 0u;
    bit = (uint16_t)(1u << g->next_event_bit++);
    return bit;
}

nma_status_t nma_rt_graph_add(nma_rt_graph_t *g, const nma_desc_t *desc,
                              uint16_t wait_mask, uint16_t signal_mask,
                              uint16_t clear_mask)
{
    nma_desc_t tmp;
    if (!g || !desc)
        return NMA_ERR_INVAL;
    if (g->count >= NMA_RT_MAX_GRAPH_NODES)
        return NMA_ERR_RANGE;
    tmp = *desc;
    nma_desc_set_events(&tmp, wait_mask, signal_mask, clear_mask);
    g->descs[g->count++] = tmp;
    return NMA_OK;
}

nma_status_t nma_rt_graph_run(nma_rt_ctx_t *rt, const nma_rt_graph_t *g)
{
    uint32_t idx = 0u, max_batch, hw_events;
    uint16_t live = 0u;
    uint16_t owned;
    if (!rt || !rt->dev || !g || g->next_event_bit > 16u || g->count > NMA_RT_MAX_GRAPH_NODES)
        return NMA_ERR_INVAL;
    if (!g->count) return NMA_OK;
    owned = (uint16_t)((1u << g->next_event_bit) - 1u);
    /* A graph owns only the events it allocated. No signal may replace a
     * live owner, and every local event must be consumed before graph return. */
    if (nma_reg_read(rt->dev, NMA_REG_EVENT_STATUS, &hw_events) != NMA_OK ||
        (hw_events & owned)) return NMA_ERR_STATE;
    for (idx = 0; idx < g->count; ++idx) {
        uint16_t wait = (uint16_t)g->descs[idx].word[14];
        uint16_t signal = (uint16_t)(g->descs[idx].word[14] >> 16);
        uint16_t clear = (uint16_t)(g->descs[idx].word[15] >> 16);
        if (((wait | signal | clear) & (uint16_t)~owned) ||
            (wait & (uint16_t)~live) || (clear & (uint16_t)~live))
            return NMA_ERR_INVAL;
        live &= (uint16_t)~clear;
        if (live & signal) return NMA_ERR_BUSY;
        live |= signal;
    }
    if (live) return NMA_ERR_INVAL;
    max_batch = rt->dev->cfg.cmdq_size - 1u;
    if (rt->dev->cfg.cplq_size - 1u < max_batch) max_batch = rt->dev->cfg.cplq_size - 1u;
    if (max_batch > 64u) max_batch = 64u;
    if (rt->mode >= NMA_RT_M2 && rt->batch_size < max_batch) max_batch = rt->batch_size;
    if (!max_batch) return NMA_ERR_INVAL;
    idx = 0u;
    while (idx < g->count) {
        uint32_t chunk = g->count - idx;
        nma_status_t st;
        if (chunk > max_batch) chunk = max_batch;
        st = nma_rt_submit_wait(rt, &g->descs[idx], chunk);
        if (st != NMA_OK) return st;
        idx += chunk;
    }
    if (nma_reg_read(rt->dev, NMA_REG_EVENT_STATUS, &hw_events) != NMA_OK ||
        (hw_events & owned)) {
        rt->spad.fault = 1;
        return NMA_ERR_STATE;
    }
    rt->stats.hw_ops += g->count;
    return NMA_OK;
}
