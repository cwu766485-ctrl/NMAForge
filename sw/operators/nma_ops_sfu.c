#include "nma_operators.h"
#include "nma_golden.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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

/* R2 selection is local to the DV thread. Parameters live only in this call. */
static _Thread_local unsigned ln_variant;
static _Thread_local unsigned r4_variant;
void nma_r4_select(unsigned v){r4_variant=v;}
unsigned nma_r4_strategy(void){return r4_variant;}
int nma_r4_ln_enabled(void){return r4_variant==1||r4_variant==3||r4_variant==4||r4_variant>=5;}
int nma_r4_batch_enabled(void){return r4_variant==2||r4_variant==3||r4_variant>=5;}

void nma_r2_select(unsigned variant) { ln_variant = variant; }

static int ln_pending(const nma_dev_t *dev)
{
    for (size_t j = 0; j < sizeof(dev->pending_ids); ++j)
        if (dev->pending_ids[j]) return 1;
    return 0;
}

static int ln_overlap(const void *a, size_t n, const void *b, size_t m)
{
    uintptr_t x = (uintptr_t)a, y = (uintptr_t)b;
    return x <= y ? y - x < n : x - y < m;
}

static nma_status_t ln_rows_impl(nma_rt_ctx_t *rt, const int32_t *x, const int32_t *g,
                         const int32_t *b, int32_t *y, uint32_t rows,
                         uint32_t len, int32_t eps, int8_t *quant, const uint32_t *resident)
{
    const unsigned v = ln_variant; /* 5 is the B2b API bridge. */
    if (!rt || (!x&&!resident) || !g || (!y&&!quant) || !rows || !len || v > 5u) return NMA_ERR_INVAL;
    if (rows > UINT32_MAX / 4u / len) return NMA_ERR_RANGE;
    uint32_t bytes = len * 4u, all = rows * bytes;
    if (v == 0u) {
        if(quant||resident)return NMA_ERR_UNSUPPORTED;
        for (uint32_t r = 0; r < rows; ++r) {
            nma_status_t rc = nma_op_sfu_layernorm(rt, x+r*len, g, b, y+r*len, len, eps);
            if (rc != NMA_OK) return rc;
        }
        return NMA_OK;
    }
    if (len > 1024u || rt->policy != NMA_POLICY_HW_ONLY) return NMA_ERR_UNSUPPORTED;
    if (quant) {
        if(v!=4||all%16||(!resident&&ln_overlap(x,all,quant,all/4))||
           ln_overlap(g,bytes,quant,all/4)||(b&&ln_overlap(b,bytes,quant,all/4)))
            return NMA_ERR_UNSUPPORTED;
    } else if ((!resident && x != y && ln_overlap(x,all,y,all)) || ln_overlap(g,bytes,y,all) ||
        (b && ln_overlap(b,bytes,y,all))) return NMA_ERR_INVAL;
    nma_dev_t *dev = rt->dev;
    nma_spad_alloc_t *a = &rt->spad;
    if (!dev || !dev->initialized || dev != a->dev || dev->recovery_required ||
        a->fault || a->generation != dev->generation) return NMA_ERR_STATE;
    if (!can_hw_sfu(rt,len)) return NMA_ERR_UNSUPPORTED;
    if (ln_pending(dev)) return NMA_ERR_BUSY;
    if(resident&&!nma_spad_alloc_contains(a,*resident,all))return NMA_ERR_STATE;
    const uint32_t mark = nma_spad_alloc_mark(a), before = a->count, ddr = rt->ddr_cursor;
    const int multi = v == 3u || v == 4u;
    uint32_t block = multi ? 16u : 1u;
    nma_status_t st;
    const int rq_batch=quant&&(r4_variant==4||r4_variant>=5);
    if(quant&&rq_batch){
        uint32_t events;
        st=nma_reg_read(dev,NMA_REG_EVENT_STATUS,&events);
        if(st!=NMA_OK)return st;
        if(events&0x8000u)return NMA_ERR_STATE;
    }
    for (; block; block >>= 1) {
        uint32_t size = bytes * block;
        uint32_t sizes[] = {size,bytes,b ? bytes : size,b ? size : size/4,size/4};
        if (block > rows || block+(rq_batch?1u:0u) > rt->batch_size ||
            block+(rq_batch?1u:0u) >= dev->cfg.cmdq_size ||
            block+(rq_batch?1u:0u) >= dev->cfg.cplq_size ||
            (quant&&(block*len>1024||block*len%4||(rows%block&&((rows%block)*len%4))))) continue;
        if (rt->mode != NMA_RT_M0 && size >= rt->dma_threshold &&
            (size/4u > 65535u || (uint64_t)ddr + ((size+15u)&~15u) > rt->ddr_size)) continue;
        st = nma_spad_alloc_preflight(a,sizes+(resident!=NULL),(b ? 4u : 3u)+(quant?1u:0u)-(resident!=NULL),16u);
        if (st == NMA_OK) break;
        if (st != NMA_ERR_RANGE) return st;
    }
    if (!block) return NMA_ERR_RANGE;
    uint32_t sx, sg, sb = 0, sy, sq=0;
    st = resident ? NMA_OK : nma_spad_alloc_bytes(a,bytes*block,16,&sx);
    if (st == NMA_OK) st = nma_spad_alloc_bytes(a,bytes,16,&sg);
    if (st == NMA_OK && b) st = nma_spad_alloc_bytes(a,bytes,16,&sb);
    if (st == NMA_OK) st = nma_spad_alloc_bytes(a,bytes*block,16,&sy);
    if(st==NMA_OK&&quant)st=nma_spad_alloc_bytes(a,len*block,16,&sq);
    if(quant)printf("[R4_LN] effective=%d block=%u rows=%u len=%u sy=%u sq=%u\n",rq_batch?2:1,block,rows,len,sy,sq);
    if (st != NMA_OK) goto quarantine;
    for (uint32_t r = 0; r < rows;) {
        uint32_t n = rows-r < block ? rows-r : block;
        nma_desc_t ds[17];
        if(resident){sx=*resident+r*bytes;st=NMA_OK;}
        else st = nma_rt_stage_to_spad(rt,x+r*len,sx,n*bytes);
        if (st == NMA_OK && (!r || v == 1u)) {
            st = nma_rt_stage_to_spad(rt,g,sg,bytes);
            if (st == NMA_OK && b) st = nma_rt_stage_to_spad(rt,b,sb,bytes);
        }
        if (st != NMA_OK) goto quarantine;
        for (uint32_t j = 0; j < n; ++j)
            nma_desc_init_compute(&ds[j],NMA_OP_LAYERNORM_Q15,0u,sx+j*bytes,sg,sb,sy+j*bytes,
                1u,1u,(uint16_t)len,b ? NMA_DESC_F_BIAS : 0u,0u,0u,(uint32_t)eps,
                0u,0u,0u,0u,0u,0u,0u,0u);
        if(quant){
            nma_desc_init_compute(ds+n,NMA_OP_REQUANT_I8,0,sy,0,0,sq,1,1,
                (uint16_t)(n*len),NMA_DESC_F_PACK_I8|NMA_DESC_F_SFU_LUT_OR_RND,1,0,0,0,0,0,0,0,0,0,0);
            if(rq_batch){
                for(uint32_t j=0;j<=n;j++)nma_desc_set_events(ds+j,j?0x8000:0,j<n?0x8000:0,j?0x8000:0);
                st=nma_rt_submit_wait(rt,ds,n+1);
            }else{
                st=nma_rt_submit_wait(rt,ds,n);
                if(st==NMA_OK){
                    uint16_t tid;nma_completion_t cpl;
                    st=nma_submit(dev,ds+n,&tid);
                    if(st==NMA_OK)st=nma_wait(dev,tid,&cpl,rt->timeout_ticks);
                    if(st==NMA_OK&&cpl.task_id!=tid)st=NMA_ERR_HW_ERROR;
                }
            }
        } else if (v <= 2u) {
            nma_completion_t cpl;
            uint16_t tid;
            st = nma_submit(dev,ds,&tid);
            if (st == NMA_OK) st = nma_wait(dev,tid,&cpl,rt->timeout_ticks);
            if (st == NMA_OK && cpl.task_id != tid) st = NMA_ERR_HW_ERROR;
        } else if (v == 4u) {
            st = nma_rt_submit_wait(rt,ds,n);
        } else {
            for (uint32_t j = 0; j < n && st == NMA_OK; ++j)
                st = nma_rt_submit_wait(rt,ds+j,1u);
        }
        if (st != NMA_OK) goto quarantine;
        st = quant?nma_rt_read_from_spad(rt,sq,quant+r*len,n*len):nma_rt_read_from_spad(rt,sy,y+r*len,n*bytes);
        if (st != NMA_OK) goto quarantine;
        rt->stats.hw_ops += n+(quant!=NULL);
        rt->stats.tiles_executed += n+(quant!=NULL);
        r += n;
    }
    if (ln_pending(dev) || rt->ddr_cursor != ddr || dev->recovery_required) {
        st = NMA_ERR_STATE;
        goto quarantine;
    }
    nma_spad_alloc_release(a,mark);
    if (!a->fault && a->count == before && a->cursor == mark) return NMA_OK;
    st = NMA_ERR_STATE;
quarantine:
    a->fault = 1;
    dev->recovery_required = 1;
    return st;
}

