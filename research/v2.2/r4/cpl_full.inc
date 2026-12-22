int sw_val_run_r4_cpl_full(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_config_t cfg;
    nma_rt_ctx_t rt;
    nma_desc_t d;
    nma_completion_t cpl;
    uint16_t tid;
    uint32_t sa,sq,qs,old,mark;
    int32_t x[256],g[256];int8_t q[256],ref[256];
    (void)test;
    nma_config_default(&cfg);cfg.cmdq_size=5;cfg.cplq_size=2;cfg.event_on_complete=1;
    SW_CHECK_OK(nma_init(dev,dev->hal,&cfg));
    SW_CHECK_OK(nma_rt_init(&rt,dev,NMA_POLICY_HW_ONLY));
    SW_CHECK_OK(nma_rt_configure(&rt,NMA_RT_M3,256,4,0x10000,0x60000));
    SW_CHECK(dev->caps.cap2&NMA_CAP2_EXPERIMENT_GELU_RQ);
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(x),16,&sa));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(q),16,&sq));
    for(unsigned i=0;i<256;i++)x[i]=sw_rand_range(&seed,-4096,4096);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,sa,sizeof(x)));
    nma_desc_init_compute(&d,NMA_OP_EXPERIMENT_GELU_RQ,0,sa,0,0,sq,1,1,256,0x90,2,0,0,
        0,0,0,0,0,0,0,0);
    SW_CHECK_OK(nma_submit(dev,&d,&tid));SW_CHECK_OK(nma_wait(dev,tid,&cpl,50000));
    /* One available entry, deliberately do not consume. */
    SW_CHECK_OK(nma_submit(dev,&d,&tid));
    nma_dpi_sv_wait_cycles(600);
    SW_CHECK_OK(nma_reg_read(dev,NMA_REG_QUEUE_STATUS,&qs));
    SW_CHECK(qs&NMA_QUEUE_STATUS_CPL_FULL);
    nma_dpi_sv_set_test_ctrl(0,0,0);
    SW_CHECK_OK(nma_submit(dev,&d,&tid));
    nma_dpi_sv_wait_cycles(600);
    SW_CHECK_OK(nma_reg_read(dev,NMA_REG_QUEUE_STATUS,&qs));
    SW_CHECK(qs&NMA_QUEUE_STATUS_CPL_FULL);
    nma_error_info_t info;SW_CHECK_OK(nma_get_error(dev,&info));
    printf("[R4_CPL_FULL] actual=1 error=%u queue_status=%u\n",info.error_code,qs);
    old=dev->generation;
    SW_CHECK_OK(nma_recover(dev,50000));SW_CHECK(dev->generation!=old);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,5,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    mark=rt.spad.cursor;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(x),16,&sa));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,sizeof(q),16,&sq));
    SW_CHECK_OK(nma_rt_stage_to_spad(&rt,x,sa,sizeof(x)));
    nma_desc_init_compute(&d,NMA_OP_EXPERIMENT_GELU_RQ,0,sa,0,0,sq,1,1,256,0x90,2,0,0,
        0,0,0,0,0,0,0,0);
    SW_CHECK_OK(nma_rt_submit_wait(&rt,&d,1));
    SW_CHECK_OK(nma_rt_read_from_spad(&rt,sq,q,sizeof(q)));
    nma_golden_gelu_q8_8(x,g,256);nma_golden_requant_i8(g,ref,256,2,1);
    SW_CHECK(!memcmp(q,ref,sizeof(q)));
    nma_spad_alloc_release(&rt.spad,mark);
    SW_CHECK(phase21_clean(&rt)==0);
    printf("[R4_DIRECT_PASS] cpl_full recovered=1\n");
    return 0;
}
