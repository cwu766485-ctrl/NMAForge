extern nma_status_t nma_r4_weight_begin(nma_rt_ctx_t *,unsigned,uint32_t);
extern nma_status_t nma_r4_weight_register(const int8_t *,uint32_t,uint32_t);
extern nma_status_t nma_r4_weight_end(nma_rt_ctx_t *);
static int r4_register_layer(const int8_t *q,const int8_t *k,const int8_t *v,const int8_t *o,
                            const int8_t *up,const int8_t *down,uint32_t dm,uint32_t dff)
{
    SW_CHECK_OK(nma_r4_weight_register(q,dm,dm));SW_CHECK_OK(nma_r4_weight_register(k,dm,dm));
    SW_CHECK_OK(nma_r4_weight_register(v,dm,dm));SW_CHECK_OK(nma_r4_weight_register(o,dm,dm));
    SW_CHECK_OK(nma_r4_weight_register(up,dff,dm));SW_CHECK_OK(nma_r4_weight_register(down,dm,dff));
    return 0;
}
int sw_val_run_r4_weight_model(nma_dev_t *dev,uint32_t seed,uint32_t test)
{
    unsigned mode=test%3u,model=test/3u;
    nma_rt_ctx_t rt;
    nma_config_t cfg;
    nma_model_report_t report;
    nma_hw_perf_t perf;
    nma_gpt2_cfg_t gc=nma_gpt2_default_cfg();
    nma_vit_cfg_t vc=nma_vit_default_cfg();
    nma_gpt2_weights_t gw;
    nma_vit_weights_t vw;
    int32_t hw[4096],ref[4096],hl[4][1024],rl[4][1024];
    uint32_t rng=seed,initial,valid,ddr,guard;
    uint64_t start,last;
    SW_CHECK(model<2);
    nma_config_default(&cfg);cfg.cmdq_size=65;cfg.cplq_size=65;cfg.event_on_complete=1;
    cfg.cmdq_external=1;cfg.cmdq_base=0x8000u;
    SW_CHECK_OK(nma_init(dev,dev->hal,&cfg));
    nma_dpi_sv_cfg_axi_slave(0,0,1,0,0,0,-1,-1,-1,0,0);
    nma_dpi_sv_set_test_ctrl(0,0,1);
    SW_CHECK_OK(nma_rt_init(&rt,dev,NMA_POLICY_HW_ONLY));
    SW_CHECK_OK(nma_rt_configure(&rt,NMA_RT_M3,256,64,0x10000,0x60000));
    SW_CHECK_OK(nma_rt_set_gemm_policy(&rt,NMA_GEMM_K256));
    rt.spad.guards=1;rt.spad.limit-=4;
    SW_CHECK_OK(nma_spad_write32(dev,rt.spad.limit,0x519aca7eu));
    initial=rt.spad.cursor;
    nma_bench_perf_reset(dev);
    start=dev->hal->get_time(dev->hal->ctx);last=start;
    if(model==0){
        SW_CHECK(nma_gpt2_weights_init(&gw,&gc,seed)==0);
        uint32_t dm=gc.d_model,dff=gc.d_ff;
        SW_CHECK_OK(nma_r4_weight_begin(&rt,mode,gc.n_layers*(4u*dm*dm+2u*dm*dff)+dm*gc.vocab_size));
        for(unsigned l=0;l<gc.n_layers;l++)
            SW_CHECK(r4_register_layer(gw.layers.wq+l*dm*dm,gw.layers.wk+l*dm*dm,gw.layers.wv+l*dm*dm,gw.layers.wo+l*dm*dm,
                gw.layers.w_up+l*dm*dff,gw.layers.w_down+l*dm*dff,dm,dff)==0);
        SW_CHECK_OK(nma_r4_weight_register(gw.lm_head,gc.vocab_size,dm));
    }else{
        SW_CHECK(nma_vit_weights_init(&vw,&vc,seed)==0);
        uint32_t dm=vc.d_model,dff=vc.d_ff,pd=vc.patch_size*vc.patch_size*vc.in_channels;
        SW_CHECK_OK(nma_r4_weight_begin(&rt,mode,vc.n_layers*(4u*dm*dm+2u*dm*dff)+dm*(pd+vc.num_classes)));
        SW_CHECK_OK(nma_r4_weight_register(vw.patch_proj,dm,pd));
        for(unsigned l=0;l<vc.n_layers;l++)
            SW_CHECK(r4_register_layer(vw.wq+l*dm*dm,vw.wk+l*dm*dm,vw.wv+l*dm*dm,vw.wo+l*dm*dm,
                vw.w_up+l*dm*dff,vw.w_down+l*dm*dff,dm,dff)==0);
        SW_CHECK_OK(nma_r4_weight_register(vw.cls_head,vc.num_classes,dm));
    }
    valid=rt.spad.cursor;ddr=rt.ddr_cursor;
    for(unsigned n=1;n<=8;n++){
        if(model==0){
            uint32_t tokens[16];for(unsigned i=0;i<16;i++)tokens[i]=sw_prng(&rng)%gc.vocab_size;
            nma_model_tiny_gpt2_cpu_ref_layers(&gw,tokens,ref,&rl[0][0]);
            SW_CHECK_OK(nma_model_tiny_gpt2_forward_layers(&rt,&gw,tokens,hw,&report,&hl[0][0]));
            SW_CHECK(memcmp(hw,ref,4096*sizeof(int32_t))==0);
        }else{
            int8_t img[1024];for(unsigned i=0;i<sizeof(img);i++)img[i]=(int8_t)sw_rand_range(&rng,-16,15);
            nma_model_tiny_vit_cpu_ref_layers(&vw,img,ref,&rl[0][0]);
            SW_CHECK_OK(nma_model_tiny_vit_forward_layers(&rt,&vw,img,hw,&report,&hl[0][0]));
            SW_CHECK(memcmp(hw,ref,16*sizeof(int32_t))==0);
        }
        SW_CHECK(memcmp(hl,rl,sizeof(hl))==0);
        SW_CHECK(report.cpu_macs==0&&!rt.stats.cpu_fallback_ops);
        SW_CHECK(rt.spad.cursor==valid&&rt.ddr_cursor==ddr&&!rt.spad.fault);
        uint64_t end=dev->hal->get_time(dev->hal->ctx);
        printf("[R4_WEIGHT_MODEL] model=%u mode=%u request=%u cycles=%llu cumulative=%llu highwater=%u ddr_high=%u elements=%u\n",
            model,mode,n,(unsigned long long)(end-last),(unsigned long long)(end-start),rt.spad.highwater,
            rt.stats.ddr_highwater,model?16u:4096u);
        last=end;
    }
    SW_CHECK_OK(nma_r4_weight_end(&rt));
    if(model==0)nma_gpt2_weights_free(&gw);else nma_vit_weights_free(&vw);
    SW_CHECK(rt.spad.cursor==initial&&!rt.spad.fault&&rt.ddr_cursor==0);
    SW_CHECK_OK(nma_spad_read32(dev,rt.spad.limit,&guard));SW_CHECK(guard==0x519aca7eu);
    uint64_t end=dev->hal->get_time(dev->hal->ctx);
    nma_bench_perf_read(dev,&perf);
    printf("[R4_WEIGHT_MODEL_END] model=%u mode=%u total=%llu cleanup=%llu dma_in=%u dma_out=%u host_ddr_in=%llu host_ddr_out=%llu\n",
        model,mode,(unsigned long long)(end-start),(unsigned long long)(end-last),perf.dma_read_bytes,perf.dma_write_bytes,
        (unsigned long long)rt.stats.ddr_host_bytes_in,(unsigned long long)rt.stats.ddr_host_bytes_out);
    printf("[R4_DIRECT_PASS] weight_model model=%u mode=%u requests=8\n",model,mode);
    return 0;
}
