extern nma_status_t nma_r3_list_begin(nma_rt_ctx_t *);
extern nma_status_t nma_r3_list_end(nma_rt_ctx_t *);
int sw_val_run_r3_list_recover(nma_dev_t *dev,uint32_t seed)
{
    nma_rt_ctx_t rt,stale;
    int32_t data[256],p[256],ref[256];
    int8_t q[256],qr[256];
    uint32_t addr;
    unsigned old;
    SW_CHECK(phase21_init(dev,&rt,NMA_RT_M3,NMA_GEMM_K256,65,1)==0);
    nma_dpi_sv_set_test_ctrl(0,1,1);
    SW_CHECK_OK(nma_r3_list_begin(&rt));
    SW_CHECK(rt.spad.count==1);
    stale=rt;old=dev->generation;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,16,&addr));
    for(unsigned j=0;j<256;j++)data[j]=sw_rand_range(&seed,-32768,32767);
    nma_dpi_sv_cfg_axi_slave(2,2,4,2,1,0,0x4000,-1,-1,2,0);
    SW_CHECK(nma_rt_stage_to_spad(&rt,data,addr,1024)==NMA_ERR_DMA_ERROR);
    SW_CHECK(rt.spad.fault&&dev->recovery_required);
    nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
    SW_CHECK_OK(nma_recover(dev,50000));
    SW_CHECK(dev->generation!=old);
    SW_CHECK(nma_r3_list_begin(&stale)==NMA_ERR_STATE);
    SW_CHECK_OK(nma_rt_init(&rt,dev,NMA_POLICY_HW_ONLY));
    SW_CHECK_OK(nma_rt_configure(&rt,NMA_RT_M3,256,64,0x10000,0x60000));
    rt.spad.guards=1;rt.spad.limit-=4;
    SW_CHECK_OK(nma_spad_write32(dev,rt.spad.limit,0x519aca7e));
    nma_dpi_sv_set_test_ctrl(0,0,1);
    SW_CHECK_OK(nma_r3_list_begin(&rt));
    for(unsigned h=0;h<2;h++){
        for(unsigned j=0;j<256;j++)data[j]=sw_rand_range(&seed,-32768,32767);
        for(unsigned j=0;j<16;j++)nma_golden_causal_softmax_q15(data+16*j,ref+16*j,16,j);
        nma_golden_requant_i8(ref,qr,256,9,1);
        SW_CHECK_OK(nma_r3_softmax(&rt,data,p,q,16,16,1));
        SW_CHECK(!memcmp(q,qr,256));
    }
    SW_CHECK_OK(nma_r3_list_end(&rt));
    SW_CHECK(phase21_clean(&rt)==0);
    printf("[R3_LIST_RECOVER_PASS] old=%u new=%u\n",old,dev->generation);
    return 0;
}
