int sw_val_run_r4_chain_fault(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;
    nma_desc_t ds[2];
    uint32_t sa,sy,sq,mark,event,val,old,status;
    int32_t x[1024],gelu[1024];
    int8_t q[1024],ref[1024];
    uint16_t ids[2];
    nma_error_info_t info;
    SW_CHECK(test<=1);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,5,1)==0);
    nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
    nma_dpi_sv_set_test_ctrl(0,0,0);
    mark=rt.spad.cursor;old=dev->generation;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(x),16,&sa));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(x),16,&sy));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(q),16,&sq));
    for(unsigned i=0;i<1024;i++)x[i]=sw_rand_range(&seed,-64000,64000);
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,sa,sizeof(x)));
    SW_CHECK_OK(nma_spad_write32(dev,sq,0xdeadbeefu));
    if(test==0){
        /* Illegal producer must not signal success to a dependent RQ. */
        nma_desc_init_compute(ds,NMA_OP_GELU_Q8_8,0,sa,0,0,sy,1,1,256,NMA_DESC_F_PACK_I8,0,0,0,
            0,0,0,0,0,0,0x8000,0);
        nma_desc_init_compute(ds+1,NMA_OP_REQUANT_I8,0,sy,0,0,sq,1,1,256,0x90,2,0,0,
            0,0,0,0,0,0x8000,0,0x8000);
        SW_CHECK_OK(nma_submit_batch(dev,ds,2,ids));
        nma_dpi_sv_wait_cycles(300);
        SW_CHECK_OK(nma_get_error(dev,&info));
        SW_CHECK(info.error_code==NMA_HW_ERR_DESC);
        SW_CHECK_OK(nma_reg_read(dev,NMA_REG_EVENT_STATUS,&event));
        SW_CHECK(!(event&0x8000u));
        SW_CHECK_OK(nma_spad_read32(dev,sq,&val));
        SW_CHECK(val==0xdeadbeefu);
        printf("[R4_CHAIN_FAULT] producer_error=%u blocked_consumer=1 event=%u\n",info.error_code,event);
    }else{
        SW_CHECK(dev->caps.cap2&NMA_CAP2_EXPERIMENT_GELU_RQ);
        nma_desc_init_compute(ds,NMA_OP_EXPERIMENT_GELU_RQ,0,sa,0,0,sq,1,1,1024,0x90,2,0,0,
            0,0,0,0,0,0,0x8000,0);
        SW_CHECK_OK(nma_submit(dev,ds,ids));
        nma_dpi_sv_wait_cycles(100);
        SW_CHECK_OK(nma_reg_read(dev,NMA_REG_STATUS,&status));
        SW_CHECK(status&NMA_STATUS_BUSY);
        printf("[R4_CHAIN_ABORT] busy=%u task=%u\n",status,ids[0]);
    }
    SW_CHECK_OK(nma_recover(dev,50000));
    SW_CHECK(dev->generation!=old);
    SW_CHECK_OK(nma_reg_read(dev,NMA_REG_EVENT_STATUS,&event));
    SW_CHECK(!(event&0x8000u));
    SW_CHECK(nma_spad_alloc_bytes(&rt.spad,16,16,&val)==NMA_ERR_STATE);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,5,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    mark=rt.spad.cursor;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(x),16,&sa));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(q),16,&sq));
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,sa,sizeof(x)));
    nma_desc_init_compute(ds,NMA_OP_EXPERIMENT_GELU_RQ,0,sa,0,0,sq,1,1,1024,0x90,2,0,0,
        0,0,0,0,0,0,0,0);
    SW_CHECK_OK(nma_rt_submit_wait(&rt,ds,1));
    SW_CHECK_OK(nma_rt_read_from_spad(&rt,sq,q,sizeof(q)));
    nma_golden_gelu_q8_8(x,gelu,1024);nma_golden_requant_i8(gelu,ref,1024,2,1);
    SW_CHECK(!memcmp(q,ref,sizeof(q)));
    nma_spad_alloc_release(&rt.spad,mark);
    SW_CHECK(phase21_clean(&rt)==0);
    printf("[R4_DIRECT_PASS] chain_fault test=%u old=%u new=%u\n",test,old,dev->generation);
    return 0;
}