nma_status_t nma_ln_rows(nma_rt_ctx_t *rt,const int32_t *x,const int32_t *g,const int32_t *b,int32_t *y,uint32_t rows,uint32_t len,int32_t eps)
{
    return ln_rows_impl(rt,x,g,b,y,rows,len,eps,NULL,NULL);
}
nma_status_t nma_ln_rows_requant_i8(nma_rt_ctx_t *rt,const int32_t *x,const int32_t *g,const int32_t *b,int32_t *y,int8_t *q,uint32_t rows,uint32_t len,int32_t eps)
{
    nma_status_t st;
    if(!rt||!x||!g||!y||!q||!rows||!len||rows>UINT32_MAX/len)return NMA_ERR_INVAL;
    if(nma_r4_ln_enabled()){
        st=ln_rows_impl(rt,x,g,b,NULL,rows,len,eps,q,NULL);
        if(st==NMA_OK)return st;
        if(rt->spad.fault||rt->dev->recovery_required|| (st!=NMA_ERR_RANGE&&st!=NMA_ERR_UNSUPPORTED))return st;
        printf("[R4_LN] effective=0 reason=resource_or_shape\n");
    }
    st=nma_ln_rows(rt,x,g,b,y,rows,len,eps);
    if(st==NMA_OK)st=nma_op_sfu_requant(rt,y,q,rows*len,1,1);
    return st;
}

