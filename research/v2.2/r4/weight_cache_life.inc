static int r4_cache_check(nma_rt_ctx_t *rt,int8_t *a,int8_t *b)
{
    int32_t hw[256],ref[256];
    nma_golden_gemm_i8(a,b,NULL,ref,16,16,64,0,0,0,NULL);
    SW_CHECK_OK(nma_op_int8_gemm(rt,a,b,NULL,hw,16,16,64,0,0,0));
    SW_CHECK(memcmp(hw,ref,sizeof(hw))==0);
    return 0;
}
int sw_val_run_r4_cache_life(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;int8_t a[1024],b[1024],other[1024];uint32_t mark,old;
    SW_CHECK(test<=1);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,65,1)==0);
    nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    for(unsigned i=0;i<1024;i++){
        a[i]=(int8_t)sw_rand_range(&seed,-16,15);b[i]=(int8_t)sw_rand_range(&seed,-16,15);
        other[i]=(int8_t)sw_rand_range(&seed,-16,15);
    }
    mark=rt.spad.cursor;
    SW_CHECK(nma_r4_weight_begin(&rt,2,rt.spad.limit-rt.spad.base)==NMA_ERR_RANGE);
    SW_CHECK(rt.spad.cursor==mark);
    SW_CHECK(r4_cache_check(&rt,a,b)==0);
    SW_CHECK_OK(nma_r4_weight_begin(&rt,2,1024));
    SW_CHECK_OK(nma_r4_weight_register(b,16,64));
    SW_CHECK(r4_cache_check(&rt,a,b)==0);
    a[0]^=7;SW_CHECK(r4_cache_check(&rt,a,b)==0);
    b[0]^=15;SW_CHECK(r4_cache_check(&rt,a,b)==0);
    SW_CHECK_OK(nma_r4_weight_end(&rt));SW_CHECK(rt.spad.cursor==mark);
    /* Another model's weight object may lease exactly the same arena address. */
    SW_CHECK_OK(nma_r4_weight_begin(&rt,2,1024));
    SW_CHECK_OK(nma_r4_weight_register(other,16,64));
    SW_CHECK(r4_cache_check(&rt,a,other)==0);
    SW_CHECK_OK(nma_r4_weight_end(&rt));SW_CHECK(phase21_clean(&rt)==0);
    old=dev->generation;
    SW_CHECK_OK(nma_r4_weight_begin(&rt,test?1u:2u,1024));
    SW_CHECK_OK(nma_r4_weight_register(b,16,64));
    if(test){
        int32_t hw[256];
        nma_dpi_sv_set_test_ctrl(0,1,0);
        nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,0x4000,-1,-1,2,0);
        SW_CHECK(nma_op_int8_gemm(&rt,a,b,NULL,hw,16,16,64,0,0,0)==NMA_ERR_DMA_ERROR);
        SW_CHECK(rt.spad.fault&&dev->recovery_required);
        nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
        SW_CHECK(nma_r4_weight_end(&rt)==NMA_ERR_STATE);
        SW_CHECK_OK(nma_recover(dev,50000));
    }else{
        SW_CHECK(r4_cache_check(&rt,a,b)==0);
        SW_CHECK_OK(nma_reset(dev,1));
        SW_CHECK(nma_r4_weight_end(&rt)==NMA_ERR_STATE);
    }
    SW_CHECK(dev->generation!=old);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,65,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    SW_CHECK_OK(nma_r4_weight_begin(&rt,2,1024));
    SW_CHECK_OK(nma_r4_weight_register(other,16,64));
    SW_CHECK(r4_cache_check(&rt,a,other)==0);
    SW_CHECK_OK(nma_r4_weight_end(&rt));
    SW_CHECK(phase21_clean(&rt)==0);
    printf("[R4_DIRECT_PASS] cache_life test=%u switch=1 capacity_fallback=1 version=1 old=%u new=%u\n",test,old,dev->generation);
    return 0;
}
