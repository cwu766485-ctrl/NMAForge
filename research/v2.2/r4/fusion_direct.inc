int sw_val_run_r4_fusion(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;
    nma_desc_t d;
    nma_completion_t cpl;
    uint16_t tid;
    uint32_t xaddr,yaddr,mark,val,event;
    int32_t x[256],g[256];
    int8_t out[256],ref[256];
    SW_CHECK(test<=8);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,5,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    nma_dpi_sv_cfg_axi_slave(2,3,3,2,1,1,-1,-1,-1,0,0);
    mark=rt.spad.cursor;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,16,&xaddr));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,256,16,&yaddr));
    SW_CHECK_OK(nma_spad_write32(dev,yaddr,0xd0c0b0a0u));
    int supported=(dev->caps.cap2&NMA_CAP2_EXPERIMENT_GELU_RQ)!=0;
    if(test||!supported){
        uint32_t src=xaddr,dst=yaddr;uint16_t len=256;uint8_t flags=0x90;
        for(unsigned i=0;i<256;i++)x[i]=(int32_t)i*13-1000;
        SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,xaddr,sizeof(x)));
        if(test==1)len=255;
        if(test==2)flags=0x10;
        if(test==3)dst=xaddr;
        if(test==4)src=0xfffffffcu;
        if(test==5)len=0;
        nma_desc_init_compute(&d,NMA_OP_EXPERIMENT_GELU_RQ,0,src,0,0,dst,1,1,len,flags,2,0,0,
            0,0,0,0,0,0,0x8000,0);
        if(test==6)d.word[8]=1;
        if(test==7)d.word[13]=1;
        nma_dpi_sv_set_test_ctrl(0,0,0);
        if(test==8&&supported)SW_CHECK_OK(nma_reg_write(dev,NMA_REG_WATCHDOG,30));
        SW_CHECK_OK(nma_submit_raw(dev,&d,&tid));
        SW_CHECK(nma_wait(dev,tid,&cpl,50000)==NMA_ERR_HW_ERROR);
        SW_CHECK(cpl.status==NMA_CPL_STATUS_ERROR);
        SW_CHECK(cpl.error_code==(test==8&&supported?NMA_HW_ERR_WATCHDOG:NMA_HW_ERR_DESC));
        SW_CHECK_OK(nma_reg_read(dev,NMA_REG_EVENT_STATUS,&event));
        SW_CHECK(!(event&0x8000u));
        if(test!=8||!supported){SW_CHECK_OK(nma_spad_read32(dev,yaddr,&val));SW_CHECK(val==0xd0c0b0a0u);}
        printf("[R4_FUSION_FAULT] test=%u cap=%d error=%u event=%u\n",test,supported,cpl.error_code,event);
        SW_CHECK_OK(nma_recover(dev,50000));
        SW_CHECK_OK(nma_reg_write(dev,NMA_REG_WATCHDOG,0));
        SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,5,1)==0);
        mark=rt.spad.cursor;
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,16,&xaddr));
        SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,256,16,&yaddr));
        nma_dpi_sv_set_test_ctrl(0,0,1);
    }
    for(unsigned j=0;j<13;j++){
        for(unsigned i=0;i<256;i++)x[i]=sw_rand_range(&seed,-64000,64000);
        nma_golden_gelu_q8_8(x,g,256);
        nma_golden_requant_i8(g,ref,256,2,1);
        SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,xaddr,sizeof(x)));
        if(supported){
            nma_desc_init_compute(&d,NMA_OP_EXPERIMENT_GELU_RQ,0,xaddr,0,0,yaddr,1,1,256,0x90,2,0,0,
                0,0,0,0,0,0,0,0);
            SW_CHECK_OK(nma_rt_submit_wait(&rt,&d,1));
        }else{
            nma_desc_init_compute(&d,NMA_OP_GELU_Q8_8,0,xaddr,0,0,xaddr,1,1,256,0,0,0,0,
                0,0,0,0,0,0,0,0);
            SW_CHECK_OK(nma_rt_submit_wait(&rt,&d,1));
            nma_desc_init_compute(&d,NMA_OP_REQUANT_I8,0,xaddr,0,0,yaddr,1,1,256,0x90,2,0,0,
                0,0,0,0,0,0,0,0);
            SW_CHECK_OK(nma_rt_submit_wait(&rt,&d,1));
        }
        SW_CHECK_OK(nma_rt_read_from_spad(&rt,yaddr,out,sizeof(out)));
        SW_CHECK(!memcmp(out,ref,sizeof(out)));
    }
    nma_spad_alloc_release(&rt.spad,mark);
    SW_CHECK(phase21_clean(&rt)==0);
    printf("[R4_DIRECT_PASS] fusion test=%u cap=%d wrap=13\n",test,supported);
    return 0;
}