/* R5 state is local to the forward call; no address survives a generation. */
static _Thread_local unsigned r5_requested;
void nma_r5_select(unsigned mode){r5_requested=mode;}
unsigned nma_r5_strategy(void){return r5_requested;}
static int r5_healthy(nma_rt_ctx_t *rt,const nma_r5_state_t *s)
{
    return rt->dev->generation==s->generation&&!rt->spad.fault&&
           !rt->dev->recovery_required&&!ln_pending(rt->dev);
}
nma_status_t nma_r5_begin(nma_rt_ctx_t *rt,nma_r5_state_t *s,const int32_t *x,
                         uint32_t rows,uint32_t dim,uint32_t ff,uint32_t head)
{
    memset(s,0,sizeof(*s));
    s->mark=s->end=rt->spad.cursor;s->generation=rt->dev->generation;
    s->requested=r5_requested;
    if(!r5_requested)return NMA_OK;
    /* Full-K path only. Budget fallback happens before allocation or submission.
     * Reserve the maximum existing GEMM workspace plus resident and residual
     * objects, with guard/alignment allowance via allocator preflight. */
    if(rows!=16||dim!=64||(ff!=64&&ff!=256)||head>1024||
       rt->mode<NMA_RT_M3||
       rt->policy!=NMA_POLICY_HW_ONLY||ln_variant!=4||!nma_r4_ln_enabled()||
       !rt->dev->caps.has_tensor_sfu||!rt->dev->caps.has_tensor_matrix||!r5_healthy(rt,s)){
        s->fallback_count++;
        printf("[R5_POLICY] requested=%u effective=0 reason=shape_mode_policy\n",r5_requested);
        return NMA_OK;
    }
    uint32_t maxn=ff>head?ff:head;
    if(maxn<dim)maxn=dim;
    uint32_t maxk=ff>dim?ff:dim;
    uint32_t scratch=16u*maxk+maxn*maxk+64u*maxn+4096u;
    uint32_t sizes[]={4096,4096,4096,4096,scratch};
    nma_status_t st=nma_spad_alloc_preflight(&rt->spad,sizes,5,16);
    int full=rt->mode==NMA_RT_M3&&rt->gemm_policy==NMA_GEMM_K256&&st==NMA_OK;
    if(!full&&(st==NMA_OK||st==NMA_ERR_RANGE)){
        /* L can keep the residual only between producer and next LN, then
         * release it before any Matrix workspace. No added live GEMM bytes. */
        if(r5_requested>=4&&nma_spad_alloc_preflight(&rt->spad,sizes,3,16)==NMA_OK){
            s->mode=4;s->transient=1;s->fallback_count++;
            printf("[R5_POLICY] requested=%u effective=4 reason=transient_L free=%u generation=%u\n",
                   r5_requested,nma_spad_alloc_free_bytes(&rt->spad),s->generation);
            return NMA_OK;
        }
        s->fallback_count++;
        printf("[R5_POLICY] requested=%u effective=0 reason=workspace free=%u need_upper=%u\n",
              r5_requested,nma_spad_alloc_free_bytes(&rt->spad),scratch+16384u);
        return NMA_OK;
    }
    if(st!=NMA_OK)return st;
    s->mode=r5_requested;
    if(s->mode>=4){
        st=nma_spad_alloc_bytes(&rt->spad,4096,16,&s->x[0]);
        if(st==NMA_OK&&s->mode==6)st=nma_spad_alloc_bytes(&rt->spad,4096,16,&s->x[1]);
        if(st!=NMA_OK)goto fault;
        if(s->mode==6){
            st=nma_rt_stage_to_spad(rt,x,s->x[0],4096);
            if(st!=NMA_OK)goto fault;
            s->valid=1;
        }
    }
    s->end=rt->spad.cursor;
    printf("[R5_POLICY] requested=%u effective=%u x0=%u x1=%u mark=%u end=%u generation=%u\n",
          r5_requested,s->mode,s->x[0],s->x[1],s->mark,s->end,s->generation);
    return NMA_OK;
fault:
    rt->spad.fault=1;rt->dev->recovery_required=1;s->valid=0;return st;
}
nma_status_t nma_r5_end(nma_rt_ctx_t *rt,nma_r5_state_t *s,nma_status_t st)
{
    if(s->requested){
        printf("[R5_SUMMARY] requested=%u effective=%u transient=%u wide_hits=%u direct_res_hits=%u resident_ln_hits=%u fallbacks=%u highwater=%u\n",
               s->requested,s->mode,s->transient,s->wide_hits,s->direct_res_hits,
               s->resident_ln_hits,s->fallback_count,rt->spad.highwater);
        s->requested=0u;
    }
    if(!s->mode)return st;
    if(st!=NMA_OK||!r5_healthy(rt,s)||rt->spad.cursor!=s->end){
        rt->spad.fault=1;rt->dev->recovery_required=1;s->valid=0;
        return st==NMA_OK?NMA_ERR_STATE:st;
    }
    nma_spad_alloc_release(&rt->spad,s->mark);
    s->valid=0;
    return rt->spad.fault?NMA_ERR_HW_ERROR:st;
}
nma_status_t nma_r5_ln(nma_rt_ctx_t *rt,nma_r5_state_t *s,const int32_t *x,
                       const int32_t *g,const int32_t *b,int32_t *y,int8_t *q,
                       uint32_t rows,uint32_t len,int32_t eps)
{
    if(!s->valid)return q?nma_ln_rows_requant_i8(rt,x,g,b,y,q,rows,len,eps):
                         nma_ln_rows(rt,x,g,b,y,rows,len,eps);
    if(!r5_healthy(rt,s))return NMA_ERR_STATE;
    printf("[R5_LN_INPUT] layer=%u src=%u generation=%u\n",rt->layer_index,s->x[s->active],s->generation);
    nma_status_t st=ln_rows_impl(rt,NULL,g,b,q?NULL:y,rows,len,eps,q,&s->x[s->active]);
    if(st==NMA_OK){
        s->resident_ln_hits++;
        if(s->transient){
            nma_spad_alloc_release(&rt->spad,s->mark);
            if(rt->spad.fault)return NMA_ERR_HW_ERROR;
            s->valid=0;s->end=s->mark;
        }
    }
    return st;
}
nma_status_t nma_r5_residual_spad(nma_rt_ctx_t *rt,uint32_t x,uint32_t c,uint32_t dst,uint8_t shift)
{
    if(!rt||shift>31||!nma_spad_alloc_contains(&rt->spad,x,4096)||
       !nma_spad_alloc_contains(&rt->spad,c,4096)||!nma_spad_alloc_contains(&rt->spad,dst,4096)||
       ((uint64_t)x+4096>c&&(uint64_t)c+4096>x)||
       ((uint64_t)x+4096>dst&&(uint64_t)dst+4096>x)||
       ((uint64_t)c+4096>dst&&(uint64_t)dst+4096>c))return NMA_ERR_INVAL;
    nma_desc_t d;
    nma_desc_init_compute(&d,NMA_OP_RESIDUAL_I32,0,x,c,0,dst,1,1,1024,0,shift,0,0,
                         0,0,0,0,0,0,0,0);
    uint16_t tid;
    nma_completion_t cp;
    nma_status_t st=nma_submit(rt->dev,&d,&tid);
    if(st==NMA_OK)st=nma_wait(rt->dev,tid,&cp,rt->timeout_ticks);
    if(st==NMA_OK&&cp.task_id!=tid)st=NMA_ERR_HW_ERROR;
    if(st==NMA_OK){rt->stats.hw_ops++;rt->stats.tiles_executed++;}
    else{rt->spad.fault=1;rt->dev->recovery_required=1;}
    return st;
}
nma_status_t nma_r5_projection(nma_rt_ctx_t *rt,nma_r5_state_t *s,const int8_t *a,
                       const int8_t *b,int32_t *c,int32_t *x,uint32_t m,uint32_t n,
                       uint32_t k,uint8_t shift,int readback)
{
    nma_status_t st;
    if(!s->mode){
        st=nma_op_int8_gemm(rt,a,b,NULL,c,m,n,k,0,NMA_ACT_NONE,0);
        return st==NMA_OK?nma_op_sfu_residual(rt,x,c,x,m*n,shift):st;
    }
    if(!r5_healthy(rt,s)||m!=16||n!=64||(k!=64&&k!=256))return NMA_ERR_STATE;
    uint32_t mark=rt->spad.cursor,sc=0,sx=0,sy=0;
    int wide=s->mode!=4, direct=s->mode==3||s->mode>=5, resident=s->mode>=4;
    if(wide){
        st=nma_spad_alloc_bytes(&rt->spad,4096,16,&sc);
        if(st==NMA_OK)st=nma_r5_wide(rt,a,b,k,sc);
        if(st!=NMA_OK)goto done;
        if(!direct){
            uint32_t bytes=s->mode==1?1024:4096;
            for(uint32_t off=0;off<4096&&st==NMA_OK;off+=bytes)
                st=nma_rt_read_from_spad(rt,sc+off,(uint8_t*)c+off,bytes);
            if(st!=NMA_OK)goto done;
            nma_spad_alloc_release(&rt->spad,mark);
            return rt->spad.fault?NMA_ERR_HW_ERROR:nma_op_sfu_residual(rt,x,c,x,1024,shift);
        }
    }else{
        st=nma_op_int8_gemm(rt,a,b,NULL,c,m,n,k,0,NMA_ACT_NONE,0);
        if(st!=NMA_OK)goto done;
        if(s->transient){
            if(s->valid||rt->spad.cursor!=s->mark){st=NMA_ERR_STATE;goto done;}
            st=nma_spad_alloc_bytes(&rt->spad,4096,16,&s->x[0]);
            if(st!=NMA_OK)goto done;
            s->end=mark=rt->spad.cursor;
        }
        st=nma_spad_alloc_bytes(&rt->spad,4096,16,&sc);
        if(st==NMA_OK)st=nma_rt_stage_to_spad(rt,c,sc,4096);
        if(st!=NMA_OK)goto done;
    }
    if(s->mode==6){
        if(!s->valid){st=NMA_ERR_STATE;goto done;}
        sx=s->x[s->active];sy=s->x[s->active^1u];
    }else{
        st=nma_spad_alloc_bytes(&rt->spad,4096,16,&sx);
        if(st==NMA_OK)st=nma_rt_stage_to_spad(rt,x,sx,4096);
        if(st!=NMA_OK)goto done;
        if(resident)sy=s->x[0];
        else st=nma_spad_alloc_bytes(&rt->spad,4096,16,&sy);
        if(st!=NMA_OK)goto done;
    }
    st=nma_r5_residual_spad(rt,sx,sc,sy,shift);
    if(st==NMA_OK&&(s->mode!=6||readback))st=nma_rt_read_from_spad(rt,sy,x,4096);
    if(st==NMA_OK){
        if(wide)s->wide_hits++;
        if(direct)s->direct_res_hits++;
        if(s->mode==6)s->active^=1u;
        s->valid=(unsigned)resident;
        printf("[R5_RESIDUAL] layer=%u k=%u x=%u c=%u dst=%u shift=%u readback=%u generation=%u\n",
               rt->layer_index,k,sx,sc,sy,shift,s->mode!=6||readback,s->generation);
    }
done:
    if(st!=NMA_OK){rt->spad.fault=1;rt->dev->recovery_required=1;s->valid=0;}
    nma_spad_alloc_release(&rt->spad,mark);
    return st==NMA_OK&&rt->spad.fault?NMA_ERR_HW_ERROR:st;
}

