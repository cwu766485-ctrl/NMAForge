#include <stdio.h>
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

/* Research-only, explicitly scoped immutable model weight owners. */
typedef struct {
    const int8_t *source;
    uint32_t n,k,bytes,offset;
    uint8_t *shadow;
    int valid;
} r4_weight_entry_t;
static _Thread_local int r4_fuse_requested;
void nma_r4_fuse_select(int enable) { r4_fuse_requested = enable ? 1 : 0; }
int nma_r4_fuse_enabled(void) { return r4_fuse_requested; }

static _Thread_local struct {
    nma_rt_ctx_t *owner;
    uint32_t generation,mode,mark,ddmark,spad,capacity,used,count;
    uint64_t ddr;
    r4_weight_entry_t entry[32];
    uint64_t loads,hits,pack_bytes;
} r4_weight_cache;
nma_status_t nma_r4_weight_begin(nma_rt_ctx_t *rt,unsigned mode,uint32_t bytes)
{
    if(!rt||mode>2u||!bytes||r4_weight_cache.owner||rt->spad.fault||
       rt->spad.generation!=rt->dev->generation)return NMA_ERR_STATE;
    memset(&r4_weight_cache,0,sizeof(r4_weight_cache));
    r4_weight_cache.owner=rt;
    r4_weight_cache.mode=mode;
    r4_weight_cache.generation=rt->dev->generation;
    r4_weight_cache.capacity=bytes;
    r4_weight_cache.mark=rt->spad.cursor;
    r4_weight_cache.ddmark=rt->ddr_cursor;
    nma_status_t st=NMA_OK;
    if(mode==1u)st=nma_rt_ddr_alloc(rt,bytes,&r4_weight_cache.ddr);
    if(mode==2u)st=nma_spad_alloc_bytes(&rt->spad,bytes,16,&r4_weight_cache.spad);
    if(st!=NMA_OK)r4_weight_cache.owner=NULL;
    return st;
}
nma_status_t nma_r4_weight_register(const int8_t *b,uint32_t n,uint32_t k)
{
    if(!r4_weight_cache.owner||!b||!n||!k||n%16u||k%16u||
       n>1024u||k>1024u||r4_weight_cache.count>=32u)return NMA_ERR_INVAL;
    uint32_t bytes=n*k;
    if(bytes>r4_weight_cache.capacity-r4_weight_cache.used)return NMA_ERR_RANGE;
    for(unsigned i=0;i<r4_weight_cache.count;i++)
        if(r4_weight_cache.entry[i].source==b)return NMA_ERR_STATE;
    r4_weight_entry_t *e=&r4_weight_cache.entry[r4_weight_cache.count++];
    e->source=b;e->n=n;e->k=k;e->bytes=bytes;e->offset=r4_weight_cache.used;
    r4_weight_cache.used+=bytes;
    if(r4_weight_cache.mode){
        e->shadow=malloc(bytes);
        if(!e->shadow)return NMA_ERR_RANGE;
    }
    return NMA_OK;
}
nma_status_t nma_r4_weight_end(nma_rt_ctx_t *rt)
{
    if(r4_weight_cache.owner!=rt)return NMA_ERR_STATE;
    nma_status_t st=NMA_OK;
    if(rt->spad.fault||rt->dev->generation!=r4_weight_cache.generation||
       rt->dev->recovery_required)st=NMA_ERR_STATE;
    if(st==NMA_OK){
        if(r4_weight_cache.mode==2u)nma_spad_alloc_release(&rt->spad,r4_weight_cache.mark);
        if(r4_weight_cache.mode==1u)rt->ddr_cursor=r4_weight_cache.ddmark;
        if(rt->spad.fault)st=NMA_ERR_STATE;
    }
    printf("[R4_WEIGHT_OWNER] mode=%u registered=%u bytes=%u loads=%llu hits=%llu pack_bytes=%llu generation=%u status=%d\n",
        r4_weight_cache.mode,r4_weight_cache.count,r4_weight_cache.used,
        (unsigned long long)r4_weight_cache.loads,(unsigned long long)r4_weight_cache.hits,
        (unsigned long long)r4_weight_cache.pack_bytes,r4_weight_cache.generation,st);
    for(unsigned i=0;i<r4_weight_cache.count;i++)free(r4_weight_cache.entry[i].shadow);
    memset(&r4_weight_cache,0,sizeof(r4_weight_cache));
    return st;
}
static r4_weight_entry_t *r4_weight_lookup(nma_rt_ctx_t *rt,const int8_t *b,uint32_t n,uint32_t k,uint32_t bytes)
{
    if(r4_weight_cache.owner!=rt||rt->dev->generation!=r4_weight_cache.generation||
       !r4_weight_cache.mode||rt->spad.fault)return NULL;
    for(unsigned i=0;i<r4_weight_cache.count;i++){
        r4_weight_entry_t *e=&r4_weight_cache.entry[i];
        if(e->source==b&&e->n==n&&e->k==k&&e->bytes==bytes)return e;
    }
    return NULL;
}
static nma_status_t r4_weight_stage(nma_rt_ctx_t *rt,r4_weight_entry_t *e,const uint32_t *packed,
                                    uint32_t spad,int hit)
{
    nma_status_t st=NMA_OK;
    if(r4_weight_cache.mode==1u){
        uint64_t ddr=r4_weight_cache.ddr+e->offset;
        if(!hit)st=nma_rt_ddr_write(rt,ddr,packed,e->bytes);
        if(st==NMA_OK)st=nma_dma_load(rt->dev,ddr,spad,e->bytes/4u,rt->timeout_ticks);
    }else{
        if(!nma_spad_alloc_contains(&rt->spad,spad,e->bytes))return NMA_ERR_STATE;
        if(!hit)st=nma_rt_stage_to_spad(rt,packed,spad,e->bytes);
    }
    if(st!=NMA_OK){
        e->valid=0;rt->spad.fault=1;rt->dev->recovery_required=1;
        return st;
    }
    if(hit)r4_weight_cache.hits++;
    else{
        memcpy(e->shadow,e->source,e->bytes);e->valid=1;
        r4_weight_cache.loads++;r4_weight_cache.pack_bytes+=e->bytes;
    }
    return NMA_OK;
}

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
    int8_t sub[16u * 256u];
    uint32_t r;
    for (r = 0; r < tm; ++r) memcpy(sub + r * tk, a + (size_t)(row + r) * k + col, tk);
    nma_layout_pack_matrix_a(sub, tm, tk, slot);
}

