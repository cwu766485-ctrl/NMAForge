#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "nma_regs.h"
#include "nma_hal.h"
#include "nma_hal_xilinx.h"
#include "nma_driver.h"
#include "nma_runtime.h"
#include "nma_operators.h"
#include "nma_models.h"
#include "nma_benchmark.h"

#ifdef NMA_HAS_FPGA_CONFIG_H
#include "nma_fpga_config.h"
#endif

#ifndef NMA_FPGA_SPAD_BYTES_EXPECTED
#define NMA_FPGA_SPAD_BYTES_EXPECTED NMA_SPAD_BYTES_512K
#endif
#ifndef NMA_FPGA_PL_FREQ_HZ
#define NMA_FPGA_PL_FREQ_HZ 200000000ULL
#endif

#if defined(__aarch64__) && !defined(NMA_XILINX_HOST_STUB)
#include "xil_cache.h"
#include "xil_exception.h"
#include "xparameters.h"
#include "xscugic.h"
#include "xstatus.h"
static XScuGic g_gic;
#endif

static volatile uint32_t g_irq_seen = 0u;
volatile uint32_t cimforge_validation_result = 0xffffffffu;

static uint32_t g_dma_bench_buf[8192] __attribute__((aligned(64)));

static int publish_result(nma_dev_t *dev, int rc)
{
    cimforge_validation_result = (uint32_t)rc;
    if (dev && dev->hal->cache_flush) {
        dev->hal->cache_flush(dev->hal->ctx, (uint64_t)(uintptr_t)&cimforge_validation_result,
                              sizeof(cimforge_validation_result));
    }
    return rc;
}

#if defined(__aarch64__) && !defined(NMA_XILINX_HOST_STUB)
static void accel_irq_isr(void *ref)
{
    nma_dev_t *dev = (nma_dev_t *)ref;
    uint32_t st = 0u;
    if (nma_reg_read(dev, NMA_REG_IRQ_STATUS, &st) == NMA_OK && (st & 1u)) {
        g_irq_seen = 1u;
        (void)nma_reg_write(dev, NMA_REG_IRQ_STATUS, 1u);
    }
}

static int setup_gic_irq(nma_dev_t *dev)
{
    XScuGic_Config *cfg = XScuGic_LookupConfig(XPAR_SCUGIC_0_DEVICE_ID);
    if (!cfg)
        return -1;
    if (XScuGic_CfgInitialize(&g_gic, cfg, cfg->CpuBaseAddress) != XST_SUCCESS)
        return -2;
    if (XScuGic_Connect(&g_gic, XPAR_FABRIC_ACCEL_0_IRQ_INTR,
                        (Xil_InterruptHandler)accel_irq_isr, dev) != XST_SUCCESS)
        return -3;
    XScuGic_SetPriorityTriggerType(&g_gic, XPAR_FABRIC_ACCEL_0_IRQ_INTR, 0xa0u, 0x1u);
    XScuGic_Enable(&g_gic, XPAR_FABRIC_ACCEL_0_IRQ_INTR);
    Xil_ExceptionInit();
    Xil_ExceptionRegisterHandler(XIL_EXCEPTION_ID_INT,
                                 (Xil_ExceptionHandler)XScuGic_InterruptHandler,
                                 &g_gic);
    Xil_ExceptionEnable();
    return 0;
}
#else
static int setup_gic_irq(nma_dev_t *dev)
{
    (void)dev;
    g_irq_seen = 1u;
    return 0;
}
#endif