/* Research selector, default retains the original single-row APIs. */
static _Thread_local unsigned r3_strategy;
static _Thread_local int r3_reuse_requested;
void nma_r3_select(unsigned strategy) { r3_strategy = strategy; }
unsigned nma_r3_strategy(void) { return r3_strategy; }
void nma_r3_reuse_select(int enable) { r3_reuse_requested = enable ? 1 : 0; }
int nma_r3_reuse_enabled(void) { return r3_reuse_requested; }
void nma_v22_rc_select(unsigned profile, int fuse)
{
    if (profile == 0u) {
        nma_r2_select(0u);
        nma_r3_select(0u);
        nma_r3_reuse_select(0);
        nma_r4_select(0u);
        nma_r4_fuse_select(0);
        nma_r5_select(0u);
    } else if (profile == 1u) {
        nma_r2_select(4u);
        nma_r3_select(7u);
        nma_r3_reuse_select(1);
        nma_r4_select(6u);
        nma_r4_fuse_select(fuse != 0);
        nma_r5_select(6u);
    } else if (profile == 2u) {
        nma_r2_select(4u);
        nma_r3_select(9u);
        nma_r3_reuse_select(0);
        nma_r4_select(6u);
        nma_r4_fuse_select(fuse != 0);
        nma_r5_select(6u);
    }
}