static void pack_b_slot(const int8_t *b, uint32_t n, uint32_t row, uint32_t col,
                        uint32_t tk, uint32_t tn, uint32_t *slot)
{
    int8_t sub[16u * 256u];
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

typedef struct {
    nma_rt_mode_t mode;
    uint32_t kt, step, slot_bytes;
    uint32_t a_slots, b_slots, c_slots, b_resident_slots;
    int rolling;
} gemm_plan_t;

static nma_status_t plan_gemm(nma_rt_ctx_t *rt, gemm_plan_t *plan, nma_rt_mode_t mode,
                              uint32_t mt, uint32_t nt, uint32_t k, int post)
{
    nma_gemm_policy_t policy = rt->gemm_policy;
    uint32_t step = policy == NMA_GEMM_K256 ? 256u :
                    (policy == NMA_GEMM_K64 || policy == NMA_GEMM_ROLL_K64 ||
                     policy == NMA_GEMM_AUTO ? 64u : 16u);
    while (step > 16u && k % step != 0u) step /= 2u;
    plan->mode = mode;
    plan->step = step;
    plan->slot_bytes = 16u * step;
    plan->kt = (k + step - 1u) / step;
    plan->a_slots = mode == NMA_RT_M2 ? plan->kt : mt * plan->kt;
    plan->b_slots = mode == NMA_RT_M2 ? plan->kt : nt * plan->kt;
    plan->rolling = policy == NMA_GEMM_ROLL || policy == NMA_GEMM_ROLL_K64 || policy == NMA_GEMM_AUTO;
    plan->c_slots = mode == NMA_RT_M2 ? 1u : mt * nt;
    if (plan->rolling) {
        uint32_t live = mode == NMA_RT_M4 ? 2u : 1u;
        if (plan->c_slots > live) plan->c_slots = live;
    }
    plan->b_resident_slots = mode == NMA_RT_M4 ? 2u * plan->kt : plan->b_slots;
    if (mt > 64u || nt > 64u || plan->kt > 64u) return NMA_ERR_RANGE;
    if (policy == NMA_GEMM_LEGACY) {
        if ((uint64_t)plan->a_slots * plan->slot_bytes +
            (uint64_t)plan->b_resident_slots * plan->slot_bytes +
            (uint64_t)plan->c_slots * (C_TILE_BYTES + (post ? TILE_BYTES : 0u)) >
            nma_spad_alloc_free_bytes(&rt->spad)) return NMA_ERR_RANGE;
        return NMA_OK;
    }
    const uint32_t sizes[] = {plan->a_slots * plan->slot_bytes,
                              plan->b_resident_slots * plan->slot_bytes,
                              plan->c_slots * C_TILE_BYTES, TILE_BYTES};
    if (policy == NMA_GEMM_AUTO && mode == NMA_RT_M4 && !rt->dev->cfg.event_on_complete)
        return NMA_ERR_RANGE;
    return nma_spad_alloc_preflight(&rt->spad, sizes, post ? 4u : 3u, 16u);
}

static nma_status_t gemm_optimized(nma_rt_ctx_t *rt, const int8_t *a, const int8_t *b,
                                  int32_t *c, int8_t *post, uint32_t m, uint32_t n,
                                  uint32_t k, uint8_t req_shift, int gelu)
{
    uint32_t mt = (m + 15u) / 16u, nt = (n + 15u) / 16u;
    gemm_plan_t plan;
    nma_status_t st = plan_gemm(rt, &plan, rt->mode, mt, nt, k, post != NULL);
    /* Only retry a side-effect-free capacity rejection. Preserve the caller's
     * configured mode and use the smaller resident set for this GEMM only. */
    if (rt->gemm_policy == NMA_GEMM_AUTO && st == NMA_ERR_RANGE && rt->mode == NMA_RT_M3)
        st = plan_gemm(rt, &plan, NMA_RT_M4, mt, nt, k, post != NULL);
    if (rt->gemm_policy == NMA_GEMM_AUTO && st == NMA_ERR_RANGE && rt->mode >= NMA_RT_M3)
        st = plan_gemm(rt, &plan, NMA_RT_M2, mt, nt, k, post != NULL);
    if (st != NMA_OK) return st;
    nma_rt_mode_t mode = plan.mode;
    uint32_t step = plan.step, slot_bytes = plan.slot_bytes, kt = plan.kt;
    uint32_t a_slots = plan.a_slots, b_slots = plan.b_slots;
    uint32_t c_slots = plan.c_slots, b_resident_slots = plan.b_resident_slots;
    int rolling = plan.rolling;
    uint32_t mark = rt->spad.cursor, ddmark = rt->ddr_cursor;
    uint32_t sp_a, sp_b, sp_c, sp_q = 0, mi, ni, ki, ti, r;
    uint32_t *ap = NULL, *bp = NULL;
    unsigned strategy = nma_r4_strategy();
    int fuse_fb_logged = 0;
    int multi = post && gelu && (strategy == 6u || strategy == 7u || strategy == 8u) &&
        mode == NMA_RT_M3 && !rolling && mt * nt >= 2u &&
        (strategy != 7u || (rt->dev->caps.cap & NMA_CAP_MACRO_V4));
    uint32_t list = 0;
    if (multi) {
        uint32_t sizes[] = {a_slots * slot_bytes, b_resident_slots * slot_bytes,
            c_slots * C_TILE_BYTES, 2u * TILE_BYTES, 4u * 64u + 64u};
        if (nma_spad_alloc_preflight(&rt->spad, sizes, strategy == 7u ? 5u : 4u, 16u) != NMA_OK)
            multi = 0;
    }
    if (post && gelu && (strategy == 6u || strategy == 7u || strategy == 8u))
        printf("[R4_MULTI] requested=%u effective=%u reason=%s\n",
               strategy, multi ? strategy : 5u, multi ? "selected" : "resource_or_mode");
    st = NMA_ERR_RANGE;
    if (nma_spad_alloc_bytes(&rt->spad, a_slots * slot_bytes, 16u, &sp_a) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, b_resident_slots * slot_bytes, 16u, &sp_b) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, c_slots * C_TILE_BYTES, 16u, &sp_c) != NMA_OK ||
        (post && nma_spad_alloc_bytes(&rt->spad, multi ? 2u*TILE_BYTES : TILE_BYTES, 16u, &sp_q) != NMA_OK) ||
        (multi && strategy == 7u && nma_spad_alloc_bytes(&rt->spad, 4u*64u, 64u, &list) != NMA_OK))
        goto done;
    r4_weight_entry_t *weight=(mode==NMA_RT_M3&&!rolling)?r4_weight_lookup(rt,b,n,k,b_slots*slot_bytes):NULL;
    int weight_hit=weight&&weight->valid&&!memcmp(weight->shadow,b,weight->bytes);
    if(weight&&r4_weight_cache.mode==2u)sp_b=r4_weight_cache.spad+weight->offset;
    if (rt->trace_map) {
        rt->trace_map(rt, "A_packed", sp_a, a_slots * slot_bytes);
        rt->trace_map(rt, mode == NMA_RT_M4 ? "B_double_buffer" : "B_packed", sp_b,
                      b_resident_slots * slot_bytes);
        rt->trace_map(rt, "C_accumulator", sp_c, c_slots * C_TILE_BYTES);
        if (post) rt->trace_map(rt, "requant", sp_q, multi ? 2u*TILE_BYTES : TILE_BYTES);
    }
    ap = calloc(a_slots * slot_bytes / 4u, sizeof(*ap));
    bp = calloc(b_slots * slot_bytes / 4u, sizeof(*bp));
    if (!ap || !bp) goto done;

    if (mode >= NMA_RT_M3) {
        for (mi = 0; mi < mt; ++mi)
            for (ki = 0; ki < kt; ++ki)
                pack_a_slot(a, k, mi * 16u, ki * step,
                            m - mi * 16u < 16u ? m - mi * 16u : 16u,
                            k - ki * step < step ? k - ki * step : step,
                            ap + (mi * kt + ki) * slot_bytes / 4u);
        if(!weight_hit)for (ni = 0; ni < nt; ++ni)
            for (ki = 0; ki < kt; ++ki)
                pack_b_slot(b, n, ki * step, ni * 16u,
                            k - ki * step < step ? k - ki * step : step,
                            n - ni * 16u < 16u ? n - ni * 16u : 16u,
                            bp + (ni * kt + ki) * slot_bytes / 4u);
        st = nma_rt_stage_to_spad(rt, ap, sp_a, a_slots * slot_bytes);
        if (st == NMA_OK && mode == NMA_RT_M3)
            st = weight?r4_weight_stage(rt,weight,bp,sp_b,weight_hit):
                        nma_rt_stage_to_spad(rt,bp,sp_b,b_slots*slot_bytes);
        if (st != NMA_OK) goto done;
        rt->stats.resident_reuses += (uint64_t)mt * kt * (nt - 1u);
        if (mode == NMA_RT_M3) rt->stats.resident_reuses += (uint64_t)nt * kt * (mt - 1u);
    }

    for (ti = 0; ti < mt * nt;) {
        nma_desc_t ds[130]; /* Two output tiles, each with <=64 K descriptors and one load. */
        uint32_t count = 0, slot, group = ((mode == NMA_RT_M4 || multi) && ti + 1u < mt * nt) ? 2u : 1u;
        if (mode == NMA_RT_M4) {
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
            aa = sp_a + (mode == NMA_RT_M2 ? 0u : mi * kt * slot_bytes);
            bb = sp_b + (mode == NMA_RT_M2 ? 0u : ni * kt * slot_bytes);
            cc = sp_c + (mode == NMA_RT_M2 ? 0u : (rolling ? slot : index) * C_TILE_BYTES);
            if (mode == NMA_RT_M2) {
                for (ki = 0; ki < kt; ++ki) {
                    uint32_t tk = k - ki * step < step ? k - ki * step : step;
                    pack_a_slot(a, k, mi * 16u, ki * step, tm, tk, ap + ki * slot_bytes / 4u);
                    pack_b_slot(b, n, ki * step, ni * 16u, tk, tn, bp + ki * slot_bytes / 4u);
                }
                st = nma_rt_stage_to_spad(rt, ap, aa, kt * slot_bytes);
                if (st == NMA_OK) st = nma_rt_stage_to_spad(rt, bp, bb, kt * slot_bytes);
                if (st != NMA_OK) goto done;
            }
            if (mode == NMA_RT_M4) {
                uint64_t ddr;
                ready = (uint16_t)(1u << slot);
                bb = sp_b + slot * kt * slot_bytes;
                st = nma_rt_ddr_alloc(rt, kt * slot_bytes, &ddr);
                if (st == NMA_OK) st = nma_rt_ddr_write(rt, ddr, bp + ni * kt * slot_bytes / 4u, kt * slot_bytes);
                if (st != NMA_OK) goto done;
                nma_desc_init_qdma_1d(&ds[count++], 0, ddr, bb, (uint16_t)(kt * slot_bytes / 4u),
                                      0, 0, 0, ready, 0);
            }
            for (ki = 0; ki < kt; ++ki)
                tile_desc(&ds[count++], aa + ki * slot_bytes, bb + ki * slot_bytes, cc, tm, tn,
                          k - ki * step < step ? k - ki * step : step, ki, ki == 0 ? ready : 0);
        }
        st = run_batches(rt, ds, count);
        if (st != NMA_OK) goto done;
        /* Both queued buffer owners have retired; DDR and the two B slots are reusable. */
        rt->ddr_cursor = ddmark;
        if (mode == NMA_RT_M4) {
            uint32_t events;
            st = nma_reg_read(rt->dev, NMA_REG_EVENT_STATUS, &events);
            if (st != NMA_OK || (events & 3u)) { st = NMA_ERR_STATE; goto done; }
        }
        if (multi && group == 2u && strategy != 8u) {
            nma_desc_t pair[4];
            uint32_t events;
            st=nma_reg_read(rt->dev,NMA_REG_EVENT_STATUS,&events);
            if(st!=NMA_OK||(events&0xc000u)){st=NMA_ERR_STATE;goto done;}
            for (slot=0;slot<group;slot++) {
                uint32_t index=ti+slot, cc=sp_c+index*C_TILE_BYTES;
                mi=index/nt; ni=index%nt;
                uint32_t tm=m-mi*16u<16u?m-mi*16u:16u;
                uint32_t tn=n-ni*16u<16u?n-ni*16u:16u;
                uint16_t event=(uint16_t)(0x4000u<<slot);
                nma_desc_init_compute(pair+2*slot,NMA_OP_GELU_Q8_8,0,cc,0,0,cc,
                    1,1,(uint16_t)(tm*tn),0,0,0,0,0,0,0,0,0,0,0,0);
                nma_desc_init_compute(pair+2*slot+1,NMA_OP_REQUANT_I8,0,cc,0,0,sp_q+slot*TILE_BYTES,
                    1,1,(uint16_t)(tm*tn),NMA_DESC_F_PACK_I8|NMA_DESC_F_SFU_LUT_OR_RND,
                    req_shift,0,0,0,0,0,0,0,0,0,0);
                if(strategy==6u){
                    nma_desc_set_events(pair+2*slot,0,event,0);
                    nma_desc_set_events(pair+2*slot+1,event,0,event);
                }
            }
            if(nma_r4_fuse_enabled() && !(rt->dev->caps.cap2 & NMA_CAP2_EXPERIMENT_GELU_RQ) && !fuse_fb_logged){
                printf("[R4_FUSE_FALLBACK] requested=1 cap=0 reason=hw_cap_absent\n");
                fuse_fb_logged = 1;
            }
            if(nma_r4_fuse_enabled() && (rt->dev->caps.cap2 & NMA_CAP2_EXPERIMENT_GELU_RQ)){
                nma_desc_t fused[2];
                for(slot=0;slot<group;slot++){
                    uint32_t index=ti+slot;
                    uint32_t tm=m-(index/nt)*16u<16u?m-(index/nt)*16u:16u;
                    uint32_t tn=n-(index%nt)*16u<16u?n-(index%nt)*16u:16u;
                    nma_desc_init_compute(fused+slot,NMA_OP_EXPERIMENT_GELU_RQ,0,sp_c+index*C_TILE_BYTES,0,0,sp_q+slot*TILE_BYTES,
                        1,1,(uint16_t)(tm*tn),NMA_DESC_F_PACK_I8|NMA_DESC_F_SFU_LUT_OR_RND,
                        req_shift,0,0,0,0,0,0,0,0,0,0);
                }
                st=nma_rt_submit_wait(rt,fused,2);
                printf("[R4_FFN_GROUP_FUSED] tiles=2\n");
            }else if(strategy==7u){
                nma_desc_t parent;
                for(unsigned i=0;i<4;i++)pair[i].word[0]|=(uint32_t)(0x9000u+i)<<16;
                st=nma_rt_stage_to_spad(rt,pair,list,4u*64u);
                nma_desc_init_macro_v7(&parent,NMA_OP_FFN,0,list,4,0,0,0,0);
                if(st==NMA_OK)st=nma_rt_submit_wait(rt,&parent,1);
            }else st=nma_rt_submit_wait(rt,pair,4);
            if(st!=NMA_OK)goto done;
            printf("[R4_FFN_GROUP] effective=%u tiles=2 list=%u\n",strategy,list);
            for(slot=0;slot<group;slot++){
                uint32_t index=ti+slot;
                mi=index/nt;ni=index%nt;
                uint32_t tm=m-mi*16u<16u?m-mi*16u:16u;
                uint32_t tn=n-ni*16u<16u?n-ni*16u:16u;
                int8_t q[TILE_BYTES];
                st=nma_rt_read_from_spad(rt,sp_q+slot*TILE_BYTES,q,tm*tn);
                if(st!=NMA_OK)goto done;
                for(r=0;r<tm;r++)memcpy(post+(size_t)(mi*16u+r)*n+ni*16u,q+r*tn,tn);
                rt->stats.intermediate_bytes_saved+=(uint64_t)tm*tn*16u;
                rt->stats.hw_ops+=2u;
            }
            ti+=group;
            continue;
        }
        for (slot = 0; slot < group; ++slot) {
            uint32_t index = ti + slot;
            uint32_t tm, tn, cc;
            mi = index / nt; ni = index % nt;
            tm = m - mi * 16u < 16u ? m - mi * 16u : 16u;
            tn = n - ni * 16u < 16u ? n - ni * 16u : 16u;
            cc = sp_c + (mode == NMA_RT_M2 ? 0u : (rolling ? slot : index) * C_TILE_BYTES);
            if (post) {
                int8_t q[TILE_BYTES];
                uint32_t qslot=sp_q+(multi?slot*TILE_BYTES:0u);
                nma_desc_t d;
                nma_desc_t pair[2];
                int fused=gelu&&nma_r4_fuse_enabled()&&
                    (rt->dev->caps.cap2 & NMA_CAP2_EXPERIMENT_GELU_RQ)&&((tm*tn)%4u==0);
                if(gelu&&nma_r4_fuse_enabled()&&!(rt->dev->caps.cap2 & NMA_CAP2_EXPERIMENT_GELU_RQ)&&!fuse_fb_logged){
                    printf("[R4_FUSE_FALLBACK] requested=1 cap=0 reason=hw_cap_absent\n");
                    fuse_fb_logged = 1;
                }
                if(fused){
                    nma_desc_init_compute(&d,NMA_OP_EXPERIMENT_GELU_RQ,0,cc,0,0,qslot,
                        1,1,(uint16_t)(tm*tn),NMA_DESC_F_PACK_I8|NMA_DESC_F_SFU_LUT_OR_RND,
                        req_shift,0,0,0,0,0,0,0,0,0,0);
                    st=nma_rt_submit_wait(rt,&d,1);
                    if(st==NMA_OK)st=nma_rt_read_from_spad(rt,qslot,q,tm*tn);
                    if(st!=NMA_OK)goto done;
                    for(r=0;r<tm;r++)
                        memcpy(post+(size_t)(mi*16u+r)*n+ni*16u,q+r*tn,tn);
                    rt->stats.intermediate_bytes_saved+=(uint64_t)tm*tn*16u;
                    rt->stats.hw_ops+=2u;
                    printf("[R4_FFN] effective=fused cc=%u q=%u len=%u shift=%u\n",cc,qslot,tm*tn,req_shift);
                    continue;
                }
                int batched=gelu&&nma_r4_batch_enabled();
                if(batched){
                    uint32_t events;
                    st=nma_reg_read(rt->dev,NMA_REG_EVENT_STATUS,&events);
                    if(st!=NMA_OK||(events&0x8000u)){st=NMA_ERR_STATE;goto done;}
                }
                if (gelu) {
                    nma_desc_init_compute(&d, NMA_OP_GELU_Q8_8, 0, cc, 0, 0, cc,
                                          1, 1, (uint16_t)(tm * tn), 0, 0, 0, 0,
                                          0, 0, 0, 0, 0, 0, 0, 0);
                    if(batched){pair[0]=d;nma_desc_set_events(pair,0,0x8000,0);}
                    else {st = nma_rt_submit_wait(rt, &d, 1);if (st != NMA_OK) goto done;}
                }
                nma_desc_init_compute(&d, NMA_OP_REQUANT_I8, 0, cc, 0, 0, qslot,
                                      1, 1, (uint16_t)(tm * tn),
                                      NMA_DESC_F_PACK_I8 | NMA_DESC_F_SFU_LUT_OR_RND, req_shift, 0, 0,
                                      0, 0, 0, 0, 0, 0, 0, 0);
                if(batched){
                    pair[1]=d;nma_desc_set_events(pair+1,0x8000,0,0x8000);
                    st=nma_rt_submit_wait(rt,pair,2);
                    printf("[R4_FFN] effective=batch cc=%u q=%u len=%u shift=%u\n",cc,qslot,tm*tn,req_shift);
                }else st = nma_rt_submit_wait(rt, &d, 1);
                if (st == NMA_OK) st = nma_rt_read_from_spad(rt, qslot, q, tm * tn);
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
    rt->stats.gemm_mode_calls[mode]++;
    st = NMA_OK;
done:
    free(ap); free(bp);
    if (rt->dev->recovery_required) rt->spad.fault = 1;
    if (!rt->spad.fault) rt->ddr_cursor = ddmark;
    nma_spad_alloc_release(&rt->spad, mark);
    return st == NMA_OK && rt->spad.fault ? NMA_ERR_HW_ERROR : st;
}

/* The caller owns the row-major C until its final consumer retires.
 * B packing is identical to four full-K, 16-column slots (verified separately). */
nma_status_t nma_r5_wide(nma_rt_ctx_t *rt,const int8_t *a,const int8_t *b,
                         uint32_t k,uint32_t c)
{
    if (!rt || !a || !b || (k != 64u && k != 256u) ||
        !nma_spad_alloc_contains(&rt->spad,c,4096u)) return NMA_ERR_INVAL;
    uint32_t sizes[]={16u*k,64u*k};
    nma_status_t st=nma_spad_alloc_preflight(&rt->spad,sizes,2,16);
    if(st!=NMA_OK)return st;
    uint32_t mark=rt->spad.cursor,sa,sb;
    uint32_t *ap=malloc(sizes[0]), *bp=malloc(sizes[1]);
    if(!ap||!bp){free(ap);free(bp);return NMA_ERR_RANGE;}
    st=nma_spad_alloc_bytes(&rt->spad,sizes[0],16,&sa);
    if(st==NMA_OK)st=nma_spad_alloc_bytes(&rt->spad,sizes[1],16,&sb);
    if(st!=NMA_OK)goto done;
    nma_layout_pack_matrix_a(a,16,k,ap);
    r4_weight_entry_t *weight=r4_weight_lookup(rt,b,64,k,sizes[1]);
    int hit=weight&&weight->valid&&!memcmp(weight->shadow,b,weight->bytes);
    if(weight&&r4_weight_cache.mode==2u)sb=r4_weight_cache.spad+weight->offset;
    if(!hit)nma_layout_pack_matrix_b(b,k,64,bp);
    if(rt->trace_map){
        rt->trace_map(rt,"A_packed",sa,sizes[0]);
        rt->trace_map(rt,"B_packed",sb,sizes[1]);
        rt->trace_map(rt,"R5_C_row_major",c,4096u);
    }
    st=nma_rt_stage_to_spad(rt,ap,sa,sizes[0]);
    if(st==NMA_OK)st=weight?r4_weight_stage(rt,weight,bp,sb,hit):nma_rt_stage_to_spad(rt,bp,sb,sizes[1]);
    if(st==NMA_OK){
        nma_desc_t d;
        tile_desc(&d,sa,sb,c,16,64,k,0,0);
        st=run_batches(rt,&d,1);
    }
    if(st==NMA_OK){
        rt->stats.hw_ops++;
        rt->stats.tiles_executed+=4;
        rt->stats.gemm_hw_macs+=(uint64_t)16u*64u*k;
        rt->stats.gemm_mode_calls[NMA_RT_M3]++;
        rt->stats.resident_reuses+=3;
        printf("[R5_WIDE] layer=%u k=%u a=%u b=%u c=%u stride=256 tiles=4 generation=%u\n",
              rt->layer_index,k,sa,sb,c,rt->dev->generation);
    }
done:
    free(ap);free(bp);
    if(st!=NMA_OK){rt->spad.fault=1;rt->dev->recovery_required=1;}
    nma_spad_alloc_release(&rt->spad,mark);
    return st==NMA_OK&&rt->spad.fault?NMA_ERR_HW_ERROR:st;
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
