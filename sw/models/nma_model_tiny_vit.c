#include "nma_models.h"
#include "nma_operators.h"
#ifdef NMA_PHASE13
#include "nma_resident.h"
#endif
#include "nma_golden.h"
#include "nma_benchmark.h"
#include <stdlib.h>
#include <string.h>

static uint32_t vit_prng(uint32_t *state)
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

static void vit_fill_i8(uint32_t *rng, int8_t *dst, size_t n, int32_t lo, int32_t hi)
{
    size_t i;
    uint32_t span = (uint32_t)(hi - lo + 1);
    for (i = 0u; i < n; ++i)
        dst[i] = (int8_t)(lo + (int32_t)(vit_prng(rng) % span));
}

nma_vit_cfg_t nma_vit_default_cfg(void)
{
    nma_vit_cfg_t c;
    c.img_h       = 16u;
    c.img_w       = 16u;
    c.in_channels = 4u;
    c.patch_size  = 4u; /* 16 patches, patch_dim = 64 */
    c.n_layers    = 4u;
    c.d_model     = 64u;
    c.n_heads     = 4u;
    c.d_ff        = 256u;
    c.num_classes = 16u;
    c.patch_shift = 3u;
    c.qkv_shift   = 3u;
    c.qk_shift    = 3u;
    c.av_shift    = 15u;
    c.out_shift   = 3u;
    c.up_shift    = 3u;
    c.req_shift   = 2u;
    c.down_shift  = 4u;
    c.cls_shift   = 3u;
    return c;
}

nma_vit_cfg_t nma_vit_sim_cfg(void)
{
    nma_vit_cfg_t c;
    c.img_h       = 8u;
    c.img_w       = 8u;
    c.in_channels = 1u;
    c.patch_size  = 4u; /* 4 patches, patch_dim = 16 */
    c.n_layers    = 1u;
    c.d_model     = 16u;
    c.n_heads     = 2u;
    c.d_ff        = 32u;
    c.num_classes = 8u;
    c.patch_shift = 2u;
    c.qkv_shift   = 2u;
    c.qk_shift    = 2u;
    c.av_shift    = 14u;
    c.out_shift   = 2u;
    c.up_shift    = 2u;
    c.req_shift   = 2u;
    c.down_shift  = 2u;
    c.cls_shift   = 2u;
    return c;
}

uint32_t nma_vit_num_patches(const nma_vit_cfg_t *cfg)
{
    return (cfg->img_h / cfg->patch_size) * (cfg->img_w / cfg->patch_size);
}

uint32_t nma_vit_patch_dim(const nma_vit_cfg_t *cfg)
{
    return cfg->in_channels * cfg->patch_size * cfg->patch_size;
}

