/* Independent A53 stage executables. Stage 8 runs the polling and model suite. */
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include "nma_driver.h"
#include "nma_regs.h"
#include "nma_runtime.h"
#include "nma_benchmark.h"
#include "nma_operators.h"
#include "nma_hal_xilinx.h"
#include "nma_fpga_config.h"
#ifndef RC_STAGE
#error RC_STAGE must be selected by the application build
#endif
#if defined(__aarch64__) && !defined(NMA_XILINX_HOST_STUB)
#include "xil_cache.h"
#include "xparameters.h"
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

#include <arm_neon.h>

enum { MODES = 5, WARMUPS = 5, REPEATS = 30, MAX_INPUT = 96*384,
       MAX_C = 128*128 };
static int8_t a[MAX_INPUT], b[MAX_INPUT];
static uint32_t apack[MAX_INPUT/4], bpack[MAX_INPUT/4];
static int32_t output[MAX_C], reference[MAX_C];
static const char *const modes[] = {"A53_REF", "A53_NEON", "M3", "DIRECT_DMA", "RESIDENT"};
static const unsigned shapes[][3] = {{16,256,64},{64,64,256},{96,96,384},{128,128,128}};
static unsigned m,n,k;
static uint32_t a_off,b_off,c_off;
static nma_desc_t direct;

typedef struct {
    uint64_t ticks;
    uint32_t matrix, mac_active, dma_read, dma_write;
} sample_t;

/* One output row at a time, 16 independent INT32 sums in NEON lanes.
 * A and B have the same ordinary row-major storage as the other modes. */
static __attribute__((noinline)) void neon_gemm(void)
{
    for (unsigned i=0; i<m; ++i)
        for (unsigned j=0; j<n; j+=16) {
            int32x4_t v0=vdupq_n_s32(0),v1=v0,v2=v0,v3=v0;
            for (unsigned x=0; x<k; ++x) {
                int8x16_t bv=vld1q_s8(b+x*n+j);
                int8x8_t av=vdup_n_s8(a[i*k+x]);
                int16x8_t lo=vmull_s8(av,vget_low_s8(bv));
                int16x8_t hi=vmull_s8(av,vget_high_s8(bv));
                v0=vaddw_s16(v0,vget_low_s16(lo));
                v1=vaddw_s16(v1,vget_high_s16(lo));
                v2=vaddw_s16(v2,vget_low_s16(hi));
                v3=vaddw_s16(v3,vget_high_s16(hi));
            }
            vst1q_s32(output+i*n+j,v0);
            vst1q_s32(output+i*n+j+4,v1);
            vst1q_s32(output+i*n+j+8,v2);
            vst1q_s32(output+i*n+j+12,v3);
        }
}

static int setup_runtime(void)
{
    OK(nma_rt_init(&rt,&dev,NMA_POLICY_HW_ONLY));
    rt.timeout_ticks=(uint32_t)timeout;
    OK(nma_rt_configure(&rt,NMA_RT_M3,256,64,(uintptr_t)dma_workspace,sizeof(dma_workspace)));
    return 0;
}

static int allocate_direct(void)
{
    CHECK(!setup_runtime());
    OK(nma_spad_alloc_bytes(&rt.spad,m*k,16u,&a_off));
    OK(nma_spad_alloc_bytes(&rt.spad,k*n,16u,&b_off));
    OK(nma_spad_alloc_bytes(&rt.spad,m*n*4u,16u,&c_off));
    nma_desc_init_compute(&direct,NMA_OP_TENSOR_GEMM,0,a_off,b_off,0,c_off,
                          m,n,k/4u,0,0,NMA_ACT_NONE,0,0,0,0,0,0,0,0,0);
    return 0;
}

static int pack_and_load(void)
{
    nma_layout_pack_matrix_a(a,m,k,apack);
    nma_layout_pack_matrix_b(b,k,n,bpack);
    OK(nma_rt_stage_to_spad(&rt,apack,a_off,m*k));
    OK(nma_rt_stage_to_spad(&rt,bpack,b_off,k*n));
    return 0;
}

static int issue_direct(void)
{
    nma_completion_t completion;
    uint16_t task;
    OK(nma_submit(&dev,&direct,&task));
    OK(nma_wait(&dev,task,&completion,(uint32_t)timeout));
    CHECK(completion.task_id==task);
    return 0;
}

