#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "nma_driver.h"
#include "nma_golden.h"
#include "nma_hal_mock.h"

#define CHECK(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        return 1; \
    } \
} while (0)

static int test_init_and_probe(void)
{
    nma_mock_ctx_t ctx;
    nma_hal_t hal;
    nma_dev_t dev;
    nma_caps_t caps;
    nma_config_t cfg;

    nma_hal_mock_init(&ctx, &hal, NMA_SPAD_BYTES_512K, 1u);
    nma_config_default(&cfg);

    /* Unaligned / invalid config checks */
    cfg.cmdq_base = 4u;
    CHECK(nma_init(&dev, &hal, &cfg) == NMA_ERR_ALIGN);
    cfg.cmdq_base = 0u;
    cfg.cmdq_size = 1u;
    CHECK(nma_init(&dev, &hal, &cfg) == NMA_ERR_INVAL);
    cfg.cmdq_size = 32u;
    cfg.cplq_base = NMA_SPAD_BYTES_512K;
    CHECK(nma_init(&dev, &hal, &cfg) == NMA_ERR_RANGE);

    nma_config_default(&cfg);
    CHECK(nma_init(&dev, &hal, &cfg) == NMA_OK);
    CHECK(nma_probe(&dev, &caps) == NMA_OK);
    CHECK(caps.version == NMA_VERSION_A10);
    CHECK(caps.spad_bytes == NMA_SPAD_BYTES_512K);
    CHECK(caps.abi_major == 7u && caps.abi_minor == 4u);
    CHECK(caps.has_cnm == 1u && caps.has_qdma == 1u);
    CHECK(caps.has_bf16 == 1u && caps.has_fp16 == 1u);
    return 0;
}

static int test_spad_and_dma_boundaries(void)
{
    nma_mock_ctx_t ctx;
    nma_hal_t hal;
    nma_dev_t dev;
    uint32_t val = 0u;
    uint32_t src[16], dst[16];
    uint32_t i;

    nma_hal_mock_init(&ctx, &hal, NMA_SPAD_BYTES_128K, 1u);
    CHECK(nma_init(&dev, &hal, NULL) == NMA_OK);

    CHECK(nma_spad_write32(&dev, 2u, 0x12345678u) == NMA_ERR_ALIGN);
    CHECK(nma_spad_write32(&dev, NMA_SPAD_BYTES_128K, 0x12345678u) == NMA_ERR_RANGE);
    CHECK(nma_spad_write32(&dev, 0x4000u, 0xdeadbeefu) == NMA_OK);
    CHECK(nma_spad_read32(&dev, 0x4000u, &val) == NMA_OK);
    CHECK(val == 0xdeadbeefu);

    for (i = 0u; i < 16u; ++i) {
        src[i] = 0x10000000u + i;
        dst[i] = 0u;
    }
    CHECK(hal.ddr_write(hal.ctx, 0x100000000ULL + 0x1000ULL, src, sizeof(src)) == 0);
    CHECK(nma_dma_load(&dev, 0x100000000ULL + 0x1000ULL, 0x8000u, 16u, 1000u) == NMA_OK);
    CHECK(nma_dma_load(&dev, 0x1000ULL, NMA_SPAD_BYTES_128K - 8u, 4u, 1000u) == NMA_ERR_RANGE);
    CHECK(nma_dma_load(&dev, 0x1002ULL, 0x8000u, 4u, 1000u) == NMA_ERR_ALIGN);
    CHECK(nma_dma_store(&dev, 0x8000u, 0x100000000ULL + 0x2000ULL, 16u, 1000u) == NMA_OK);
    CHECK(hal.ddr_read(hal.ctx, 0x100000000ULL + 0x2000ULL, dst, sizeof(dst)) == 0);
    CHECK(memcmp(src, dst, sizeof(src)) == 0);
    return 0;
}

