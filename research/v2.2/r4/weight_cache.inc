/* Research-only, explicitly scoped immutable model weight owners. */
typedef struct {
    const int8_t *source;
    uint32_t n,k,bytes,offset;
    uint8_t *shadow;
    int valid;
} r4_weight_entry_t;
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
