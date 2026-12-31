#include "nma_operators.h"
#include "nma_golden.h"
#include <string.h>
#include <stdlib.h>

#define GEMM_TILE_M 16u
#define GEMM_TILE_N 16u
#define GEMM_TILE_K 16u

/* Packed 16x16 slots retain the exact original per-K accumulation order. */
#define TILE_BYTES 256u
#define C_TILE_BYTES 1024u

static nma_status_t run_batches(nma_rt_ctx_t *rt, const nma_desc_t *descs, uint32_t count)
{
    uint32_t limit = rt->batch_size;
    if (limit > rt->dev->cfg.cmdq_size - 1u) limit = rt->dev->cfg.cmdq_size - 1u;
    if (limit > rt->dev->cfg.cplq_size - 1u) limit = rt->dev->cfg.cplq_size - 1u;
    if (!limit) return NMA_ERR_INVAL;
    while (count) {
        uint32_t n = count < limit ? count : limit;
        nma_status_t st = nma_rt_submit_wait(rt, descs, n);
        if (st != NMA_OK) return st;
        count -= n;
        descs += n;
    }
    return NMA_OK;
}

static void pack_a_slot(const int8_t *a, uint32_t k, uint32_t row, uint32_t col,
                        uint32_t tm, uint32_t tk, uint32_t *slot)
{
    int8_t sub[TILE_BYTES];
    uint32_t r;
    for (r = 0; r < tm; ++r) memcpy(sub + r * tk, a + (size_t)(row + r) * k + col, tk);
    nma_layout_pack_matrix_a(sub, tm, tk, slot);
}

static void pack_b_slot(const int8_t *b, uint32_t n, uint32_t row, uint32_t col,
                        uint32_t tk, uint32_t tn, uint32_t *slot)
{
    int8_t sub[TILE_BYTES];
    uint32_t r;
    for (r = 0; r < tk; ++r) memcpy(sub + r * tn, b + (size_t)(row + r) * n + col, tn);
    nma_layout_pack_matrix_b(sub, tk, tn, slot);
}

static void tile_desc(nma_desc_t *d, uint32_t a, uint32_t b, uint32_t c,
                      uint32_t tm, uint32_t tn, uint32_t tk, uint32_t part,
                      uint16_t ready)
{
    nma_desc_init_compute(d, NMA_OP_TENSOR_GEMM, 0, a, b, 0, c,
                          (uint16_t)tm, (uint16_t)tn, (uint16_t)(tk / 4u),
                          part ? NMA_DESC_F_GEMM_ACC : 0u, 0, 0, 0,
                          0, 0, 0, 0, 0, ready, 0, ready);
}

/* Experimental runtime switch set by the paired board inference benchmark. */
int nma_model_whole_gemm;
unsigned nma_model_direct_calls;

static nma_status_t whole_gemm(nma_rt_ctx_t *rt, const int8_t *a, const int8_t *b,
                               int32_t *c, int8_t *post, uint32_t m, uint32_t n,
                               uint32_t k, uint8_t shift, int gelu)
{
    const uint32_t mark=nma_spad_alloc_mark(&rt->spad);
    const uint32_t elements=m*n;
    uint32_t aa,bb,cc,qq;
    uint32_t *packed=malloc((m>n ? m : n)*k);
    if (!packed) return NMA_ERR_RANGE;
    nma_status_t st=nma_spad_alloc_bytes(&rt->spad,m*k,16,&aa);
    if (st==NMA_OK) st=nma_spad_alloc_bytes(&rt->spad,k*n,16,&bb);
    if (st==NMA_OK) st=nma_spad_alloc_bytes(&rt->spad,elements*4,16,&cc);
    if (st==NMA_OK && post) st=nma_spad_alloc_bytes(&rt->spad,elements,16,&qq);
    if (st!=NMA_OK) goto done;
    nma_layout_pack_matrix_a(a,m,k,packed);
    st=nma_rt_stage_to_spad(rt,packed,aa,m*k);
    if (st!=NMA_OK) goto done;
    nma_layout_pack_matrix_b(b,k,n,packed);
    st=nma_rt_stage_to_spad(rt,packed,bb,k*n);
    if (st!=NMA_OK) goto done;
    nma_desc_t d;
    tile_desc(&d,aa,bb,cc,m,n,k,0,0);
    st=nma_rt_submit_wait(rt,&d,1);
    if (st!=NMA_OK) goto done;
    if (post) {
        if (gelu) {
            nma_desc_init_compute(&d,NMA_OP_GELU_Q8_8,0,cc,0,0,cc,1,1,elements,0,0,0,0,
                                  0,0,0,0,0,0,0,0);
            st=nma_rt_submit_wait(rt,&d,1);
            if (st!=NMA_OK) goto done;
        }
        nma_desc_init_compute(&d,NMA_OP_REQUANT_I8,0,cc,0,0,qq,1,1,elements,
                              NMA_DESC_F_PACK_I8|NMA_DESC_F_SFU_LUT_OR_RND,shift,0,0,
                              0,0,0,0,0,0,0,0);
        st=nma_rt_submit_wait(rt,&d,1);
        if (st==NMA_OK) st=nma_rt_read_from_spad(rt,qq,post,elements);
    } else {
        st=nma_rt_read_from_spad(rt,cc,c,elements*4);
    }
    if (st==NMA_OK) {
        ++nma_model_direct_calls;
        rt->stats.gemm_hw_macs+=(uint64_t)m*n*k;
        rt->stats.tiles_executed+=(m/16)*(n/16)*(k/16);
        rt->stats.hw_ops+=1+(post ? 1+gelu : 0);
    }
done:
    free(packed);
    nma_spad_alloc_release(&rt->spad,mark);
    return st==NMA_OK && rt->spad.fault ? NMA_ERR_HW_ERROR : st;
}

