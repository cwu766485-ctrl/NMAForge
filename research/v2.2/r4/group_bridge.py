from pathlib import Path
p=Path('sw/operators/nma_ops_matrix.c')
s=p.read_text()
s=s.replace('uint32_t *ap = NULL, *bp = NULL;', '''uint32_t *ap = NULL, *bp = NULL;
    unsigned strategy = nma_r4_strategy();
    int multi = post && gelu && (strategy == 6u || strategy == 7u) &&
        mode == NMA_RT_M3 && !rolling && mt * nt >= 2u;
    uint32_t list = 0;
    if (multi) {
        uint32_t sizes[] = {a_slots * slot_bytes, b_resident_slots * slot_bytes,
            c_slots * C_TILE_BYTES, 2u * TILE_BYTES, 4u * 64u + 64u};
        if (nma_spad_alloc_preflight(&rt->spad, sizes, strategy == 7u ? 5u : 4u, 16u) != NMA_OK)
            multi = 0;
    }
    if (post && gelu && (strategy == 6u || strategy == 7u))
        printf("[R4_MULTI] requested=%u effective=%u reason=%s\\n",
               strategy, multi ? strategy : 5u, multi ? "selected" : "resource_or_mode");''')
s=s.replace('post && nma_spad_alloc_bytes(&rt->spad, TILE_BYTES, 16u, &sp_q) != NMA_OK))','post && nma_spad_alloc_bytes(&rt->spad, multi ? 2u*TILE_BYTES : TILE_BYTES, 16u, &sp_q) != NMA_OK) ||\n        (multi && strategy == 7u && nma_spad_alloc_bytes(&rt->spad, 4u*64u, 64u, &list) != NMA_OK))')
s=s.replace('sp_q, TILE_BYTES);','sp_q, multi ? 2u*TILE_BYTES : TILE_BYTES);')
s=s.replace('(mode == NMA_RT_M4 && ti + 1u < mt * nt)', '((mode == NMA_RT_M4 || multi) && ti + 1u < mt * nt)')
needle='''        for (slot = 0; slot < group; ++slot) {
            uint32_t index = ti + slot;
            uint32_t tm, tn, cc;'''
assert s.count(needle)==1
s=s.replace(needle,'''        if (multi && group == 2u) {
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
            if(strategy==7u){
                nma_desc_t parent;
                for(unsigned i=0;i<4;i++)pair[i].word[0]|=(uint32_t)(0x9000u+i)<<16;
                st=nma_rt_stage_to_spad(rt,pair,list,4u*64u);
                nma_desc_init_macro_v7(&parent,NMA_OP_FFN,0,list,4,0,0,0,0);
                if(st==NMA_OK)st=nma_rt_submit_wait(rt,&parent,1);
            }else st=nma_rt_submit_wait(rt,pair,4);
            if(st!=NMA_OK)goto done;
            printf("[R4_FFN_GROUP] effective=%u tiles=2 list=%u\\n",strategy,list);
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
''' + needle)
p.write_text(s)