static nma_status_t r3_submit(nma_rt_ctx_t *rt, nma_desc_t *d, unsigned count, int batch)
{
    if (batch) return nma_rt_submit_wait(rt,d,count);
    for (unsigned i=0;i<count;i++) {
        uint16_t id;
        nma_completion_t cpl;
        nma_status_t st=nma_submit(rt->dev,d+i,&id);
        if (st==NMA_OK) st=nma_wait(rt->dev,id,&cpl,rt->timeout_ticks);
        if (st!=NMA_OK) return st;
        if (cpl.task_id!=id) return NMA_ERR_HW_ERROR;
    }
    return NMA_OK;
}

/* The list lifetime is one layer's head loop. Content and generation must
 * match before the same physical list can serve another head. */
static _Thread_local struct {
    nma_rt_ctx_t *owner;
    uint32_t addr,mark,generation;
    unsigned valid;
    nma_desc_t image[16];
} r3_list;

nma_status_t nma_r3_list_begin(nma_rt_ctx_t *rt)
{
    if(!rt||!rt->dev||rt->spad.fault||rt->dev->recovery_required||
       rt->spad.generation!=rt->dev->generation)return NMA_ERR_STATE;
    /* A recovered device has invalidated every previous list allocation.
     * Never dereference the old runtime pointer. */
    if(r3_list.owner&&r3_list.generation!=rt->dev->generation){
        r3_list.owner=NULL;r3_list.valid=0;
    }
    if(r3_list.owner)return NMA_ERR_STATE;
    if(!nma_r3_reuse_enabled()||r3_strategy!=7||rt->mode!=NMA_RT_M3||
       rt->gemm_policy==NMA_GEMM_AUTO)return NMA_OK;
    uint32_t size=1024;
    nma_status_t st=nma_spad_alloc_preflight(&rt->spad,&size,1,64);
    if(st==NMA_ERR_RANGE)return NMA_OK;
    if(st!=NMA_OK)return st;
    r3_list.mark=rt->spad.cursor;
    st=nma_spad_alloc_bytes(&rt->spad,1024,64,&r3_list.addr);
    if(st==NMA_OK){
        r3_list.owner=rt;r3_list.generation=rt->dev->generation;r3_list.valid=0;
    }
    return st;
}
nma_status_t nma_r3_list_end(nma_rt_ctx_t *rt)
{
    if(!r3_list.owner)return NMA_OK;
    if(r3_list.owner!=rt)return NMA_ERR_STATE;
    if(rt->dev->generation!=r3_list.generation||ln_pending(rt->dev)){
        rt->spad.fault=1;rt->dev->recovery_required=1;
        return NMA_ERR_STATE;
    }
    nma_spad_alloc_release(&rt->spad,r3_list.mark);
    r3_list.owner=NULL;r3_list.valid=0;
    return rt->spad.fault?NMA_ERR_STATE:NMA_OK;
}

