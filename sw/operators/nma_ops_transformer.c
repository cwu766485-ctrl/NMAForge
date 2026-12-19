#include "nma_operators.h"
#include "nma_golden.h"

/*
 * P2 Composite Attention:
 *   Q, K, V = Requant(X * Wq/Wk/Wv)
 *   S       = (Q * K^T) >> qk_shift
 *   P       = Requant(CausalSoftmax(S), shift=8)
 *   AV      = Requant(P * V, shift=av_shift)
 *   Out     = (AV * Wo) >> out_shift
 */
nma_status_t nma_op_attention(
    nma_rt_ctx_t *rt,
    const int8_t *x_i8, const int8_t *wq, const int8_t *wk, const int8_t *wv,
    const int8_t *wo, uint32_t seq_len, uint32_t d_model,
    uint8_t qkv_shift, uint8_t qk_shift, uint8_t av_shift, uint8_t out_shift,
    int32_t *out_i32)
{
    int hw_ok;
    uint32_t mark;
    uint32_t sp_x, sp_wq, sp_wk, sp_wv, sp_wo;
    uint32_t sp_q32, sp_k32, sp_v32, sp_q8, sp_k8, sp_v8;
    uint32_t sp_s32, sp_p32, sp_p8, sp_av32, sp_av8, sp_out32;
    uint32_t x_pack[1024], wq_pack[1024], wk_pack[1024], wv_pack[1024], wo_pack[1024];
    nma_rt_graph_t g;
    nma_desc_t d;
    uint16_t ev_qkv, ev_req, ev_qk, ev_sm, ev_av, ev_avr;
    uint32_t r;
    nma_status_t st;

    if (!rt || !x_i8 || !wq || !wk || !wv || !wo || !out_i32 ||
        seq_len == 0u || d_model == 0u)
        return NMA_ERR_INVAL;

    hw_ok = (rt->policy != NMA_POLICY_CPU_ONLY) &&
            rt->dev && rt->dev->initialized &&
            rt->dev->caps.has_tensor_matrix && rt->dev->caps.has_tensor_sfu &&
            ((seq_len & 3u) == 0u) && ((d_model & 3u) == 0u) &&
            (seq_len <= 16u) && (d_model <= 16u);

    if (!hw_ok) {
        if (rt->policy == NMA_POLICY_HW_ONLY)
            return NMA_ERR_UNSUPPORTED;
        nma_golden_attention_i8(x_i8, wq, wk, wv, wo, seq_len, d_model,
                                qkv_shift, qk_shift, av_shift, out_shift, out_i32);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }

    mark = nma_spad_alloc_mark(&rt->spad);
    if (nma_spad_alloc_bytes(&rt->spad, seq_len * d_model, 16u, &sp_x) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, d_model * d_model, 16u, &sp_wq) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, d_model * d_model, 16u, &sp_wk) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, d_model * d_model, 16u, &sp_wv) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, d_model * d_model, 16u, &sp_wo) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * d_model * 4u, 16u, &sp_q32) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * d_model * 4u, 16u, &sp_k32) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * d_model * 4u, 16u, &sp_v32) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * d_model, 16u, &sp_q8) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * d_model, 16u, &sp_k8) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * d_model, 16u, &sp_v8) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * seq_len * 4u, 16u, &sp_s32) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * seq_len * 4u, 16u, &sp_p32) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * seq_len, 16u, &sp_p8) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * d_model * 4u, 16u, &sp_av32) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * d_model, 16u, &sp_av8) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * d_model * 4u, 16u, &sp_out32) != NMA_OK) {
        nma_spad_alloc_release(&rt->spad, mark);
        return NMA_ERR_RANGE;
    }

    nma_layout_pack_matrix_a(x_i8, seq_len, d_model, x_pack);
    nma_layout_pack_matrix_b(wq, d_model, d_model, wq_pack);
    nma_layout_pack_matrix_b(wk, d_model, d_model, wk_pack);
    nma_layout_pack_matrix_b(wv, d_model, d_model, wv_pack);
    nma_layout_pack_matrix_b(wo, d_model, d_model, wo_pack);

    st = nma_rt_stage_to_spad(rt, x_pack, sp_x, seq_len * d_model);
    if (st == NMA_OK) st = nma_rt_stage_to_spad(rt, wq_pack, sp_wq, d_model * d_model);
    if (st == NMA_OK) st = nma_rt_stage_to_spad(rt, wk_pack, sp_wk, d_model * d_model);
    if (st == NMA_OK) st = nma_rt_stage_to_spad(rt, wv_pack, sp_wv, d_model * d_model);
    if (st == NMA_OK) st = nma_rt_stage_to_spad(rt, wo_pack, sp_wo, d_model * d_model);
    if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }

    /* Phase A: Q/K/V GEMMs + Requant to Matrix-A/B tile layouts */
    nma_rt_graph_init(&g);
    ev_qkv = nma_rt_graph_alloc_event(&g);
    ev_req = nma_rt_graph_alloc_event(&g);

    nma_desc_init_compute(&d, NMA_OP_TENSOR_GEMM, 0u, sp_x, sp_wq, 0u, sp_q32,
                          (uint16_t)seq_len, (uint16_t)d_model, (uint16_t)(d_model / 4u),
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_rt_graph_add(&g, &d, 0u, 0u, 0u);

    nma_desc_init_compute(&d, NMA_OP_TENSOR_GEMM, 0u, sp_x, sp_wk, 0u, sp_k32,
                          (uint16_t)seq_len, (uint16_t)d_model, (uint16_t)(d_model / 4u),
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_rt_graph_add(&g, &d, 0u, 0u, 0u);

    nma_desc_init_compute(&d, NMA_OP_TENSOR_GEMM, 0u, sp_x, sp_wv, 0u, sp_v32,
                          (uint16_t)seq_len, (uint16_t)d_model, (uint16_t)(d_model / 4u),
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_rt_graph_add(&g, &d, 0u, ev_qkv, 0u);

    /* Q -> Matrix-A tile; K (row-major [seq, d]) -> Matrix-B tile of K^T [d, seq] == same pack_a!;
     * For V, we pack on host after reading or use pack_a for Q and K^T! */
    nma_desc_init_compute(&d, NMA_OP_REQUANT_I8, 0u, sp_q32, 0u, 0u, sp_q8,
                          (uint16_t)seq_len, (uint16_t)d_model, (uint16_t)(seq_len * d_model),
                          NMA_DESC_F_PACK_I8 | NMA_DESC_F_PACK_I8_TILE_A, qkv_shift, 0u, 0u,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_rt_graph_add(&g, &d, ev_qkv, 0u, 0u);

    nma_desc_init_compute(&d, NMA_OP_REQUANT_I8, 0u, sp_k32, 0u, 0u, sp_k8,
                          (uint16_t)seq_len, (uint16_t)d_model, (uint16_t)(seq_len * d_model),
                          NMA_DESC_F_PACK_I8 | NMA_DESC_F_PACK_I8_TILE_A, qkv_shift, 0u, 0u,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_rt_graph_add(&g, &d, ev_qkv, ev_req, ev_qkv);

    /* S = Q * K^T (since sp_k8 is pack_a(K), which equals pack_b(K^T)!) */
    ev_qk = nma_rt_graph_alloc_event(&g);
    nma_desc_init_compute(&d, NMA_OP_TENSOR_GEMM, 0u, sp_q8, sp_k8, 0u, sp_s32,
                          (uint16_t)seq_len, (uint16_t)seq_len, (uint16_t)(d_model / 4u),
                          0u, qk_shift, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_rt_graph_add(&g, &d, ev_req, ev_qk, ev_req);

    /* Row-wise Causal Softmax */
    ev_sm = nma_rt_graph_alloc_event(&g);
    for (r = 0u; r < seq_len; ++r) {
        nma_desc_init_compute(&d, NMA_OP_CAUSAL_SOFTMAX_Q15, 0u,
                              sp_s32 + r * seq_len * 4u, 0u, 0u, sp_p32 + r * seq_len * 4u,
                              1u, 1u, (uint16_t)seq_len, 0u, 0u, 0u, r,
                              0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        nma_rt_graph_add(&g, &d, (r == 0u) ? ev_qk : 0u,
                         (r + 1u == seq_len) ? ev_sm : 0u,
                         (r + 1u == seq_len) ? ev_qk : 0u);
    }

    /* Requant P -> Matrix-A tile (shift=8) */
    nma_desc_init_compute(&d, NMA_OP_REQUANT_I8, 0u, sp_p32, 0u, 0u, sp_p8,
                          (uint16_t)seq_len, (uint16_t)seq_len, (uint16_t)(seq_len * seq_len),
                          NMA_DESC_F_PACK_I8 | NMA_DESC_F_PACK_I8_TILE_A, 8u, 0u, 0u,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_rt_graph_add(&g, &d, ev_sm, 0u, ev_sm);

    st = nma_rt_graph_run(rt, &g);
    if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }

    /* Pack V into Matrix-B tile layout (via V32 -> Requant -> pack_b) */
    {
        int32_t v32_host[256];
        int8_t v8_host[256];
        uint32_t v_pack[256];
        st = nma_rt_read_from_spad(rt, sp_v32, v32_host, seq_len * d_model * 4u);
        if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }
        nma_golden_requant_i8(v32_host, v8_host, seq_len * d_model, qkv_shift, 0);
        nma_layout_pack_matrix_b(v8_host, seq_len, d_model, v_pack);
        st = nma_rt_stage_to_spad(rt, v_pack, sp_v8, seq_len * d_model);
        if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }
    }

    /* Phase B: AV = P * V -> Requant -> Out = AV * Wo */
    nma_rt_graph_init(&g);
    ev_av = nma_rt_graph_alloc_event(&g);
    ev_avr = nma_rt_graph_alloc_event(&g);

    nma_desc_init_compute(&d, NMA_OP_TENSOR_GEMM, 0u, sp_p8, sp_v8, 0u, sp_av32,
                          (uint16_t)seq_len, (uint16_t)d_model, (uint16_t)(seq_len / 4u),
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_rt_graph_add(&g, &d, 0u, ev_av, 0u);

    nma_desc_init_compute(&d, NMA_OP_REQUANT_I8, 0u, sp_av32, 0u, 0u, sp_av8,
                          (uint16_t)seq_len, (uint16_t)d_model, (uint16_t)(seq_len * d_model),
                          NMA_DESC_F_PACK_I8 | NMA_DESC_F_PACK_I8_TILE_A, av_shift, 0u, 0u,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_rt_graph_add(&g, &d, ev_av, ev_avr, ev_av);

    nma_desc_init_compute(&d, NMA_OP_TENSOR_GEMM, 0u, sp_av8, sp_wo, 0u, sp_out32,
                          (uint16_t)seq_len, (uint16_t)d_model, (uint16_t)(d_model / 4u),
                          0u, out_shift, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_rt_graph_add(&g, &d, ev_avr, 0u, ev_avr);

    st = nma_rt_graph_run(rt, &g);
    if (st == NMA_OK)
        st = nma_rt_read_from_spad(rt, sp_out32, out_i32, seq_len * d_model * 4u);

    nma_spad_alloc_release(&rt->spad, mark);
    return st;
}

/*
 * P2 Composite FFN:
 *   Up   = (X * W_up) >> up_shift
 *   Act  = GELU/SiLU(Up)
 *   Req  = Requant(Act, req_shift, Tile-A)
 *   Down = (Req * W_down) >> down_shift
 *   Res  = Residual(Down, residual_i32) [optional]
 *   Out  = LayerNorm/RMSNorm(Res, gamma, beta) [optional]
 */
nma_status_t nma_op_ffn(
    nma_rt_ctx_t *rt,
    const int8_t *x_i8, const int8_t *w_up, const int8_t *w_down,
    const int32_t *residual_i32, const int32_t *gamma_q15, const int32_t *beta_i32,
    uint32_t seq_len, uint32_t d_model, uint32_t d_ff,
    uint8_t up_shift, uint8_t req_shift, uint8_t down_shift,
    int use_silu, int32_t *out_i32)
{
    int hw_ok;
    uint32_t mark;
    uint32_t sp_x, sp_wu, sp_wd, sp_up, sp_act, sp_req, sp_down, sp_res = 0u;
    uint32_t sp_gamma = 0u, sp_beta = 0u, sp_out;
    uint32_t x_pack[1024], wu_pack[2048], wd_pack[2048];
    nma_rt_graph_t g;
    nma_desc_t d;
    uint16_t ev1, ev2, ev3, ev4, ev5;
    uint32_t r;
    nma_status_t st;

    if (!rt || !x_i8 || !w_up || !w_down || !out_i32 ||
        seq_len == 0u || d_model == 0u || d_ff == 0u)
        return NMA_ERR_INVAL;

    hw_ok = (rt->policy != NMA_POLICY_CPU_ONLY) &&
            rt->dev && rt->dev->initialized &&
            rt->dev->caps.has_tensor_matrix && rt->dev->caps.has_tensor_sfu &&
            ((seq_len & 3u) == 0u) && ((d_model & 3u) == 0u) && ((d_ff & 3u) == 0u) &&
            (seq_len <= 16u) && (d_model <= 16u) && (d_ff <= 32u);

    if (!hw_ok) {
        if (rt->policy == NMA_POLICY_HW_ONLY)
            return NMA_ERR_UNSUPPORTED;
        nma_golden_ffn_i8(x_i8, w_up, w_down, residual_i32, gamma_q15, beta_i32,
                          seq_len, d_model, d_ff, up_shift, req_shift, down_shift,
                          use_silu, out_i32);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }

    mark = nma_spad_alloc_mark(&rt->spad);
    if (nma_spad_alloc_bytes(&rt->spad, seq_len * d_model, 16u, &sp_x) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, d_model * d_ff, 16u, &sp_wu) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, d_ff * d_model, 16u, &sp_wd) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * d_ff * 4u, 16u, &sp_up) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * d_ff * 4u, 16u, &sp_act) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * d_ff, 16u, &sp_req) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * d_model * 4u, 16u, &sp_down) != NMA_OK ||
        (residual_i32 && nma_spad_alloc_bytes(&rt->spad, seq_len * d_model * 4u, 16u, &sp_res) != NMA_OK) ||
        (gamma_q15 && nma_spad_alloc_bytes(&rt->spad, d_model * 4u, 16u, &sp_gamma) != NMA_OK) ||
        (beta_i32 && nma_spad_alloc_bytes(&rt->spad, d_model * 4u, 16u, &sp_beta) != NMA_OK) ||
        nma_spad_alloc_bytes(&rt->spad, seq_len * d_model * 4u, 16u, &sp_out) != NMA_OK) {
        nma_spad_alloc_release(&rt->spad, mark);
        return NMA_ERR_RANGE;
    }

    nma_layout_pack_matrix_a(x_i8, seq_len, d_model, x_pack);
    nma_layout_pack_matrix_b(w_up, d_model, d_ff, wu_pack);
    nma_layout_pack_matrix_b(w_down, d_ff, d_model, wd_pack);

    st = nma_rt_stage_to_spad(rt, x_pack, sp_x, seq_len * d_model);
    if (st == NMA_OK) st = nma_rt_stage_to_spad(rt, wu_pack, sp_wu, d_model * d_ff);
    if (st == NMA_OK) st = nma_rt_stage_to_spad(rt, wd_pack, sp_wd, d_ff * d_model);
    if (st == NMA_OK && residual_i32) st = nma_rt_stage_to_spad(rt, residual_i32, sp_res, seq_len * d_model * 4u);
    if (st == NMA_OK && gamma_q15) st = nma_rt_stage_to_spad(rt, gamma_q15, sp_gamma, d_model * 4u);
    if (st == NMA_OK && beta_i32) st = nma_rt_stage_to_spad(rt, beta_i32, sp_beta, d_model * 4u);
    if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }

    nma_rt_graph_init(&g);
    ev1 = nma_rt_graph_alloc_event(&g);
    ev2 = nma_rt_graph_alloc_event(&g);
    ev3 = nma_rt_graph_alloc_event(&g);
    ev4 = nma_rt_graph_alloc_event(&g);
    ev5 = nma_rt_graph_alloc_event(&g);

    nma_desc_init_compute(&d, NMA_OP_TENSOR_GEMM, 0u, sp_x, sp_wu, 0u, sp_up,
                          (uint16_t)seq_len, (uint16_t)d_ff, (uint16_t)(d_model / 4u),
                          0u, up_shift, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_rt_graph_add(&g, &d, 0u, ev1, 0u);

    nma_desc_init_compute(&d, use_silu ? NMA_OP_SILU_Q8_8 : NMA_OP_GELU_Q8_8, 0u,
                          sp_up, 0u, 0u, sp_act,
                          1u, 1u, (uint16_t)(seq_len * d_ff),
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_rt_graph_add(&g, &d, ev1, ev2, ev1);

    nma_desc_init_compute(&d, NMA_OP_REQUANT_I8, 0u, sp_act, 0u, 0u, sp_req,
                          (uint16_t)seq_len, (uint16_t)d_ff, (uint16_t)(seq_len * d_ff),
                          NMA_DESC_F_PACK_I8 | NMA_DESC_F_PACK_I8_TILE_A, req_shift, 0u, 0u,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_rt_graph_add(&g, &d, ev2, ev3, ev2);

    nma_desc_init_compute(&d, NMA_OP_TENSOR_GEMM, 0u, sp_req, sp_wd, 0u, sp_down,
                          (uint16_t)seq_len, (uint16_t)d_model, (uint16_t)(d_ff / 4u),
                          0u, down_shift, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_rt_graph_add(&g, &d, ev3, (residual_i32 || gamma_q15) ? ev4 : 0u, ev3);

    {
        uint32_t norm_src = sp_down;
        uint16_t norm_wait = ev4;
        if (residual_i32) {
            uint32_t res_dst = gamma_q15 ? sp_res : sp_out;
            nma_desc_init_compute(&d, NMA_OP_RESIDUAL_I32, 0u, sp_down, sp_res, 0u, res_dst,
                                  1u, 1u, (uint16_t)(seq_len * d_model),
                                  0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
            nma_rt_graph_add(&g, &d, ev4, gamma_q15 ? ev5 : 0u, ev4);
            norm_src = res_dst;
            norm_wait = ev5;
        }
        if (gamma_q15) {
            for (r = 0u; r < seq_len; ++r) {
                uint8_t op_norm = beta_i32 ? NMA_OP_LAYERNORM_Q15 : NMA_OP_RMSNORM_Q15;
                uint8_t fl = beta_i32 ? NMA_DESC_F_BIAS : 0u;
                nma_desc_init_compute(&d, op_norm, 0u,
                                      norm_src + r * d_model * 4u, sp_gamma, sp_beta,
                                      sp_out + r * d_model * 4u,
                                      1u, 1u, (uint16_t)d_model, fl, 0u, 0u, 1u,
                                      0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
                nma_rt_graph_add(&g, &d, (r == 0u) ? norm_wait : 0u, 0u,
                                 (r + 1u == seq_len) ? norm_wait : 0u);
            }
        }
    }

    st = nma_rt_graph_run(rt, &g);
    if (st == NMA_OK) {
        uint32_t final_sp = (residual_i32 || gamma_q15) ? sp_out : sp_down;
        st = nma_rt_read_from_spad(rt, final_sp, out_i32, seq_len * d_model * 4u);
    }
    nma_spad_alloc_release(&rt->spad, mark);
    return st;
}
