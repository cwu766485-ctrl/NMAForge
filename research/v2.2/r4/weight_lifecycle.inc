int sw_val_run_r4_weight_life(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;
    int8_t a[1024],b[1024];
    uint32_t ap[256],bp[256],sa,sb,sc,old,unused;
    int32_t out[256],ref[256];
    SW_CHECK(test<=1);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,65,1)==0);
    nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    old=dev->generation;
    uint32_t mark=rt.spad.cursor;
    uint32_t impossible=rt.spad.limit-rt.spad.base;
    SW_CHECK(nma_spad_alloc_preflight(&rt.spad,&impossible,1,16)==NMA_ERR_RANGE);
    SW_CHECK(rt.spad.cursor==mark);
    for(unsigned i=0;i<1024;i++){
        a[i]=(int8_t)sw_rand_range(&seed,-16,15);
        b[i]=(int8_t)sw_rand_range(&seed,-16,15);
    }
    nma_layout_pack_matrix_a(a,16,64,ap);
    nma_layout_pack_matrix_b(b,64,16,bp);
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(bp),16,&sb));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(ap),16,&sa));
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,bp,sb,sizeof(bp)));
    if(test){
        nma_dpi_sv_set_test_ctrl(0,1,0);
        nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,0x4000,-1,-1,2,0);
        SW_CHECK(nma_rt_stage_to_spad(&rt,ap,sa,sizeof(ap))==NMA_ERR_DMA_ERROR);
        SW_CHECK(rt.spad.fault && dev->recovery_required);
        nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
        SW_CHECK_OK(nma_recover(dev,50000));
    }else SW_CHECK_OK(nma_reset(dev,1));
    SW_CHECK(dev->generation!=old);
    SW_CHECK(nma_spad_alloc_bytes(&rt.spad,16,16,&unused)==NMA_ERR_STATE);
    SW_CHECK(nma_rt_stage_to_spad(&rt,bp,sb,sizeof(bp))==NMA_ERR_STATE);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,65,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    mark=rt.spad.cursor;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(bp),16,&sb));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(ap),16,&sa));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(out),16,&sc));
    for(unsigned i=0;i<1024;i++)b[i]=(int8_t)sw_rand_range(&seed,-16,15);
    nma_layout_pack_matrix_b(b,64,16,bp);
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,bp,sb,sizeof(bp)));
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,ap,sa,sizeof(ap)));
    nma_desc_t d;
    nma_desc_init_compute(&d,NMA_OP_TENSOR_GEMM,0,sa,sb,0,sc,16,16,16,0,0,0,0,0,0,0,0,0,0,0,0);
    SW_CHECK_OK(nma_rt_submit_wait(&rt,&d,1));
    SW_CHECK_OK(nma_rt_read_from_spad(&rt,sc,out,sizeof(out)));
    nma_golden_gemm_i8(a,b,NULL,ref,16,16,64,0,0,0,NULL);
    SW_CHECK(memcmp(out,ref,sizeof(out))==0);
    nma_spad_alloc_release(&rt.spad,mark);
    SW_CHECK(phase21_clean(&rt)==0);
    printf("[R4_DIRECT_PASS] weight_lifecycle fault=%u generation_old=%u new=%u\n",test,old,dev->generation);
    return 0;
}
