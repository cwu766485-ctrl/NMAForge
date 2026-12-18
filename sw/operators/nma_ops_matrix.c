#include "nma_operators.h"
#include "nma_golden.h"
#include <string.h>

#define GEMM_TILE_M 16u
#define GEMM_TILE_N 16u
#define GEMM_TILE_K 16u

nma_status_t nma_op_int8_gemm(
    nma_rt_ctx_t *rt,
    const int8_t *a, const int8_t *b, const int32_t *bias, int32_t *c,
    uint32_t m, uint32_t n, uint32_t k,
    uint8_t shift, uint8_t activation, int accumulate)
{
    uint32_t mark;
    uint32_t sp_a, sp_b, sp_bias = 0u, sp_c;
    uint32_t m0, n0, k0;
    int hw_ok;

    if (!rt || !a || !b || !c || m == 0u || n == 0u || k == 0u)
        return NMA_ERR_INVAL;

    hw_ok = (rt->policy != NMA_POLICY_CPU_ONLY) &&
            rt->dev && rt->dev->initialized &&
            rt->dev->caps.has_tensor_matrix &&
            ((m & 3u) == 0u) && ((n & 3u) == 0u) && ((k & 3u) == 0u) &&
            ((k <= GEMM_TILE_K) || (shift == 0u && activation == NMA_ACT_NONE && rt->dev->caps.has_gemm_acc));

    if (!hw_ok) {
        if (rt->policy == NMA_POLICY_HW_ONLY)
            return NMA_ERR_UNSUPPORTED;
        nma_golden_gemm_i8(a, b, bias, c, m, n, k, shift, activation, accumulate, c);
        rt->stats.cpu_fallback_ops++;
        rt->stats.gemm_cpu_macs += (uint64_t)m * n * k;
        return NMA_OK;
    }

    mark = nma_spad_alloc_mark(&rt->spad);
    if (nma_spad_alloc_bytes(&rt->spad, GEMM_TILE_M * GEMM_TILE_K, 16u, &sp_a) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, GEMM_TILE_K * GEMM_TILE_N, 16u, &sp_b) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, GEMM_TILE_M * GEMM_TILE_N * 4u, 16u, &sp_c) != NMA_OK ||
        (bias && nma_spad_alloc_bytes(&rt->spad, GEMM_TILE_N * 4u, 16u, &sp_bias) != NMA_OK)) {
        nma_spad_alloc_release(&rt->spad, mark);
        return NMA_ERR_RANGE;
    }

    for (m0 = 0u; m0 < m; m0 += GEMM_TILE_M) {
        uint32_t tm = (m - m0 < GEMM_TILE_M) ? (m - m0) : GEMM_TILE_M;
        for (n0 = 0u; n0 < n; n0 += GEMM_TILE_N) {
            uint32_t tn = (n - n0 < GEMM_TILE_N) ? (n - n0) : GEMM_TILE_N;
            int32_t c_tile[GEMM_TILE_M * GEMM_TILE_N];
            nma_status_t st;

            if (accumulate) {
                uint32_t r;
                for (r = 0u; r < tm; ++r)
                    memcpy(&c_tile[r * tn], &c[(size_t)(m0 + r) * n + n0], tn * 4u);
                st = nma_rt_stage_to_spad(rt, c_tile, sp_c, tm * tn * 4u);
                if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }
            }
            if (bias) {
                st = nma_rt_stage_to_spad(rt, &bias[n0], sp_bias, tn * 4u);
                if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }
            }

            for (k0 = 0u; k0 < k; k0 += GEMM_TILE_K) {
                uint32_t tk = (k - k0 < GEMM_TILE_K) ? (k - k0) : GEMM_TILE_K;
                int8_t a_sub[GEMM_TILE_M * GEMM_TILE_K];
                int8_t b_sub[GEMM_TILE_K * GEMM_TILE_N];
                uint32_t a_pack[(GEMM_TILE_M * GEMM_TILE_K) / 4u];
                uint32_t b_pack[(GEMM_TILE_K * GEMM_TILE_N) / 4u];
                uint32_t r;
                int use_bias = (bias != NULL && k0 == 0u);
                int use_acc  = (accumulate || k0 > 0u);
                uint8_t flags = (uint8_t)((use_bias ? NMA_DESC_F_BIAS : 0u) |
                                          (use_acc  ? NMA_DESC_F_GEMM_ACC : 0u));
                nma_desc_t desc;
                nma_completion_t cpl;
                uint16_t tid = 0u;

                for (r = 0u; r < tm; ++r)
                    memcpy(&a_sub[r * tk], &a[(size_t)(m0 + r) * k + k0], tk);
                for (r = 0u; r < tk; ++r)
                    memcpy(&b_sub[r * tn], &b[(size_t)(k0 + r) * n + n0], tn);

                nma_layout_pack_matrix_a(a_sub, tm, tk, a_pack);
                nma_layout_pack_matrix_b(b_sub, tk, tn, b_pack);

                st = nma_rt_stage_to_spad(rt, a_pack, sp_a, tm * tk);
                if (st == NMA_OK)
                    st = nma_rt_stage_to_spad(rt, b_pack, sp_b, tk * tn);
                if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }

                nma_desc_init_compute(&desc, NMA_OP_TENSOR_GEMM, 0u,
                                      sp_a, sp_b, use_bias ? sp_bias : 0u, sp_c,
                                      (uint16_t)tm, (uint16_t)tn, (uint16_t)(tk / 4u),
                                      flags, shift, activation, 0u,
                                      0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
                st = nma_submit(rt->dev, &desc, &tid);
                if (st == NMA_OK)
                    st = nma_wait(rt->dev, tid, &cpl, rt->timeout_ticks);
                if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }
                rt->stats.tiles_executed++;
            }

            st = nma_rt_read_from_spad(rt, sp_c, c_tile, tm * tn * 4u);
            if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }
            {
                uint32_t r;
                for (r = 0u; r < tm; ++r)
                    memcpy(&c[(size_t)(m0 + r) * n + n0], &c_tile[r * tn], tn * 4u);
            }
        }
    }

    rt->stats.hw_ops++;
    rt->stats.gemm_hw_macs += (uint64_t)m * n * k;
    nma_spad_alloc_release(&rt->spad, mark);
    return NMA_OK;
}