static int sample(unsigned mode,sample_t *s)
{
    uint32_t state;
    nma_hw_perf_t perf;
    if (mode==2) CHECK(!setup_runtime());
    if (mode>=3) {
        CHECK(!allocate_direct());
        if (mode==4) CHECK(!pack_and_load());
        /* Poison the reserved result so each trial must write all elements. */
        memset(output,0x69,m*n*4u);
        OK(nma_rt_stage_to_spad(&rt,output,c_off,m*n*4u));
    }
    memset(output,0x5a,m*n*4u);
    nma_bench_perf_reset(&dev);
    const uint64_t start=hal.get_time(hal.ctx);
    switch (mode) {
    case 0: nma_cpu_gemm_i8(a,b,NULL,output,m,n,k,0,NMA_ACT_NONE,0,NULL); break;
    case 1: neon_gemm(); break;
    case 2: OK(nma_op_int8_gemm(&rt,a,b,NULL,output,m,n,k,0,NMA_ACT_NONE,0)); break;
    case 3:
        CHECK(!pack_and_load());
        CHECK(!issue_direct());
        OK(nma_rt_read_from_spad(&rt,c_off,output,m*n*4u));
        break;
    case 4: CHECK(!issue_direct()); break;
    }
    const uint64_t end=hal.get_time(hal.ctx);
    nma_bench_perf_read(&dev,&perf);
    if (mode==4) OK(nma_rt_read_from_spad(&rt,c_off,output,m*n*4u));
    for (unsigned i=0;i<m*n;++i) {
        if (output[i]!=reference[i]) {
            printf("GEMM_MISMATCH mode=%s index=%u got=%d expected=%d\n",
                   modes[mode],i,output[i],reference[i]);
            return 1;
        }
    }
    if (mode==2) {
        CHECK(!rt.stats.cpu_fallback_ops && !rt.stats.gemm_cpu_macs &&
              rt.stats.gemm_hw_macs==(uint64_t)m*n*k && !rt.spad.fault && !rt.spad.count);
    }
    if (mode>=2) CHECK(perf.matrix_cycles && perf.matrix_mac_cycles &&
                       perf.matrix_cycles>=perf.matrix_mac_cycles);
    if (mode==2 || mode==3) CHECK(perf.dma_read_bytes>0 && perf.dma_write_bytes>0);
    if (mode<=1 || mode==4) CHECK(!perf.dma_read_bytes && !perf.dma_write_bytes);
    if (mode<=1) CHECK(!perf.matrix_cycles && !perf.matrix_mac_cycles);
    OK(nma_reg_read(&dev,NMA_REG_QUEUE_STATUS,&state));
    CHECK((state & (NMA_QUEUE_STATUS_CMD_EMPTY|NMA_QUEUE_STATUS_CPL_EMPTY|NMA_QUEUE_STATUS_BUSY)) ==
          (NMA_QUEUE_STATUS_CMD_EMPTY|NMA_QUEUE_STATUS_CPL_EMPTY) && !dev.recovery_required);
    CHECK(end>start);
    *s=(sample_t){end-start,perf.matrix_cycles,perf.matrix_mac_cycles,
                  perf.dma_read_bytes,perf.dma_write_bytes};
    return 0;
}

static int sweep(void)
{
    CHECK(!probe());
    printf("GEMM_INFO nonce=%08x timer_hz=%llu pl_hz=%llu warmups=%u repeats=%u\n",
           (unsigned)nma_rc_nonce,(unsigned long long)nma_hal_xilinx_timer_hz(),
           (unsigned long long)NMA_FPGA_PL_FREQ_HZ,WARMUPS,REPEATS);
    for (unsigned w=0;w<sizeof(shapes)/sizeof(shapes[0]);++w) {
        m=shapes[w][0]; n=shapes[w][1]; k=shapes[w][2];
        uint32_t state=20261218u+w;
        for (unsigned i=0;i<m*k;++i) { state=1664525u*state+1013904223u; a[i]=(int8_t)(state>>24); }
        for (unsigned i=0;i<k*n;++i) { state=1664525u*state+1013904223u; b[i]=(int8_t)(state>>24); }
        for (unsigned i=0;i<m;++i)
            for (unsigned j=0;j<n;++j) {
                int32_t sum=0;
                for (unsigned x=0;x<k;++x) sum+=(int32_t)a[i*k+x]*b[x*n+j];
                reference[i*n+j]=sum;
            }
        for (unsigned r=0;r<WARMUPS+REPEATS;++r) {
            sample_t samples[MODES];
            for (unsigned slot=0;slot<MODES;++slot) {
                const unsigned mode=(r+slot)%MODES;
                CHECK(!sample(mode,&samples[mode]));
            }
            if (r>=WARMUPS) {
                for (unsigned mode=0;mode<MODES;++mode) {
                    const sample_t *s=&samples[mode];
                    printf("GEMM_SAMPLE %08x %u %u %u %s %u %llu %u %u %u %u PASS\n",
                           (unsigned)nma_rc_nonce,m,n,k,modes[mode],r-WARMUPS+1,
                           (unsigned long long)s->ticks,s->matrix,s->mac_active,s->dma_read,s->dma_write);
                }
            }
        }
    }
    return 0;
}

int main(void)
{
    Xil_DCacheInvalidateRange((INTPTR)&nma_rc_nonce,sizeof(nma_rc_nonce));
    printf("RC_BEGIN stage=8 nonce=%08x\n",(unsigned)nma_rc_nonce);
    const int result=sweep();
    nma_rc_result=(uint32_t)result;
    Xil_DCacheFlushRange((INTPTR)&nma_rc_result,sizeof(nma_rc_result));
    printf("RC_END stage=8 nonce=%08x result=%d\n",(unsigned)nma_rc_nonce,result);
    fflush(stdout);
    return result;
}
