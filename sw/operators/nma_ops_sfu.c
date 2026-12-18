#include "nma_operators.h"
#include "nma_golden.h"

static nma_status_t run_sfu_op(
    nma_rt_ctx_t *rt, uint8_t op,
    const int32_t *src0, const int32_t *src1, const int32_t *bias,
    int32_t *dst, uint32_t len, uint8_t flags, uint8_t shift, uint32_t aux0)
{
    uint32_t mark;
    uint32_t sp0, sp1 = 0u, spb = 0u, spd;
    nma_desc_t desc;
    nma_completion_t cpl;
    uint16_t tid = 0u;
    nma_status_t st;

    if (!rt || !src0 || !dst || len == 0u || len > 65535u)
        return NMA_ERR_INVAL;

    mark = nma_spad_alloc_mark(&rt->spad);
    if (nma_spad_alloc_bytes(&rt->spad, len * 4u, 16u, &sp0) != NMA_OK ||
        (src1 && nma_spad_alloc_bytes(&rt->spad, len * 4u, 16u, &sp1) != NMA_OK) ||
        (bias && nma_spad_alloc_bytes(&rt->spad, len * 4u, 16u, &spb) != NMA_OK) ||
        nma_spad_alloc_bytes(&rt->spad, len * 4u, 16u, &spd) != NMA_OK) {
        nma_spad_alloc_release(&rt->spad, mark);
        return NMA_ERR_RANGE;
    }

    st = nma_rt_stage_to_spad(rt, src0, sp0, len * 4u);
    if (st == NMA_OK && src1) st = nma_rt_stage_to_spad(rt, src1, sp1, len * 4u);
    if (st == NMA_OK && bias) st = nma_rt_stage_to_spad(rt, bias, spb, len * 4u);
    if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }

    nma_desc_init_compute(&desc, op, 0u, sp0, sp1, spb, spd,
                          1u, 1u, (uint16_t)len, flags, shift, 0u, aux0,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    st = nma_submit(rt->dev, &desc, &tid);
    if (st == NMA_OK) st = nma_wait(rt->dev, tid, &cpl, rt->timeout_ticks);
    if (st == NMA_OK) st = nma_rt_read_from_spad(rt, spd, dst, len * 4u);
    if (st == NMA_OK) {
        rt->stats.hw_ops++;
        rt->stats.tiles_executed++;
    }
    nma_spad_alloc_release(&rt->spad, mark);
    return st;
}

static int can_hw_sfu(const nma_rt_ctx_t *rt, uint32_t len)
{
    return (rt->policy != NMA_POLICY_CPU_ONLY) &&
           rt->dev && rt->dev->initialized &&
           rt->dev->caps.has_tensor_sfu && (len > 0u) && (len <= 1024u);
}

nma_status_t nma_op_sfu_softmax(
    nma_rt_ctx_t *rt, const int32_t *scores_q88, int32_t *out_q15, uint32_t len)
{
    if (!rt || !scores_q88 || !out_q15 || len == 0u) return NMA_ERR_INVAL;
    if (!can_hw_sfu(rt, len) || len > 256u) {
        if (rt->policy == NMA_POLICY_HW_ONLY) return NMA_ERR_UNSUPPORTED;
        nma_golden_softmax_q15(scores_q88, out_q15, len);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }
    return run_sfu_op(rt, NMA_OP_SOFTMAX_Q15, scores_q88, NULL, NULL,
                      out_q15, len, 0u, 0u, 0u);
}

nma_status_t nma_op_sfu_causal_softmax(
    nma_rt_ctx_t *rt, const int32_t *scores_q88, int32_t *out_q15,
    uint32_t len, uint32_t query_idx)
{
    if (!rt || !scores_q88 || !out_q15 || len == 0u || query_idx >= len)
        return NMA_ERR_INVAL;
    if (!can_hw_sfu(rt, len) || len > 256u) {
        if (rt->policy == NMA_POLICY_HW_ONLY) return NMA_ERR_UNSUPPORTED;
        nma_golden_causal_softmax_q15(scores_q88, out_q15, len, query_idx);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }
    return run_sfu_op(rt, NMA_OP_CAUSAL_SOFTMAX_Q15, scores_q88, NULL, NULL,
                      out_q15, len, 0u, 0u, query_idx);
}

nma_status_t nma_op_sfu_rmsnorm(
    nma_rt_ctx_t *rt, const int32_t *x, const int32_t *gamma_q15,
    int32_t *out, uint32_t len, int32_t eps)
{
    if (!rt || !x || !gamma_q15 || !out || len == 0u) return NMA_ERR_INVAL;
    if (!can_hw_sfu(rt, len)) {
        if (rt->policy == NMA_POLICY_HW_ONLY) return NMA_ERR_UNSUPPORTED;
        nma_golden_rmsnorm_q15(x, gamma_q15, out, len, eps);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }
    return run_sfu_op(rt, NMA_OP_RMSNORM_Q15, x, gamma_q15, NULL,
                      out, len, 0u, 0u, (uint32_t)eps);
}

