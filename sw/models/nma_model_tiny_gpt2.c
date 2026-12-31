#include "nma_models.h"
#include "nma_operators.h"
#ifdef NMA_PHASE13
#include "nma_resident.h"
#endif
#include "nma_golden.h"
#include "nma_benchmark.h"
#include <stdlib.h>
#include <string.h>

static uint32_t gpt2_prng(uint32_t *state)
{
    uint32_t x = *state;
    if (x == 0u)
        x = 0x9e3779b9u;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *state = x;
    return x;
}

static void fill_rand_i8(uint32_t *rng, int8_t *dst, size_t n, int32_t lo, int32_t hi)
{
    size_t i;
    uint32_t span = (uint32_t)(hi - lo + 1);
    for (i = 0u; i < n; ++i)
        dst[i] = (int8_t)(lo + (int32_t)(gpt2_prng(rng) % span));
}

nma_gpt2_cfg_t nma_gpt2_default_cfg(void)
{
    nma_gpt2_cfg_t c;
    c.n_layers   = 4u;
    c.d_model    = 64u;
    c.n_heads    = 4u;
    c.d_ff       = 256u;
    c.seq_len    = 16u;
    c.vocab_size = 256u;
    c.qkv_shift  = 3u;
    c.qk_shift   = 3u;
    c.av_shift   = 15u;
    c.out_shift  = 3u;
    c.up_shift   = 3u;
    c.req_shift  = 2u;
    c.down_shift = 4u;
    c.lm_shift   = 3u;
    return c;
}

nma_gpt2_cfg_t nma_gpt2_sim_cfg(void)
{
    nma_gpt2_cfg_t c;
    c.n_layers   = 1u;
    c.d_model    = 16u;
    c.n_heads    = 2u;
    c.d_ff       = 32u;
    c.seq_len    = 4u;
    c.vocab_size = 16u;
    c.qkv_shift  = 2u;
    c.qk_shift   = 2u;
    c.av_shift   = 14u;
    c.out_shift  = 2u;
    c.up_shift   = 2u;
    c.req_shift  = 2u;
    c.down_shift = 2u;
    c.lm_shift   = 2u;
    return c;
}

int nma_gpt2_weights_init(nma_gpt2_weights_t *w, const nma_gpt2_cfg_t *cfg, uint32_t seed)
{
    uint32_t rng = seed ^ 0x47505432u;
    size_t l_mm, l_mf, l_m, i;
    if (!w || !cfg || cfg->n_layers == 0u || cfg->n_heads == 0u ||
        (cfg->d_model % cfg->n_heads) != 0u)
        return -1;
    memset(w, 0, sizeof(*w));
    w->cfg = *cfg;

    l_mm = (size_t)cfg->n_layers * cfg->d_model * cfg->d_model;
    l_mf = (size_t)cfg->n_layers * cfg->d_model * cfg->d_ff;
    l_m  = (size_t)cfg->n_layers * cfg->d_model;

    w->tok_emb       = (int8_t *)calloc((size_t)cfg->vocab_size * cfg->d_model, sizeof(int8_t));
    w->pos_emb       = (int8_t *)calloc((size_t)cfg->seq_len * cfg->d_model, sizeof(int8_t));
    w->gamma_f       = (int32_t *)calloc(cfg->d_model, sizeof(int32_t));
    w->beta_f        = (int32_t *)calloc(cfg->d_model, sizeof(int32_t));
    w->lm_head       = (int8_t *)calloc((size_t)cfg->d_model * cfg->vocab_size, sizeof(int8_t));
    w->layers.wq     = (int8_t *)calloc(l_mm, sizeof(int8_t));
    w->layers.wk     = (int8_t *)calloc(l_mm, sizeof(int8_t));
    w->layers.wv     = (int8_t *)calloc(l_mm, sizeof(int8_t));
    w->layers.wo     = (int8_t *)calloc(l_mm, sizeof(int8_t));
    w->layers.w_up   = (int8_t *)calloc(l_mf, sizeof(int8_t));
    w->layers.w_down = (int8_t *)calloc(l_mf, sizeof(int8_t));
    w->layers.gamma1 = (int32_t *)calloc(l_m, sizeof(int32_t));
    w->layers.beta1  = (int32_t *)calloc(l_m, sizeof(int32_t));
    w->layers.gamma2 = (int32_t *)calloc(l_m, sizeof(int32_t));
    w->layers.beta2  = (int32_t *)calloc(l_m, sizeof(int32_t));

    if (!w->tok_emb || !w->pos_emb || !w->gamma_f || !w->beta_f || !w->lm_head ||
        !w->layers.wq || !w->layers.wk || !w->layers.wv || !w->layers.wo ||
        !w->layers.w_up || !w->layers.w_down || !w->layers.gamma1 || !w->layers.beta1 ||
        !w->layers.gamma2 || !w->layers.beta2) {
        nma_gpt2_weights_free(w);
        return -1;
    }

    fill_rand_i8(&rng, w->tok_emb, (size_t)cfg->vocab_size * cfg->d_model, -16, 16);
    fill_rand_i8(&rng, w->pos_emb, (size_t)cfg->seq_len * cfg->d_model, -8, 8);
    fill_rand_i8(&rng, w->lm_head, (size_t)cfg->d_model * cfg->vocab_size, -6, 6);
    fill_rand_i8(&rng, w->layers.wq, l_mm, -5, 5);
    fill_rand_i8(&rng, w->layers.wk, l_mm, -5, 5);
    fill_rand_i8(&rng, w->layers.wv, l_mm, -5, 5);
    fill_rand_i8(&rng, w->layers.wo, l_mm, -5, 5);
    fill_rand_i8(&rng, w->layers.w_up, l_mf, -5, 5);
    fill_rand_i8(&rng, w->layers.w_down, l_mf, -5, 5);

    for (i = 0u; i < cfg->d_model; ++i) {
        w->gamma_f[i] = 16384 + (int32_t)(gpt2_prng(&rng) % 16384u);
        w->beta_f[i]  = -8 + (int32_t)(gpt2_prng(&rng) % 17u);
    }
    for (i = 0u; i < l_m; ++i) {
        w->layers.gamma1[i] = 16384 + (int32_t)(gpt2_prng(&rng) % 16384u);
        w->layers.beta1[i]  = -8 + (int32_t)(gpt2_prng(&rng) % 17u);
        w->layers.gamma2[i] = 16384 + (int32_t)(gpt2_prng(&rng) % 16384u);
        w->layers.beta2[i]  = -8 + (int32_t)(gpt2_prng(&rng) % 17u);
    }
    return 0;
}

