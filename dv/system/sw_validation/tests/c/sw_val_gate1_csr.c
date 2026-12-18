#include "sw_val_common.h"

int sw_val_run_gate1(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    uint32_t val = 0u;
    (void)seed;

    nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);

    switch (case_id % 15u) {
    case 0: {
        nma_caps_t caps;
        SW_CHECK_OK(nma_probe(dev, &caps));
        SW_CHECK(caps.version == NMA_VERSION_A10);
        SW_CHECK(caps.abi_info == 0x10400407u);
        SW_CHECK(caps.cap == 0x001fff17u);
        SW_CHECK(caps.cap2 == 0x00000fffu);
        SW_CHECK(caps.spad_bytes == NMA_SPAD_BYTES_512K);
        SW_CHECK(caps.has_cnm == 1u && caps.has_qdma == 1u &&
                 caps.has_bf16 == 1u && caps.has_fp16 == 1u &&
                 caps.has_gemm_acc == 1u && caps.has_int4_expand == 1u);
        break;
    }
    case 1: {
        static const uint32_t rw_regs[] = {
            NMA_REG_OP, NMA_REG_SRC0, NMA_REG_SRC1, NMA_REG_DST,
            NMA_REG_LENGTH, NMA_REG_M, NMA_REG_N, NMA_REG_K,
            NMA_REG_BIAS_BASE, NMA_REG_WATCHDOG
        };
        uint32_t i;
        for (i = 0u; i < sizeof(rw_regs) / sizeof(rw_regs[0]); ++i) {
            uint32_t pat = (rw_regs[i] == NMA_REG_OP) ? 0x51u :
                           (rw_regs[i] == NMA_REG_LENGTH || rw_regs[i] == NMA_REG_M ||
                            rw_regs[i] == NMA_REG_N || rw_regs[i] == NMA_REG_K) ? (0x1234u + i) :
                           (0xa5a50000u + i * 0x1111u);
            SW_CHECK_OK(nma_reg_write(dev, rw_regs[i], pat));
            SW_CHECK_OK(nma_reg_read(dev, rw_regs[i], &val));
            SW_CHECK(val == pat);
        }
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_QUANT, 0x45u));
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_QUANT, &val));
        SW_CHECK(val == 0x45u);
        break;
    }
    case 2: {
        static const uint32_t ro_regs[] = {
            NMA_REG_VERSION, NMA_REG_CAP, NMA_REG_CAP2, NMA_REG_ABI_INFO,
            NMA_REG_SPAD_INFO, NMA_REG_ERROR_INFO, NMA_REG_QUEUE_STATUS,
            NMA_REG_RESULT, NMA_REG_ERROR
        };
        uint32_t i;
        nma_dpi_sv_set_test_ctrl(1u, 0u, 0u);
        for (i = 0u; i < sizeof(ro_regs) / sizeof(ro_regs[0]); ++i) {
            uint32_t before = 0u, after = 0u;
            SW_CHECK_OK(nma_reg_read(dev, ro_regs[i], &before));
            SW_CHECK(nma_reg_write(dev, ro_regs[i], 0xdeadbeefu) == NMA_ERR_BUS);
            SW_CHECK_OK(nma_reg_read(dev, ro_regs[i], &after));
            SW_CHECK(before == after);
        }
        nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
        break;
    }
    case 3: {
        static const uint32_t unmapped[] = { 0x04cu, 0x07cu, 0x1b4u, 0x1fcu, 0x200u };
        uint32_t i;
        nma_dpi_sv_set_test_ctrl(1u, 0u, 0u);
        for (i = 0u; i < sizeof(unmapped) / sizeof(unmapped[0]); ++i) {
            SW_CHECK(nma_reg_read(dev, unmapped[i], &val) == NMA_ERR_BUS);
            SW_CHECK(nma_reg_write(dev, unmapped[i], 0u) == NMA_ERR_BUS);
        }
        nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
        break;
    }
    case 4: {
        nma_dpi_sv_set_test_ctrl(1u, 0u, 0u);
        SW_CHECK(nma_reg_read(dev, 0x002u, &val) == NMA_ERR_ALIGN);
        SW_CHECK(nma_reg_write(dev, 0x00cu + 1u, 0u) == NMA_ERR_ALIGN);
        SW_CHECK(nma_spad_write32(dev, 2u, 0u) == NMA_ERR_ALIGN);
        SW_CHECK(nma_spad_write32(dev, dev->caps.spad_bytes, 0u) == NMA_ERR_RANGE);
        nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
        break;
    }
    case 5: {
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_QUEUE_STATUS, &val));
        SW_CHECK((val & NMA_QUEUE_STATUS_CMD_EMPTY) != 0u);
        SW_CHECK((val & NMA_QUEUE_STATUS_CPL_EMPTY) != 0u);
        SW_CHECK((val & NMA_QUEUE_STATUS_CPL_FULL) == 0u);
        SW_CHECK((val & NMA_QUEUE_STATUS_BUSY) == 0u);
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_CMD_TAIL, 1u));
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_QUEUE_STATUS, &val));
        SW_CHECK((val & NMA_QUEUE_STATUS_CMD_EMPTY) == 0u);
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_CMD_TAIL, 0u));
        break;
    }
    case 6: {
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_DMA_EXT, 0x12345678u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_DMA_EXT_HI, 0x00000001u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_DMA_CFG, NMA_DMA_CFG_RD_OUTSTANDING(3u) | NMA_DMA_CFG_GATHER));
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_DMA_CFG, &val));
        SW_CHECK((val & NMA_DMA_CFG_WIDE128) != 0u);
        SW_CHECK((val & NMA_DMA_CFG_GATHER) != 0u);
        SW_CHECK(((val >> 8) & 7u) == 3u);
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_DMA_CFG, NMA_DMA_CFG_RD_OUTSTANDING(4u)));
        break;
    }
    case 7: {
        uint32_t r;
        for (r = 0u; r < 4u; ++r) {
            SW_CHECK_OK(nma_set_spad_region(dev, r, 0x1000u * r, 0x1000u * (r + 1u), 0x0bu));
            SW_CHECK_OK(nma_reg_read(dev, NMA_REG_R0_BASE + r * 12u, &val));
            SW_CHECK(val == 0x1000u * r);
            SW_CHECK_OK(nma_reg_read(dev, NMA_REG_R0_LIMIT + r * 12u, &val));
            SW_CHECK(val == 0x1000u * (r + 1u));
            SW_CHECK_OK(nma_reg_read(dev, NMA_REG_R0_PERM + r * 12u, &val));
            SW_CHECK(val == 0x0bu);
            SW_CHECK_OK(nma_set_spad_region(dev, r, 0u, 0u, 0u));
        }
        break;
    }
    case 8: {
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_TILE_COUNT, 4u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_TILE_EXT_IN, 0x2000u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_TILE_EXT_IN_HI, 0x1u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_TILE_EXT_OUT, 0x4000u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_TILE_EXT_OUT_HI, 0x2u));
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_TILE_EXT_IN_HI, &val));
        SW_CHECK(val == 0x1u);
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_TILE_EXT_OUT_HI, &val));
        SW_CHECK(val == 0x2u);
        break;
    }
    case 9: {
        nma_perf_counters_t perf;
        SW_CHECK_OK(nma_perf_clear(dev));
        SW_CHECK_OK(nma_perf_read(dev, &perf));
        SW_CHECK(perf.matrix_cycles == 0u && perf.dma_read_bytes == 0u);
        break;
    }
    case 10: {
        nma_desc_t d;
        nma_completion_t cpl;
        uint16_t tid = 0u;
        uint32_t irq_v = 0u;
        nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);
        SW_CHECK_OK(nma_spad_write32(dev, 0x4000u, 0x01010101u));
        SW_CHECK_OK(nma_spad_write32(dev, 0x4040u, 0x02020202u));
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK_OK(nma_wait(dev, tid, &cpl, 50000u));
        SW_CHECK(cpl.result == 8u);
        nma_dpi_sv_get_irq(&irq_v);
        SW_CHECK(irq_v == 1u);
        SW_CHECK_OK(nma_irq_ack(dev));
        nma_dpi_sv_get_irq(&irq_v);
        SW_CHECK(irq_v == 0u);
        break;
    }
    case 11: {
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_CTRL, NMA_CTRL_IRQ_ENABLE));
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_IRQ_ENABLE, &val));
        SW_CHECK(val == 1u);
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_STATUS, NMA_STATUS_DONE | NMA_STATUS_ERROR));
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_STATUS, &val));
        SW_CHECK((val & (NMA_STATUS_DONE | NMA_STATUS_ERROR)) == 0u);
        break;
    }
    case 12: {
        nma_desc_t d;
        nma_completion_t cpl;
        uint16_t tid = 0u;
        uint32_t i;
        nma_dpi_sv_set_test_ctrl(1u, 0u, 1u);
        for (i = 0u; i < 64u; ++i) {
            SW_CHECK_OK(nma_spad_write32(dev, 0x4000u + i * 4u, 0x01010101u));
            SW_CHECK_OK(nma_spad_write32(dev, 0x4200u + i * 4u, 0x01010101u));
        }
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4200u, 0u, 0x4400u,
                              1u, 1u, 64u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        /* While busy, OP write must fail with SLVERR, while CPL_HEAD write succeeds */
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_STATUS, &val));
        if (val & NMA_STATUS_BUSY) {
            SW_CHECK(nma_reg_write(dev, NMA_REG_OP, 0x10u) == NMA_ERR_BUS);
            SW_CHECK_OK(nma_reg_write(dev, NMA_REG_CPL_HEAD, dev->sw_cplq_head));
        }
        SW_CHECK_OK(nma_wait(dev, tid, &cpl, 50000u));
        nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
        break;
    }
    case 13: {
        /* Direct mode via CTRL[0] */
        nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);
        SW_CHECK_OK(nma_spad_write32(dev, 0x4000u, 0x04030201u));
        SW_CHECK_OK(nma_spad_write32(dev, 0x4040u, 0x08070605u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_OP, NMA_OP_VDOT_INT8));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_SRC0, 0x4000u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_SRC1, 0x4040u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_DST, 0x4080u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_LENGTH, 1u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_QUANT, 0u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_POST_CTRL, 0u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_CTRL, NMA_CTRL_DIRECT_START | NMA_CTRL_IRQ_ENABLE));
        for (;;) {
            SW_CHECK_OK(nma_reg_read(dev, NMA_REG_STATUS, &val));
            if (val & NMA_STATUS_DONE)
                break;
            nma_dpi_sv_wait_cycles(4u);
        }
        SW_CHECK((val & NMA_STATUS_ERROR) == 0u);
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_RESULT, &val));
        SW_CHECK(val == 70u);
        break;
    }
    case 14: {
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_WATCHDOG, 0x12345u));
        SW_CHECK_OK(nma_reset(dev, 1));
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_WATCHDOG, &val));
        SW_CHECK(val == 0u);
        break;
    }
    }
    return 0;
}
