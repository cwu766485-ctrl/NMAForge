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
static uint8_t dma_workspace[0x60000] __attribute__((aligned(64)));
static nma_dev_t dev;
static nma_hal_t hal;
static nma_xilinx_ctx_t xil;
static nma_rt_ctx_t rt;
static uint64_t timeout;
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

/* Host wall-clock buckets. The outermost profiled call owns the interval,
 * so DMA polling inside a staging function is counted once, as movement. */
enum { MOVE, SUBMIT, WAIT, BUCKETS };
static uint64_t profile_ticks[BUCKETS];
static unsigned profile_calls[BUCKETS], profile_depth;
static int profile_enabled;

#define PROFILE_WRAP(category, name, params, args) \
    extern nma_status_t __real_##name params; \
    nma_status_t __wrap_##name params \
    { \
        if (!profile_enabled || profile_depth) return __real_##name args; \
        profile_depth=1; \
        uint64_t t=hal.get_time(hal.ctx); \
        nma_status_t result=__real_##name args; \
        profile_ticks[category]+=hal.get_time(hal.ctx)-t; \
        profile_calls[category]++; \
        profile_depth=0; \
        return result; \
    }
PROFILE_WRAP(MOVE, nma_rt_stage_to_spad, (nma_rt_ctx_t *rt,const void *src,uint32_t addr,uint32_t bytes), (rt,src,addr,bytes))
PROFILE_WRAP(MOVE, nma_rt_read_from_spad, (nma_rt_ctx_t *rt,uint32_t addr,void *dst,uint32_t bytes), (rt,addr,dst,bytes))
PROFILE_WRAP(MOVE, nma_spad_write, (nma_dev_t *dev,uint32_t addr,const void *src,size_t bytes), (dev,addr,src,bytes))
PROFILE_WRAP(MOVE, nma_spad_read, (nma_dev_t *dev,uint32_t addr,void *dst,size_t bytes), (dev,addr,dst,bytes))
PROFILE_WRAP(MOVE, nma_dma_load, (nma_dev_t *dev,uint64_t ddr,uint32_t addr,uint32_t words,uint32_t timeout), (dev,ddr,addr,words,timeout))
PROFILE_WRAP(MOVE, nma_dma_store, (nma_dev_t *dev,uint32_t addr,uint64_t ddr,uint32_t words,uint32_t timeout), (dev,addr,ddr,words,timeout))
PROFILE_WRAP(SUBMIT, nma_submit, (nma_dev_t *dev,const nma_desc_t *d,uint16_t *ids), (dev,d,ids))
PROFILE_WRAP(SUBMIT, nma_submit_batch, (nma_dev_t *dev,const nma_desc_t *d,uint32_t count,uint16_t *ids), (dev,d,count,ids))
PROFILE_WRAP(WAIT, nma_wait, (nma_dev_t *dev,uint16_t id,nma_completion_t *cpl,uint32_t timeout), (dev,id,cpl,timeout))
PROFILE_WRAP(WAIT, nma_wait_all, (nma_dev_t *dev,uint32_t count,nma_completion_t *cpl,uint32_t timeout), (dev,count,cpl,timeout))

extern int nma_model_whole_gemm,nma_model_neon;
extern unsigned nma_model_direct_calls;
enum { MODES=4, WARMUPS=5, REPEATS=30 };
static const char *const modes[]={"A53_REF","A53_NEON","M3","M3_DIRECT"};
static const char *const models[]={"TinyGPT2","TinyViT"};
static int32_t output[4096],layers[4096];
static nma_gpt2_weights_t gpt;
static nma_vit_weights_t vit;
typedef struct {
    uint64_t ticks;
    uint32_t matrix,active,reads,writes,direct;
    uint64_t buckets[BUCKETS];
    unsigned calls[BUCKETS];
} sample_t;