void nma_gpt2_weights_free(nma_gpt2_weights_t *w)
{
    if (!w)
        return;
    free(w->tok_emb);
    free(w->pos_emb);
    free(w->gamma_f);
    free(w->beta_f);
    free(w->lm_head);
    free(w->layers.wq);
    free(w->layers.wk);
    free(w->layers.wv);
    free(w->layers.wo);
    free(w->layers.w_up);
    free(w->layers.w_down);
    free(w->layers.gamma1);
    free(w->layers.beta1);
    free(w->layers.gamma2);
    free(w->layers.beta2);
    memset(w, 0, sizeof(*w));
}

static void extract_head_q_v(const int8_t *src, int8_t *dst,
                             uint32_t seq, uint32_t d_model,
                             uint32_t head, uint32_t d_head)
{
    uint32_t s, d;
    for (s = 0u; s < seq; ++s) {
        for (d = 0u; d < d_head; ++d)
            dst[s * d_head + d] = src[s * d_model + head * d_head + d];
    }
}

static void extract_head_k_t(const int8_t *src, int8_t *dst_t,
                             uint32_t seq, uint32_t d_model,
                             uint32_t head, uint32_t d_head)
{
    uint32_t s, d;
    for (d = 0u; d < d_head; ++d) {
        for (s = 0u; s < seq; ++s)
            dst_t[d * seq + s] = src[s * d_model + head * d_head + d];
    }
}

static void scatter_head_ctx(const int8_t *head_ctx, int8_t *concat_out,
                             uint32_t seq, uint32_t d_model,
                             uint32_t head, uint32_t d_head)
{
    uint32_t s, d;
    for (s = 0u; s < seq; ++s) {
        for (d = 0u; d < d_head; ++d)
            concat_out[s * d_model + head * d_head + d] = head_ctx[s * d_head + d];
    }
}