nma_status_t nma_op_int8_gemv(
    nma_rt_ctx_t *rt,
    const int8_t *a_mat, const int8_t *x_vec, const int32_t *bias, int32_t *y,
    uint32_t m, uint32_t k, uint8_t shift, uint8_t activation)
{
    uint32_t mark;
    uint32_t sp_vec, sp_mat, sp_bias = 0u, sp_dst;
    int can_cnm;
    int can_scalar;
    nma_desc_t desc;
    nma_completion_t cpl;
    uint16_t tid = 0u;
    nma_status_t st;

    if (!rt || !a_mat || !x_vec || !y || m == 0u || k == 0u)
        return NMA_ERR_INVAL;

    can_cnm = (rt->policy != NMA_POLICY_CPU_ONLY) &&
              rt->dev && rt->dev->initialized &&
              rt->dev->caps.has_cnm && ((k & 15u) == 0u) &&
              (bias == NULL) && (activation != NMA_ACT_RELU6) &&
              (m <= 65535u) && (k / 16u <= 65535u);

    can_scalar = (rt->policy != NMA_POLICY_CPU_ONLY) &&
                 rt->dev && rt->dev->initialized &&
                 ((k & 3u) == 0u) && (m <= 65535u) && (k / 4u <= 65535u);

    if (!can_cnm && !can_scalar) {
        if (rt->policy == NMA_POLICY_HW_ONLY)
            return NMA_ERR_UNSUPPORTED;
        nma_golden_gemv_i8(a_mat, x_vec, bias, y, m, k, shift, activation);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }

    mark = nma_spad_alloc_mark(&rt->spad);
    if (nma_spad_alloc_bytes(&rt->spad, k, 16u, &sp_vec) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, m * k, 16u, &sp_mat) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, m * 4u, 16u, &sp_dst) != NMA_OK ||
        (bias && nma_spad_alloc_bytes(&rt->spad, m * 4u, 16u, &sp_bias) != NMA_OK)) {
        nma_spad_alloc_release(&rt->spad, mark);
        return NMA_ERR_RANGE;
    }

    st = nma_rt_stage_to_spad(rt, x_vec, sp_vec, k);
    if (st == NMA_OK) st = nma_rt_stage_to_spad(rt, a_mat, sp_mat, m * k);
    if (st == NMA_OK && bias) st = nma_rt_stage_to_spad(rt, bias, sp_bias, m * 4u);
    if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }

    if (can_cnm) {
        nma_desc_init_compute(&desc, NMA_OP_BANKED_GEMV, 0u,
                              sp_vec, sp_mat, 0u, sp_dst,
                              (uint16_t)m, 1u, (uint16_t)(k / 16u),
                              0u, shift, activation, 0u,
                              0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    } else {
        /* Scalar 0x11: src0=vector, src1=matrix */
        nma_desc_init_compute(&desc, NMA_OP_GEMV_INT8, 0u,
                              sp_vec, sp_mat, bias ? sp_bias : 0u, sp_dst,
                              (uint16_t)m, 1u, (uint16_t)(k / 4u),
                              bias ? NMA_DESC_F_BIAS : 0u, shift, activation, 0u,
                              0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    }

    st = nma_submit(rt->dev, &desc, &tid);
    if (st == NMA_OK) st = nma_wait(rt->dev, tid, &cpl, rt->timeout_ticks);
    if (st == NMA_OK) st = nma_rt_read_from_spad(rt, sp_dst, y, m * 4u);
    if (st == NMA_OK) {
        rt->stats.hw_ops++;
        rt->stats.tiles_executed++;
    }
    nma_spad_alloc_release(&rt->spad, mark);
    return st;
}

nma_status_t nma_op_int8_vdot(
    nma_rt_ctx_t *rt,
    const int8_t *a, const int8_t *b, uint32_t len,
    uint8_t shift, uint8_t activation, int32_t *out)
{
    uint32_t mark;
    uint32_t sp_a, sp_b, sp_dst;
    int can_cnm;
    int can_scalar;
    nma_desc_t desc;
    nma_completion_t cpl;
    uint16_t tid = 0u;
    nma_status_t st;

    if (!rt || !a || !b || !out || len == 0u)
        return NMA_ERR_INVAL;

    can_cnm = (rt->policy != NMA_POLICY_CPU_ONLY) &&
              rt->dev && rt->dev->initialized &&
              rt->dev->caps.has_cnm && ((len & 15u) == 0u) &&
              (activation != NMA_ACT_RELU6) && (len / 16u <= 65535u);
    can_scalar = (rt->policy != NMA_POLICY_CPU_ONLY) &&
                 rt->dev && rt->dev->initialized &&
                 ((len & 3u) == 0u) && (len / 4u <= 65535u);

    if (!can_cnm && !can_scalar) {
        if (rt->policy == NMA_POLICY_HW_ONLY)
            return NMA_ERR_UNSUPPORTED;
        *out = nma_golden_vdot_i8(a, b, len, shift, activation);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }

    mark = nma_spad_alloc_mark(&rt->spad);
    if (nma_spad_alloc_bytes(&rt->spad, len, 16u, &sp_a) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, len, 16u, &sp_b) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, 4u, 16u, &sp_dst) != NMA_OK) {
        nma_spad_alloc_release(&rt->spad, mark);
        return NMA_ERR_RANGE;
    }

    st = nma_rt_stage_to_spad(rt, a, sp_a, len);
    if (st == NMA_OK) st = nma_rt_stage_to_spad(rt, b, sp_b, len);
    if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }

    nma_desc_init_compute(&desc,
                          can_cnm ? NMA_OP_BANKED_VDOT : NMA_OP_VDOT_INT8, 0u,
                          sp_a, sp_b, 0u, sp_dst, 1u, 1u,
                          can_cnm ? (uint16_t)(len / 16u) : (uint16_t)(len / 4u),
                          0u, shift, activation, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    st = nma_submit(rt->dev, &desc, &tid);
    if (st == NMA_OK) st = nma_wait(rt->dev, tid, &cpl, rt->timeout_ticks);
    if (st == NMA_OK) st = nma_rt_read_from_spad(rt, sp_dst, out, 4u);
    if (st == NMA_OK) {
        rt->stats.hw_ops++;
        rt->stats.tiles_executed++;
    }
    nma_spad_alloc_release(&rt->spad, mark);
    return st;
}
