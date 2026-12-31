/* Phase 13 is compiled only by the opt-in full-model benchmark. */
#include "nma_resident.h"
#ifdef NMA_PHASE13
#include <string.h>
unsigned nma_ffn_groups, nma_attn_groups, nma_pack_hits;

/* One immutable four-layer model per benchmark session. The owner must
 * invalidate before changing or freeing any source weight. */
static struct {
    const int8_t *source[4][6];
    uint32_t words[4][49152/4];
    int valid;
} plan;

void nma_release_weights(void)
{
    plan.valid = 0;
    memset(plan.source, 0, sizeof(plan.source));
}

static const unsigned offsets[] = {0,4096,8192,12288,16384,32768};
nma_status_t nma_prepare_weights(const nma_gpt2_weights_t *gpt, const nma_vit_weights_t *vit)
{
    nma_release_weights();
    if (!!gpt == !!vit) return NMA_ERR_INVAL;
    if (gpt ? (gpt->cfg.n_layers!=4 || gpt->cfg.d_model!=64 || gpt->cfg.d_ff!=256)
            : (vit->cfg.n_layers!=4 || vit->cfg.d_model!=64 || vit->cfg.d_ff!=256))
        return NMA_ERR_UNSUPPORTED;
#define WEIGHT(field) (gpt ? gpt->layers.field : vit->field)
    const int8_t *src[] = {WEIGHT(wq), WEIGHT(wk), WEIGHT(wv), WEIGHT(wo),
                           WEIGHT(w_up), WEIGHT(w_down)};
#undef WEIGHT
    for (unsigned i=0; i<6; ++i) {
        if (!src[i]) return NMA_ERR_INVAL;
        unsigned k = i==5 ? 256u : 64u, n = i==4 ? 256u : 64u;
        for (unsigned l=0; l<4; ++l) {
            plan.source[l][i] = src[i]+l*k*n;
            nma_layout_pack_matrix_b(plan.source[l][i], k, n, plan.words[l]+offsets[i]/4);
        }
    }
    plan.valid = 1;
    return NMA_OK;
}

static nma_status_t weight(nma_rt_ctx_t *rt, unsigned i, const int8_t *raw, uint32_t dst)
{
    uint32_t tmp[16384/4];
    const uint32_t *words = tmp;
    unsigned k = i==5 ? 256u : 64u, n = i==4 ? 256u : 64u;
    if (nma_rows_mode == 5) {
        unsigned l = rt->layer_index-1u;
        if (!plan.valid || l>=4 || plan.source[l][i]!=raw) return NMA_ERR_STATE;
        words = plan.words[l]+offsets[i]/4;
        ++nma_pack_hits;
    } else {
        nma_layout_pack_matrix_b(raw, k, n, tmp);
    }
    return nma_rt_stage_to_spad(rt, words, dst, k*n);
}

static void gemm(nma_desc_t *d, uint32_t a, uint32_t b, uint32_t out, uint16_t n, uint16_t k)
{
    nma_desc_init_compute(d,NMA_OP_TENSOR_GEMM,0,a,b,0,out,16,n,k/4u,0,0,0,0,0,0,0,0,0,0,0,0);
}

static void quant(nma_desc_t *d, uint32_t in, uint32_t out, uint16_t n, uint8_t shift, int tile)
{
    uint8_t flags = NMA_DESC_F_PACK_I8 | NMA_DESC_F_SFU_LUT_OR_RND;
    if (tile) flags |= NMA_DESC_F_PACK_I8_TILE_A;
    nma_desc_init_compute(d,NMA_OP_REQUANT_I8,0,in,0,0,out,16,n,(uint16_t)(16u*n),
                          flags,shift,0,0,0,0,0,0,0,0,0,0);
}

static void residual(nma_desc_t *d, uint32_t skip, uint32_t delta, uint32_t out, uint8_t shift)
{
    nma_desc_init_compute(d,NMA_OP_RESIDUAL_I32,0,skip,delta,0,out,1,1,1024,
                          0,shift,0,0,0,0,0,0,0,0,0,0);
}

/* The graph owns every edge until the consuming instruction clears it. */
static nma_status_t chain(nma_rt_ctx_t *rt, nma_desc_t *d, unsigned count)
{
    nma_rt_graph_t graph;
    uint16_t prev=0;
    nma_rt_graph_init(&graph);
    for (unsigned i=0; i<count; ++i) {
        uint16_t next = i+1u<count ? nma_rt_graph_alloc_event(&graph) : 0;
        if (!next && i+1u<count) return NMA_ERR_RANGE;
        nma_status_t st = nma_rt_graph_add(&graph, &d[i], prev, next, prev);
        if (st!=NMA_OK) return st;
        prev=next;
    }
    return nma_rt_graph_run(rt,&graph);
}

static nma_status_t finish(nma_rt_ctx_t *rt, uint32_t mark, nma_status_t st,
                           unsigned calls, unsigned macs, unsigned extra_ops)
{
    if (rt->dev->recovery_required) rt->spad.fault=1;
    nma_spad_alloc_release(&rt->spad,mark);
    if (st!=NMA_OK) return st;
    if (rt->spad.fault) return NMA_ERR_HW_ERROR;
    nma_model_direct_calls += calls;
    rt->stats.gemm_hw_macs += macs;
    rt->stats.hw_ops += extra_ops; /* graph_run accounts for chained ops */
    rt->stats.tiles_executed += macs/4096u;
    return NMA_OK;
}

#define TRY(call) do { st=(call); if (st!=NMA_OK) goto done; } while (0)
#define RESERVE(addr,bytes) TRY(nma_spad_alloc_bytes(&rt->spad,(bytes),16,&(addr)))
#define LOAD(addr,src,bytes) TRY(nma_rt_stage_to_spad(rt,(src),(addr),(bytes)))