nma_status_t nma_model_tiny_gpt2_forward_layers(
    nma_rt_ctx_t *rt, const nma_gpt2_weights_t *w,
    const uint32_t *tokens, int32_t *logits_out, nma_model_report_t *report, int32_t *layer_outputs)
{
    const nma_gpt2_cfg_t *c;
    uint32_t seq, dm, nh, dh, dff, vs, l, s, h, d;
    int32_t *x_i32 = NULL, *tmp_m = NULL, *ffn_up_i32 = NULL;
    int32_t *scores_i32 = NULL, *probs_q15 = NULL, *ctx_i32 = NULL;
    int8_t  *x_i8 = NULL, *q_i8 = NULL, *k_i8 = NULL, *v_i8 = NULL;
    int8_t  *qh = NULL, *kh_t = NULL, *vh = NULL, *prob_i8 = NULL;
    int8_t  *ctx_h = NULL, *concat_i8 = NULL, *ffn_i8 = NULL;
    uint32_t *kv_words = NULL;
    uint32_t kv_spad_base = 0u, kv_alloc_base = 0u, kv_end = 0u, kv_mark_after = 0u;
    uint32_t canary = 0x7ac01eafU, observed_canary = 0u;
    uint32_t mark;
    nma_status_t st = NMA_OK;
    uint32_t hw_ops_start, cpu_ops = 0u;
    uint64_t hw_macs_start, cpu_macs_start;
    uint64_t t0, t1;

    if (!rt || !w || !tokens || !logits_out)
        return NMA_ERR_INVAL;
    c   = &w->cfg;
    seq = c->seq_len;
    dm  = c->d_model;
    nh  = c->n_heads;
    dh  = dm / nh;
    dff = c->d_ff;
    vs  = c->vocab_size;

    x_i32      = (int32_t *)calloc((size_t)seq * dm, sizeof(int32_t));
    tmp_m      = (int32_t *)calloc((size_t)seq * dm, sizeof(int32_t));
    ffn_up_i32 = (int32_t *)calloc((size_t)seq * dff, sizeof(int32_t));
    scores_i32 = (int32_t *)calloc((size_t)seq * seq, sizeof(int32_t));
    probs_q15  = (int32_t *)calloc((size_t)seq * seq, sizeof(int32_t));
    ctx_i32    = (int32_t *)calloc((size_t)seq * dh, sizeof(int32_t));
    x_i8       = (int8_t *)calloc((size_t)seq * dm, sizeof(int8_t));
    q_i8       = (int8_t *)calloc((size_t)seq * dm, sizeof(int8_t));
    k_i8       = (int8_t *)calloc((size_t)seq * dm, sizeof(int8_t));
    v_i8       = (int8_t *)calloc((size_t)seq * dm, sizeof(int8_t));
    qh         = (int8_t *)calloc((size_t)seq * dh, sizeof(int8_t));
    kh_t       = (int8_t *)calloc((size_t)dh * seq, sizeof(int8_t));
    vh         = (int8_t *)calloc((size_t)seq * dh, sizeof(int8_t));
    prob_i8    = (int8_t *)calloc((size_t)seq * seq, sizeof(int8_t));
    ctx_h      = (int8_t *)calloc((size_t)seq * dh, sizeof(int8_t));
    concat_i8  = (int8_t *)calloc((size_t)seq * dm, sizeof(int8_t));
    ffn_i8     = (int8_t *)calloc((size_t)seq * dff, sizeof(int8_t));
    kv_words   = (uint32_t *)calloc(dm / 4u, sizeof(uint32_t));

    if (!x_i32 || !tmp_m || !ffn_up_i32 || !scores_i32 || !probs_q15 || !ctx_i32 ||
        !x_i8 || !q_i8 || !k_i8 || !v_i8 || !qh || !kh_t || !vh || !prob_i8 ||
        !ctx_h || !concat_i8 || !ffn_i8 || !kv_words) {
        st = NMA_ERR_INVAL;
        goto cleanup;
    }

    mark = nma_spad_alloc_mark(&rt->spad);
    if ((uint64_t)dm * c->n_layers + 32u > UINT32_MAX ||
        nma_spad_alloc_bytes(&rt->spad, dm * c->n_layers + 32u, 16u, &kv_alloc_base) != NMA_OK) {
        st = NMA_ERR_RANGE;
        goto cleanup;
    }

    kv_spad_base = kv_alloc_base + 16u;
    kv_end = kv_spad_base + dm * c->n_layers;
    kv_mark_after = rt->spad.cursor;
    if (rt->trace_map) rt->trace_map(rt, "KV", kv_spad_base, dm * c->n_layers);
    st = nma_spad_write32(rt->dev, kv_spad_base - 4u, canary);
    if (st == NMA_OK) st = nma_spad_write32(rt->dev, kv_end, canary);
    if (st != NMA_OK) goto cleanup_spad;

    hw_ops_start = rt->stats.hw_ops;
    hw_macs_start = rt->stats.gemm_hw_macs;
    cpu_macs_start = rt->stats.gemm_cpu_macs;
    t0 = rt->dev->hal->get_time(rt->dev->hal->ctx);

    /* 1. Token + Position embedding lookup (CPU) */
    for (s = 0u; s < seq; ++s) {
        uint32_t tok = tokens[s] % vs;
        for (d = 0u; d < dm; ++d) {
            int32_t v = (int32_t)w->tok_emb[tok * dm + d] + (int32_t)w->pos_emb[s * dm + d];
            x_i32[s * dm + d] = v;
        }
    }
    cpu_ops += 1u;

    for (l = 0u; l < c->n_layers; ++l) {
        uint64_t layer_start = rt->dev->hal->get_time(rt->dev->hal->ctx);
        uint64_t layer_guard = rt->spad.validation_ticks;
        uint64_t layer_ddr = rt->stats.ddr_host_ticks;
        uint32_t layer_allocs = rt->spad.total_allocations;
        uint64_t layer_reuses = rt->stats.resident_reuses;
        uint64_t layer_saved = rt->stats.intermediate_bytes_saved;
        rt->layer_index = l + 1u;
        rt->spad.layer_highwater = rt->spad.cursor;
        const int8_t *wq = &w->layers.wq[(size_t)l * dm * dm];
        const int8_t *wk = &w->layers.wk[(size_t)l * dm * dm];
        const int8_t *wv = &w->layers.wv[(size_t)l * dm * dm];
        const int8_t *wo = &w->layers.wo[(size_t)l * dm * dm];
        const int8_t *wu = &w->layers.w_up[(size_t)l * dm * dff];
        const int8_t *wd = &w->layers.w_down[(size_t)l * dff * dm];
        const int32_t *g1 = &w->layers.gamma1[(size_t)l * dm];
        const int32_t *b1 = &w->layers.beta1[(size_t)l * dm];
        const int32_t *g2 = &w->layers.gamma2[(size_t)l * dm];
        const int32_t *b2 = &w->layers.beta2[(size_t)l * dm];

#ifdef NMA_PHASE13
        const int resident = nma_model_whole_gemm && rt->mode == NMA_RT_M3 &&
            dm == 64u && dff == 256u && nh == 4u && dh == 16u && c->n_layers == 4u &&
            nma_rows_enabled(rt, 3, seq, dm);
#endif
        /* Pre-LN + Requant */
#ifdef NMA_PHASE13
        if (dm == 64u && nma_rows_enabled(rt, 1, seq, dm)) {
            st = nma_rows_layernorm(rt, x_i32, g1, b1, NULL, x_i8);
            if (st != NMA_OK) goto cleanup_spad;
        } else
#endif
        {
            for (s = 0u; s < seq; ++s) {
                st = nma_op_sfu_layernorm(rt, &x_i32[s * dm], g1, b1, &tmp_m[s * dm], dm, 1);
                if (st != NMA_OK) goto cleanup_spad;
            }
            st = nma_op_sfu_requant(rt, tmp_m, x_i8, seq * dm, 1u, 1);
            if (st != NMA_OK) goto cleanup_spad;
        }

        /* Q, K, V projections (shift=0 in GEMM for multi-K-tile HW, shift applied in SFU requant) */
#ifdef NMA_PHASE13
        if (resident && nma_rows_mode >= 4) {
            st = nma_resident_qkv(rt, x_i8, wq, wk, wv, q_i8, k_i8, v_i8,
                                  (uint8_t)(c->qkv_shift + 1u));
            if (st != NMA_OK) goto cleanup_spad;
        } else
#endif
        {
            if (rt->mode >= NMA_RT_M3) {
                st = nma_op_int8_gemm_post(rt, x_i8, wq, q_i8, seq, dm, dm, (uint8_t)(c->qkv_shift + 1u), 0);
            } else {
                st = nma_op_int8_gemm(rt, x_i8, wq, NULL, tmp_m, seq, dm, dm, 0u, NMA_ACT_NONE, 0);
                if (st != NMA_OK) goto cleanup_spad;
                st = nma_op_sfu_requant(rt, tmp_m, q_i8, seq * dm, (uint8_t)(c->qkv_shift + 1u), 1);
            }
            if (st != NMA_OK) goto cleanup_spad;


            if (rt->mode >= NMA_RT_M3) {
                st = nma_op_int8_gemm_post(rt, x_i8, wk, k_i8, seq, dm, dm, (uint8_t)(c->qkv_shift + 1u), 0);
            } else {
                st = nma_op_int8_gemm(rt, x_i8, wk, NULL, tmp_m, seq, dm, dm, 0u, NMA_ACT_NONE, 0);
                if (st != NMA_OK) goto cleanup_spad;
                st = nma_op_sfu_requant(rt, tmp_m, k_i8, seq * dm, (uint8_t)(c->qkv_shift + 1u), 1);
            }
            if (st != NMA_OK) goto cleanup_spad;


            if (rt->mode >= NMA_RT_M3) {
                st = nma_op_int8_gemm_post(rt, x_i8, wv, v_i8, seq, dm, dm, (uint8_t)(c->qkv_shift + 1u), 0);
            } else {
                st = nma_op_int8_gemm(rt, x_i8, wv, NULL, tmp_m, seq, dm, dm, 0u, NMA_ACT_NONE, 0);
                if (st != NMA_OK) goto cleanup_spad;
                st = nma_op_sfu_requant(rt, tmp_m, v_i8, seq * dm, (uint8_t)(c->qkv_shift + 1u), 1);
            }
            if (st != NMA_OK) goto cleanup_spad;
        }

        /* KV Cache write + read round-trip check for token 0 of this layer */
        memcpy(kv_words, k_i8, dm);
        st = nma_op_kv_write(rt, kv_words, kv_spad_base, 0u, (uint16_t)l,
                             (uint16_t)(dm / 4u), dm, dm * 8u);
        if (st != NMA_OK) goto cleanup_spad;
        st = nma_op_kv_read(rt, kv_spad_base, kv_words, 0u, (uint16_t)l,
                            (uint16_t)(dm / 4u), dm, dm * 8u);
        if (st != NMA_OK) goto cleanup_spad;

        if (memcmp(kv_words, k_i8, dm) != 0) {
            st = NMA_ERR_HW_ERROR;
            goto cleanup_spad;
        }
        st = nma_spad_read32(rt->dev, kv_spad_base - 4u, &observed_canary);
        if (st != NMA_OK || observed_canary != canary) {
            st = NMA_ERR_HW_ERROR;
            goto cleanup_spad;
        }
        st = nma_spad_read32(rt->dev, kv_end, &observed_canary);
        if (st != NMA_OK || observed_canary != canary || rt->spad.cursor != kv_mark_after) {
            st = NMA_ERR_HW_ERROR;
            goto cleanup_spad;
        }

        /* Multi-head causal attention */
        for (h = 0u; h < nh; ++h) {
            extract_head_q_v(q_i8, qh, seq, dm, h, dh);
            extract_head_k_t(k_i8, kh_t, seq, dm, h, dh);
            extract_head_q_v(v_i8, vh, seq, dm, h, dh);
            cpu_ops += 1u;

#ifdef NMA_PHASE13
            if (resident && nma_rows_mode >= 4) {
                st = nma_resident_head(rt, qh, kh_t, vh, ctx_h, 1, c->av_shift);
                if (st != NMA_OK) goto cleanup_spad;
            } else
#endif
            {
                st = nma_op_int8_gemm(rt, qh, kh_t, NULL, scores_i32,
                                      seq, seq, dh, 0u, NMA_ACT_NONE, 0);
                if (st != NMA_OK) goto cleanup_spad;


#ifdef NMA_PHASE13
                if (nma_rows_enabled(rt, 2, seq, seq)) {
                    st = nma_rows_softmax(rt, scores_i32, prob_i8, 1);
                    if (st != NMA_OK) goto cleanup_spad;
                } else
#endif
                {
                    for (s = 0u; s < seq; ++s) {
                        st = nma_op_sfu_causal_softmax(rt, &scores_i32[s * seq],
                                                       &probs_q15[s * seq], seq, s);
                        if (st != NMA_OK) goto cleanup_spad;
                    }
                    st = nma_op_sfu_requant(rt, probs_q15, prob_i8, seq * seq, 9u, 1);
                    if (st != NMA_OK) goto cleanup_spad;
                }

                if (rt->mode >= NMA_RT_M3) {
                    st = nma_op_int8_gemm_post(rt, prob_i8, vh, ctx_h, seq, dh, seq, c->av_shift, 0);
                } else {
                    st = nma_op_int8_gemm(rt, prob_i8, vh, NULL, ctx_i32,
                    seq, dh, seq, 0u, NMA_ACT_NONE, 0);
                    if (st != NMA_OK) goto cleanup_spad;
                    st = nma_op_sfu_requant(rt, ctx_i32, ctx_h, seq * dh, c->av_shift, 1);
                }
                if (st != NMA_OK) goto cleanup_spad;
            }

            scatter_head_ctx(ctx_h, concat_i8, seq, dm, h, dh);
            cpu_ops += 1u;
        }

        /* Output projection + Residual */
#ifdef NMA_PHASE13
        if (resident && nma_rows_mode >= 4) {
            st = nma_resident_output(rt, concat_i8, wo, x_i32, c->out_shift);
            if (st != NMA_OK) goto cleanup_spad;
        } else
#endif
        {
            st = nma_op_int8_gemm(rt, concat_i8, wo, NULL, tmp_m,
                                  seq, dm, dm, 0u, NMA_ACT_NONE, 0);
            if (st != NMA_OK) goto cleanup_spad;


            st = nma_op_sfu_residual(rt, x_i32, tmp_m, x_i32, seq * dm, c->out_shift);
            if (st != NMA_OK) goto cleanup_spad;
        }

        /* Post-LN + FFN (Up -> GELU -> Requant -> Down -> Residual) */
#ifdef NMA_PHASE13
        if (dm == 64u && nma_rows_enabled(rt, 1, seq, dm)) {
            st = nma_rows_layernorm(rt, x_i32, g2, b2, NULL, x_i8);
            if (st != NMA_OK) goto cleanup_spad;
        } else
#endif
        {
            for (s = 0u; s < seq; ++s) {
                st = nma_op_sfu_layernorm(rt, &x_i32[s * dm], g2, b2, &tmp_m[s * dm], dm, 1);
                if (st != NMA_OK) goto cleanup_spad;
            }
            st = nma_op_sfu_requant(rt, tmp_m, x_i8, seq * dm, 1u, 1);
            if (st != NMA_OK) goto cleanup_spad;
        }

#ifdef NMA_PHASE13
        if (resident) {
            st = nma_resident_ffn(rt, x_i8, wu, wd, x_i32, c->req_shift, c->down_shift);
            if (st != NMA_OK) goto cleanup_spad;
        } else
#endif
        {
            if (rt->mode >= NMA_RT_M3) {
                st = nma_op_int8_gemm_post(rt, x_i8, wu, ffn_i8, seq, dff, dm, c->req_shift, 1);
                if (st != NMA_OK) goto cleanup_spad;
            } else {
                st = nma_op_int8_gemm(rt, x_i8, wu, NULL, ffn_up_i32,
                                      seq, dff, dm, 0u, NMA_ACT_NONE, 0);
                if (st != NMA_OK) goto cleanup_spad;


                for (s = 0u; s < seq; ++s) {
                    st = nma_op_sfu_gelu(rt, &ffn_up_i32[s * dff], &ffn_up_i32[s * dff], dff);
                    if (st != NMA_OK) goto cleanup_spad;
                    st = nma_op_sfu_requant(rt, &ffn_up_i32[s * dff], &ffn_i8[s * dff],
                                            dff, c->req_shift, 1);
                    if (st != NMA_OK) goto cleanup_spad;
                }
            }

            st = nma_op_int8_gemm(rt, ffn_i8, wd, NULL, tmp_m,
                                  seq, dm, dff, 0u, NMA_ACT_NONE, 0);
            if (st != NMA_OK) goto cleanup_spad;


            st = nma_op_sfu_residual(rt, x_i32, tmp_m, x_i32, seq * dm, c->down_shift);
            if (st != NMA_OK) goto cleanup_spad;
        }

        if (rt->spad.cursor != kv_mark_after) {
            st = NMA_ERR_HW_ERROR;
            goto cleanup_spad;
        }
        if (l < 16u) {
            rt->layer_ticks[l] = rt->dev->hal->get_time(rt->dev->hal->ctx) - layer_start;
            rt->layer_validation_ticks[l] = rt->spad.validation_ticks - layer_guard;
            rt->layer_ddr_ticks[l] = rt->stats.ddr_host_ticks - layer_ddr;
            rt->layer_spad_highwater[l] = rt->spad.layer_highwater;
            rt->layer_allocations[l] = rt->spad.total_allocations - layer_allocs;
            rt->layer_reuses[l] = rt->stats.resident_reuses - layer_reuses;
            rt->layer_intermediate_saved[l] = rt->stats.intermediate_bytes_saved - layer_saved;
        }
        if (layer_outputs) memcpy(layer_outputs + (size_t)l * seq * dm, x_i32, (size_t)seq * dm * sizeof(int32_t));
    }

    rt->layer_index = c->n_layers + 1u;
    /* Final LayerNorm + Requant + LM Head */
#ifdef NMA_PHASE13
    if (dm == 64u && nma_rows_enabled(rt, 1, seq, dm)) {
        st = nma_rows_layernorm(rt, x_i32, w->gamma_f, w->beta_f, NULL, x_i8);
        if (st != NMA_OK) goto cleanup_spad;
    } else
#endif
    {
        for (s = 0u; s < seq; ++s) {
            st = nma_op_sfu_layernorm(rt, &x_i32[s * dm], w->gamma_f, w->beta_f,
                                      &tmp_m[s * dm], dm, 1);
            if (st != NMA_OK) goto cleanup_spad;
        }
        st = nma_op_sfu_requant(rt, tmp_m, x_i8, seq * dm, 1u, 1);
        if (st != NMA_OK) goto cleanup_spad;
    }

    st = nma_op_int8_gemm(rt, x_i8, w->lm_head, NULL, logits_out,
                          seq, vs, dm, 0u, NMA_ACT_NONE, 0);
    if (st != NMA_OK) goto cleanup_spad;


    t1 = rt->dev->hal->get_time(rt->dev->hal->ctx);
    if (report) {
        uint32_t hw_ops = rt->stats.hw_ops - hw_ops_start;
        memset(report, 0, sizeof(*report));
        report->hw_ops           = hw_ops;
        report->cpu_ops          = cpu_ops;
        report->total_ops        = hw_ops + cpu_ops;
        report->hw_op_ratio_pct  = (report->total_ops > 0u)
                                       ? (100.0 * (double)hw_ops / (double)report->total_ops)
                                       : 0.0;
        report->cpu_op_ratio_pct = 100.0 - report->hw_op_ratio_pct;
        report->hw_macs          = rt->stats.gemm_hw_macs - hw_macs_start;
        report->cpu_macs         = rt->stats.gemm_cpu_macs - cpu_macs_start;
        report->total_macs       = report->hw_macs + report->cpu_macs;
        report->hw_mac_ratio_pct = report->total_macs ?
            100.0 * (double)report->hw_macs / (double)report->total_macs : 0.0;
        report->npu_total_ticks  = t1 - t0;
    }

cleanup_spad:
    nma_spad_alloc_release(&rt->spad, mark);
cleanup:
    free(x_i32); free(tmp_m); free(ffn_up_i32); free(scores_i32);
    free(probs_q15); free(ctx_i32); free(x_i8); free(q_i8);
    free(k_i8); free(v_i8); free(qh); free(kh_t); free(vh);
    free(prob_i8); free(ctx_h); free(concat_i8); free(ffn_i8);
    free(kv_words);
    return st;
}

