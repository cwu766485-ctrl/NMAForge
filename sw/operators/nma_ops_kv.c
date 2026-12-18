#include "nma_operators.h"

nma_status_t nma_op_kv_write(
    nma_rt_ctx_t *rt, const uint32_t *src_words, uint32_t cache_spad_base,
    uint16_t head_idx, uint16_t token_idx, uint16_t len_words,
    uint32_t token_stride, uint32_t head_stride)
{
    uint32_t mark, sp_src;
    uint32_t aux0 = ((uint32_t)head_idx << 16) | (uint32_t)token_idx;
    nma_desc_t desc;
    nma_completion_t cpl;
    uint16_t tid = 0u;
    nma_status_t st;

    if (!rt || !rt->dev || !src_words || len_words == 0u)
        return NMA_ERR_INVAL;
    if (rt->policy == NMA_POLICY_CPU_ONLY)
        return NMA_ERR_UNSUPPORTED;

    mark = nma_spad_alloc_mark(&rt->spad);
    if (nma_spad_alloc_bytes(&rt->spad, (uint32_t)len_words * 4u, 16u, &sp_src) != NMA_OK) {
        nma_spad_alloc_release(&rt->spad, mark);
        return NMA_ERR_RANGE;
    }

    st = nma_rt_stage_to_spad(rt, src_words, sp_src, (uint32_t)len_words * 4u);
    if (st == NMA_OK) {
        nma_desc_init_compute(&desc, NMA_OP_KV_WRITE, 0u, sp_src, 0u, 0u, cache_spad_base,
                              1u, 1u, len_words, 0u, 0u, 0u, aux0,
                              token_stride, head_stride, 0u, 1u, 1u, 0u, 0u, 0u);
        st = nma_submit(rt->dev, &desc, &tid);
        if (st == NMA_OK) st = nma_wait(rt->dev, tid, &cpl, rt->timeout_ticks);
    }
    if (st == NMA_OK) {
        rt->stats.hw_ops++;
        rt->stats.tiles_executed++;
    }
    nma_spad_alloc_release(&rt->spad, mark);
    return st;
}

nma_status_t nma_op_kv_read(
    nma_rt_ctx_t *rt, uint32_t cache_spad_base, uint32_t *dst_words,
    uint16_t head_idx, uint16_t token_idx, uint16_t len_words,
    uint32_t token_stride, uint32_t head_stride)
{
    uint32_t mark, sp_dst;
    uint32_t aux0 = ((uint32_t)head_idx << 16) | (uint32_t)token_idx;
    nma_desc_t desc;
    nma_completion_t cpl;
    uint16_t tid = 0u;
    nma_status_t st;

    if (!rt || !rt->dev || !dst_words || len_words == 0u)
        return NMA_ERR_INVAL;
    if (rt->policy == NMA_POLICY_CPU_ONLY)
        return NMA_ERR_UNSUPPORTED;

    mark = nma_spad_alloc_mark(&rt->spad);
    if (nma_spad_alloc_bytes(&rt->spad, (uint32_t)len_words * 4u, 16u, &sp_dst) != NMA_OK) {
        nma_spad_alloc_release(&rt->spad, mark);
        return NMA_ERR_RANGE;
    }

    nma_desc_init_compute(&desc, NMA_OP_KV_READ, 0u, cache_spad_base, 0u, 0u, sp_dst,
                          1u, 1u, len_words, 0u, 0u, 0u, aux0,
                          token_stride, head_stride, 0u, 1u, 1u, 0u, 0u, 0u);
    st = nma_submit(rt->dev, &desc, &tid);
    if (st == NMA_OK) st = nma_wait(rt->dev, tid, &cpl, rt->timeout_ticks);
    if (st == NMA_OK) st = nma_rt_read_from_spad(rt, sp_dst, dst_words, (uint32_t)len_words * 4u);
    if (st == NMA_OK) {
        rt->stats.hw_ops++;
        rt->stats.tiles_executed++;
    }
    nma_spad_alloc_release(&rt->spad, mark);
    return st;
}