static nma_status_t gemm_optimized(nma_rt_ctx_t *rt, const int8_t *a, const int8_t *b,
                                  int32_t *c, int8_t *post, uint32_t m, uint32_t n,
                                  uint32_t k, uint8_t req_shift, int gelu)
{
    /* Limit experimental dispatch to aligned, SPAD-fitting shapes. */
    const uint64_t bytes=(uint64_t)(m+n)*k+(uint64_t)m*n*(post ? 5u : 4u);
    if (nma_model_whole_gemm && rt->mode==NMA_RT_M3 && ((m|n|k)&15u)==0u &&
        m<=128u && n<=256u && k<=384u && m*n<=65535u &&
        bytes+256u<=nma_spad_alloc_free_bytes(&rt->spad))
        return whole_gemm(rt,a,b,c,post,m,n,k,req_shift,gelu);
    uint32_t mt = (m + 15u) / 16u, nt = (n + 15u) / 16u, kt = (k + 15u) / 16u;
    uint32_t mark = rt->spad.cursor, ddmark = rt->ddr_cursor;
    uint32_t sp_a, sp_b, sp_c, sp_q = 0, mi, ni, ki, ti, r;
    uint32_t a_slots = rt->mode == NMA_RT_M2 ? kt : mt * kt;
    uint32_t b_slots = rt->mode == NMA_RT_M2 ? kt : nt * kt;
    uint32_t c_slots = rt->mode == NMA_RT_M2 ? 1u : mt * nt;
    uint32_t b_resident_slots = rt->mode == NMA_RT_M4 ? 2u * kt : b_slots;
    uint32_t *ap = NULL, *bp = NULL;
    nma_status_t st = NMA_ERR_RANGE;
    if (mt > 64u || nt > 64u || kt > 64u ||
        (uint64_t)a_slots * TILE_BYTES + (uint64_t)b_resident_slots * TILE_BYTES +
        (uint64_t)c_slots * (C_TILE_BYTES + (post ? TILE_BYTES : 0u)) > nma_spad_alloc_free_bytes(&rt->spad))
        return st;
    if (nma_spad_alloc_bytes(&rt->spad, a_slots * TILE_BYTES, 16u, &sp_a) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, b_resident_slots * TILE_BYTES, 16u, &sp_b) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, c_slots * C_TILE_BYTES, 16u, &sp_c) != NMA_OK ||
        (post && nma_spad_alloc_bytes(&rt->spad, TILE_BYTES, 16u, &sp_q) != NMA_OK))
        goto done;
    if (rt->trace_map) {
        rt->trace_map(rt, "A_packed", sp_a, a_slots * TILE_BYTES);
        rt->trace_map(rt, rt->mode == NMA_RT_M4 ? "B_double_buffer" : "B_packed", sp_b,
                      b_resident_slots * TILE_BYTES);
        rt->trace_map(rt, "C_accumulator", sp_c, c_slots * C_TILE_BYTES);
        if (post) rt->trace_map(rt, "requant", sp_q, TILE_BYTES);
    }
    ap = calloc(a_slots * TILE_BYTES / 4u, sizeof(*ap));
    bp = calloc(b_slots * TILE_BYTES / 4u, sizeof(*bp));
    if (!ap || !bp) goto done;

    if (rt->mode >= NMA_RT_M3) {
        for (mi = 0; mi < mt; ++mi)
            for (ki = 0; ki < kt; ++ki)
                pack_a_slot(a, k, mi * 16u, ki * 16u,
                            m - mi * 16u < 16u ? m - mi * 16u : 16u,
                            k - ki * 16u < 16u ? k - ki * 16u : 16u,
                            ap + (mi * kt + ki) * TILE_BYTES / 4u);
        for (ni = 0; ni < nt; ++ni)
            for (ki = 0; ki < kt; ++ki)
                pack_b_slot(b, n, ki * 16u, ni * 16u,
                            k - ki * 16u < 16u ? k - ki * 16u : 16u,
                            n - ni * 16u < 16u ? n - ni * 16u : 16u,
                            bp + (ni * kt + ki) * TILE_BYTES / 4u);
        st = nma_rt_stage_to_spad(rt, ap, sp_a, a_slots * TILE_BYTES);
        if (st == NMA_OK && rt->mode == NMA_RT_M3)
            st = nma_rt_stage_to_spad(rt, bp, sp_b, b_slots * TILE_BYTES);
        if (st != NMA_OK) goto done;
        rt->stats.resident_reuses += (uint64_t)mt * kt * (nt - 1u);
        if (rt->mode == NMA_RT_M3) rt->stats.resident_reuses += (uint64_t)nt * kt * (mt - 1u);
    }

    for (ti = 0; ti < mt * nt;) {
        nma_desc_t ds[130]; /* Two output tiles, each with <=64 K descriptors and one load. */
        uint32_t count = 0, slot, group = (rt->mode == NMA_RT_M4 && ti + 1u < mt * nt) ? 2u : 1u;
        if (rt->mode == NMA_RT_M4) {
            uint32_t events;
            st = nma_reg_read(rt->dev, NMA_REG_EVENT_STATUS, &events);
            if (st != NMA_OK || (events & 3u) || !rt->dev->cfg.event_on_complete) {
                st = NMA_ERR_STATE; goto done;
            }
        }
        for (slot = 0; slot < group; ++slot) {
            uint32_t index = ti + slot;
            uint32_t aa, bb, cc, tm, tn;
            uint16_t ready = 0;
            mi = index / nt; ni = index % nt;
            tm = m - mi * 16u < 16u ? m - mi * 16u : 16u;
            tn = n - ni * 16u < 16u ? n - ni * 16u : 16u;
            aa = sp_a + (rt->mode == NMA_RT_M2 ? 0u : mi * kt * TILE_BYTES);
            bb = sp_b + (rt->mode == NMA_RT_M2 ? 0u : ni * kt * TILE_BYTES);
            cc = sp_c + (rt->mode == NMA_RT_M2 ? 0u : index * C_TILE_BYTES);
            if (rt->mode == NMA_RT_M2) {
                for (ki = 0; ki < kt; ++ki) {
                    uint32_t tk = k - ki * 16u < 16u ? k - ki * 16u : 16u;
                    pack_a_slot(a, k, mi * 16u, ki * 16u, tm, tk, ap + ki * TILE_BYTES / 4u);
                    pack_b_slot(b, n, ki * 16u, ni * 16u, tk, tn, bp + ki * TILE_BYTES / 4u);
                }
                st = nma_rt_stage_to_spad(rt, ap, aa, kt * TILE_BYTES);
                if (st == NMA_OK) st = nma_rt_stage_to_spad(rt, bp, bb, kt * TILE_BYTES);
                if (st != NMA_OK) goto done;
            }
            if (rt->mode == NMA_RT_M4) {
                uint64_t ddr;
                ready = (uint16_t)(1u << slot);
                bb = sp_b + slot * kt * TILE_BYTES;
                st = nma_rt_ddr_alloc(rt, kt * TILE_BYTES, &ddr);
                if (st == NMA_OK) st = nma_rt_ddr_write(rt, ddr, bp + ni * kt * TILE_BYTES / 4u, kt * TILE_BYTES);
                if (st != NMA_OK) goto done;
                nma_desc_init_qdma_1d(&ds[count++], 0, ddr, bb, (uint16_t)(kt * TILE_BYTES / 4u),
                                      0, 0, 0, ready, 0);
            }
            for (ki = 0; ki < kt; ++ki)
                tile_desc(&ds[count++], aa + ki * TILE_BYTES, bb + ki * TILE_BYTES, cc, tm, tn,
                          k - ki * 16u < 16u ? k - ki * 16u : 16u, ki, ki == 0 ? ready : 0);
        }
        st = run_batches(rt, ds, count);
        if (st != NMA_OK) goto done;
        /* Both queued buffer owners have retired; DDR and the two B slots are reusable. */
        rt->ddr_cursor = ddmark;
        if (rt->mode == NMA_RT_M4) {
            uint32_t events;
            st = nma_reg_read(rt->dev, NMA_REG_EVENT_STATUS, &events);
            if (st != NMA_OK || (events & 3u)) { st = NMA_ERR_STATE; goto done; }
        }
        for (slot = 0; slot < group; ++slot) {
            uint32_t index = ti + slot;
            uint32_t tm, tn, cc;
            mi = index / nt; ni = index % nt;
            tm = m - mi * 16u < 16u ? m - mi * 16u : 16u;
            tn = n - ni * 16u < 16u ? n - ni * 16u : 16u;
            cc = sp_c + (rt->mode == NMA_RT_M2 ? 0u : index * C_TILE_BYTES);
            if (post) {
                int8_t q[TILE_BYTES];
                nma_desc_t d;
                if (gelu) {
                    nma_desc_init_compute(&d, NMA_OP_GELU_Q8_8, 0, cc, 0, 0, cc,
                                          1, 1, (uint16_t)(tm * tn), 0, 0, 0, 0,
                                          0, 0, 0, 0, 0, 0, 0, 0);
                    st = nma_rt_submit_wait(rt, &d, 1);
                    if (st != NMA_OK) goto done;
                }
                nma_desc_init_compute(&d, NMA_OP_REQUANT_I8, 0, cc, 0, 0, sp_q,
                                      1, 1, (uint16_t)(tm * tn),
                                      NMA_DESC_F_PACK_I8 | NMA_DESC_F_SFU_LUT_OR_RND, req_shift, 0, 0,
                                      0, 0, 0, 0, 0, 0, 0, 0);
                st = nma_rt_submit_wait(rt, &d, 1);
                if (st == NMA_OK) st = nma_rt_read_from_spad(rt, sp_q, q, tm * tn);
                if (st != NMA_OK) goto done;
                for (r = 0; r < tm; ++r)
                    memcpy(post + (size_t)(mi * 16u + r) * n + ni * 16u, q + r * tn, tn);
                rt->stats.intermediate_bytes_saved += (uint64_t)tm * tn * (gelu ? 16u : 8u);
                rt->stats.hw_ops += gelu ? 2u : 1u;
            } else {
                int32_t tile[TILE_BYTES];
                st = nma_rt_read_from_spad(rt, cc, tile, tm * tn * 4u);
                if (st != NMA_OK) goto done;
                for (r = 0; r < tm; ++r)
                    memcpy(c + (size_t)(mi * 16u + r) * n + ni * 16u, tile + r * tn, tn * 4u);
            }
        }
        ti += group;
    }
    rt->stats.hw_ops++;
    rt->stats.tiles_executed += mt * nt * kt;
    rt->stats.gemm_hw_macs += (uint64_t)m * n * k;
    st = NMA_OK;
