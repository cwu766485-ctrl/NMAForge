#include "nma_runtime.h"
#include <string.h>

nma_status_t nma_rt_init(nma_rt_ctx_t *rt, nma_dev_t *dev, nma_exec_policy_t policy)
{
    nma_status_t st;
    if (!rt || !dev || !dev->initialized)
        return NMA_ERR_INVAL;
    memset(rt, 0, sizeof(*rt));
    rt->dev           = dev;
    rt->policy        = policy;
    rt->timeout_ticks = 200000u;
    st = nma_spad_alloc_init(&rt->spad, dev);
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
    if (padded < bytes || (rt->check_alloc_bounds &&
        (spad_addr < rt->spad.base || (uint64_t)spad_addr + padded > rt->spad.cursor)))
        return NMA_ERR_RANGE;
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
    if (!g)
        return 0u;
    bit = (uint16_t)(1u << (g->next_event_bit & 15u));
    g->next_event_bit = (uint16_t)((g->next_event_bit + 1u) & 15u);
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
    uint32_t idx = 0u;
    uint32_t max_batch;
    if (!rt || !rt->dev || !g)
        return NMA_ERR_INVAL;
    if (g->count == 0u)
        return NMA_OK;

    max_batch = (rt->dev->cfg.cmdq_size - 1u);
    if (rt->dev->cfg.cplq_size - 1u < max_batch)
        max_batch = rt->dev->cfg.cplq_size - 1u;
    if (max_batch == 0u)
        return NMA_ERR_INVAL;

    while (idx < g->count) {
        uint32_t chunk = g->count - idx;
        nma_status_t st;
        if (chunk > max_batch)
            chunk = max_batch;
        st = nma_submit_batch(rt->dev, &g->descs[idx], chunk, NULL);
        if (st != NMA_OK)
            return st;
        st = nma_wait_all(rt->dev, chunk, NULL, rt->timeout_ticks);
        if (st != NMA_OK)
            return st;
        idx += chunk;
    }
    rt->stats.hw_ops += g->count;
    return NMA_OK;
}
