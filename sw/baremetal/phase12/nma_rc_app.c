/* Independent A53 stage executables. Stage 8 runs the polling and model suite. */
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include "nma_driver.h"
#include "nma_regs.h"
#include "nma_runtime.h"
#include "nma_models.h"
#include "nma_benchmark.h"
#include "nma_operators.h"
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
volatile uint32_t nma_rc_repeats __attribute__((aligned(64))) = 1u;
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

/* Stage 8 retains RC_BENCH and adds independently checked paired samples.
 * Inputs and weights are initialized in DDR before timing. Each invocation
 * includes its own temporaries, packing, cache maintenance and result return.
 */
#define RC_WARMUPS 5u
#define RC_PAIRS 30u
#ifndef NMA_RC_BUILD_ID
#define NMA_RC_BUILD_ID "unidentified"
#endif
#ifndef XPAR_CPU_CORE_CLOCK_FREQ_HZ
#define XPAR_CPU_CORE_CLOCK_FREQ_HZ 0u
#endif
static const char *const rc_modes[] = {"CPU", "M0", "M3"};
static const char *const rc_workloads[] = {
    "TinyGPT2", "TinyViT", "GEMM_16x16x16", "GEMM_16x64x64", "GEMM_16x256x64"
};
static const uint32_t rc_macs[] = {3538944,3343360,4096,65536,262144};
static const uint32_t rc_n[] = {16,64,256};
static const uint32_t rc_k[] = {16,64,64};
static int8_t rc_a[16*64], rc_b[64*256];
static int32_t rc_output[4096], rc_expected[4096], rc_layer_check[4096];
static nma_gpt2_weights_t rc_gpt;
static nma_vit_weights_t rc_vit;

typedef struct {
    uint64_t ticks, useful_macs, issued_shape_macs, fallback;
    uint32_t matrix_cycles, mac_cycles, dma_read, dma_write, crc;
    unsigned mode, phase, pair;
} rc_sample_t;
static rc_sample_t rc_samples[3*(1+RC_WARMUPS+RC_PAIRS)];

static int rc_queue_idle(void)
{
    uint32_t status;
    OK(nma_reg_read(&dev,NMA_REG_QUEUE_STATUS,&status));
    CHECK((status & (NMA_QUEUE_STATUS_CMD_EMPTY|NMA_QUEUE_STATUS_CPL_EMPTY|NMA_QUEUE_STATUS_BUSY)) ==
          (NMA_QUEUE_STATUS_CMD_EMPTY|NMA_QUEUE_STATUS_CPL_EMPTY));
    CHECK(!dev.recovery_required);
    for (size_t i=0;i<sizeof(dev.pending_ids);++i) CHECK(!dev.pending_ids[i]);
    return 0;
}

