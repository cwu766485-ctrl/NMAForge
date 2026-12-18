#include "nma_operators.h"
#include "nma_golden.h"

#define FP_DOT_TILE_ELEMS 1024u

static nma_status_t run_fp_dot_common(
    nma_rt_ctx_t *rt, uint8_t op,
    const uint16_t *a, const uint16_t *b, uint32_t len, uint32_t *out_fp32_bits)
{
    uint32_t mark;
    uint32_t sp_a, sp_b, sp_dst;
    uint32_t off = 0u;
    uint32_t acc = 0u;
    int hw_ok;

    if (!rt || !a || !b || !out_fp32_bits || len == 0u)
        return NMA_ERR_INVAL;

    hw_ok = (rt->policy != NMA_POLICY_CPU_ONLY) &&
            rt->dev && rt->dev->initialized &&
            ((op == NMA_OP_FP16_DOT_ACC_FP32) ? rt->dev->caps.has_fp16
                                              : rt->dev->caps.has_bf16);

    if (!hw_ok) {
        if (rt->policy == NMA_POLICY_HW_ONLY)
            return NMA_ERR_UNSUPPORTED;
        *out_fp32_bits = (op == NMA_OP_FP16_DOT_ACC_FP32)
                             ? nma_golden_fp16_dot_fp32(a, b, len)
                             : nma_golden_bf16_dot_fp32(a, b, len);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }

    mark = nma_spad_alloc_mark(&rt->spad);
    if (nma_spad_alloc_bytes(&rt->spad, FP_DOT_TILE_ELEMS * 2u, 16u, &sp_a) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, FP_DOT_TILE_ELEMS * 2u, 16u, &sp_b) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, 4u, 16u, &sp_dst) != NMA_OK) {
        nma_spad_alloc_release(&rt->spad, mark);
        return NMA_ERR_RANGE;
    }

    while (off < len) {
        uint32_t chunk = (len - off < FP_DOT_TILE_ELEMS) ? (len - off) : FP_DOT_TILE_ELEMS;
        nma_desc_t desc;
        nma_completion_t cpl;
        uint16_t tid = 0u;
        uint32_t partial = 0u;
        nma_status_t st;

        st = nma_rt_stage_to_spad(rt, &a[off], sp_a, chunk * 2u);
        if (st == NMA_OK)
            st = nma_rt_stage_to_spad(rt, &b[off], sp_b, chunk * 2u);
        if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }

        nma_desc_init_fp_dot(&desc, op, 0u, sp_a, sp_b, sp_dst, (uint16_t)chunk, 0u, 0u, 0u);
        st = nma_submit(rt->dev, &desc, &tid);
        if (st == NMA_OK)
            st = nma_wait(rt->dev, tid, &cpl, rt->timeout_ticks);
        if (st == NMA_OK)
            st = nma_rt_read_from_spad(rt, sp_dst, &partial, 4u);
        if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }

        acc = (off == 0u) ? partial : nma_golden_fp32_add(acc, partial);
        rt->stats.tiles_executed++;
        off += chunk;
    }

    *out_fp32_bits = acc;
    rt->stats.hw_ops++;
    nma_spad_alloc_release(&rt->spad, mark);
    return NMA_OK;
}

nma_status_t nma_op_fp16_dot(
    nma_rt_ctx_t *rt,
    const uint16_t *a, const uint16_t *b, uint32_t len, uint32_t *out_fp32_bits)
{
    return run_fp_dot_common(rt, NMA_OP_FP16_DOT_ACC_FP32, a, b, len, out_fp32_bits);
}

nma_status_t nma_op_bf16_dot(
    nma_rt_ctx_t *rt,
    const uint16_t *a, const uint16_t *b, uint32_t len, uint32_t *out_fp32_bits)
{
    return run_fp_dot_common(rt, NMA_OP_BF16_DOT_ACC_FP32, a, b, len, out_fp32_bits);
}
