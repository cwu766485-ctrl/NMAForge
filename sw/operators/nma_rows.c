#include "nma_rows.h"
#ifdef NMA_PHASE13

enum { ROWS = 16, LN_COLS = 64, SM_COLS = 16 };

int nma_rows_mode = 0;
unsigned nma_ln_groups;
unsigned nma_sm_groups;

int nma_rows_enabled(const nma_rt_ctx_t *rt, int minimum_mode,
                     uint32_t rows, uint32_t cols)
{
    uint32_t bytes;
    uint32_t objects;
    if (nma_rows_mode < minimum_mode || rows != ROWS ||
        (cols != LN_COLS && cols != SM_COLS) || !rt || !rt->dev ||
        rt->mode != NMA_RT_M3 || rt->dev->recovery_required ||
        !rt->dev->initialized || !rt->dev->caps.has_tensor_sfu ||
        rt->policy == NMA_POLICY_CPU_ONLY || rt->spad.fault ||
        rt->spad.generation != rt->dev->generation ||
        rt->dev->cfg.cmdq_size <= ROWS || rt->dev->cfg.cplq_size <= ROWS ||
        rt->batch_size < ROWS)
        return 0;

    objects = cols == LN_COLS ? 5u : 3u;
    bytes = ROWS * cols * (2u * (uint32_t)sizeof(int32_t) + (uint32_t)sizeof(int8_t));
    if (cols == LN_COLS)
        bytes += 2u * cols * (uint32_t)sizeof(int32_t);
    /* Allow for leading alignment and both guard words per object. */
    return rt->spad.count <= NMA_SPAD_MAX_OBJECTS - objects &&
           nma_spad_alloc_free_bytes(&rt->spad) >= bytes + objects * 23u;
}

static nma_status_t run_rows(nma_rt_ctx_t *rt, uint8_t op, uint32_t cols,
                             const int32_t *src, const int32_t *gamma,
                             const int32_t *beta, int32_t *q15_out,
                             int8_t *i8_out, uint8_t shift)
{
    nma_desc_t desc[ROWS];
    uint32_t sp_src, sp_q15, sp_i8, sp_gamma = 0u, sp_beta = 0u;
    uint32_t mark = nma_spad_alloc_mark(&rt->spad);
    uint32_t stride = cols * (uint32_t)sizeof(int32_t);
    uint32_t elements = ROWS * cols;
    uint32_t bytes = ROWS * stride;
    uint8_t flags = beta ? NMA_DESC_F_BIAS : 0u;
    nma_status_t st;

    st = nma_spad_alloc_bytes(&rt->spad, bytes, 16u, &sp_src);
    if (st == NMA_OK)
        st = nma_spad_alloc_bytes(&rt->spad, bytes, 16u, &sp_q15);
    if (st == NMA_OK && gamma)
        st = nma_spad_alloc_bytes(&rt->spad, stride, 16u, &sp_gamma);
    if (st == NMA_OK && beta)
        st = nma_spad_alloc_bytes(&rt->spad, stride, 16u, &sp_beta);
    if (st == NMA_OK && i8_out)
        st = nma_spad_alloc_bytes(&rt->spad, elements, 16u, &sp_i8);
    if (st == NMA_OK)
        st = nma_rt_stage_to_spad(rt, src, sp_src, bytes);
    if (st == NMA_OK && gamma)
        st = nma_rt_stage_to_spad(rt, gamma, sp_gamma, stride);
    if (st == NMA_OK && beta)
        st = nma_rt_stage_to_spad(rt, beta, sp_beta, stride);
    if (st != NMA_OK)
        goto cleanup;

    for (uint32_t row = 0u; row < ROWS; ++row) {
        uint32_t aux0 = op == NMA_OP_CAUSAL_SOFTMAX_Q15 ? row : 0u;
        if (op == NMA_OP_LAYERNORM_Q15)
            aux0 = 1u;
        nma_desc_init_compute(&desc[row], op, 0u, sp_src + row * stride,
                              sp_gamma, sp_beta, sp_q15 + row * stride,
                              1u, 1u, (uint16_t)cols, flags, 0u, 0u, aux0,
                              0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    }
    st = nma_rt_submit_wait(rt, desc, ROWS);
    if (st != NMA_OK)
        goto cleanup;

    if (i8_out) {
        /* The rows have retired, so their SPAD output is ready for requant. */
        nma_desc_init_compute(&desc[0], NMA_OP_REQUANT_I8, 0u, sp_q15, 0u, 0u,
                              sp_i8, 1u, 1u, (uint16_t)elements,
                              NMA_DESC_F_PACK_I8 | NMA_DESC_F_SFU_LUT_OR_RND,
                              shift, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        st = nma_rt_submit_wait(rt, desc, 1u);
        if (st == NMA_OK)
            st = nma_rt_read_from_spad(rt, sp_i8, i8_out, elements);
    } else {
        st = nma_rt_read_from_spad(rt, sp_q15, q15_out, bytes);
    }

cleanup:
    if (rt->dev->recovery_required) rt->spad.fault = 1;
    nma_spad_alloc_release(&rt->spad, mark);
    if (st == NMA_OK && rt->spad.fault)
        st = NMA_ERR_HW_ERROR;
    if (st == NMA_OK) {
        uint32_t ops = ROWS + (i8_out != NULL);
        rt->stats.hw_ops += ops;
        rt->stats.tiles_executed += ops;
        if (i8_out)
            rt->stats.intermediate_bytes_saved += 2u * bytes;
    }
    return st;
}

nma_status_t nma_rows_layernorm(nma_rt_ctx_t *rt, const int32_t *x,
                                const int32_t *gamma, const int32_t *beta,
                                int32_t *q15_out, int8_t *i8_out)
{
    nma_status_t st;
    if (!x || !gamma || (!!q15_out == !!i8_out))
        return NMA_ERR_INVAL;
    if (!nma_rows_enabled(rt, 1, ROWS, LN_COLS))
        return NMA_ERR_UNSUPPORTED;
    st = run_rows(rt, NMA_OP_LAYERNORM_Q15, LN_COLS, x, gamma, beta,
                  q15_out, i8_out, 1u);
    if (st == NMA_OK)
        ++nma_ln_groups;
    return st;
}

nma_status_t nma_rows_softmax(nma_rt_ctx_t *rt, const int32_t *scores,
                              int8_t *prob_i8, int causal)
{
    nma_status_t st;
    if (!scores || !prob_i8)
        return NMA_ERR_INVAL;
    if (!nma_rows_enabled(rt, 2, ROWS, SM_COLS))
        return NMA_ERR_UNSUPPORTED;
    st = run_rows(rt, causal ? NMA_OP_CAUSAL_SOFTMAX_Q15 : NMA_OP_SOFTMAX_Q15,
                  SM_COLS, scores, NULL, NULL, NULL, prob_i8, 9u);
    if (st == NMA_OK)
        ++nma_sm_groups;
    return st;
}
#endif