static int rc_run_sample(unsigned work, unsigned mode, int instrumented, uint64_t workspace, rc_sample_t *sample)
{
    const unsigned elements = work==0 ? 4096 : work==1 ? 16 : 16*rc_n[work-2];
    const int32_t *golden = work==0 ? rc_gpt_logits : work==1 ? rc_vit_logits : rc_expected;
    nma_model_report_t rep={0};
    nma_hw_perf_t perf;
    CHECK(!rc_queue_idle());
    if(mode) {
        OK(nma_rt_init(&rt,&dev,NMA_POLICY_HW_ONLY));
        rt.timeout_ticks=(uint32_t)timeout;
        OK(nma_rt_configure(&rt,mode==1 ? NMA_RT_M0 : NMA_RT_M3,256,64,
                            workspace,sizeof(dma_workspace)));
        rt.spad.guards=instrumented;
    }
    memset(rc_output,0x69,elements*sizeof(int32_t));
    if(instrumented) memset(rc_layer_check,0x69,sizeof(rc_layer_check));
    OK(nma_reg_write(&dev,NMA_REG_PERF_CTRL,1u));
    uint64_t start=hal.get_time(hal.ctx);
    nma_status_t st=NMA_OK;
    if (work==0) {
        if (mode) st=nma_model_tiny_gpt2_forward_layers(&rt,&rc_gpt,rc_tokens,rc_output,&rep,instrumented ? rc_layer_check : NULL);
        else nma_model_tiny_gpt2_cpu_ref_layers(&rc_gpt,rc_tokens,rc_output,instrumented ? rc_layer_check : NULL);
    } else if (work==1) {
        if (mode) st=nma_model_tiny_vit_forward_layers(&rt,&rc_vit,rc_image,rc_output,&rep,instrumented ? rc_layer_check : NULL);
        else nma_model_tiny_vit_cpu_ref_layers(&rc_vit,rc_image,rc_output,instrumented ? rc_layer_check : NULL);
    } else {
        unsigned n=rc_n[work-2], k=rc_k[work-2];
        if (mode) st=nma_op_int8_gemm(&rt,rc_a,rc_b,NULL,rc_output,16,n,k,0,NMA_ACT_NONE,0);
        else nma_cpu_gemm_i8(rc_a,rc_b,NULL,rc_output,16,n,k,0,NMA_ACT_NONE,0,NULL);
    }
    uint64_t end=hal.get_time(hal.ctx);
    CHECK(st==NMA_OK && end>start);
    nma_bench_perf_read(&dev,&perf);
    CHECK(!memcmp(rc_output,golden,elements*sizeof(int32_t)));
    if(instrumented && work<2) CHECK(!memcmp(rc_layer_check,work==0 ? rc_gpt_layers : rc_vit_layers,sizeof(rc_layer_check)));
    if(mode) {
        CHECK(!rt.spad.fault && !rt.spad.count && !rt.stats.cpu_fallback_ops && !rt.stats.gemm_cpu_macs);
        CHECK(rt.stats.gemm_hw_macs==rc_macs[work]+(work==1 ? 3u*16u*64u : 0u));
        if(work<2) CHECK(rep.hw_macs==rc_macs[work] && !rep.cpu_macs);
        CHECK(perf.matrix_cycles && perf.matrix_mac_cycles && perf.matrix_mac_cycles<=perf.matrix_cycles);
        if(mode==1) CHECK(!perf.dma_read_bytes && !perf.dma_write_bytes);
        else CHECK(perf.dma_read_bytes && perf.dma_write_bytes);
    } else {
        CHECK(!perf.matrix_cycles && !perf.matrix_mac_cycles && !perf.dma_read_bytes && !perf.dma_write_bytes);
    }
    CHECK(!rc_queue_idle());
    sample->ticks=end-start;
    sample->useful_macs=rc_macs[work];
    sample->issued_shape_macs=mode ? rt.stats.gemm_hw_macs : rc_macs[work];
    sample->fallback=mode ? rt.stats.gemm_cpu_macs : 0;
    sample->matrix_cycles=perf.matrix_cycles;sample->mac_cycles=perf.matrix_mac_cycles;
    sample->dma_read=perf.dma_read_bytes;sample->dma_write=perf.dma_write_bytes;
    sample->crc=~rc_crc(~0u,rc_output,elements*sizeof(int32_t));
    return 0;
}