int nma_vit_weights_init(nma_vit_weights_t *w, const nma_vit_cfg_t *cfg, uint32_t seed)
{
    uint32_t rng = seed ^ 0x56695431u;
    uint32_t np, pd;
    size_t l_mm, l_mf, l_m, i;
    if (!w || !cfg || cfg->n_layers == 0u || cfg->n_heads == 0u ||
        (cfg->d_model % cfg->n_heads) != 0u)
        return -1;
    memset(w, 0, sizeof(*w));
    w->cfg = *cfg;

    np   = nma_vit_num_patches(cfg);
    pd   = nma_vit_patch_dim(cfg);
    l_mm = (size_t)cfg->n_layers * cfg->d_model * cfg->d_model;
    l_mf = (size_t)cfg->n_layers * cfg->d_model * cfg->d_ff;
    l_m  = (size_t)cfg->n_layers * cfg->d_model;

    w->patch_proj = (int8_t *)calloc((size_t)pd * cfg->d_model, sizeof(int8_t));
    w->pos_emb    = (int32_t *)calloc((size_t)np * cfg->d_model, sizeof(int32_t));
    w->wq         = (int8_t *)calloc(l_mm, sizeof(int8_t));
    w->wk         = (int8_t *)calloc(l_mm, sizeof(int8_t));
    w->wv         = (int8_t *)calloc(l_mm, sizeof(int8_t));
    w->wo         = (int8_t *)calloc(l_mm, sizeof(int8_t));
    w->w_up       = (int8_t *)calloc(l_mf, sizeof(int8_t));
    w->w_down     = (int8_t *)calloc(l_mf, sizeof(int8_t));
    w->gamma1     = (int32_t *)calloc(l_m, sizeof(int32_t));
    w->beta1      = (int32_t *)calloc(l_m, sizeof(int32_t));
    w->gamma2     = (int32_t *)calloc(l_m, sizeof(int32_t));
    w->beta2      = (int32_t *)calloc(l_m, sizeof(int32_t));
    w->gamma_f    = (int32_t *)calloc(cfg->d_model, sizeof(int32_t));
    w->beta_f     = (int32_t *)calloc(cfg->d_model, sizeof(int32_t));
    w->cls_head   = (int8_t *)calloc((size_t)cfg->d_model * cfg->num_classes, sizeof(int8_t));

    if (!w->patch_proj || !w->pos_emb || !w->wq || !w->wk || !w->wv || !w->wo ||
        !w->w_up || !w->w_down || !w->gamma1 || !w->beta1 || !w->gamma2 || !w->beta2 ||
        !w->gamma_f || !w->beta_f || !w->cls_head) {
        nma_vit_weights_free(w);
        return -1;
    }

    vit_fill_i8(&rng, w->patch_proj, (size_t)pd * cfg->d_model, -6, 6);
    vit_fill_i8(&rng, w->wq, l_mm, -5, 5);
    vit_fill_i8(&rng, w->wk, l_mm, -5, 5);
    vit_fill_i8(&rng, w->wv, l_mm, -5, 5);
    vit_fill_i8(&rng, w->wo, l_mm, -5, 5);
    vit_fill_i8(&rng, w->w_up, l_mf, -5, 5);
    vit_fill_i8(&rng, w->w_down, l_mf, -5, 5);
    vit_fill_i8(&rng, w->cls_head, (size_t)cfg->d_model * cfg->num_classes, -6, 6);

    for (i = 0u; i < (size_t)np * cfg->d_model; ++i)
        w->pos_emb[i] = -16 + (int32_t)(vit_prng(&rng) % 33u);
    for (i = 0u; i < cfg->d_model; ++i) {
        w->gamma_f[i] = 16384 + (int32_t)(vit_prng(&rng) % 16384u);
        w->beta_f[i]  = -8 + (int32_t)(vit_prng(&rng) % 17u);
    }
    for (i = 0u; i < l_m; ++i) {
        w->gamma1[i] = 16384 + (int32_t)(vit_prng(&rng) % 16384u);
        w->beta1[i]  = -8 + (int32_t)(vit_prng(&rng) % 17u);
        w->gamma2[i] = 16384 + (int32_t)(vit_prng(&rng) % 16384u);
        w->beta2[i]  = -8 + (int32_t)(vit_prng(&rng) % 17u);
    }
    return 0;
}

void nma_vit_weights_free(nma_vit_weights_t *w)
{
    if (!w)
        return;
    free(w->patch_proj);
    free(w->pos_emb);
    free(w->wq);
    free(w->wk);
    free(w->wv);
    free(w->wo);
    free(w->w_up);
    free(w->w_down);
    free(w->gamma1);
    free(w->beta1);
    free(w->gamma2);
    free(w->beta2);
    free(w->gamma_f);
    free(w->beta_f);
    free(w->cls_head);
    memset(w, 0, sizeof(*w));
}

static void im2patch(const nma_vit_cfg_t *c, const int8_t *img_chw, int8_t *patches)
{
    uint32_t gh = c->img_h / c->patch_size;
    uint32_t gw = c->img_w / c->patch_size;
    uint32_t pd = nma_vit_patch_dim(c);
    uint32_t py, px, ch, dy, dx;
    for (py = 0u; py < gh; ++py) {
        for (px = 0u; px < gw; ++px) {
            uint32_t p_idx = py * gw + px;
            uint32_t off = 0u;
            for (ch = 0u; ch < c->in_channels; ++ch) {
                for (dy = 0u; dy < c->patch_size; ++dy) {
                    for (dx = 0u; dx < c->patch_size; ++dx) {
                        uint32_t y = py * c->patch_size + dy;
                        uint32_t x = px * c->patch_size + dx;
                        patches[p_idx * pd + off++] =
                            img_chw[(ch * c->img_h + y) * c->img_w + x];
                    }
                }
            }
        }
    }
}

static void vit_extract_head(const int8_t *src, int8_t *dst,
                             uint32_t np, uint32_t dm, uint32_t h, uint32_t dh)
{
    uint32_t p, d;
    for (p = 0u; p < np; ++p)
        for (d = 0u; d < dh; ++d)
            dst[p * dh + d] = src[p * dm + h * dh + d];
}

static void vit_extract_head_t(const int8_t *src, int8_t *dst_t,
                               uint32_t np, uint32_t dm, uint32_t h, uint32_t dh)
{
    uint32_t p, d;
    for (d = 0u; d < dh; ++d)
        for (p = 0u; p < np; ++p)
            dst_t[d * np + p] = src[p * dm + h * dh + d];
}