void nma_r3_list_discard(nma_rt_ctx_t *rt)
{
    if(r3_list.owner==rt){r3_list.owner=NULL;r3_list.valid=0;}
}

static nma_status_t r3_rows(nma_rt_ctx_t *rt, uint32_t x, uint32_t y,
                            uint32_t rows, uint32_t cols, uint32_t base,
                            int causal, unsigned strategy)
{
    nma_desc_t d[16];
    for (unsigned i=0;i<rows;i++)
        nma_desc_init_compute(d+i,causal?NMA_OP_CAUSAL_SOFTMAX_Q15:NMA_OP_SOFTMAX_Q15,
            0,x+4*i*cols,0,0,y+4*i*cols,1,1,(uint16_t)cols,0,0,0,causal?base+i:0,
            0,0,0,0,0,0,0,0);
    if (strategy==7 && rows>=3) {
        uint32_t mark=rt->spad.cursor, list;
        int reuse=rows==16&&r3_list.owner==rt&&r3_list.generation==rt->dev->generation;
        nma_status_t st=NMA_OK;
        if(reuse)list=r3_list.addr;
        else st=nma_spad_alloc_bytes(&rt->spad,rows*64,64,&list);
        if(st!=NMA_OK)return st;
        for(unsigned i=0;i<rows;i++) d[i].word[0]|=(uint32_t)(0x8000+i)<<16;
        int hit=reuse&&r3_list.valid&&!memcmp(r3_list.image,d,sizeof(d));
        if(!hit)st=nma_rt_stage_to_spad(rt,d,list,rows*64);
        if(st==NMA_OK&&reuse){memcpy(r3_list.image,d,sizeof(d));r3_list.valid=1;}
        printf("[R3_MACRO_LIST_USE] list=%u reused=%d\n",list,hit);
        nma_desc_t parent;
        nma_desc_init_macro_v7(&parent,NMA_OP_MHA,0,list,(uint16_t)rows,0,0,0,0);
        if(st==NMA_OK) st=nma_rt_submit_wait(rt,&parent,1);
        if(st==NMA_OK&&!reuse) nma_spad_alloc_release(&rt->spad,mark);
        if(rt->spad.fault && st==NMA_OK) st=NMA_ERR_STATE;
        if(st!=NMA_OK)return st;
    } else if (strategy>=3 && strategy!=6) {
        nma_status_t st=nma_rt_submit_wait(rt,d,rows);
        if(st!=NMA_OK)return st;
    } else {
        for(unsigned i=0;i<rows;i++) {
            nma_status_t st=r3_submit(rt,d+i,1,strategy!=1);
            if(st!=NMA_OK)return st;
        }
    }
    rt->stats.hw_ops+=rows;
    rt->stats.tiles_executed+=rows;
    return NMA_OK;
}
static nma_status_t r3_requant(nma_rt_ctx_t *rt,uint32_t x,uint32_t y,
                               uint32_t len,uint8_t shift,int tile)
{
    nma_desc_t d;
    nma_desc_init_compute(&d,NMA_OP_REQUANT_I8,0,x,0,0,y,
        tile?16:1,tile?16:1,(uint16_t)len,
        NMA_DESC_F_PACK_I8|NMA_DESC_F_SFU_LUT_OR_RND|(tile?NMA_DESC_F_PACK_I8_TILE_A:0),
        shift,0,0,0,0,0,0,0,0,0,0);
    nma_status_t st=r3_submit(rt,&d,1,0);
    if(st==NMA_OK){rt->stats.hw_ops++;rt->stats.tiles_executed++;}
    return st;
}

