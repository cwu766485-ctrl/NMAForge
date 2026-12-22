#include "nma_golden.h"
int sw_val_run_r4_weight(nma_dev_t *dev, uint32_t seed, uint32_t mode)
{
    nma_config_t cfg;
    nma_rt_ctx_t rt;
    nma_hw_perf_t perf;
    int8_t a[1024], b[1024];
    uint32_t ap[256], bp[256];
    int32_t c[256], ref[256];
    uint32_t sa,sb,sc,guard_word;
    uint64_t ddr=0,start,previous;
    uint32_t rng=seed;
    SW_CHECK(mode<=2);
    nma_config_default(&cfg);
    cfg.cmdq_size=65;cfg.cplq_size=65;cfg.event_on_complete=1;
    cfg.cmdq_external=1;cfg.cmdq_base=0x8000u;
    SW_CHECK_OK(nma_init(dev,dev->hal,&cfg));
    nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
    SW_CHECK_OK(nma_rt_init(&rt,dev,NMA_POLICY_HW_ONLY));
    SW_CHECK_OK(nma_rt_configure(&rt,NMA_RT_M3,256,64,0x10000,0x60000));
    SW_CHECK_OK(nma_rt_set_gemm_policy(&rt,NMA_GEMM_K256));
    rt.spad.guards=1;rt.check_alloc_bounds=1;
    rt.spad.limit-=4;
    SW_CHECK_OK(nma_spad_write32(dev,rt.spad.limit,0x519aca7eu));
    nma_bench_perf_reset(dev);
    start=dev->hal->get_time(dev->hal->ctx);previous=start;
    uint32_t mark=rt.spad.cursor, generation=dev->generation;
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,16,&sb));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,16,&sa));
    SW_CHECK_OK(nma_spad_alloc_bytes(&rt.spad,1024,16,&sc));
    if(mode==1)SW_CHECK_OK(nma_rt_ddr_alloc(&rt,1024,&ddr));
    for(unsigned i=0;i<1024;i++)b[i]=(int8_t)sw_rand_range(&rng,-16,15);
    for(unsigned n=1;n<=9;n++){
        /* Ninth request replaces weights at identical addresses. */
        if(n==9)for(unsigned i=0;i<1024;i++)b[i]=(int8_t)sw_rand_range(&rng,-16,15);
        SW_CHECK(dev->generation==generation);
        SW_CHECK(nma_spad_alloc_contains(&rt.spad,sb,1024));
        for(unsigned i=0;i<1024;i++)a[i]=(int8_t)sw_rand_range(&rng,-16,15);
        nma_layout_pack_matrix_a(a,16,64,ap);
        if(mode==0||n==1||n==9){
            nma_layout_pack_matrix_b(b,64,16,bp);
            if(mode==1)SW_CHECK_OK(nma_rt_ddr_write(&rt,ddr,bp,1024));
            else SW_CHECK_OK(nma_rt_stage_to_spad(&rt,bp,sb,1024));
        }
        if(mode==1)SW_CHECK_OK(nma_dma_load(dev,ddr,sb,256,rt.timeout_ticks));
        SW_CHECK_OK(nma_rt_stage_to_spad(&rt,ap,sa,1024));
        nma_desc_t d;
        nma_desc_init_compute(&d,NMA_OP_TENSOR_GEMM,0,sa,sb,0,sc,16,16,16,0,0,0,0,0,0,0,0,0,0,0,0);
        SW_CHECK_OK(nma_rt_submit_wait(&rt,&d,1));
        SW_CHECK_OK(nma_rt_read_from_spad(&rt,sc,c,1024));
        nma_golden_gemm_i8(a,b,NULL,ref,16,16,64,0,0,0,NULL);
        SW_CHECK(memcmp(c,ref,sizeof(c))==0);
        uint64_t end=dev->hal->get_time(dev->hal->ctx);
        nma_bench_perf_read(dev,&perf);
        printf("[R4_WEIGHT] mode=%u request=%u version=%u cycles=%llu cumulative=%llu dma_in=%u dma_out=%u highwater=%u ddr_high=%u\n",
            mode,n,n==9?2u:1u,(unsigned long long)(end-previous),(unsigned long long)(end-start),
            perf.dma_read_bytes,perf.dma_write_bytes,rt.spad.highwater,rt.ddr_cursor);
        previous=end;
    }
    nma_spad_alloc_release(&rt.spad,mark);
    SW_CHECK(rt.spad.cursor==mark&&!rt.spad.fault);
    SW_CHECK_OK(nma_spad_read32(dev,rt.spad.limit,&guard_word));
    SW_CHECK(guard_word==0x519aca7eu);
    printf("[R4_DIRECT_PASS] weight mode=%u version_change=1 requests=9\n",mode);
    return 0;
}