nma_status_t nma_resident_ffn(nma_rt_ctx_t *rt, const int8_t *x, const int8_t *wu,
                              const int8_t *wd, int32_t *skip, uint8_t req, uint8_t down)
{
    uint32_t mark=nma_spad_alloc_mark(&rt->spad), a,b,c,h,u,v,z,s;
    uint32_t packed[256];
    nma_desc_t d[5];
    nma_status_t st;
    RESERVE(a,1024); RESERVE(b,16384); RESERVE(c,16384); RESERVE(h,16384);
    RESERVE(u,4096); RESERVE(v,4096); RESERVE(z,4096); RESERVE(s,4096);
    nma_layout_pack_matrix_a(x,16,64,packed);
    LOAD(a,packed,1024);
    TRY(weight(rt,4,wu,b)); TRY(weight(rt,5,wd,c));
    LOAD(s,skip,4096);
    gemm(d,a,b,h,256,64);
    nma_desc_init_compute(&d[1],NMA_OP_GELU_Q8_8,0,h,0,0,h,1,1,4096,0,0,0,0,0,0,0,0,0,0,0,0);
    quant(&d[2],h,u,256,req,1);
    gemm(&d[3],u,c,v,64,256);
    residual(&d[4],s,v,z,down);
    TRY(chain(rt,d,5));
    TRY(nma_rt_read_from_spad(rt,z,skip,4096));
done:
    st=finish(rt,mark,st,2,524288,0);
    if (st==NMA_OK) ++nma_ffn_groups;
    return st;
}

nma_status_t nma_resident_qkv(nma_rt_ctx_t *rt, const int8_t *x, const int8_t *wq,
                              const int8_t *wk, const int8_t *wv, int8_t *q,
                              int8_t *k, int8_t *v, uint8_t shift)
{
    uint32_t mark=nma_spad_alloc_mark(&rt->spad), a,b,h,z,packed[256];
    const int8_t *weights[]={wq,wk,wv};
    int8_t *out[]={q,k,v};
    nma_desc_t d[3];
    nma_status_t st;
    RESERVE(a,1024); RESERVE(b,12288); RESERVE(h,12288); RESERVE(z,3072);
    nma_layout_pack_matrix_a(x,16,64,packed);
    LOAD(a,packed,1024);
    for (unsigned i=0;i<3;++i) {
        TRY(weight(rt,i,weights[i],b+i*4096));
        gemm(&d[i],a,b+i*4096,h+i*4096,64,64);
    }
    TRY(nma_rt_submit_wait(rt,d,3));
    for (unsigned i=0;i<3;++i) quant(&d[i],h+i*4096,z+i*1024,64,shift,0);
    TRY(nma_rt_submit_wait(rt,d,3));
    for (unsigned i=0;i<3;++i) TRY(nma_rt_read_from_spad(rt,z+i*1024,out[i],1024));
done:
    return finish(rt,mark,st,3,196608,6);
}

nma_status_t nma_resident_head(nma_rt_ctx_t *rt, const int8_t *q, const int8_t *kt,
                               const int8_t *v, int8_t *ctx, int causal, uint8_t shift)
{
    uint32_t mark=nma_spad_alloc_mark(&rt->spad), a,s,p,b,h,z,packed[3*64];
    nma_desc_t d[16];
    nma_status_t st;
    RESERVE(a,768); RESERVE(s,1024); RESERVE(p,1024);
    RESERVE(b,256); RESERVE(h,1024); RESERVE(z,256);
    nma_layout_pack_matrix_a(q,16,16,packed);
    nma_layout_pack_matrix_b(kt,16,16,packed+64);
    nma_layout_pack_matrix_b(v,16,16,packed+128);
    LOAD(a,packed,768);
    gemm(d,a,a+256,s,16,16);
    TRY(nma_rt_submit_wait(rt,d,1));
    for (unsigned i=0;i<16;++i)
        nma_desc_init_compute(&d[i],causal ? NMA_OP_CAUSAL_SOFTMAX_Q15 : NMA_OP_SOFTMAX_Q15,
                              0,s+i*64,0,0,p+i*64,1,1,16,0,0,0,causal?i:0,0,0,0,0,0,0,0,0);
    TRY(nma_rt_submit_wait(rt,d,16));
    quant(d,p,b,16,9,1);
    gemm(&d[1],b,a+512,h,16,16);
    quant(&d[2],h,z,16,shift,0);
    TRY(chain(rt,d,3));
    TRY(nma_rt_read_from_spad(rt,z,ctx,256));
done:
    st=finish(rt,mark,st,2,8192,17);
    if (st==NMA_OK) { ++nma_attn_groups; ++nma_sm_groups; }
    return st;
}

nma_status_t nma_resident_output(nma_rt_ctx_t *rt, const int8_t *x, const int8_t *wo,
                                 int32_t *skip, uint8_t shift)
{
    uint32_t mark=nma_spad_alloc_mark(&rt->spad), a,b,h,s,z,packed[256];
    nma_desc_t d[2];
    nma_status_t st;
    RESERVE(a,1024); RESERVE(b,4096); RESERVE(h,4096); RESERVE(s,4096); RESERVE(z,4096);
    nma_layout_pack_matrix_a(x,16,64,packed);
    LOAD(a,packed,1024); TRY(weight(rt,3,wo,b)); LOAD(s,skip,4096);
    gemm(d,a,b,h,64,64);
    residual(&d[1],s,h,z,shift);
    TRY(chain(rt,d,2));
    TRY(nma_rt_read_from_spad(rt,z,skip,4096));
done:
    return finish(rt,mark,st,1,65536,0);
}
#endif