nma_status_t nma_r3_softmax(nma_rt_ctx_t *rt,const int32_t *scores,
        int32_t *probs,int8_t *quant,uint32_t rows,uint32_t cols,int causal)
{
    unsigned strategy=r3_strategy;
    if(!rt||!scores||!probs||!quant||!rows||!cols||cols>256||rows>UINT32_MAX/4/cols||
        (causal&&rows>cols))return NMA_ERR_INVAL;
    uint32_t bytes=cols*4, total=rows*cols;
    if(strategy==0) {
        for(unsigned i=0;i<rows;i++){
            nma_status_t st=causal?nma_op_sfu_causal_softmax(rt,scores+i*cols,probs+i*cols,cols,i):
                nma_op_sfu_softmax(rt,scores+i*cols,probs+i*cols,cols);
            if(st!=NMA_OK)return st;
        }
        return nma_op_sfu_requant(rt,probs,quant,total,9,1);
    }
    if(!can_hw_sfu(rt,cols)||rt->policy!=NMA_POLICY_HW_ONLY||total>1024||total%4)
        return NMA_ERR_UNSUPPORTED;
    if(rt->spad.fault||rt->dev->recovery_required||rt->spad.generation!=rt->dev->generation)
        return NMA_ERR_STATE;
    if(ln_pending(rt->dev))return NMA_ERR_BUSY;
    if(ln_overlap(scores,total*4,probs,total*4)||ln_overlap(scores,total*4,quant,total)||
       ln_overlap(probs,total*4,quant,total))return NMA_ERR_INVAL;
    unsigned resident=strategy>=4&&strategy!=6;
    unsigned block=(strategy==1||strategy==6)?1:16;
    uint32_t mark=rt->spad.cursor, count=rt->spad.count, ddmark=rt->ddr_cursor;
    uint32_t x,y,q=0;
    nma_status_t st=NMA_ERR_RANGE;
    for(;block;block>>=1){
        uint32_t sizes[3]={bytes*block,bytes*block,total};
        if(block>rows||block>rt->batch_size||block>=rt->dev->cfg.cmdq_size||block>=rt->dev->cfg.cplq_size)continue;
        if(resident&&block!=rows)continue;
        if(bytes*block>=rt->dma_threshold && (uint64_t)ddmark+bytes*block>rt->ddr_size)continue;
        st=nma_spad_alloc_preflight(&rt->spad,sizes,resident?3:2,16);
        if(st==NMA_OK)break;
        if(st!=NMA_ERR_RANGE)return st;
    }
    if(!block&&resident){ /* Choose S3 before any allocation. */
        unsigned saved=r3_strategy;
        r3_strategy=3;
        st=nma_r3_softmax(rt,scores,probs,quant,rows,cols,causal);
        r3_strategy=saved;
        return st;
    }
    if(!block)return NMA_ERR_RANGE;
    printf("[R3_GROUP] requested=%u effective=%u rows=%u cols=%u block=%u resident=%u\n",strategy,strategy,rows,cols,block,resident);
    st=nma_spad_alloc_bytes(&rt->spad,bytes*block,16,&x);
    if(st==NMA_OK)st=nma_spad_alloc_bytes(&rt->spad,bytes*block,16,&y);
    if(st==NMA_OK&&resident)st=nma_spad_alloc_bytes(&rt->spad,total,16,&q);
    for(unsigned i=0;st==NMA_OK&&i<rows;i+=block){
        unsigned n=rows-i<block?rows-i:block;
        st=nma_rt_stage_to_spad(rt,scores+i*cols,x,n*bytes);
        if(st==NMA_OK)st=r3_rows(rt,x,y,n,cols,i,causal,strategy);
        if(st==NMA_OK&&!resident)st=nma_rt_read_from_spad(rt,y,probs+i*cols,n*bytes);
    }
    if(st==NMA_OK&&resident)st=r3_requant(rt,y,q,total,9,0);
    if(st==NMA_OK&&resident)st=nma_rt_read_from_spad(rt,q,quant,total);
    if(st==NMA_OK)nma_spad_alloc_release(&rt->spad,mark);
    if(st==NMA_OK&&(rt->spad.fault||rt->spad.count!=count||rt->spad.cursor!=mark||
        rt->ddr_cursor!=ddmark||ln_pending(rt->dev)))st=NMA_ERR_STATE;
    if(st!=NMA_OK){rt->spad.fault=1;rt->dev->recovery_required=1;return st;}
    return resident?NMA_OK:nma_op_sfu_requant(rt,probs,quant,total,9,1);
}

/* One native 16x16x16 tile. Shape and M3 policy are checked by the caller.
 * Each operand uses the same layout and exact K step as gemm_optimized. */