void nma_model_tiny_gpt2_cpu_ref_layers(const nma_gpt2_weights_t *w,
                                 const uint32_t *tokens,
                                 int32_t *logits_out, int32_t *layer_outputs)
{
    const nma_gpt2_cfg_t *c = &w->cfg;
    uint32_t seq = c->seq_len, dm = c->d_model, nh = c->n_heads;
    uint32_t dh = dm / nh, dff = c->d_ff, vs = c->vocab_size;
    uint32_t l, s, h, d;

    int32_t *x_i32      = (int32_t *)calloc((size_t)seq * dm, sizeof(int32_t));
    int32_t *tmp_m      = (int32_t *)calloc((size_t)seq * dm, sizeof(int32_t));
    int32_t *ffn_up_i32 = (int32_t *)calloc((size_t)seq * dff, sizeof(int32_t));
    int32_t *scores_i32 = (int32_t *)calloc((size_t)seq * seq, sizeof(int32_t));
    int32_t *probs_q15  = (int32_t *)calloc((size_t)seq * seq, sizeof(int32_t));
    int32_t *ctx_i32    = (int32_t *)calloc((size_t)seq * dh, sizeof(int32_t));
    int8_t  *x_i8       = (int8_t *)calloc((size_t)seq * dm, sizeof(int8_t));
    int8_t  *q_i8       = (int8_t *)calloc((size_t)seq * dm, sizeof(int8_t));
    int8_t  *k_i8       = (int8_t *)calloc((size_t)seq * dm, sizeof(int8_t));
    int8_t  *v_i8       = (int8_t *)calloc((size_t)seq * dm, sizeof(int8_t));
    int8_t  *qh         = (int8_t *)calloc((size_t)seq * dh, sizeof(int8_t));
    int8_t  *kh_t       = (int8_t *)calloc((size_t)dh * seq, sizeof(int8_t));
    int8_t  *vh         = (int8_t *)calloc((size_t)seq * dh, sizeof(int8_t));
    int8_t  *prob_i8    = (int8_t *)calloc((size_t)seq * seq, sizeof(int8_t));
    int8_t  *ctx_h      = (int8_t *)calloc((size_t)seq * dh, sizeof(int8_t));
    int8_t  *concat_i8  = (int8_t *)calloc((size_t)seq * dm, sizeof(int8_t));
    int8_t  *ffn_i8     = (int8_t *)calloc((size_t)seq * dff, sizeof(int8_t));

    for (s = 0u; s < seq; ++s) {
        uint32_t tok = tokens[s] % vs;
        for (d = 0u; d < dm; ++d)
            x_i32[s * dm + d] = (int32_t)w->tok_emb[tok * dm + d] + (int32_t)w->pos_emb[s * dm + d];
    }

    for (l = 0u; l < c->n_layers; ++l) {
        const int8_t *wq = &w->layers.wq[(size_t)l * dm * dm];
        const int8_t *wk = &w->layers.wk[(size_t)l * dm * dm];
        const int8_t *wv = &w->layers.wv[(size_t)l * dm * dm];
        const int8_t *wo = &w->layers.wo[(size_t)l * dm * dm];
        const int8_t *wu = &w->layers.w_up[(size_t)l * dm * dff];
        const int8_t *wd = &w->layers.w_down[(size_t)l * dff * dm];
        const int32_t *g1 = &w->layers.gamma1[(size_t)l * dm];
        const int32_t *b1 = &w->layers.beta1[(size_t)l * dm];
        const int32_t *g2 = &w->layers.gamma2[(size_t)l * dm];
        const int32_t *b2 = &w->layers.beta2[(size_t)l * dm];

        for (s = 0u; s < seq; ++s)
            nma_golden_layernorm_q15(&x_i32[s * dm], g1, b1, &tmp_m[s * dm], dm, 1);
        nma_golden_requant_i8(tmp_m, x_i8, seq * dm, 1u, 1);

        nma_cpu_gemm_i8(x_i8, wq, NULL, tmp_m, seq, dm, dm, 0u, NMA_ACT_NONE, 0, NULL);
        nma_golden_requant_i8(tmp_m, q_i8, seq * dm, (uint8_t)(c->qkv_shift + 1u), 1);
        nma_cpu_gemm_i8(x_i8, wk, NULL, tmp_m, seq, dm, dm, 0u, NMA_ACT_NONE, 0, NULL);
        nma_golden_requant_i8(tmp_m, k_i8, seq * dm, (uint8_t)(c->qkv_shift + 1u), 1);
        nma_cpu_gemm_i8(x_i8, wv, NULL, tmp_m, seq, dm, dm, 0u, NMA_ACT_NONE, 0, NULL);
        nma_golden_requant_i8(tmp_m, v_i8, seq * dm, (uint8_t)(c->qkv_shift + 1u), 1);

        for (h = 0u; h < nh; ++h) {
            extract_head_q_v(q_i8, qh, seq, dm, h, dh);
            extract_head_k_t(k_i8, kh_t, seq, dm, h, dh);
            extract_head_q_v(v_i8, vh, seq, dm, h, dh);
            nma_cpu_gemm_i8(qh, kh_t, NULL, scores_i32, seq, seq, dh, 0u, NMA_ACT_NONE, 0, NULL);
            for (s = 0u; s < seq; ++s)
                nma_golden_causal_softmax_q15(&scores_i32[s * seq], &probs_q15[s * seq], seq, s);
            nma_golden_requant_i8(probs_q15, prob_i8, seq * seq, 9u, 1);
            nma_cpu_gemm_i8(prob_i8, vh, NULL, ctx_i32, seq, dh, seq, 0u, NMA_ACT_NONE, 0, NULL);
            nma_golden_requant_i8(ctx_i32, ctx_h, seq * dh, c->av_shift, 1);
            scatter_head_ctx(ctx_h, concat_i8, seq, dm, h, dh);
        }

        nma_cpu_gemm_i8(concat_i8, wo, NULL, tmp_m, seq, dm, dm, 0u, NMA_ACT_NONE, 0, NULL);
        nma_golden_residual_i32(x_i32, tmp_m, x_i32, seq * dm, c->out_shift);

        for (s = 0u; s < seq; ++s)
            nma_golden_layernorm_q15(&x_i32[s * dm], g2, b2, &tmp_m[s * dm], dm, 1);
        nma_golden_requant_i8(tmp_m, x_i8, seq * dm, 1u, 1);

        nma_cpu_gemm_i8(x_i8, wu, NULL, ffn_up_i32, seq, dff, dm, 0u, NMA_ACT_NONE, 0, NULL);
        nma_golden_gelu_q8_8(ffn_up_i32, ffn_up_i32, seq * dff);
        nma_golden_requant_i8(ffn_up_i32, ffn_i8, seq * dff, c->req_shift, 1);
        nma_cpu_gemm_i8(ffn_i8, wd, NULL, tmp_m, seq, dm, dff, 0u, NMA_ACT_NONE, 0, NULL);
        nma_golden_residual_i32(x_i32, tmp_m, x_i32, seq * dm, c->down_shift);
        if (layer_outputs) memcpy(layer_outputs + (size_t)l * seq * dm, x_i32, (size_t)seq * dm * sizeof(int32_t));
    }

    for (s = 0u; s < seq; ++s)
        nma_golden_layernorm_q15(&x_i32[s * dm], w->gamma_f, w->beta_f, &tmp_m[s * dm], dm, 1);
    nma_golden_requant_i8(tmp_m, x_i8, seq * dm, 1u, 1);
    nma_cpu_gemm_i8(x_i8, w->lm_head, NULL, logits_out, seq, vs, dm, 0u, NMA_ACT_NONE, 0, NULL);

    free(x_i32); free(tmp_m); free(ffn_up_i32); free(scores_i32);
    free(probs_q15); free(ctx_i32); free(x_i8); free(q_i8);
    free(k_i8); free(v_i8); free(qh); free(kh_t); free(vh);
    free(prob_i8); free(ctx_h); free(concat_i8); free(ffn_i8);
}