int main(void)
{
    nma_xilinx_ctx_t xil_ctx;
    nma_hal_t hal;
    nma_dev_t dev;
    nma_caps_t caps;
    nma_rt_ctx_t rt;
    uint64_t timer_hz = nma_hal_xilinx_timer_hz();
    uint64_t npu_hz   = (uint64_t)NMA_FPGA_PL_FREQ_HZ;
    nma_bench_result_t results[5];
    uint32_t res_count = 0u;
    uint32_t i;

    nma_hal_xilinx_init(&xil_ctx, &hal, (uintptr_t)NMA_BASE_ADDR_DEFAULT);

    printf("\n=== NMAForge V1.11 ZU15EG Bring-up, AI Models & Benchmark ===\n");
    if (nma_init(&dev, &hal, NULL) != NMA_OK) {
        printf("FAIL: NMAForge V1.11 FPGA nma_init failed\n");
        return publish_result(NULL, 1);
    }
    if (nma_probe(&dev, &caps) != NMA_OK) {
        printf("FAIL: NMAForge V1.11 FPGA nma_probe failed\n");
        return publish_result(&dev, 2);
    }

    printf("HW Probe: VERSION=0x%08x ABI=%u.%u SPAD=%u B CNM=%u\n",
           caps.version, caps.abi_major, caps.abi_minor, caps.spad_bytes, caps.has_cnm);
    if (caps.version != NMA_VERSION_A10 || caps.spad_bytes != NMA_FPGA_SPAD_BYTES_EXPECTED) {
        printf("FAIL: NMAForge V1.11 FPGA version/spad mismatch (expected ver=0x%08x spad=%u)\n",
               NMA_VERSION_A10, (unsigned)NMA_FPGA_SPAD_BYTES_EXPECTED);
        return publish_result(&dev, 3);
    }

    /* Enable GIC IRQ and run a single VDOT smoke to confirm PL->PS IRQ path */
    if (setup_gic_irq(&dev) != 0) {
        printf("FAIL: NMAForge V1.11 FPGA GIC IRQ setup failed\n");
        return publish_result(&dev, 4);
    }
    (void)nma_reg_write(&dev, NMA_REG_IRQ_ENABLE, 1u);
    {
        nma_desc_t desc;
        nma_completion_t cpl;
        uint16_t tid = 0u;
        uint32_t out_w = 0u;
        (void)nma_spad_write32(&dev, 0x4000u, 0x04030201u);
        (void)nma_spad_write32(&dev, 0x4040u, 0x08070605u);
        nma_desc_init_compute(&desc, NMA_OP_VDOT_INT8, 0u,
                              0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 1u, 0u, 0u, NMA_ACT_NONE, 0u,
                              0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        if (nma_submit(&dev, &desc, &tid) != NMA_OK ||
            nma_wait(&dev, tid, &cpl, 5000000u) != NMA_OK ||
            nma_spad_read32(&dev, 0x4080u, &out_w) != NMA_OK ||
            out_w != 70u || !g_irq_seen) {
            printf("FAIL: NMAForge V1.11 FPGA VDOT/IRQ smoke failed (out=%u irq=%u)\n",
                   out_w, (unsigned)g_irq_seen);
            return publish_result(&dev, 5);
        }
    }
    /* Clear IRQ enable before benchmark loops so polling runs without ISR overhead */
    (void)nma_reg_write(&dev, NMA_REG_IRQ_ENABLE, 0u);
    (void)nma_reg_write(&dev, NMA_REG_IRQ_STATUS, 1u);

    if (nma_rt_init(&rt, &dev, NMA_POLICY_HW_OR_CPU_FALLBACK) != NMA_OK) {
        printf("FAIL: NMAForge V1.11 FPGA nma_rt_init failed\n");
        return publish_result(&dev, 6);
    }

    /* Phase 7 Benchmark 1: GEMM 32x32x32 */
    if (nma_bench_gemm(&rt, 32u, 32u, 32u, timer_hz, npu_hz, &results[res_count++]) != NMA_OK) {
        printf("FAIL: NMAForge V1.11 FPGA GEMM bench failed\n");
        return publish_result(&dev, 7);
    }

    /* Phase 7 Benchmark 2 & 3: DDR <-> SPAD DMA 4 KiB & 16 KiB */
    if (nma_bench_dma(&rt, (uint64_t)(uintptr_t)g_dma_bench_buf, 4096u,
                      timer_hz, npu_hz, &results[res_count++]) != NMA_OK) {
        printf("FAIL: NMAForge V1.11 FPGA DMA 4K bench failed\n");
        return publish_result(&dev, 8);
    }
    if (nma_bench_dma(&rt, (uint64_t)(uintptr_t)g_dma_bench_buf, 16384u,
                      timer_hz, npu_hz, &results[res_count++]) != NMA_OK) {
        printf("FAIL: NMAForge V1.11 FPGA DMA 16K bench failed\n");
        return publish_result(&dev, 9);
    }

    /* Phase 6 & 7 Benchmark 4: Full-scale Tiny GPT-2 (L=4, H=64, Heads=4, FFN=256, Seq=16) */
    {
        nma_gpt2_cfg_t gcfg = nma_gpt2_default_cfg();
        if (nma_bench_tiny_gpt2(&rt, &gcfg, timer_hz, npu_hz, &results[res_count++]) != NMA_OK) {
            printf("FAIL: NMAForge V1.11 FPGA Tiny GPT-2 failed\n");
            return publish_result(&dev, 10);
        }
    }

    /* Phase 6 & 7 Benchmark 5: Full-scale Tiny ViT (16x16, P=4, L=4, H=64, Heads=4, FFN=256) */
    {
        nma_vit_cfg_t vcfg = nma_vit_default_cfg();
        if (nma_bench_tiny_vit(&rt, &vcfg, timer_hz, npu_hz, &results[res_count++]) != NMA_OK) {
            printf("FAIL: NMAForge V1.11 FPGA Tiny ViT failed\n");
            return publish_result(&dev, 11);
        }
    }

    for (i = 0u; i < res_count; ++i) {
        if (results[i].max_abs_err != 0) {
            printf("FAIL: NMAForge V1.11 FPGA numerical mismatch on %s (err=%d)\n",
                   results[i].name, results[i].max_abs_err);
            return publish_result(&dev, 12);
        }
    }

    nma_bench_print_table(results, res_count);
    nma_bench_print_csv(results, res_count);

    printf("CIMFORGE_BAREMETAL_PASS\n");
    printf("PASS: NMAForge V1.11 FPGA bringup/models/benchmark all verified\n");
    return publish_result(&dev, 0);
}