static nma_status_t r3_gemm(nma_rt_ctx_t *rt,uint32_t x,uint32_t b,uint32_t y)
{
    nma_desc_t d;
    nma_desc_init_compute(&d,NMA_OP_TENSOR_GEMM,0,x,b,0,y,16,16,4,0,0,0,0,
        0,0,0,0,0,0,0,0);
    nma_status_t st=nma_rt_submit_wait(rt,&d,1);
    if(st==NMA_OK){rt->stats.hw_ops++;rt->stats.tiles_executed++;
        rt->stats.gemm_hw_macs+=4096;rt->stats.gemm_mode_calls[NMA_RT_M3]++;}
    return st;
}

nma_status_t nma_r3_head(nma_rt_ctx_t *rt,const int8_t *qh,const int8_t *kt,
        const int8_t *vh,int32_t *scores,int32_t *probs,int8_t *quant,int8_t *ctx,
        uint32_t seq,uint32_t dh,uint8_t shift,int causal)
{
    unsigned strategy=r3_strategy;
    if(strategy==0)return NMA_ERR_UNSUPPORTED; /* caller retains original API */
    int resident=(strategy==5||strategy==7||strategy==8||strategy==9);
    const uint32_t sizes[]={256,256,1024,1024,256,1024,256};
    if(resident&&(seq!=16||dh!=16||rt->mode!=NMA_RT_M3||
       rt->gemm_policy==NMA_GEMM_AUTO||
       nma_spad_alloc_preflight(&rt->spad,sizes,7,16)!=NMA_OK||
       rt->batch_size<16||rt->dev->cfg.cmdq_size<=16||rt->dev->cfg.cplq_size<=16))
        resident=0;
    if(!resident){
        if(strategy>=4&&strategy!=6)printf("[R3_HEAD] requested=%u effective=4 reason=%s\n",strategy,strategy==4?"selected":"shape_or_mode");
        nma_status_t st=nma_op_int8_gemm(rt,qh,kt,NULL,scores,seq,seq,dh,0,NMA_ACT_NONE,0);
        unsigned saved=r3_strategy;
        if(strategy==5||strategy==8||strategy==9)r3_strategy=4;
        if(st==NMA_OK)st=nma_r3_softmax(rt,scores,probs,quant,seq,seq,causal);
        r3_strategy=saved;
        if(st==NMA_OK)st=nma_op_int8_gemm_post(rt,quant,vh,ctx,seq,dh,seq,shift,0);
        return st;
    }
    if(rt->spad.fault||rt->dev->recovery_required||rt->spad.generation!=rt->dev->generation||ln_pending(rt->dev))
        return NMA_ERR_STATE;
    if(1024u+rt->ddr_cursor>rt->ddr_size)return NMA_ERR_RANGE;
    printf("[R3_HEAD] requested=%u effective=%u reason=selected\n",strategy,strategy);
    uint32_t mark=rt->spad.cursor, addr[7], count=rt->spad.count, ddmark=rt->ddr_cursor;
    uint32_t packed[64];
    nma_status_t st=NMA_OK;
    for(unsigned i=0;i<7&&st==NMA_OK;i++)st=nma_spad_alloc_bytes(&rt->spad,sizes[i],16,addr+i);
    if(st!=NMA_OK)goto fault;
    nma_layout_pack_matrix_a(qh,16,16,packed);
    st=nma_rt_stage_to_spad(rt,packed,addr[0],256);
    nma_layout_pack_matrix_b(kt,16,16,packed);
    if(st==NMA_OK)st=nma_rt_stage_to_spad(rt,packed,addr[1],256);
    if(st==NMA_OK)st=r3_gemm(rt,addr[0],addr[1],addr[2]);
    if(st==NMA_OK)st=r3_rows(rt,addr[2],addr[3],16,16,0,causal,strategy);
    int packed_av=strategy!=5;
    if(st==NMA_OK)st=r3_requant(rt,addr[3],addr[4],256,9,packed_av);
    if(st==NMA_OK&&!packed_av){
        st=nma_rt_read_from_spad(rt,addr[4],quant,256);
        if(st==NMA_OK){nma_spad_alloc_release(&rt->spad,mark);
            if(rt->spad.fault)return NMA_ERR_STATE;
            return nma_op_int8_gemm_post(rt,quant,vh,ctx,16,16,16,shift,0);}
    }
    nma_layout_pack_matrix_b(vh,16,16,packed);
    if(st==NMA_OK)st=nma_rt_stage_to_spad(rt,packed,addr[1],256);
    if(st==NMA_OK)st=r3_gemm(rt,addr[4],addr[1],addr[5]);
    if(st==NMA_OK)st=r3_requant(rt,addr[5],addr[6],256,shift,0);
    if(st==NMA_OK)st=nma_rt_read_from_spad(rt,addr[6],ctx,256);
    if(st==NMA_OK){rt->stats.intermediate_bytes_saved+=2048;
        nma_spad_alloc_release(&rt->spad,mark);
        if(!rt->spad.fault&&rt->spad.cursor==mark&&rt->spad.count==count&&rt->ddr_cursor==ddmark&&!ln_pending(rt->dev))return NMA_OK;
        st=NMA_ERR_STATE;}
fault:
    rt->spad.fault=1;rt->dev->recovery_required=1;return st;
}
