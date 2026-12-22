extern void nma_r3_arm(void);
extern void nma_r3_abort_at(unsigned row,unsigned phase,unsigned partial,unsigned *hit);
int sw_val_run_r3_fault(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;
    SW_CHECK(test<=5);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,65,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    nma_dpi_sv_cfg_axi_slave(2,3,3,2,1,1,-1,-1,-1,0,0);
    if(test>=4){
        uint32_t mark=rt.spad.cursor,x,y,list,check[256];
        int32_t v[256],ref[256],out[256];
        nma_desc_t ds[16],parent;
        SW_CHECK(dev->caps.cap & NMA_CAP_MACRO_V4);
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,16,&x));
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,16,&y));
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,64,&list));
        for(unsigned i=0;i<16;i++)nma_desc_init_compute(ds+i,test==5?NMA_OP_CAUSAL_SOFTMAX_Q15:NMA_OP_SOFTMAX_Q15,
            (uint16_t)(0x8000+i),x+64*i,0,0,y+64*i,1,1,16,0,0,0,test==5?i:0,0,0,0,0,0,0,0,0);
        uint64_t start=dev->hal->get_time(dev->hal->ctx);
        SW_CHECK_OK(nma_rt_stage_to_spad(&rt,ds,list,1024));
        printf("[R3_MACRO_LIST] bytes=1024 ticks=%llu\n",(unsigned long long)(dev->hal->get_time(dev->hal->ctx)-start));
        for(unsigned h=0;h<2;h++){
            for(unsigned j=0;j<256;j++)v[j]=sw_rand_range(&seed,-4000,4000);
            for(unsigned i=0;i<16;i++){
                if(test==5)nma_golden_causal_softmax_q15(v+16*i,ref+16*i,16,i);
                else nma_golden_softmax_q15(v+16*i,ref+16*i,16);
            }
            start=dev->hal->get_time(dev->hal->ctx);
            SW_CHECK_OK(nma_rt_stage_to_spad(&rt,v,x,1024));
            nma_desc_init_macro_v7(&parent,NMA_OP_MHA,0,list,16,0,0,0,0);
            SW_CHECK_OK(nma_rt_submit_wait(&rt,&parent,1));
            SW_CHECK_OK(nma_rt_read_from_spad(&rt,y,out,1024));
            printf("[R3_MACRO_REUSE] head=%u ticks=%llu list=%u\n",h,(unsigned long long)(dev->hal->get_time(dev->hal->ctx)-start),list);
            SW_CHECK(!memcmp(ref,out,1024));
        }
        SW_CHECK_OK(nma_rt_read_from_spad(&rt,list,check,1024));
        SW_CHECK(!memcmp(ds,check,1024));
        nma_spad_alloc_release(&rt.spad,mark);
        SW_CHECK(phase21_clean(&rt)==0);
        puts("[R3_MACRO_REUSE_PASS]");
        return 0;
    }
    uint32_t x,y,g,b,mark=rt.spad.cursor;
    int32_t data[192],gamma[64],beta[64],ref[192],got[192];
    int8_t qr[192],q[192];
    unsigned len=test==2?64:16;
    for(unsigned j=0;j<192;j++)data[j]=sw_rand_range(&seed,-2000,2000);
    for(unsigned j=0;j<64;j++){gamma[j]=24000+j;beta[j]=(int32_t)j-21;}
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,3*len*4,16,&x));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,3*len*4,16,&y));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,256,16,&g));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,256,16,&b));
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,data,x,3*len*4));
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,gamma,g,256));
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,beta,b,256));
    nma_desc_t ds[3];uint16_t ids[3];nma_completion_t cpl[3];
    for(unsigned i=0;i<3;i++)
        nma_desc_init_compute(ds+i,test==2?NMA_OP_LAYERNORM_Q15:NMA_OP_CAUSAL_SOFTMAX_Q15,
            0,x+4*i*len,test==2?g:0,test==2?b:0,y+4*i*len,1,1,(uint16_t)len,
            test==2?NMA_DESC_F_BIAS:0,0,0,test==2?1:i,0,0,0,0,0,0,0,0);
    if(test==3){
        /* Independent layout micro-test with a complete native packed tile. */
        int32_t v[256];int8_t rq[256];uint32_t expected[64],actual[64],sx,sy;
        for(unsigned i=0;i<256;i++)v[i]=(int32_t)(i*731)-70000;
        nma_golden_requant_i8(v,rq,256,9,1);
        nma_layout_pack_matrix_a(rq,16,16,expected);
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,16,&sx));
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,256,16,&sy));
        SW_CHECK_OK(nma_rt_stage_to_spad(&rt,v,sx,1024));
        nma_desc_init_compute(ds,NMA_OP_REQUANT_I8,0,sx,0,0,sy,16,16,256,
            NMA_DESC_F_PACK_I8|NMA_DESC_F_PACK_I8_TILE_A|NMA_DESC_F_SFU_LUT_OR_RND,9,0,0,0,0,0,0,0,0,0,0);
        SW_CHECK_OK(nma_rt_submit_wait(&rt,ds,1));
        SW_CHECK_OK(nma_rt_read_from_spad(&rt,sy,actual,256));
        SW_CHECK(!memcmp(expected,actual,256));
        nma_spad_alloc_release(&rt.spad,mark);
        SW_CHECK(phase21_clean(&rt)==0);
        printf("[R3_PACK_PASS] bytes=256\n");
        return 0;
    }
    nma_r3_arm();
    SW_CHECK_OK(nma_submit_batch(dev,ds,3,ids));
    unsigned hit;
    nma_r3_abort_at(test+1,test==0?9:test==1?10:4,test==1,&hit);
    SW_CHECK(hit==1);
    nma_status_t st=nma_wait_all(dev,3,cpl,20000);
    SW_CHECK(st==NMA_ERR_HW_ERROR||st==NMA_ERR_TIMEOUT);
    unsigned matches=0;
    for(unsigned j=0;j<dev->last_wait_count;j++)
        if(cpl[j].task_id==ids[test]&&cpl[j].error_code==NMA_HW_ERR_ABORT)matches++;
    SW_CHECK(matches==1);
    unsigned old=dev->generation;
    rt.spad.fault=1;
    SW_CHECK_OK(nma_recover(dev,50000));
    SW_CHECK(dev->generation!=old);
    uint32_t val;
    uint32_t addrs[]={x,y,g,b};
    uint32_t lens[]={3*len*4,3*len*4,256,256};
    for(unsigned j=0;j<4;j++){
        SW_CHECK_OK(nma_spad_read32(dev,addrs[j]-4,&val));
        SW_CHECK(val==0xc0de51adu);
        SW_CHECK_OK(nma_spad_read32(dev,addrs[j]+lens[j],&val));
        SW_CHECK(val==0xc0de51adu);
    }
    SW_CHECK_OK(nma_spad_read32(dev,rt.spad.limit,&val));
    SW_CHECK(val==0x519aca7eu);
    for(unsigned j=0;j<test;j++){
        if(test==2)nma_golden_layernorm_q15(data+j*len,gamma,beta,ref+j*len,len,1);
        else nma_golden_causal_softmax_q15(data+j*len,ref+j*len,len,j);
        for(unsigned i=0;i<len;i++){
            SW_CHECK_OK(nma_spad_read32(dev,y+4*(j*len+i),&val));
            SW_CHECK(val==(uint32_t)ref[j*len+i]);
        }
    }
    puts("[R3_ABORT_GUARD_PREFIX_PASS]");
    SW_CHECK(nma_spad_alloc_bytes(&rt.spad,16,16,&x)==NMA_ERR_STATE);
    SW_CHECK_OK(nma_rt_init(&rt,dev,NMA_POLICY_HW_ONLY));
    SW_CHECK_OK(nma_rt_configure(&rt,NMA_RT_M3,256,64,0x10000,0x60000));
    rt.spad.guards=1;
    rt.spad.limit-=4;
    SW_CHECK_OK(nma_spad_write32(dev,rt.spad.limit,0x519aca7e));
    if(test==2){
        for(unsigned j=0;j<3;j++)nma_golden_layernorm_q15(data+j*len,gamma,beta,ref+j*len,len,1);
        SW_CHECK_OK(nma_ln_rows(&rt,data,gamma,beta,got,3,len,1));
        SW_CHECK(!memcmp(ref,got,3*len*4));
    }else{
        for(unsigned j=0;j<3;j++)nma_golden_causal_softmax_q15(data+j*len,ref+j*len,len,j);
        nma_golden_requant_i8(ref,qr,3*len,9,1);
        SW_CHECK_OK(nma_r3_softmax(&rt,data,got,q,3,len,1));
        SW_CHECK(!memcmp(q,qr,3*len));
    }
    SW_CHECK(phase21_clean(&rt)==0);
    printf("[R3_ACTIVE_ABORT_PASS] test=%u hit=%u generation=%u\n",test,hit,dev->generation);
    return 0;
}