static int inference(unsigned model,unsigned mode,int check_layers,sample_t *sample)
{
    const unsigned size=model ? 16 : 4096;
    const int32_t *expected=model ? rc_vit_logits : rc_gpt_logits;
    const int32_t *expected_layers=model ? rc_vit_layers : rc_gpt_layers;
    nma_model_report_t report={0};
    nma_hw_perf_t perf;

    nma_model_neon=(mode==1);
    nma_model_whole_gemm=(mode==3);
    nma_model_direct_calls=0;
    if (mode>=2) {
        OK(nma_rt_init(&rt,&dev,NMA_POLICY_HW_ONLY));
        rt.timeout_ticks=(uint32_t)timeout;
        OK(nma_rt_configure(&rt,NMA_RT_M3,256,64,(uintptr_t)dma_workspace,sizeof(dma_workspace)));
        rt.spad.guards=check_layers;
    }
    memset(output,0x69,size*sizeof(*output));
    if (check_layers) memset(layers,0x69,sizeof(layers));
    nma_bench_perf_reset(&dev);
    memset(profile_ticks,0,sizeof(profile_ticks));
    memset(profile_calls,0,sizeof(profile_calls));
    profile_enabled=mode>=2 && !check_layers;
    const uint64_t start=hal.get_time(hal.ctx);
    nma_status_t st=NMA_OK;
    if (model) {
        if (mode>=2) st=nma_model_tiny_vit_forward_layers(&rt,&vit,rc_image,output,&report,check_layers ? layers : NULL);
        else nma_model_tiny_vit_cpu_ref_layers(&vit,rc_image,output,check_layers ? layers : NULL);
    } else {
        if (mode>=2) st=nma_model_tiny_gpt2_forward_layers(&rt,&gpt,rc_tokens,output,&report,check_layers ? layers : NULL);
        else nma_model_tiny_gpt2_cpu_ref_layers(&gpt,rc_tokens,output,check_layers ? layers : NULL);
    }
    const uint64_t end=hal.get_time(hal.ctx);
    profile_enabled=0;
    if (st!=NMA_OK || memcmp(output,expected,size*sizeof(*output)) ||
        (check_layers && memcmp(layers,expected_layers,sizeof(layers)))) {
        printf("MODEL_MISMATCH %s %s status=%d direct_calls=%u\n",models[model],modes[mode],st,nma_model_direct_calls);
        return 1;
    }
    nma_bench_perf_read(&dev,&perf);
    if (mode>=2) {
        CHECK(!report.cpu_macs && report.hw_macs==(model ? 3343360u : 3538944u));
        CHECK(!rt.spad.fault && !rt.spad.count && !rt.stats.gemm_cpu_macs &&
              !rt.stats.cpu_fallback_ops && perf.matrix_mac_cycles && perf.matrix_cycles &&
              perf.dma_read_bytes && perf.dma_write_bytes);
    } else CHECK(!perf.matrix_cycles && !perf.matrix_mac_cycles && !perf.dma_read_bytes && !perf.dma_write_bytes);
    CHECK((mode==3)==(nma_model_direct_calls>0) && end>start);
    *sample=(sample_t){end-start,perf.matrix_cycles,perf.matrix_mac_cycles,
                       perf.dma_read_bytes,perf.dma_write_bytes,nma_model_direct_calls,{0},{0}};
    CHECK(!profile_depth && profile_ticks[MOVE]+profile_ticks[SUBMIT]+profile_ticks[WAIT]<=sample->ticks);
    memcpy(sample->buckets,profile_ticks,sizeof(profile_ticks));
    memcpy(sample->calls,profile_calls,sizeof(profile_calls));
    return 0;
}

static int run_models(void)
{
    CHECK(!probe());
    nma_gpt2_cfg_t gc=nma_gpt2_default_cfg();
    nma_vit_cfg_t vc=nma_vit_default_cfg();
    CHECK(!nma_gpt2_weights_init(&gpt,&gc,RC_SEED) && rc_gpt_crc(&gpt)==RC_GPT_CRC);
    CHECK(!nma_vit_weights_init(&vit,&vc,RC_SEED) && rc_vit_crc(&vit)==RC_VIT_CRC);
    printf("INFER_INFO nonce=%08x seed=%u timer_hz=%llu pl_hz=%llu warmups=%u repeats=%u\n",
           (unsigned)nma_rc_nonce,RC_SEED,(unsigned long long)nma_hal_xilinx_timer_hz(),
           (unsigned long long)NMA_FPGA_PL_FREQ_HZ,WARMUPS,REPEATS);
    for (unsigned model=0;model<2;++model) {
        for (unsigned mode=0;mode<MODES;++mode) {
            sample_t s;
            CHECK(!inference(model,mode,1,&s));
            printf("INFER_LAYER %s %s direct=%u PASS\n",models[model],modes[mode],s.direct);
        }
        fflush(stdout);
        for (unsigned r=0;r<WARMUPS+REPEATS;++r) {
            sample_t samples[MODES];
            for (unsigned slot=0;slot<MODES;++slot) {
                const unsigned mode=(r+slot)%MODES;
                CHECK(!inference(model,mode,0,&samples[mode]));
            }
            if (r>=WARMUPS)
                for (unsigned mode=0;mode<MODES;++mode) {
                    const sample_t *s=&samples[mode];
                    printf("INFER_SAMPLE %08x %s %s %u %llu %u %u %u %u %u PASS\n",
                           (unsigned)nma_rc_nonce,models[model],modes[mode],r-WARMUPS+1,
                           (unsigned long long)s->ticks,s->matrix,s->active,s->reads,s->writes,s->direct);
                    if (mode>=2) printf("INFER_PROFILE %08x %s %s %u %llu %llu %llu %u %u %u\n",
                        (unsigned)nma_rc_nonce,models[model],modes[mode],r-WARMUPS+1,
                        (unsigned long long)s->buckets[MOVE],(unsigned long long)s->buckets[SUBMIT],
                        (unsigned long long)s->buckets[WAIT],s->calls[MOVE],s->calls[SUBMIT],s->calls[WAIT]);
                }
        }
    }
    nma_gpt2_weights_free(&gpt);
    nma_vit_weights_free(&vit);
    return 0;
}

int main(void)
{
    Xil_DCacheInvalidateRange((INTPTR)&nma_rc_nonce,sizeof(nma_rc_nonce));
    printf("RC_BEGIN stage=8 nonce=%08x\n",(unsigned)nma_rc_nonce);
    const int result=run_models();
    nma_rc_result=(uint32_t)result;
    Xil_DCacheFlushRange((INTPTR)&nma_rc_result,sizeof(nma_rc_result));
    printf("RC_END stage=8 nonce=%08x result=%d\n",(unsigned)nma_rc_nonce,result);
    fflush(stdout);
    return result;
}
