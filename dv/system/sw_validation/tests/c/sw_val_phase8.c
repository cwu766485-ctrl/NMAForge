#include "sw_val_common.h"

int sw_val_run_phase8(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    uint32_t data[32], result[32], val = 0u;
    uint32_t i;
    uint32_t scenario = case_id;
    if (case_id >= 100u) {
        if (case_id % 10u == 0u) scenario = 1u + ((case_id / 10u) & 1u);
        else if (case_id % 10u == 1u) scenario = 0u;
        else if (case_id % 100u == 2u) scenario = 3u + ((case_id / 100u) % 3u);
    }
    for (i = 0; i < 32; ++i) data[i] = sw_prng(&seed);
    nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);
    SW_CHECK(dev->hal->ddr_write(dev->hal->ctx, 0x1000u, data, sizeof(data)) == 0);
    if (scenario == 0u) {
        nma_config_t cfg;
        nma_desc_t desc[3];
        nma_completion_t cpl[3];
        uint16_t tids[3];
        nma_config_default(&cfg);
        cfg.cmdq_external = 1u;
        cfg.cmdq_base = 0x8000u;
        SW_CHECK_OK(nma_init(dev, dev->hal, &cfg));
        if (case_id >= 100u) {
            uint32_t gap = sw_prng(&seed) % 4u;
            nma_dpi_sv_cfg_axi_slave(gap, gap, gap, gap, 1u, seed & 1u, -1, -1, -1, 0u, 0u);
        }
        nma_desc_init_qdma_1d(&desc[0], 0u, 0x1000u, 0x4000u, 32u, 0, 0, 0u, 1u, 0u);
        nma_desc_init_qdma_1d(&desc[1], 0u, 0x2000u, 0x4000u, 32u, 1, 0, 1u, 2u, 1u);
        nma_desc_init_qdma_1d(&desc[2], 0u, 0x2000u, 0x5000u, 32u, 0, 0, 2u, 0u, 2u);
        SW_CHECK_OK(nma_submit_batch(dev, desc, 1u, tids));
        nma_dpi_sv_wait_cycles(50u + (case_id >= 100u ? sw_prng(&seed) % 20u : 0u));
        SW_CHECK_OK(nma_submit_batch(dev, &desc[1], 2u, &tids[1]));
        SW_CHECK_OK(nma_wait_all(dev, 3u, cpl, 20000u));
        SW_CHECK_OK(nma_spad_read(dev, 0x5000u, result, sizeof(result)));
        SW_CHECK(memcmp(data, result, sizeof(data)) == 0);
    } else if (scenario == 1u || scenario == 2u) {
        int store = scenario == 2u;
        uint32_t words = case_id >= 100u ? 4u * (1u + sw_prng(&seed) % 8u) : 32u;
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, data, sizeof(data)));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_DMA_EXT, 0x1000u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_DMA_SPAD, 0x4000u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_DMA_LEN, words));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_DMA_CTRL, NMA_DMA_CTRL_START | (store ? NMA_DMA_CTRL_STORE : 0u)));
        nma_dpi_sv_wait_cycles((store ? 45u : 10u) + (case_id >= 100u ? sw_prng(&seed) % 10u : 0u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_ABORT, 1u));
        nma_dpi_sv_wait_cycles(300u);
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_DMA_STATUS, &val));
        SW_CHECK((val & (NMA_DMA_STATUS_BUSY | NMA_DMA_STATUS_ERROR)) == NMA_DMA_STATUS_ERROR);
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_DMA_ERROR, &val));
        SW_CHECK(val == NMA_DMA_ERR_ABORT);
        SW_CHECK_OK(nma_recover(dev, 20000u));
        SW_CHECK_OK(nma_dma_load(dev, 0x1000u, 0x5000u, 32u, 20000u));
        SW_CHECK_OK(nma_spad_read(dev, 0x5000u, result, sizeof(result)));
        SW_CHECK(memcmp(data, result, sizeof(data)) == 0);
    } else if (scenario < 6u) {
        uint32_t words = 65530u + scenario;
        const uint32_t spad = 0x4000u;
        /* The original full-length regression requires the ASIC capacity.
         * On the smaller FPGA profile, verify rejection before any DMA
         * transaction and then transfer the maximum legal in-range length.
         */
        if ((uint64_t)spad + (uint64_t)words * 4u > dev->caps.spad_bytes) {
            uint32_t read_before, write_before, read_after, write_after;
            SW_CHECK(dev->caps.spad_bytes > spad);
            SW_CHECK_OK(nma_reg_read(dev, NMA_REG_PERF_DMA_READ_BYTES, &read_before));
            SW_CHECK_OK(nma_reg_read(dev, NMA_REG_PERF_DMA_WRITE_BYTES, &write_before));
            SW_CHECK(nma_dma_load(dev, 0u, spad, words, 200000u) == NMA_ERR_RANGE);
            SW_CHECK(nma_dma_store(dev, spad, 0x40000u, words, 200000u) == NMA_ERR_RANGE);
            SW_CHECK_OK(nma_reg_read(dev, NMA_REG_PERF_DMA_READ_BYTES, &read_after));
            SW_CHECK_OK(nma_reg_read(dev, NMA_REG_PERF_DMA_WRITE_BYTES, &write_after));
            SW_CHECK(read_before == read_after && write_before == write_after);
            printf("[PHASE8_SPAD_RANGE] requested_words=%u capacity=%u rejected=2\n", words, dev->caps.spad_bytes);
            words = (dev->caps.spad_bytes - spad) / 4u;
        }
        uint32_t *src = calloc(words, sizeof(*src));
        uint32_t *dst = calloc(words, sizeof(*dst));
        SW_CHECK(src && dst);
        for (i = 0; i < words; ++i) src[i] = sw_prng(&seed);
        SW_CHECK(dev->hal->ddr_write(dev->hal->ctx, 0u, src, words * 4u) == 0);
        SW_CHECK_OK(nma_dma_load(dev, 0u, 0x4000u, words, 200000u));
        SW_CHECK_OK(nma_dma_store(dev, 0x4000u, 0x40000u, words, 200000u));
        SW_CHECK(dev->hal->ddr_read(dev->hal->ctx, 0x40000u, dst, words * 4u) == 0);
        SW_CHECK(memcmp(src, dst, words * 4u) == 0);
        SW_CHECK_OK(nma_spad_read32(dev, spad + (words - 1u) * 4u, &val));
        SW_CHECK(val == src[words - 1u]);
        free(src);
        free(dst);
    } else if (case_id == 6u || case_id == 7u) {
        nma_config_t cfg;
        nma_desc_t desc;
        nma_completion_t cpl;
        uint16_t tid;
        nma_config_default(&cfg);
        if (case_id == 6u) {
            cfg.cmdq_external = 1u;
            cfg.cmdq_base = 0x8000u;
        }
        SW_CHECK_OK(nma_init(dev, dev->hal, &cfg));
        nma_desc_init_compute(&desc, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u,
                              case_id == 7u ? 0x8000u : 0u, 0u, 0u);
        if (case_id == 6u) {
            nma_dpi_sv_set_test_ctrl(0u, 1u, 1u);
            nma_dpi_sv_cfg_axi_slave(0u, 0u, 0u, 0u, 0u, 0u, -1, -1, 0, 2u, 0u);
        }
        uint64_t start = dev->hal->get_time(dev->hal->ctx);
        SW_CHECK_OK(nma_submit(dev, &desc, &tid));
        SW_CHECK(nma_wait(dev, case_id == 6u ? 0u : tid, &cpl, 100000u) == NMA_ERR_HW_ERROR);
        SW_CHECK(cpl.status == NMA_CPL_STATUS_ERROR);
        SW_CHECK(cpl.error_code == (case_id == 6u ? NMA_HW_ERR_FETCH : NMA_HW_ERR_DEPENDENCY));
        if (case_id == 7u) {
            uint64_t elapsed = dev->hal->get_time(dev->hal->ctx) - start;
            SW_CHECK(elapsed >= 65535u && elapsed < 67536u);
        }
        nma_dpi_sv_cfg_axi_slave(0u, 0u, 0u, 0u, 0u, 0u, -1, -1, -1, 0u, 0u);
        nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);
        SW_CHECK_OK(nma_recover(dev, 20000u));
    } else if (case_id == 8u) {
        nma_config_t cfg;
        nma_desc_t desc[3];
        nma_completion_t cpl[3];
        uint16_t tids[3];
        nma_config_default(&cfg);
        cfg.cplq_size = 2;
        SW_CHECK_OK(nma_init(dev, dev->hal, &cfg));
        SW_CHECK_OK(nma_spad_write32(dev, 0x4000u, 0x01020304u));
        SW_CHECK_OK(nma_spad_write32(dev, 0x4040u, 0x01010101u));
        for (i = 0; i < 3; ++i)
            nma_desc_init_compute(&desc[i], NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u + i * 4u,
                                  1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit_batch(dev, desc, 3u, tids));
        nma_dpi_sv_wait_cycles(200u);
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_QUEUE_STATUS, &val));
        SW_CHECK(val & NMA_QUEUE_STATUS_CPL_FULL);
        SW_CHECK_OK(nma_wait_all(dev, 3u, cpl, 20000u));
        for (i = 0; i < 3; ++i) SW_CHECK(cpl[i].task_id == tids[i] && cpl[i].result == 10u);
    } else if (case_id == 9u) {
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_DMA_EXT, 0x1000u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_DMA_SPAD, 0x4000u));
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_DMA_LEN, 1024u));
        nma_dpi_sv_cfg_axi_slave(0u, 0u, 3u, 0u, 0u, 0u, -1, -1, -1, 0u, 0u);
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_DMA_CTRL, NMA_DMA_CTRL_START));
        nma_dpi_sv_wait_cycles(20u);
        SW_CHECK_OK(nma_reg_write(dev, NMA_REG_ABORT, 1u));
        nma_dpi_sv_wait_cycles(1000u);
        SW_CHECK_OK(nma_reg_read(dev, NMA_REG_DMA_ERROR, &val));
        SW_CHECK(val == NMA_DMA_ERR_ABORT);
        SW_CHECK_OK(nma_recover(dev, 20000u));
    } else {
        uint32_t src[512], dst[512];
        uint32_t words = case_id < 100u ? 1u + ((case_id - 10u) % 15u) :
                         1u + sw_prng(&seed) % 512u;
        uint32_t addr = 0x1000u - 4u * (1u + (case_id < 100u ? (case_id - 10u) / 15u : sw_prng(&seed) % 32u));
        uint32_t gap = case_id < 100u ? case_id % 4u : sw_prng(&seed) % 4u;
        uint32_t spad = 0x8000u + 4u * (case_id % 4u);
        uint32_t out_addr = 0x3000u + (addr & 15u);
        for (i = 0; i < words; ++i) src[i] = sw_prng(&seed);
        SW_CHECK(dev->hal->ddr_write(dev->hal->ctx, addr, src, words * 4u) == 0);
        SW_CHECK_OK(nma_spad_write32(dev, spad - 4u, 0xa55a1122u));
        SW_CHECK_OK(nma_spad_write32(dev, spad + words * 4u, 0x1122a55au));
        nma_dpi_sv_cfg_axi_slave(gap, gap, gap, gap, case_id >= 100u, case_id & 1u, -1, -1, -1, 0u, 0u);
        if (case_id & 1u) {
            nma_config_t cfg;
            nma_desc_t desc[2];
            nma_completion_t cpl[2];
            uint16_t tids[2];
            nma_config_default(&cfg);
            cfg.cmdq_external = 1u;
            cfg.cmdq_base = 0x10000u;
            cfg.event_on_complete = (uint8_t)((case_id >> 1u) & 1u);
            cfg.cmdq_size = 4u;
            cfg.cplq_size = 4u;
            SW_CHECK_OK(nma_init(dev, dev->hal, &cfg));
            nma_desc_init_qdma_1d(&desc[0], 0u, addr, spad, (uint16_t)words, 0, 0, 0u, 1u, 0u);
            nma_desc_init_qdma_1d(&desc[1], 0u, out_addr, spad, (uint16_t)words, 1, 0, 1u, 0u, 1u);
            SW_CHECK_OK(nma_submit_batch(dev, desc, 2u, tids));
            SW_CHECK_OK(nma_wait_all(dev, 2u, cpl, 50000u));
            SW_CHECK(cpl[0].task_id == tids[0] && cpl[1].task_id == tids[1]);
        } else {
            SW_CHECK_OK(nma_dma_load(dev, addr, spad, words, 50000u));
            SW_CHECK_OK(nma_dma_store(dev, spad, out_addr, words, 50000u));
        }
        SW_CHECK(dev->hal->ddr_read(dev->hal->ctx, out_addr, dst, words * 4u) == 0);
        SW_CHECK(memcmp(src, dst, words * 4u) == 0);
        SW_CHECK_OK(nma_spad_read32(dev, spad - 4u, &val)); SW_CHECK(val == 0xa55a1122u);
        SW_CHECK_OK(nma_spad_read32(dev, spad + words * 4u, &val)); SW_CHECK(val == 0x1122a55au);
    }
    /* The compute/SPAD scoreboard also gets a real read/check after the DMA. */
    {
        nma_desc_t desc;
        nma_completion_t cpl;
        uint16_t tid;
        SW_CHECK_OK(nma_spad_write32(dev, 0x4000u, 0x01020304u));
        SW_CHECK_OK(nma_spad_write32(dev, 0x4040u, 0x01010101u));
        nma_desc_init_compute(&desc, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &desc, &tid));
        SW_CHECK_OK(nma_wait(dev, tid, &cpl, 20000u));
        SW_CHECK(cpl.result == 10u);
    }
    return 0;
}