void nma_model_compare_logits(const int32_t *hw_logits, const int32_t *ref_logits,
                              uint32_t rows, uint32_t cols, uint32_t eval_row,
                              nma_model_report_t *report)
{
    uint32_t total = rows * cols;
    uint32_t i, c;
    int64_t sum_err = 0;
    int32_t max_err = 0;
    uint32_t exact = 0u;
    uint32_t best_hw_idx = 0u, best_ref_idx = 0u;
    int32_t best_hw_val, best_ref_val;
    const int32_t *r_hw, *r_ref;

    if (!hw_logits || !ref_logits || !report || total == 0u)
        return;

    for (i = 0u; i < total; ++i) {
        int32_t d = hw_logits[i] - ref_logits[i];
        int32_t ad = (d < 0) ? -d : d;
        if (ad == 0)
            exact++;
        if (ad > max_err)
            max_err = ad;
        sum_err += ad;
    }

    r_hw = &hw_logits[(size_t)eval_row * cols];
    r_ref = &ref_logits[(size_t)eval_row * cols];
    best_hw_val = r_hw[0];
    best_ref_val = r_ref[0];
    for (c = 1u; c < cols; ++c) {
        if (r_hw[c] > best_hw_val) { best_hw_val = r_hw[c]; best_hw_idx = c; }
        if (r_ref[c] > best_ref_val) { best_ref_val = r_ref[c]; best_ref_idx = c; }
    }

    report->max_abs_err       = max_err;
    report->mean_abs_err      = (double)sum_err / (double)total;
    report->exact_match_count = exact;
    report->total_outputs     = total;
    report->top1_hw           = (int32_t)best_hw_idx;
    report->top1_ref          = (int32_t)best_ref_idx;
    report->top1_match        = (best_hw_idx == best_ref_idx) ? 1 : 0;
}

nma_status_t nma_model_tiny_gpt2_forward(
    nma_rt_ctx_t *rt, const nma_gpt2_weights_t *w,
    const uint32_t *tokens, int32_t *logits_out, nma_model_report_t *report)
{
    return nma_model_tiny_gpt2_forward_layers(rt, w, tokens, logits_out, report, NULL);
}

void nma_model_tiny_gpt2_cpu_ref(const nma_gpt2_weights_t *w,
                                 const uint32_t *tokens,
                                 int32_t *logits_out)
{
    nma_model_tiny_gpt2_cpu_ref_layers(w, tokens, logits_out, NULL);
}
