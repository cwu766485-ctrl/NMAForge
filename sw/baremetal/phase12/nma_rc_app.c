/* Independent A53 stage executables. Stage 8 runs the polling and model suite. */
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include "nma_driver.h"
#include "nma_regs.h"
#include "nma_runtime.h"
#include "nma_models.h"
#include "nma_benchmark.h"
#include "nma_hal_xilinx.h"
#include "model_image.h"
#include "model_fixture.h"
#include "nma_fpga_config.h"
#ifndef RC_STAGE
#error RC_STAGE must be selected by the application build
#endif
#if defined(__aarch64__) && !defined(NMA_XILINX_HOST_STUB)
#include "xil_cache.h"
#include "xil_exception.h"
#include "xparameters.h"
#include "xscugic.h"
#endif
volatile uint32_t nma_rc_result __attribute__((aligned(64))) = 0xffffffffu;
volatile uint32_t nma_rc_runtime __attribute__((aligned(64))) = 3u;
volatile uint32_t nma_rc_nonce __attribute__((aligned(64)));
/* Linker owns these disjoint aligned ranges. No arbitrary physical DDR writes. */
static uint32_t ddr_test[16384] __attribute__((aligned(64)));
static uint8_t dma_workspace[0x60000] __attribute__((aligned(64)));
static nma_dev_t dev;
static nma_hal_t hal;
static nma_xilinx_ctx_t xil;
static nma_rt_ctx_t rt;
static uint64_t timeout;
static volatile uint32_t irq_seen;
#define CHECK(x) do { if (!(x)) { printf("RC_CHECK_FAIL line=%u\n", (unsigned)__LINE__); return 1; } } while (0)
#define OK(x) CHECK((x)==NMA_OK)
static int map_dma(void *ctx,uint64_t addr,uint64_t n,uint64_t *canonical)
{
    uint64_t base=(uintptr_t)dma_workspace; (void)ctx;
    if (!n || addr<base || addr-base>sizeof(dma_workspace) || n>sizeof(dma_workspace)-(addr-base) || addr>UINT32_MAX || n-1>UINT32_MAX-addr) return -1;
    *canonical=addr; return 0;
}
static int probe(void)
{
    nma_config_t cfg; nma_caps_t caps;
    nma_hal_xilinx_init(&xil,&hal,NMA_FPGA_MMIO_BASE); hal.ddr_map=map_dma;
    /* Read identity before initializing the queues. */
    memset(&dev,0,sizeof(dev)); dev.hal=&hal;
    OK(nma_probe(&dev,&caps));
    CHECK(caps.version==NMA_FPGA_HW_VERSION && caps.spad_bytes==NMA_FPGA_SPAD_BYTES_EXPECTED && caps.has_cnm==NMA_FPGA_CNM && caps.has_addr64 && caps.has_qdma);
    nma_config_default(&cfg); cfg.cmdq_size=65; cfg.cplq_size=65; cfg.event_on_complete=1; cfg.irq_enable=0;
    OK(nma_init(&dev,&hal,&cfg));
    timeout=nma_hal_xilinx_timer_hz()*5u; if(timeout>UINT32_MAX) timeout=UINT32_MAX; CHECK(timeout>0);
    printf("RC_PROBE version=%08x spad=%u cnm=%u timer_hz=%llu pl_config_hz=%llu\n",caps.version,caps.spad_bytes,caps.has_cnm,(unsigned long long)nma_hal_xilinx_timer_hz(),(unsigned long long)NMA_FPGA_PL_FREQ_HZ);
    return 0;
}
static int ddr(void)
{
    uintptr_t base=(uintptr_t)ddr_test;
    CHECK(base>=0x100000u && base<=UINT32_MAX-sizeof(ddr_test));
    nma_hal_xilinx_init(&xil,&hal,NMA_FPGA_MMIO_BASE);
    for (unsigned i=0;i<16384;i++) ddr_test[i]=0xa5a50000u^i;
    hal.cache_flush(hal.ctx,base,sizeof(ddr_test)); hal.cache_invalidate(hal.ctx,base,sizeof(ddr_test));
    for (unsigned i=0;i<16384;i++) CHECK(ddr_test[i]==(0xa5a50000u^i));
    printf("RC_DDR base=%llx bytes=%u\n",(unsigned long long)base,(unsigned)sizeof(ddr_test));return 0;
}
static int compute(void)
{
    nma_desc_t d; nma_completion_t c; uint16_t id; uint32_t out;
    OK(nma_spad_write32(&dev,0x4000,0x04030201)); OK(nma_spad_write32(&dev,0x4040,0x08070605));
    nma_desc_init_compute(&d,NMA_OP_VDOT_INT8,0,0x4000,0x4040,0,0x4080,1,1,1,0,0,0,0,0,0,0,0,0,0,0,0);
    OK(nma_submit(&dev,&d,&id)); OK(nma_wait(&dev,id,&c,(uint32_t)timeout));
    OK(nma_spad_read32(&dev,0x4080,&out));CHECK(c.task_id==id && out==70 && c.result==70);return 0;
}
static int dma(void)
{
    uint32_t *words=(uint32_t *)dma_workspace; uint64_t base=(uintptr_t)words, mapped;
    CHECK(map_dma(NULL,base,sizeof(dma_workspace),&mapped)==0);
    for(unsigned i=0;i<1024;i++) words[i]=i^0x17ab0000u;
    memset(words+1024,0,4096);hal.cache_flush(hal.ctx,base,8192);
    OK(nma_dma_load(&dev,base,0x4000,1024,(uint32_t)timeout));
    OK(nma_dma_store(&dev,0x4000,base+4096,1024,(uint32_t)timeout));
    hal.cache_invalidate(hal.ctx,base+4096,4096);
    CHECK(memcmp(words,words+1024,4096)==0);
    CHECK(nma_dma_load(&dev,UINT64_MAX-3,0x4000,2,(uint32_t)timeout)==NMA_ERR_RANGE);
    printf("RC_DMA base=%llx bytes=4096 addr64_abi=1\n",(unsigned long long)base);return 0;
}
#if RC_STAGE == 6 && defined(__aarch64__) && !defined(NMA_XILINX_HOST_STUB)
static XScuGic gic;
static void irq_handler(void *ref) { nma_dev_t *d=ref; uint32_t st=0; if(nma_reg_read(d,NMA_REG_IRQ_STATUS,&st)==NMA_OK && (st&1)) {irq_seen=1; (void)nma_irq_ack(d);} }
static int irq(void)
{
#ifdef SDT
    XScuGic_Config *cfg=XScuGic_LookupConfig(XPAR_XSCUGIC_0_BASEADDR);
    const uint32_t irq_id=NMA_FPGA_IRQ_ID; /* Derived from actual SDT SPI mapping */
#else
    XScuGic_Config *cfg=XScuGic_LookupConfig(XPAR_SCUGIC_0_DEVICE_ID);
    const uint32_t irq_id=XPAR_FABRIC_ACCEL_0_IRQ_INTR;
#endif
    CHECK(cfg);
    CHECK(XScuGic_CfgInitialize(&gic,cfg,cfg->CpuBaseAddress)==0);
    CHECK(XScuGic_Connect(&gic,irq_id,(Xil_InterruptHandler)irq_handler,&dev)==0);
    XScuGic_SetPriorityTriggerType(&gic,irq_id,0xa0,1);
    XScuGic_Enable(&gic,irq_id); Xil_ExceptionInit();
    Xil_ExceptionRegisterHandler(XIL_EXCEPTION_ID_INT,(Xil_ExceptionHandler)XScuGic_InterruptHandler,&gic);Xil_ExceptionEnable();
    OK(nma_reg_write(&dev,NMA_REG_IRQ_ENABLE,1));int rc=compute();
    uint64_t start=hal.get_time(hal.ctx);while(!irq_seen && hal.get_time(hal.ctx)-start<timeout){}
    OK(nma_reg_write(&dev,NMA_REG_IRQ_ENABLE,0)); CHECK(!rc && irq_seen);return 0;
}
#else
static int irq(void) { return 1; }
#endif
static int models(void)
{
    nma_gpt2_weights_t g; nma_vit_weights_t v; nma_gpt2_cfg_t gc=nma_gpt2_default_cfg();nma_vit_cfg_t vc=nma_vit_default_cfg();
    nma_model_report_t rep; nma_hw_perf_t perf; static int32_t layers[4096],logits[4096];
    uint32_t mode=nma_rc_runtime; CHECK(mode==0 || mode==3 || mode==4);
    OK(nma_rt_init(&rt,&dev,NMA_POLICY_HW_ONLY)); rt.timeout_ticks=(uint32_t)timeout;
    OK(nma_rt_configure(&rt,(nma_rt_mode_t)mode,256,64,(uintptr_t)dma_workspace,sizeof(dma_workspace)));rt.spad.guards=1;
    CHECK(!nma_gpt2_weights_init(&g,&gc,RC_SEED)); CHECK(rc_gpt_crc(&g)==RC_GPT_CRC);
    nma_bench_perf_reset(&dev); uint64_t start=hal.get_time(hal.ctx);
    OK(nma_model_tiny_gpt2_forward_layers(&rt,&g,rc_tokens,logits,&rep,layers)); uint64_t ticks=hal.get_time(hal.ctx)-start;
    CHECK(!memcmp(layers,rc_gpt_layers,sizeof(layers)) && !memcmp(logits,rc_gpt_logits,sizeof(logits)) && !rep.cpu_macs && rep.hw_macs==3538944 && !rt.spad.fault && !rt.spad.count);
    nma_bench_perf_read(&dev,&perf);printf("RC_MODEL TinyGPT2 M%u PASS\n",mode);printf("RC_BENCH TinyGPT2 M%u %llu %u %u %u %u\n",mode,(unsigned long long)ticks,perf.matrix_cycles,perf.matrix_mac_cycles,perf.dma_read_bytes,perf.dma_write_bytes);nma_gpt2_weights_free(&g);
    CHECK(!nma_vit_weights_init(&v,&vc,RC_SEED)); CHECK(rc_vit_crc(&v)==RC_VIT_CRC);
    nma_bench_perf_reset(&dev);start=hal.get_time(hal.ctx);
    OK(nma_model_tiny_vit_forward_layers(&rt,&v,rc_image,logits,&rep,layers));ticks=hal.get_time(hal.ctx)-start;
    CHECK(!memcmp(layers,rc_vit_layers,sizeof(layers)) && !memcmp(logits,rc_vit_logits,sizeof(rc_vit_logits)) && !rep.cpu_macs && rep.hw_macs==3343360 && !rt.spad.fault && !rt.spad.count);
    nma_bench_perf_read(&dev,&perf);printf("RC_MODEL TinyViT M%u PASS\n",mode);printf("RC_BENCH TinyViT M%u %llu %u %u %u %u\n",mode,(unsigned long long)ticks,perf.matrix_cycles,perf.matrix_mac_cycles,perf.dma_read_bytes,perf.dma_write_bytes);nma_vit_weights_free(&v);return 0;
}
int main(void)
{
    int rc=0;
#if defined(__aarch64__) && !defined(NMA_XILINX_HOST_STUB)
    Xil_DCacheInvalidateRange((INTPTR)&nma_rc_nonce,sizeof(nma_rc_nonce));
    Xil_DCacheInvalidateRange((INTPTR)&nma_rc_runtime,sizeof(nma_rc_runtime));
#endif
    printf("RC_BEGIN stage=%u nonce=%08x\n",RC_STAGE,(unsigned)nma_rc_nonce);
    if(RC_STAGE==1) printf("RC_PS_HELLO timer_hz=%llu\n",(unsigned long long)nma_hal_xilinx_timer_hz());
    else if(RC_STAGE==2) rc=ddr();
    else { if(RC_STAGE==8) rc=ddr(); if(!rc) rc=probe(); if(!rc) {
        if(RC_STAGE==4 || RC_STAGE==8) rc=compute();
        if(!rc && (RC_STAGE==5 || RC_STAGE==8)) rc=dma();
        if(!rc && RC_STAGE==6) rc=irq();
        if(!rc && (RC_STAGE==7 || RC_STAGE==8)) rc=models();
    }}
    nma_rc_result=(uint32_t)rc;
#if defined(__aarch64__) && !defined(NMA_XILINX_HOST_STUB)
    Xil_DCacheFlushRange((INTPTR)&nma_rc_result,sizeof(nma_rc_result));
#endif
    printf("RC_END stage=%u nonce=%08x result=%d\n",RC_STAGE,(unsigned)nma_rc_nonce,rc);fflush(stdout);return rc;
}
