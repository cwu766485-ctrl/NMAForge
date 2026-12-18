#include "sw_val_common.h"

int sw_val_run_gate7(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    uint32_t rng = seed ^ (case_id * 0x27d4eb2du) ^ 0xa55aa55au;
    uint32_t scenario = case_id % 5u;
    nma_desc_t d;
    nma_completion_t cpl;
    uint16_t tid = 0u;
    uint32_t val = 0u;

    /* Prepare valid operands in SPAD & DDR */
    SW_CHECK_OK(nma_spad_write32(dev, 0x4000u, 0x04030201u));
    SW_CHECK_OK(nma_spad_write32(dev, 0x4040u, 0x08070605u));

    switch (scenario) {
    case 0: {
        /* Init -> Run -> Hard Reset (aresetn pulse) mid-compute -> Re-init -> Golden */
        nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 64u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        nma_dpi_sv_wait_cycles((uint32_t)sw_rand_range(&rng, 6, 30));
        SW_CHECK_OK(nma_reset(dev, 1));
        break;
    }
    case 1: {
        /* SW Abort mid-compute -> Recover -> Golden */
        nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 128u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        nma_dpi_sv_wait_cycles((uint32_t)sw_rand_range(&rng, 8, 25));
        SW_CHECK_OK(nma_recover(dev, 50000u));
        break;
    }
    case 2: {
        /* Random illegal descriptor -> Recover -> Golden */
        nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
        nma_desc_init_compute(&d, (uint8_t)(0xe0u + (sw_prng(&rng) & 0xfu)), 0u,
                              0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK(nma_wait(dev, tid, &cpl, 50000u) == NMA_ERR_HW_ERROR);
        SW_CHECK(cpl.error_code == NMA_HW_ERR_DESC);
        SW_CHECK_OK(nma_recover(dev, 50000u));
        break;
    }
    case 3: {
        /* Random AXI read SLVERR during queued DMA -> Recover -> Golden */
        nma_dpi_sv_set_test_ctrl(0u, 1u, 0u);
        nma_dpi_sv_cfg_axi_slave(0u, 0u, 1u, 0u, 0u, 0u, 0x400 + 4, -1, -1, 2u, 0u);
        nma_desc_init_qdma_1d(&d, 0u, 0x1000u, 0x8000u, 16u, 0, 0, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK(nma_wait(dev, tid, &cpl, 50000u) == NMA_ERR_HW_ERROR);
        nma_dpi_sv_cfg_axi_slave(0u, 0u, 1u, 0u, 0u, 0u, -1, -1, -1, 0u, 0u);
        nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
        SW_CHECK_OK(nma_recover(dev, 50000u));
        break;
    }
    case 4: {
        /* Multi-round Stop / Restart loop */
        uint32_t r;
        nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);
        for (r = 0u; r < 3u; ++r) {
            SW_CHECK_OK(nma_spad_write32(dev, 0x4000u, 0x04030201u));
            SW_CHECK_OK(nma_spad_write32(dev, 0x4040u, 0x08070605u));
            nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                                  1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
            SW_CHECK_OK(nma_submit(dev, &d, &tid));
            SW_CHECK_OK(nma_wait(dev, tid, &cpl, 50000u));
            SW_CHECK(cpl.result == 70u);
            SW_CHECK_OK(nma_recover(dev, 50000u));
        }
        break;
    }
    }

    /* Post-recovery golden check */
    nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);
    SW_CHECK_OK(nma_spad_write32(dev, 0x6000u, 0x04030201u));
    SW_CHECK_OK(nma_spad_write32(dev, 0x6040u, 0x08070605u));
    nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x6000u, 0x6040u, 0u, 0x6080u,
                          1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    SW_CHECK_OK(nma_submit(dev, &d, &tid));
    SW_CHECK_OK(nma_wait(dev, tid, &cpl, 50000u));
    SW_CHECK_OK(nma_spad_read32(dev, 0x6080u, &val));
    SW_CHECK(val == 70u && cpl.result == 70u);
    return 0;
}
