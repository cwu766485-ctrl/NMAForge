int sw_val_run_r4_ln(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    nma_rt_ctx_t rt;
    int32_t x[17*64],y[17*64],ref[17*64],g[64],b[64];
    int8_t q[17*64],qr[17*64];
    SW_CHECK(test<=3);
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,test==3?5u:65u,1)==0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    nma_dpi_sv_cfg_axi_slave(2,3,3,2,1,1,-1,-1,-1,0,0);
    for(unsigned j=0;j<17*64;j++)x[j]=sw_rand_range(&seed,-127,127);
    for(unsigned j=0;j<64;j++){g[j]=23000+(int32_t)j;b[j]=(int32_t)j-17;}
    if(test==1||test==2){
        uint32_t old=dev->generation;
        const nma_hal_t *orig=dev->hal;
        nma_hal_t proxy=*orig;
        r2_context=&rt;r2_mode=test;r2_loads=r2_hit=0;
        phase21_saved_write=proxy.write32;proxy.write32=r2_fault;dev->hal=&proxy;
        nma_dpi_sv_set_test_ctrl(0,test==1,0);
        nma_status_t st=nma_ln_rows_requant_i8(&rt,x,g,b,y,q,16,64,1);
        dev->hal=orig;
        printf("[R4_LN_FAULT] test=%u hit=%u status=%d fault=%u count=%u\n",test,r2_hit,st,rt.spad.fault,rt.spad.count);
        SW_CHECK(r2_hit==1&&st==(test==1?NMA_ERR_DMA_ERROR:NMA_ERR_TIMEOUT)&&rt.spad.fault);
        nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
        SW_CHECK_OK(nma_recover(dev,50000));SW_CHECK(dev->generation!=old);
        SW_CHECK(nma_ln_rows_requant_i8(&rt,x,g,b,y,q,16,64,1)==NMA_ERR_STATE);
        SW_CHECK_OK(nma_reset(dev,1));
        SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,65,1)==0);
        nma_dpi_sv_set_test_ctrl(0,0,1);
    }
    const unsigned shapes[]={1,2,15,16,17,16};
    for(unsigned z=0;z<6;z++){
        unsigned n=shapes[z];
        g[2]+=441;b[4]-=71;
        const int32_t *beta=z==3?NULL:b;
        for(unsigned j=0;j<n;j++)nma_golden_layernorm_q15(x+j*64,g,beta,ref+j*64,64,1);
        nma_golden_requant_i8(ref,qr,n*64u,1,1);
        SW_CHECK_OK(nma_ln_rows_requant_i8(&rt,x,g,beta,y,q,n,64,1));
        SW_CHECK(!memcmp(q,qr,n*64u));
        SW_CHECK(phase21_clean(&rt)==0);
        printf("[R4_LN_DIRECT] rows=%u beta=%u version=%u\n",n,beta!=NULL,z);
    }
    printf("[R4_DIRECT_PASS] ln test=%u\n",test);
    return 0;
}