static void vit_scatter_head(const int8_t *ctx_h, int8_t *concat_out,
                             uint32_t np, uint32_t dm, uint32_t h, uint32_t dh)
{
    uint32_t p, d;
    for (p = 0u; p < np; ++p)
        for (d = 0u; d < dh; ++d)
            concat_out[p * dm + h * dh + d] = ctx_h[p * dh + d];
}

nma_status_t nma_model_tiny_vit_forward_layers(
    nma_rt_ctx_t *rt, const nma_vit_weights_t *w,
    const int8_t *img_chw, int32_t *logits_out, nma_model_report_t *report, int32_t *layer_outputs)
{
    const nma_vit_cfg_t *c;
    uint32_t np, pd, dm, nh, dh, dff, nc, l, p, h, d;
    int8_t  *patches = NULL, *x_i8 = NULL, *q_i8 = NULL, *k_i8 = NULL, *v_i8 = NULL;
    int8_t  *qh = NULL, *kh_t = NULL, *vh = NULL, *prob_i8 = NULL;
    int8_t  *ctx_h = NULL, *concat_i8 = NULL, *ffn_i8 = NULL, *pooled_i8 = NULL;
    int32_t *x_i32 = NULL, *tmp_m = NULL, *ffn_up_i32 = NULL;
    int32_t *scores_i32 = NULL, *probs_q15 = NULL, *ctx_i32 = NULL, *pooled_i32 = NULL;
    nma_status_t st = NMA_OK;
    uint32_t hw_ops_start, cpu_ops = 0u;
    uint64_t hw_macs_start, cpu_macs_start, head_hw_start;
    uint32_t initial_mark;
    uint64_t t0, t1;

    if (!rt || !w || !img_chw || !logits_out)
        return NMA_ERR_INVAL;
    c   = &w->cfg;
    np  = nma_vit_num_patches(c);
    pd  = nma_vit_patch_dim(c);
    dm  = c->d_model;
    nh  = c->n_heads;
    dh  = dm / nh;
    dff = c->d_ff;
    nc  = c->num_classes;

    patches    = (int8_t *)calloc((size_t)np * pd, sizeof(int8_t));
    x_i32      = (int32_t *)calloc((size_t)np * dm, sizeof(int32_t));
    tmp_m      = (int32_t *)calloc((size_t)np * dm, sizeof(int32_t));
    ffn_up_i32 = (int32_t *)calloc((size_t)np * dff, sizeof(int32_t));
    scores_i32 = (int32_t *)calloc((size_t)np * np, sizeof(int32_t));
    probs_q15  = (int32_t *)calloc((size_t)np * np, sizeof(int32_t));
    ctx_i32    = (int32_t *)calloc((size_t)np * dh, sizeof(int32_t));
    pooled_i32 = (int32_t *)calloc(dm, sizeof(int32_t));
    x_i8       = (int8_t *)calloc((size_t)np * dm, sizeof(int8_t));
    q_i8       = (int8_t *)calloc((size_t)np * dm, sizeof(int8_t));
    k_i8       = (int8_t *)calloc((size_t)np * dm, sizeof(int8_t));
    v_i8       = (int8_t *)calloc((size_t)np * dm, sizeof(int8_t));
    qh         = (int8_t *)calloc((size_t)np * dh, sizeof(int8_t));
    kh_t       = (int8_t *)calloc((size_t)dh * np, sizeof(int8_t));
    vh         = (int8_t *)calloc((size_t)np * dh, sizeof(int8_t));
    prob_i8    = (int8_t *)calloc((size_t)np * np, sizeof(int8_t));
    ctx_h      = (int8_t *)calloc((size_t)np * dh, sizeof(int8_t));
    concat_i8  = (int8_t *)calloc((size_t)np * dm, sizeof(int8_t));
    ffn_i8     = (int8_t *)calloc((size_t)np * dff, sizeof(int8_t));
    pooled_i8  = (int8_t *)calloc(dm, sizeof(int8_t));

    if (!patches || !x_i32 || !tmp_m || !ffn_up_i32 || !scores_i32 || !probs_q15 ||
        !ctx_i32 || !pooled_i32 || !x_i8 || !q_i8 || !k_i8 || !v_i8 || !qh ||
        !kh_t || !vh || !prob_i8 || !ctx_h || !concat_i8 || !ffn_i8 || !pooled_i8) {
        st = NMA_ERR_INVAL;
        goto cleanup;
    }

    initial_mark = nma_spad_alloc_mark(&rt->spad);
    hw_ops_start = rt->stats.hw_ops;
    hw_macs_start = rt->stats.gemm_hw_macs;
    cpu_macs_start = rt->stats.gemm_cpu_macs;
    t0 = rt->dev->hal->get_time(rt->dev->hal->ctx);

    /* 1. Patch extraction (CPU) + Patch Projection (HW) + PosEmb Residual (HW) */
    im2patch(c, img_chw, patches);
    cpu_ops += 1u;

    st = nma_op_int8_gemm(rt, patches, w->patch_proj, NULL, x_i32,
                          np, dm, pd, 0u, NMA_ACT_NONE, 0);
    if (st != NMA_OK) goto cleanup;


    st = nma_op_sfu_residual(rt, x_i32, w->pos_emb, x_i32, np * dm, 0u);
    if (st != NMA_OK) goto cleanup;

    /* 2. Transformer Encoder Layers */
    for (l = 0u; l < c->n_layers; ++l) {
        uint64_t layer_start = rt->dev->hal->get_time(rt->dev->hal->ctx);
        uint64_t layer_guard = rt->spad.validation_ticks;
        uint64_t layer_ddr = rt->stats.ddr_host_ticks;
        uint32_t layer_allocs = rt->spad.total_allocations;
        uint64_t layer_reuses = rt->stats.resident_reuses;
        uint64_t layer_saved = rt->stats.intermediate_bytes_saved;
        rt->layer_index = l + 1u;
        rt->spad.layer_highwater = rt->spad.cursor;
        const int8_t *wq = &w->wq[(size_t)l * dm * dm];
        const int8_t *wk = &w->wk[(size_t)l * dm * dm];
        const int8_t *wv = &w->wv[(size_t)l * dm * dm];
        const int8_t *wo = &w->wo[(size_t)l * dm * dm];
        const int8_t *wu = &w->w_up[(size_t)l * dm * dff];
        const int8_t *wd = &w->w_down[(size_t)l * dff * dm];
        const int32_t *g1 = &w->gamma1[(size_t)l * dm];
        const int32_t *b1 = &w->beta1[(size_t)l * dm];
        const int32_t *g2 = &w->gamma2[(size_t)l * dm];
        const int32_t *b2 = &w->beta2[(size_t)l * dm];

#ifdef NMA_PHASE13
        const int resident = nma_model_whole_gemm && rt->mode == NMA_RT_M3 &&
            dm == 64u && dff == 256u && nh == 4u && dh == 16u && c->n_layers == 4u &&
            nma_rows_enabled(rt, 3, np, dm);
#endif
#ifdef NMA_PHASE13
        if (dm == 64u && nma_rows_enabled(rt, 1, np, dm)) {
            st = nma_rows_layernorm(rt, x_i32, g1, b1, NULL, x_i8);
            if (st != NMA_OK) goto cleanup;
        } else
#endif
        {
            for (p = 0u; p < np; ++p) {
                st = nma_op_sfu_layernorm(rt, &x_i32[p * dm], g1, b1, &tmp_m[p * dm], dm, 1);
                if (st != NMA_OK) goto cleanup;
            }
            st = nma_op_sfu_requant(rt, tmp_m, x_i8, np * dm, 1u, 1);
            if (st != NMA_OK) goto cleanup;
        }

#ifdef NMA_PHASE13
        if (resident && nma_rows_mode >= 4) {
            st = nma_resident_qkv(rt, x_i8, wq, wk, wv, q_i8, k_i8, v_i8,
                                  (uint8_t)(c->qkv_shift + 1u));
            if (st != NMA_OK) goto cleanup;
        } else
#endif
        {
            if (rt->mode >= NMA_RT_M3) {
                st = nma_op_int8_gemm_post(rt, x_i8, wq, q_i8, np, dm, dm, (uint8_t)(c->qkv_shift + 1u), 0);
            } else {
                st = nma_op_int8_gemm(rt, x_i8, wq, NULL, tmp_m, np, dm, dm, 0u, NMA_ACT_NONE, 0);
                if (st != NMA_OK) goto cleanup;
                st = nma_op_sfu_requant(rt, tmp_m, q_i8, np * dm, (uint8_t)(c->qkv_shift + 1u), 1);
            }
            if (st != NMA_OK) goto cleanup;


            if (rt->mode >= NMA_RT_M3) {
                st = nma_op_int8_gemm_post(rt, x_i8, wk, k_i8, np, dm, dm, (uint8_t)(c->qkv_shift + 1u), 0);
            } else {
                st = nma_op_int8_gemm(rt, x_i8, wk, NULL, tmp_m, np, dm, dm, 0u, NMA_ACT_NONE, 0);
                if (st != NMA_OK) goto cleanup;
                st = nma_op_sfu_requant(rt, tmp_m, k_i8, np * dm, (uint8_t)(c->qkv_shift + 1u), 1);
            }
            if (st != NMA_OK) goto cleanup;


            if (rt->mode >= NMA_RT_M3) {
                st = nma_op_int8_gemm_post(rt, x_i8, wv, v_i8, np, dm, dm, (uint8_t)(c->qkv_shift + 1u), 0);
            } else {
                st = nma_op_int8_gemm(rt, x_i8, wv, NULL, tmp_m, np, dm, dm, 0u, NMA_ACT_NONE, 0);
                if (st != NMA_OK) goto cleanup;
                st = nma_op_sfu_requant(rt, tmp_m, v_i8, np * dm, (uint8_t)(c->qkv_shift + 1u), 1);
            }
            if (st != NMA_OK) goto cleanup;
        }

        for (h = 0u; h < nh; ++h) {
            vit_extract_head(q_i8, qh, np, dm, h, dh);
            vit_extract_head_t(k_i8, kh_t, np, dm, h, dh);
            vit_extract_head(v_i8, vh, np, dm, h, dh);
            cpu_ops += 1u;

#ifdef NMA_PHASE13
            if (resident && nma_rows_mode >= 4) {
                st = nma_resident_head(rt, qh, kh_t, vh, ctx_h, 0, c->av_shift);
                if (st != NMA_OK) goto cleanup;
            } else
#endif
            {
                st = nma_op_int8_gemm(rt, qh, kh_t, NULL, scores_i32,
                                      np, np, dh, 0u, NMA_ACT_NONE, 0);
                if (st != NMA_OK) goto cleanup;


#ifdef NMA_PHASE13
                if (nma_rows_enabled(rt, 2, np, np)) {
                    st = nma_rows_softmax(rt, scores_i32, prob_i8, 0);
                    if (st != NMA_OK) goto cleanup;
                } else
#endif
                {
                    for (p = 0u; p < np; ++p) {
                        st = nma_op_sfu_softmax(rt, &scores_i32[p * np], &probs_q15[p * np], np);
                        if (st != NMA_OK) goto cleanup;
                    }
                    st = nma_op_sfu_requant(rt, probs_q15, prob_i8, np * np, 9u, 1);
                    if (st != NMA_OK) goto cleanup;
                }

                if (rt->mode >= NMA_RT_M3) {
                    st = nma_op_int8_gemm_post(rt, prob_i8, vh, ctx_h, np, dh, np, c->av_shift, 0);
                } else {
                    st = nma_op_int8_gemm(rt, prob_i8, vh, NULL, ctx_i32,
                    np, dh, np, 0u, NMA_ACT_NONE, 0);
                    if (st != NMA_OK) goto cleanup;
                    st = nma_op_sfu_requant(rt, ctx_i32, ctx_h, np * dh, c->av_shift, 1);
                }
                if (st != NMA_OK) goto cleanup;
            }

            vit_scatter_head(ctx_h, concat_i8, np, dm, h, dh);
            cpu_ops += 1u;
        }

#ifdef NMA_PHASE13
        if (resident && nma_rows_mode >= 4) {
            st = nma_resident_output(rt, concat_i8, wo, x_i32, c->out_shift);
            if (st != NMA_OK) goto cleanup;
        } else
#endif
        {
            st = nma_op_int8_gemm(rt, concat_i8, wo, NULL, tmp_m,
                                  np, dm, dm, 0u, NMA_ACT_NONE, 0);
            if (st != NMA_OK) goto cleanup;


            st = nma_op_sfu_residual(rt, x_i32, tmp_m, x_i32, np * dm, c->out_shift);
            if (st != NMA_OK) goto cleanup;
        }

#ifdef NMA_PHASE13
        if (dm == 64u && nma_rows_enabled(rt, 1, np, dm)) {
            st = nma_rows_layernorm(rt, x_i32, g2, b2, NULL, x_i8);
            if (st != NMA_OK) goto cleanup;
        } else
#endif
        {
            for (p = 0u; p < np; ++p) {
                st = nma_op_sfu_layernorm(rt, &x_i32[p * dm], g2, b2, &tmp_m[p * dm], dm, 1);
                if (st != NMA_OK) goto cleanup;
            }
            st = nma_op_sfu_requant(rt, tmp_m, x_i8, np * dm, 1u, 1);
            if (st != NMA_OK) goto cleanup;
        }

#ifdef NMA_PHASE13
        if (resident) {
            st = nma_resident_ffn(rt, x_i8, wu, wd, x_i32, c->req_shift, c->down_shift);
            if (st != NMA_OK) goto cleanup;
        } else
#endif
        {
            if (rt->mode >= NMA_RT_M3) {
                st = nma_op_int8_gemm_post(rt, x_i8, wu, ffn_i8, np, dff, dm, c->req_shift, 1);
                if (st != NMA_OK) goto cleanup;
            } else {
                st = nma_op_int8_gemm(rt, x_i8, wu, NULL, ffn_up_i32,
                                      np, dff, dm, 0u, NMA_ACT_NONE, 0);
                if (st != NMA_OK) goto cleanup;


                for (p = 0u; p < np; ++p) {
                    st = nma_op_sfu_gelu(rt, &ffn_up_i32[p * dff], &ffn_up_i32[p * dff], dff);
                    if (st != NMA_OK) goto cleanup;
                    st = nma_op_sfu_requant(rt, &ffn_up_i32[p * dff], &ffn_i8[p * dff],
                                            dff, c->req_shift, 1);
                    if (st != NMA_OK) goto cleanup;
                }
            }

            st = nma_op_int8_gemm(rt, ffn_i8, wd, NULL, tmp_m,
                                  np, dm, dff, 0u, NMA_ACT_NONE, 0);
            if (st != NMA_OK) goto cleanup;


            st = nma_op_sfu_residual(rt, x_i32, tmp_m, x_i32, np * dm, c->down_shift);
            if (st != NMA_OK) goto cleanup;
        }

        if (rt->spad.cursor != initial_mark) {
            st = NMA_ERR_HW_ERROR;
            goto cleanup;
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
        if (layer_outputs) memcpy(layer_outputs + (size_t)l * np * dm, x_i32, (size_t)np * dm * sizeof(int32_t));
    }

    rt->layer_index = c->n_layers + 1u;
    /* 3. Final LN + Mean Token Pool (CPU) + Classification Head (HW) */
#ifdef NMA_PHASE13
    if (dm == 64u && nma_rows_enabled(rt, 1, np, dm)) {
        st = nma_rows_layernorm(rt, x_i32, w->gamma_f, w->beta_f, tmp_m, NULL);
        if (st != NMA_OK) goto cleanup;
    } else
#endif
    {
        for (p = 0u; p < np; ++p) {
            st = nma_op_sfu_layernorm(rt, &x_i32[p * dm], w->gamma_f, w->beta_f,
                                      &tmp_m[p * dm], dm, 1);
            if (st != NMA_OK) goto cleanup;
        }
    }
    for (d = 0u; d < dm; ++d) {
        int64_t acc = 0;
        for (p = 0u; p < np; ++p)
            acc += tmp_m[p * dm + d];
        pooled_i32[d] = (int32_t)(acc / (int64_t)np);
    }
    cpu_ops += 1u;

    st = nma_op_sfu_requant(rt, pooled_i32, pooled_i8, dm, 1u, 1);
    if (st != NMA_OK) goto cleanup;

    {
        int8_t *cls_in4 = (int8_t *)calloc((size_t)4u * dm, sizeof(int8_t));
        int32_t *cls_out4 = (int32_t *)calloc((size_t)4u * nc, sizeof(int32_t));
        if (!cls_in4 || !cls_out4) { free(cls_in4); free(cls_out4); st = NMA_ERR_INVAL; goto cleanup; }
        memcpy(cls_in4, pooled_i8, dm);
        head_hw_start = rt->stats.gemm_hw_macs;
        st = nma_op_int8_gemm(rt, cls_in4, w->cls_head, NULL, cls_out4,
                              4u, nc, dm, 0u, NMA_ACT_NONE, 0);
        memcpy(logits_out, cls_out4, nc * sizeof(int32_t));
        free(cls_in4);
        free(cls_out4);
        if (st != NMA_OK) goto cleanup;
    }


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
        /* Three padded classification rows do not contribute to the model. */
        if (rt->stats.gemm_hw_macs != head_hw_start)
            report->hw_macs -= (uint64_t)3u * nc * dm;
        else
            report->cpu_macs -= (uint64_t)3u * nc * dm;
        report->total_macs       = report->hw_macs + report->cpu_macs;
        report->hw_mac_ratio_pct = report->total_macs ?
            100.0 * (double)report->hw_macs / (double)report->total_macs : 0.0;
        report->npu_total_ticks  = t1 - t0;
    }

cleanup:
    free(patches); free(x_i32); free(tmp_m); free(ffn_up_i32);
    free(scores_i32); free(probs_q15); free(ctx_i32); free(pooled_i32);
    free(x_i8); free(q_i8); free(k_i8); free(v_i8);
    free(qh); free(kh_t); free(vh); free(prob_i8);
    free(ctx_h); free(concat_i8); free(ffn_i8); free(pooled_i8);
    return st;
}