static int test_cmdq_wrap_and_vdot(void)
{
    nma_mock_ctx_t ctx;
    nma_hal_t hal;
    nma_dev_t dev;
    nma_config_t cfg;
    uint32_t i;

    nma_hal_mock_init(&ctx, &hal, NMA_SPAD_BYTES_512K, 1u);
    nma_config_default(&cfg);
    cfg.cmdq_size = 4u;
    cfg.cplq_size = 4u;
    CHECK(nma_init(&dev, &hal, &cfg) == NMA_OK);

    CHECK(nma_spad_write32(&dev, 0x4000u, 0x04030201u) == NMA_OK);
    CHECK(nma_spad_write32(&dev, 0x4040u, 0x08070605u) == NMA_OK);

    for (i = 0u; i < 10u; ++i) {
        nma_desc_t d;
        nma_completion_t cpl;
        uint16_t tid = 0u;
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u,
                              0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 1u, 0u, 0u, NMA_ACT_NONE, 0u,
                              0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        CHECK(nma_submit(&dev, &d, &tid) == NMA_OK);
        CHECK(nma_wait(&dev, tid, &cpl, 1000u) == NMA_OK);
        CHECK(cpl.task_id == tid);
        CHECK(cpl.result == 70u);
    }
    return 0;
}

static int test_timeout_fault_recover_and_cnm_disable(void)
{
    nma_mock_ctx_t ctx;
    nma_hal_t hal;
    nma_dev_t dev;
    nma_desc_t d;
    nma_completion_t cpl;
    nma_error_info_t einfo;
    uint16_t tid = 0u;

    /* Timeout test */
    nma_hal_mock_init(&ctx, &hal, NMA_SPAD_BYTES_512K, 1u);
    CHECK(nma_init(&dev, &hal, NULL) == NMA_OK);
    ctx.inject_timeout = 1u;
    nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u,
                          0x4000u, 0x4040u, 0u, 0x4080u,
                          1u, 1u, 1u, 0u, 0u, NMA_ACT_NONE, 0u,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    CHECK(nma_submit(&dev, &d, &tid) == NMA_OK);
    CHECK(nma_wait(&dev, tid, &cpl, 20u) == NMA_ERR_TIMEOUT);
    ctx.inject_timeout = 0u;
    CHECK(nma_recover(&dev, 100u) == NMA_OK);

    /* CNM disabled test */
    nma_hal_mock_init(&ctx, &hal, NMA_SPAD_BYTES_512K, 0u);
    CHECK(nma_init(&dev, &hal, NULL) == NMA_OK);
    CHECK(dev.caps.has_cnm == 0u);
    nma_desc_init_compute(&d, NMA_OP_BANKED_VDOT, 0u,
                          0x4000u, 0x4040u, 0u, 0x4080u,
                          1u, 1u, 1u, 0u, 0u, NMA_ACT_NONE, 0u,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    CHECK(nma_submit(&dev, &d, &tid) == NMA_OK);
    CHECK(nma_wait(&dev, tid, &cpl, 100u) == NMA_ERR_HW_ERROR);
    CHECK(cpl.status == NMA_CPL_STATUS_ERROR);
    CHECK(cpl.error_code == NMA_HW_ERR_OP);
    CHECK(nma_get_error(&dev, &einfo) == NMA_OK);
    CHECK(einfo.error_code == NMA_HW_ERR_OP);
    CHECK(nma_recover(&dev, 100u) == NMA_OK);

    /* Reset test */
    CHECK(nma_reset(&dev, 1) == NMA_OK);
    CHECK(ctx.reset_count == 1u);
    return 0;
}

static int test_phase10_fifo_ranges(void)
{
    nma_mock_ctx_t ctx;
    nma_hal_t hal;
    nma_dev_t dev;
    nma_config_t cfg;
    nma_desc_t d[2];
    nma_completion_t cpl;
    uint16_t ids[2];
    nma_hal_mock_init(&ctx, &hal, NMA_SPAD_BYTES_512K, 1u);
    nma_config_default(&cfg);
    CHECK(nma_init(&dev, &hal, &cfg) == NMA_OK);
    nma_desc_init_compute(&d[0], NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                          1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    d[1] = d[0];
    CHECK(nma_spad_write32(&dev, 0x4000u, 0x01010101u) == NMA_OK);
    CHECK(nma_spad_write32(&dev, 0x4040u, 0x02020202u) == NMA_OK);
    CHECK(nma_submit_batch(&dev, d, 2u, ids) == NMA_OK);
    CHECK(nma_wait(&dev, ids[1], &cpl, 1000u) == NMA_ERR_BUSY);
    CHECK(dev.sw_cplq_head == 0u);
    nma_desc_set_task_id(&d[0], ids[0]);
    CHECK(nma_submit(&dev, d, NULL) == NMA_ERR_BUSY);
    CHECK(nma_wait(&dev, ids[0], &cpl, 1000u) == NMA_OK && cpl.task_id == ids[0]);
    CHECK(nma_wait(&dev, ids[1], &cpl, 1000u) == NMA_OK && cpl.task_id == ids[1]);
    CHECK(nma_dma_load(&dev, UINT64_MAX - 3u, 0x4000u, 2u, 1000u) == NMA_ERR_RANGE);
    CHECK(nma_dma_store_2d(&dev, 0x4000u, UINT64_MAX - 15u, 4u, 2u, 16u, 16u, 1000u) == NMA_ERR_RANGE);
    nma_desc_init_qdma_1d(&d[0], 0u, UINT64_MAX - 3u, 0x4000u, 2u, 0, 0, 0u, 0u, 0u);
    CHECK(nma_submit(&dev, d, NULL) == NMA_ERR_RANGE);
    nma_config_default(&cfg);
    cfg.cplq_base = 64u;
    CHECK(nma_init(&dev, &hal, &cfg) == NMA_ERR_RANGE);
    CHECK(dev.initialized && dev.cfg.cplq_base == 0x2000u);
    nma_config_default(&cfg);
    cfg.cmdq_external = 1;
    cfg.cmdq_base = 0x100008000ULL;
    CHECK(nma_init(&dev, &hal, &cfg) == NMA_OK);
    CHECK(nma_dma_load(&dev, 0x8000u, 0x4000u, 4u, 1000u) == NMA_ERR_RANGE);
    CHECK(nma_spad_write32(&dev, 0x5000u, 0x8000u) == NMA_OK);
    CHECK(nma_dma_gather(&dev, 0, 0x4000u, 0x5000u, 4u, 1u, 16u, 1000u) == NMA_ERR_RANGE);
    CHECK(nma_spad_write32(&dev, 0x5000u, 0x8001u) == NMA_OK);
    CHECK(nma_dma_gather(&dev, 0, 0x4000u, 0x5000u, 4u, 1u, 16u, 1000u) == NMA_ERR_ALIGN);
    nma_desc_init_qdma_1d(&d[0], 0u, 0x8000u, 0x4000u, 4u, 0, 0, 0u, 0u, 0u);
    CHECK(nma_submit(&dev, d, NULL) == NMA_ERR_RANGE);
    return 0;
}

static int test_golden_math_sanity(void)
{
    uint16_t fa[2] = { 0x3c00u, 0x4000u }; /* 1.0, 2.0 */
    uint16_t fb[2] = { 0x4200u, 0x4400u }; /* 3.0, 4.0 */
    uint16_t ba[2] = { 0x3f80u, 0x4000u }; /* 1.0, 2.0 */
    uint16_t bb[2] = { 0x4040u, 0x4080u }; /* 3.0, 4.0 */
    CHECK(nma_golden_fp16_dot_fp32(fa, fb, 2u) == 0x41300000u); /* 11.0 */
    CHECK(nma_golden_bf16_dot_fp32(ba, bb, 2u) == 0x41300000u); /* 11.0 */
    return 0;
}

int main(void)
{
    if (test_init_and_probe() != 0) return 1;
    if (test_spad_and_dma_boundaries() != 0) return 1;
    if (test_cmdq_wrap_and_vdot() != 0) return 1;
    if (test_timeout_fault_recover_and_cnm_disable() != 0) return 1;
    if (test_phase10_fifo_ranges() != 0) return 1;
    if (test_golden_math_sanity() != 0) return 1;
    printf("PASS: test_driver_mock (all 6 suites)\n");
    return 0;
}