static int paired_benchmark(uint64_t workspace)
{
    nma_gpt2_cfg_t gc=nma_gpt2_default_cfg();nma_vit_cfg_t vc=nma_vit_default_cfg();
    CHECK(!nma_gpt2_weights_init(&rc_gpt,&gc,RC_SEED));CHECK(rc_gpt_crc(&rc_gpt)==RC_GPT_CRC);
    CHECK(!nma_vit_weights_init(&rc_vit,&vc,RC_SEED));CHECK(rc_vit_crc(&rc_vit)==RC_VIT_CRC);
    CHECK(nma_hal_xilinx_timer_hz()>0 && XPAR_CPU_CORE_CLOCK_FREQ_HZ>0);
    printf("RC_PAIR_INFO nonce=%08x build=%s seed=%u pl_hz=%llu timer_hz=%llu cpu_hz=%u cache=warm gcc=%d.%d.%d\n",
           (unsigned)nma_rc_nonce,NMA_RC_BUILD_ID,RC_SEED,(unsigned long long)NMA_FPGA_PL_FREQ_HZ,
           (unsigned long long)nma_hal_xilinx_timer_hz(),(unsigned)XPAR_CPU_CORE_CLOCK_FREQ_HZ,
           __GNUC__,__GNUC_MINOR__,__GNUC_PATCHLEVEL__);
    for(unsigned work=0;work<5;++work) {
        if(work>=2) {
            unsigned n=rc_n[work-2],k=rc_k[work-2];
            for(unsigned i=0;i<16*k;++i) rc_a[i]=(int8_t)((int)(i%15)-7);
            for(unsigned i=0;i<k*n;++i) rc_b[i]=(int8_t)((int)(i%13)-6);
            for(unsigned i=0;i<16;++i) for(unsigned j=0;j<n;++j) {
                int32_t sum=0;
                for(unsigned l=0;l<k;++l) sum+=(int32_t)rc_a[i*k+l]*rc_b[l*n+j];
                rc_expected[i*n+j]=sum;
            }
        }
        /* All paths, including CPU, are validated before warm measurements. */
        for(unsigned mode=0;mode<3;++mode) {
            rc_sample_t validation={0};CHECK(!rc_run_sample(work,mode,1,workspace,&validation));
            printf("RC_PAIR_VALIDATE %s %s %08x PASS\n",rc_workloads[work],rc_modes[mode],validation.crc);
        }
        unsigned count=0;
        for(unsigned run=0;run<1+RC_WARMUPS+RC_PAIRS;++run) {
            for(unsigned slot=0;slot<3;++slot) {
                unsigned mode=(run+slot)%3;
                rc_sample_t *sample=&rc_samples[count++];
                sample->mode=mode;sample->phase=run==0 ? 0 : run<=RC_WARMUPS ? 1 : 2;
                sample->pair=run<=RC_WARMUPS ? run : run-RC_WARMUPS;
                CHECK(!rc_run_sample(work,mode,0,workspace,sample));
            }
        }
        for(unsigned i=0;i<count;++i) {
            const rc_sample_t *s=&rc_samples[i];
            printf("RC_SAMPLE %08x %s %s %u %u %llu %u %u %u %u %llu %llu %llu %08x PASS\n",
                   (unsigned)nma_rc_nonce,rc_workloads[work],rc_modes[s->mode],s->phase,s->pair,
                   (unsigned long long)s->ticks,s->matrix_cycles,s->mac_cycles,s->dma_read,s->dma_write,
                   (unsigned long long)s->useful_macs,(unsigned long long)s->issued_shape_macs,(unsigned long long)s->fallback,s->crc);
        }
    }
    nma_gpt2_weights_free(&rc_gpt);nma_vit_weights_free(&rc_vit);
    return 0;
}

int main(void)
{
    int rc=0;
#if defined(__aarch64__) && !defined(NMA_XILINX_HOST_STUB)
    Xil_DCacheInvalidateRange((INTPTR)&nma_rc_nonce,sizeof(nma_rc_nonce));
    Xil_DCacheInvalidateRange((INTPTR)&nma_rc_runtime,sizeof(nma_rc_runtime));
    Xil_DCacheInvalidateRange((INTPTR)&nma_rc_repeats,sizeof(nma_rc_repeats));
#endif
    printf("RC_BEGIN stage=%u nonce=%08x\n",RC_STAGE,(unsigned)nma_rc_nonce);
    if(RC_STAGE==1) printf("RC_PS_HELLO timer_hz=%llu\n",(unsigned long long)nma_hal_xilinx_timer_hz());
    else if(RC_STAGE==2) rc=ddr();
    else { if(RC_STAGE==8) rc=ddr(); if(!rc) rc=probe(); if(!rc) {
        if(RC_STAGE==4 || RC_STAGE==8) rc=compute();
        if(!rc && (RC_STAGE==5 || RC_STAGE==8)) rc=dma();
        if(!rc && RC_STAGE==6) rc=irq();
        if(!rc && RC_STAGE==7) {
            if(nma_rc_repeats<1 || nma_rc_repeats>100) rc=1;
            for(unsigned i=1;!rc && i<=nma_rc_repeats;++i) {
                rc=models();
                if(!rc && nma_rc_repeats>1) printf("RC_STABILITY %u PASS\n",i);
            }
        }
        if(!rc && RC_STAGE==8) rc=models();
        if(!rc && RC_STAGE==8) rc=paired_benchmark((uintptr_t)dma_workspace);
    }}
    nma_rc_result=(uint32_t)rc;
#if defined(__aarch64__) && !defined(NMA_XILINX_HOST_STUB)
    Xil_DCacheFlushRange((INTPTR)&nma_rc_result,sizeof(nma_rc_result));
#endif
    printf("RC_END stage=%u nonce=%08x result=%d\n",RC_STAGE,(unsigned)nma_rc_nonce,rc);fflush(stdout);return rc;
}
