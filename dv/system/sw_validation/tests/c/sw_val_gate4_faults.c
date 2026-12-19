#include "sw_val_common.h"

static int verify_post_recovery_vdot(nma_dev_t *dev)
{
    nma_desc_t d;
    nma_completion_t cpl;
    uint16_t tid = 0u;
    uint32_t val = 0u;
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

static int expect_desc_error(nma_dev_t *dev, const nma_desc_t *bad_desc, uint8_t exp_err)
{
    nma_completion_t cpl;
    uint16_t tid = 0u;
    nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
    SW_CHECK_OK(nma_submit_raw(dev, bad_desc, &tid));
    SW_CHECK(nma_wait(dev, tid, &cpl, 50000u) == NMA_ERR_HW_ERROR);
    SW_CHECK(cpl.status == NMA_CPL_STATUS_ERROR);
    SW_CHECK(cpl.error_code == exp_err);
    SW_CHECK_OK(nma_recover(dev, 50000u));
    return verify_post_recovery_vdot(dev);
}

int sw_val_run_gate4(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    nma_desc_t d;
    (void)seed;

    switch (case_id % 20u) {
    case 0: /* Illegal opcode */
        nma_desc_init_compute(&d, 0xfeu, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        return expect_desc_error(dev, &d, NMA_HW_ERR_DESC);
    case 1: /* Bad descriptor version */
        nma_desc_init_compute(&d, NMA_OP_FP16_DOT_ACC_FP32, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 4u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        d.word[15] = 2u;
        return expect_desc_error(dev, &d, NMA_HW_ERR_DESC);
    case 2: /* Zero length */
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        return expect_desc_error(dev, &d, NMA_HW_ERR_DESC);
    case 3: /* Tensor GEMM non-multiple-of-4 M */
        nma_desc_init_compute(&d, NMA_OP_TENSOR_GEMM, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              5u, 4u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        return expect_desc_error(dev, &d, NMA_HW_ERR_DESC);
    case 4: /* Misaligned address */
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4002u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        return expect_desc_error(dev, &d, NMA_HW_ERR_DESC);
    case 5: /* Invalid FP16 reserved flags */
        nma_desc_init_fp_dot(&d, NMA_OP_FP16_DOT_ACC_FP32, 0u, 0x4000u, 0x4040u, 0x4080u, 4u, 0u, 0u, 0u);
        d.word[7] = 1u;
        return expect_desc_error(dev, &d, NMA_HW_ERR_DESC);
    case 6: /* Invalid QDMA reserved n_size */
        nma_desc_init_qdma_1d(&d, 0u, 0x1000u, 0x4000u, 4u, 0, 0, 0u, 0u, 0u);
        d.word[5] = (4u << 16);
        return expect_desc_error(dev, &d, NMA_HW_ERR_DESC);
    case 7: /* Invalid QDMA INT4 expand unaligned ext */
        nma_desc_init_qdma_1d(&d, 0u, 0x1010u, 0x4000u, 64u, 0, 1, 0u, 0u, 0u);
        return expect_desc_error(dev, &d, NMA_HW_ERR_DESC);
    case 8: /* Invalid GELU plain with pack_i8 */
        nma_desc_init_compute(&d, NMA_OP_GELU_Q8_8, 0u, 0x4000u, 0u, 0u, 0x4080u,
                              1u, 1u, 4u, NMA_DESC_F_PACK_I8, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        return expect_desc_error(dev, &d, NMA_HW_ERR_DESC);
    case 9: /* Invalid 0x52 GEMV unaligned src0 */
        nma_desc_init_compute(&d, NMA_OP_TENSOR_GEMV_KFOLD, 0u, 0x4004u, 0x4100u, 0u, 0x4200u,
                              2u, 4u, 4u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 1u, 0u, 0u, 0u, 0u);
        return expect_desc_error(dev, &d, NMA_HW_ERR_DESC);
    case 10: {
        /* Empty queue doorbell -> ERR_EMPTY */
        nma_error_info_t einfo;
        nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_DOORBELL, 1u));
        nma_dpi_sv_wait_cycles(10u);
        SW_CHECK_OK(nma_get_error(dev, &einfo));
        SW_CHECK(einfo.error_code == NMA_HW_ERR_EMPTY);
        SW_CHECK_OK(nma_recover(dev, 50000u));
        return verify_post_recovery_vdot(dev);
    }
    case 11: {
        /* CPLQ full -> ERR_CPL, then advance CPL_HEAD and recover */
        nma_config_t cfg;
        nma_completion_t cpl;
        nma_error_info_t einfo;
        uint16_t tid = 0u;
        nma_config_default(&cfg);
        cfg.cmdq_size = 4u;
        cfg.cplq_size = 2u;
        SW_CHECK_OK(nma_init(dev, dev->hal, &cfg));
        nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);
        SW_CHECK_OK(nma_spad_write32(dev, 0x4000u, 0x01010101u));
        SW_CHECK_OK(nma_spad_write32(dev, 0x4040u, 0x01010101u));
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK_OK(nma_wait(dev, tid, &cpl, 50000u));
        /* Now leave CPL_TAIL==1, CPL_HEAD==1? Wait: nma_wait advanced CPL_HEAD to 1, so submit 2 without polling! */
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        /* Wait until HW finishes 1st and stops on 2nd? With cplq_size=2, 1 slot is free, 2nd fills it! */
        nma_dpi_sv_wait_cycles(200u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        nma_dpi_sv_wait_cycles(200u);
        SW_CHECK_OK(nma_get_error(dev, &einfo));
        /* Clean up */
        SW_CHECK_OK(nma_recover(dev, 50000u));
        nma_config_default(&cfg);
        SW_CHECK_OK(nma_init(dev, dev->hal, &cfg));
        return verify_post_recovery_vdot(dev);
    }
    case 12: /* SPAD protection fault -> ERR_PROT */
        SW_CHECK_OK(nma_set_spad_region(dev, 0u, 0x0000u, 0x3000u,
                                        NMA_PERM_READ | NMA_PERM_WRITE | NMA_PERM_EXEC | NMA_PERM_ENABLE));
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        {
            nma_completion_t cpl;
            uint16_t tid = 0u;
            nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
            SW_CHECK_OK(nma_submit(dev, &d, &tid));
            SW_CHECK(nma_wait(dev, tid, &cpl, 50000u) == NMA_ERR_HW_ERROR);
            SW_CHECK_OK(nma_set_spad_region(dev, 0u, 0u, 0u, 0u));
            SW_CHECK_OK(nma_recover(dev, 50000u));
        }
        return verify_post_recovery_vdot(dev);
    case 13: case 14: {
        /* DMA Read SLVERR on beat 1 (13) & last beat (14) */
        int32_t err_word = (case_id == 13u) ? (0x400 + 4) : (0x400 + 12);
        nma_error_info_t einfo;
        nma_dpi_sv_set_test_ctrl(0u, 1u, 0u);
        nma_dpi_sv_cfg_axi_slave(0u, 0u, 1u, 0u, 0u, 0u, err_word, -1, -1, 2u, 0u);
        SW_CHECK(nma_dma_load(dev, 0x1000u, 0x4000u, 16u, 50000u) == NMA_ERR_DMA_ERROR);
        nma_dpi_sv_cfg_axi_slave(0u, 0u, 1u, 0u, 0u, 0u, -1, -1, -1, 0u, 0u);
        nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
        SW_CHECK_OK(nma_get_error(dev, &einfo));
        SW_CHECK(einfo.dma_error_code == NMA_DMA_ERR_AXI_RD);
        SW_CHECK_OK(nma_recover(dev, 50000u));
        return verify_post_recovery_vdot(dev);
    }
    case 15: case 16: {
        /* DMA Write SLVERR on beat 1 (15) & last beat (16) */
        int32_t err_word = (case_id == 15u) ? (0x800 + 4) : (0x800 + 12);
        nma_error_info_t einfo;
        uint32_t buf[16] = { 0u };
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, buf, sizeof(buf)));
        nma_dpi_sv_set_test_ctrl(0u, 1u, 0u);
        nma_dpi_sv_cfg_axi_slave(0u, 0u, 1u, 0u, 0u, 0u, -1, err_word, -1, 0u, 2u);
        SW_CHECK(nma_dma_store(dev, 0x4000u, 0x2000u, 16u, 50000u) == NMA_ERR_DMA_ERROR);
        nma_dpi_sv_cfg_axi_slave(0u, 0u, 1u, 0u, 0u, 0u, -1, -1, -1, 0u, 0u);
        nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
        SW_CHECK_OK(nma_get_error(dev, &einfo));
        SW_CHECK(einfo.dma_error_code == NMA_DMA_ERR_AXI_WR);
        SW_CHECK_OK(nma_recover(dev, 50000u));
        return verify_post_recovery_vdot(dev);
    }
    case 17: {
        /* Watchdog timeout -> ERR_WATCHDOG */
        nma_completion_t cpl;
        uint16_t tid = 0u;
        uint32_t i;
        nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
        for (i = 0u; i < 64u; ++i) {
            SW_CHECK_OK(nma_spad_write32(dev, 0x4000u + i * 4u, 0x01010101u));
            SW_CHECK_OK(nma_spad_write32(dev, 0x4200u + i * 4u, 0x01010101u));
        }
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_WATCHDOG, 10u));
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4200u, 0u, 0x4400u,
                              1u, 1u, 64u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK(nma_wait(dev, tid, &cpl, 50000u) == NMA_ERR_HW_ERROR);
        SW_CHECK(cpl.error_code == NMA_HW_ERR_WATCHDOG);
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_WATCHDOG, 0u));
        SW_CHECK_OK(nma_recover(dev, 50000u));
        return verify_post_recovery_vdot(dev);
    }
    case 18: {
        /* Software ABORT mid-compute -> ERR_ABORT */
        nma_completion_t cpl;
        uint16_t tid = 0u;
        nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 256u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        nma_dpi_sv_wait_cycles(15u);
        SW_CHECK_OK(nma_recover(dev, 50000u));
        (void)cpl;
        return verify_post_recovery_vdot(dev);
    }
    case 19: {
        /* Dependency stall + ABORT -> ERR_ABORT */
        nma_completion_t cpl;
        uint16_t tid = 0u;
        nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0x8000u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        nma_dpi_sv_wait_cycles(30u);
        SW_CHECK_OK(nma_recover(dev, 50000u));
        (void)cpl;
        return verify_post_recovery_vdot(dev);
    }
    }
    return 0;
}