void nma_model_tiny_vit_cpu_ref_layers(const nma_vit_weights_t *w,
                                const int8_t *img_chw,
                                int32_t *logits_out, int32_t *layer_outputs)
{
    const nma_vit_cfg_t *c = &w->cfg;
    uint32_t np = nma_vit_num_patches(c), pd = nma_vit_patch_dim(c);
    uint32_t dm = c->d_model, nh = c->n_heads, dh = dm / nh;
    uint32_t dff = c->d_ff, nc = c->num_classes;
    uint32_t l, p, h, d;

    int8_t  *patches    = (int8_t *)calloc((size_t)np * pd, sizeof(int8_t));
    int32_t *x_i32      = (int32_t *)calloc((size_t)np * dm, sizeof(int32_t));
    int32_t *tmp_m      = (int32_t *)calloc((size_t)np * dm, sizeof(int32_t));
    int32_t *ffn_up_i32 = (int32_t *)calloc((size_t)np * dff, sizeof(int32_t));
    int32_t *scores_i32 = (int32_t *)calloc((size_t)np * np, sizeof(int32_t));
    int32_t *probs_q15  = (int32_t *)calloc((size_t)np * np, sizeof(int32_t));
    int32_t *ctx_i32    = (int32_t *)calloc((size_t)np * dh, sizeof(int32_t));
    int32_t *pooled_i32 = (int32_t *)calloc(dm, sizeof(int32_t));
    int8_t  *x_i8       = (int8_t *)calloc((size_t)np * dm, sizeof(int8_t));
    int8_t  *q_i8       = (int8_t *)calloc((size_t)np * dm, sizeof(int8_t));
    int8_t  *k_i8       = (int8_t *)calloc((size_t)np * dm, sizeof(int8_t));
    int8_t  *v_i8       = (int8_t *)calloc((size_t)np * dm, sizeof(int8_t));
    int8_t  *qh         = (int8_t *)calloc((size_t)np * dh, sizeof(int8_t));
    int8_t  *kh_t       = (int8_t *)calloc((size_t)dh * np, sizeof(int8_t));
    int8_t  *vh         = (int8_t *)calloc((size_t)np * dh, sizeof(int8_t));
    int8_t  *prob_i8    = (int8_t *)calloc((size_t)np * np, sizeof(int8_t));
    int8_t  *ctx_h      = (int8_t *)calloc((size_t)np * dh, sizeof(int8_t));
    int8_t  *concat_i8  = (int8_t *)calloc((size_t)np * dm, sizeof(int8_t));
    int8_t  *ffn_i8     = (int8_t *)calloc((size_t)np * dff, sizeof(int8_t));
    int8_t  *pooled_i8  = (int8_t *)calloc(dm, sizeof(int8_t));

    im2patch(c, img_chw, patches);
    nma_cpu_gemm_i8(patches, w->patch_proj, NULL, x_i32, np, dm, pd, 0u, NMA_ACT_NONE, 0, NULL);
    nma_golden_residual_i32(x_i32, w->pos_emb, x_i32, np * dm, 0u);

    for (l = 0u; l < c->n_layers; ++l) {
        const int8_t *wq = &w->wq[(size_t)l * dm * dm];
        const int8_t *wk = &w->wk[(size_t)l * dm * dm];
        const int8_t *wv = &w->wv[(size_t)l * dm * dm];
        const int8_t *wo = &w->wo[(size_t)l * dm * dm];
        const int8_t *wu = &w->w_up[(size_t)l * dm * dff];
        const int8_t *wd = &w->w_down[(size_t)l * dff * dm];
        const int32_t *g1 = &w->gamma1[(size_t)l * dm];
        const int32_t *b1 = &w->beta1[(size_t)l * dm];
        const int32_t *g2 = &w->gamma2[(size_t)l * dm];
        const int32_t *b2 = &w->beta2[(size_t)l * dm];

        for (p = 0u; p < np; ++p)
            nma_golden_layernorm_q15(&x_i32[p * dm], g1, b1, &tmp_m[p * dm], dm, 1);
        nma_golden_requant_i8(tmp_m, x_i8, np * dm, 1u, 1);

        nma_cpu_gemm_i8(x_i8, wq, NULL, tmp_m, np, dm, dm, 0u, NMA_ACT_NONE, 0, NULL);
        nma_golden_requant_i8(tmp_m, q_i8, np * dm, (uint8_t)(c->qkv_shift + 1u), 1);
        nma_cpu_gemm_i8(x_i8, wk, NULL, tmp_m, np, dm, dm, 0u, NMA_ACT_NONE, 0, NULL);
        nma_golden_requant_i8(tmp_m, k_i8, np * dm, (uint8_t)(c->qkv_shift + 1u), 1);
        nma_cpu_gemm_i8(x_i8, wv, NULL, tmp_m, np, dm, dm, 0u, NMA_ACT_NONE, 0, NULL);
        nma_golden_requant_i8(tmp_m, v_i8, np * dm, (uint8_t)(c->qkv_shift + 1u), 1);

        for (h = 0u; h < nh; ++h) {
            vit_extract_head(q_i8, qh, np, dm, h, dh);
            vit_extract_head_t(k_i8, kh_t, np, dm, h, dh);
            vit_extract_head(v_i8, vh, np, dm, h, dh);
            nma_cpu_gemm_i8(qh, kh_t, NULL, scores_i32, np, np, dh, 0u, NMA_ACT_NONE, 0, NULL);
            for (p = 0u; p < np; ++p)
                nma_golden_softmax_q15(&scores_i32[p * np], &probs_q15[p * np], np);
            nma_golden_requant_i8(probs_q15, prob_i8, np * np, 9u, 1);
            nma_cpu_gemm_i8(prob_i8, vh, NULL, ctx_i32, np, dh, np, 0u, NMA_ACT_NONE, 0, NULL);
            nma_golden_requant_i8(ctx_i32, ctx_h, np * dh, c->av_shift, 1);
            vit_scatter_head(ctx_h, concat_i8, np, dm, h, dh);
        }

        nma_cpu_gemm_i8(concat_i8, wo, NULL, tmp_m, np, dm, dm, 0u, NMA_ACT_NONE, 0, NULL);
        nma_golden_residual_i32(x_i32, tmp_m, x_i32, np * dm, c->out_shift);

        for (p = 0u; p < np; ++p)
            nma_golden_layernorm_q15(&x_i32[p * dm], g2, b2, &tmp_m[p * dm], dm, 1);
        nma_golden_requant_i8(tmp_m, x_i8, np * dm, 1u, 1);

        nma_cpu_gemm_i8(x_i8, wu, NULL, ffn_up_i32, np, dff, dm, 0u, NMA_ACT_NONE, 0, NULL);
        nma_golden_gelu_q8_8(ffn_up_i32, ffn_up_i32, np * dff);
        nma_golden_requant_i8(ffn_up_i32, ffn_i8, np * dff, c->req_shift, 1);
        nma_cpu_gemm_i8(ffn_i8, wd, NULL, tmp_m, np, dm, dff, 0u, NMA_ACT_NONE, 0, NULL);
        nma_golden_residual_i32(x_i32, tmp_m, x_i32, np * dm, c->down_shift);
        if (layer_outputs) memcpy(layer_outputs + (size_t)l * np * dm, x_i32, (size_t)np * dm * sizeof(int32_t));
    }

    for (p = 0u; p < np; ++p)
        nma_golden_layernorm_q15(&x_i32[p * dm], w->gamma_f, w->beta_f, &tmp_m[p * dm], dm, 1);
    for (d = 0u; d < dm; ++d) {
        int64_t acc = 0;
        for (p = 0u; p < np; ++p)
            acc += tmp_m[p * dm + d];
        pooled_i32[d] = (int32_t)(acc / (int64_t)np);
    }
    nma_golden_requant_i8(pooled_i32, pooled_i8, dm, 1u, 1);
    nma_cpu_gemm_i8(pooled_i8, w->cls_head, NULL, logits_out, 1u, nc, dm, 0u, NMA_ACT_NONE, 0, NULL);

    free(patches); free(x_i32); free(tmp_m); free(ffn_up_i32);
    free(scores_i32); free(probs_q15); free(ctx_i32); free(pooled_i32);
    free(x_i8); free(q_i8); free(k_i8); free(v_i8);
    free(qh); free(kh_t); free(vh); free(prob_i8);
    free(ctx_h); free(concat_i8); free(ffn_i8); free(pooled_i8);
}

nma_status_t nma_model_tiny_vit_forward(
    nma_rt_ctx_t *rt, const nma_vit_weights_t *w,
    const int8_t *img_chw, int32_t *logits_out, nma_model_report_t *report)
{
    return nma_model_tiny_vit_forward_layers(rt, w, img_chw, logits_out, report, NULL);
}

void nma_model_tiny_vit_cpu_ref(const nma_vit_weights_t *w,
                                const int8_t *img_chw,
                                int32_t *logits_out)
{
    nma_model_tiny_vit_cpu_ref_layers(w, img_chw, logits_out, NULL);
}
