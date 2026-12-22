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
    if(!getenv("NMA_R3_REUSE")||r3_strategy!=7||rt->mode!=NMA_RT_M3||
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