done:
    free(ap); free(bp);
    if (st == NMA_OK) rt->ddr_cursor = ddmark;
    nma_spad_alloc_release(&rt->spad, mark);
    return st == NMA_OK && rt->spad.fault ? NMA_ERR_HW_ERROR : st;
}

nma_status_t nma_op_int8_gemm_post(nma_rt_ctx_t *rt, const int8_t *a, const int8_t *b,
                                  int8_t *out, uint32_t m, uint32_t n, uint32_t k,
                                  uint8_t req_shift, int gelu)
{
    if (!rt || !a || !b || !out || rt->mode < NMA_RT_M3 || !m || !n || !k ||
        ((m | n | k) & 3u) || m > 1024u || n > 1024u || k > 1024u || req_shift > 31u ||
        rt->policy == NMA_POLICY_CPU_ONLY || !rt->dev->caps.has_tensor_matrix || !rt->dev->caps.has_tensor_sfu)
        return NMA_ERR_INVAL;
    return gemm_optimized(rt, a, b, NULL, out, m, n, k, req_shift, gelu);
}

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

    if (rt->mode >= NMA_RT_M2 && !bias && !accumulate && !shift && activation == NMA_ACT_NONE &&
        m <= 1024u && n <= 1024u && k <= 1024u)
        return gemm_optimized(rt, a, b, c, NULL, m, n, k, 0u, 0);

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