nma_status_t nma_op_sfu_layernorm(
    nma_rt_ctx_t *rt, const int32_t *x, const int32_t *gamma_q15,
    const int32_t *beta, int32_t *out, uint32_t len, int32_t eps)
{
    if (!rt || !x || !gamma_q15 || !out || len == 0u) return NMA_ERR_INVAL;
    if (!can_hw_sfu(rt, len)) {
        if (rt->policy == NMA_POLICY_HW_ONLY) return NMA_ERR_UNSUPPORTED;
        nma_golden_layernorm_q15(x, gamma_q15, beta, out, len, eps);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }
    return run_sfu_op(rt, NMA_OP_LAYERNORM_Q15, x, gamma_q15, beta,
                      out, len, beta ? NMA_DESC_F_BIAS : 0u, 0u, (uint32_t)eps);
}

nma_status_t nma_op_sfu_residual(
    nma_rt_ctx_t *rt, const int32_t *x, const int32_t *y,
    int32_t *out, uint32_t len, uint8_t shift)
{
    if (!rt || !x || !y || !out || len == 0u) return NMA_ERR_INVAL;
    if (!can_hw_sfu(rt, len)) {
        if (rt->policy == NMA_POLICY_HW_ONLY) return NMA_ERR_UNSUPPORTED;
        nma_golden_residual_i32(x, y, out, len, shift);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }
    return run_sfu_op(rt, NMA_OP_RESIDUAL_I32, x, y, NULL,
                      out, len, 0u, shift, 0u);
}

nma_status_t nma_op_sfu_gelu(
    nma_rt_ctx_t *rt, const int32_t *x, int32_t *out, uint32_t len)
{
    if (!rt || !x || !out || len == 0u) return NMA_ERR_INVAL;
    if (!can_hw_sfu(rt, len)) {
        if (rt->policy == NMA_POLICY_HW_ONLY) return NMA_ERR_UNSUPPORTED;
        nma_golden_gelu_q8_8(x, out, len);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }
    return run_sfu_op(rt, NMA_OP_GELU_Q8_8, x, NULL, NULL,
                      out, len, 0u, 0u, 0u);
}

nma_status_t nma_op_sfu_silu(
    nma_rt_ctx_t *rt, const int32_t *x, int32_t *out, uint32_t len)
{
    if (!rt || !x || !out || len == 0u) return NMA_ERR_INVAL;
    if (!can_hw_sfu(rt, len)) {
        if (rt->policy == NMA_POLICY_HW_ONLY) return NMA_ERR_UNSUPPORTED;
        nma_golden_silu_q8_8(x, out, len);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }
    return run_sfu_op(rt, NMA_OP_SILU_Q8_8, x, NULL, NULL,
                      out, len, 0u, 0u, 0u);
}

nma_status_t nma_op_sfu_requant(
    nma_rt_ctx_t *rt, const int32_t *x, int8_t *out, uint32_t len,
    uint8_t shift, int round_nearest)
{
    uint32_t mark;
    uint32_t sp0, spd;
    int can_pack;
    nma_desc_t desc;
    nma_completion_t cpl;
    uint16_t tid = 0u;
    nma_status_t st;

    if (!rt || !x || !out || len == 0u) return NMA_ERR_INVAL;
    can_pack = can_hw_sfu(rt, len) && ((len & 3u) == 0u);
    if (!can_pack) {
        if (rt->policy == NMA_POLICY_HW_ONLY) return NMA_ERR_UNSUPPORTED;
        nma_golden_requant_i8(x, out, len, shift, round_nearest);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }

    mark = nma_spad_alloc_mark(&rt->spad);
    if (nma_spad_alloc_bytes(&rt->spad, len * 4u, 16u, &sp0) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, len, 16u, &spd) != NMA_OK) {
        nma_spad_alloc_release(&rt->spad, mark);
        return NMA_ERR_RANGE;
    }
    st = nma_rt_stage_to_spad(rt, x, sp0, len * 4u);
    if (st == NMA_OK) {
        uint8_t flags = (uint8_t)(NMA_DESC_F_PACK_I8 |
                                  (round_nearest ? NMA_DESC_F_SFU_LUT_OR_RND : 0u));
        nma_desc_init_compute(&desc, NMA_OP_REQUANT_I8, 0u, sp0, 0u, 0u, spd,
                              1u, 1u, (uint16_t)len, flags, shift, 0u, 0u,
                              0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        st = nma_submit(rt->dev, &desc, &tid);
        if (st == NMA_OK) st = nma_wait(rt->dev, tid, &cpl, rt->timeout_ticks);
        if (st == NMA_OK) st = nma_rt_read_from_spad(rt, spd, out, len);
    }
    if (st == NMA_OK) {
        rt->stats.hw_ops++;
        rt->stats.tiles_executed++;
    }
    nma_spad_alloc_release(&rt->spad, mark);
    return st;
}
