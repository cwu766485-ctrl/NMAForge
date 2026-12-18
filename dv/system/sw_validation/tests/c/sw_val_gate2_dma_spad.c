#include "sw_val_common.h"

static int run_dma_1d_roundtrip(nma_dev_t *dev, uint64_t ext_in, uint64_t ext_out,
                                uint32_t spad_addr, uint32_t words)
{
    uint32_t buf_in[256], buf_out[256];
    uint32_t i;
    SW_CHECK(words <= 256u);
    for (i = 0u; i < words; ++i) {
        buf_in[i] = 0xa5000000u ^ (i * 0x01010101u) ^ spad_addr;
        buf_out[i] = 0u;
    }
    SW_CHECK(dev->hal->ddr_write(dev->hal->ctx, ext_in, buf_in, words * 4u) == 0);
    SW_CHECK_OK(nma_dma_load(dev, ext_in, spad_addr, words, 100000u));
    SW_CHECK_OK(nma_dma_store(dev, spad_addr, ext_out, words, 100000u));
    SW_CHECK(dev->hal->ddr_read(dev->hal->ctx, ext_out, buf_out, words * 4u) == 0);
    SW_CHECK(memcmp(buf_in, buf_out, words * 4u) == 0);
    return 0;
}

int sw_val_run_gate2(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    (void)seed;
    nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);

    switch (case_id % 25u) {
    case 0: return run_dma_1d_roundtrip(dev, 0x1000u, 0x2000u, 0x4000u, 1u);
    case 1: return run_dma_1d_roundtrip(dev, 0x1004u, 0x2004u, 0x4004u, 3u);
    case 2: return run_dma_1d_roundtrip(dev, 0x1008u, 0x2008u, 0x4008u, 7u);
    case 3: return run_dma_1d_roundtrip(dev, 0x1000u, 0x2000u, 0x4000u, 64u);   /* 16-beat */
    case 4: return run_dma_1d_roundtrip(dev, 0x1000u, 0x2000u, 0x4000u, 128u);  /* 32-beat / 2 bursts */
    case 5: return run_dma_1d_roundtrip(dev, 0x1000u, 0x2000u, 0x4000u, 256u);  /* 1 KiB */
    case 6: return run_dma_1d_roundtrip(dev, 0x0fc0u, 0x2fc0u, 0x4000u, 32u);   /* 4KiB boundary */
    case 7: return run_dma_1d_roundtrip(dev, 0x100001000ULL, 0x100002000ULL, 0x4000u, 16u); /* 64-bit ext */
    case 8: {
        /* 2D strided load & store */
        uint32_t ext[64], out[64];
        uint32_t r, c;
        for (r = 0u; r < 4u; ++r)
            for (c = 0u; c < 8u; ++c)
                ext[r * 8u + c] = 0x55000000u + r * 16u + c;
        memset(out, 0, sizeof(out));
        SW_CHECK(dev->hal->ddr_write(dev->hal->ctx, 0x1000u, ext, 32u * 4u) == 0);
        SW_CHECK_OK(nma_dma_load_2d(dev, 0x1000u, 0x8000u, 4u, 4u, 32u, 16u, 100000u));
        SW_CHECK_OK(nma_dma_store_2d(dev, 0x8000u, 0x2000u, 4u, 4u, 16u, 16u, 100000u));
        SW_CHECK(dev->hal->ddr_read(dev->hal->ctx, 0x2000u, out, 16u * 4u) == 0);
        for (r = 0u; r < 4u; ++r)
            for (c = 0u; c < 4u; ++c)
                SW_CHECK(out[r * 4u + c] == ext[r * 8u + c]);
        break;
    }
    case 9: {
        /* DMA gather: index table holds absolute 32-bit external byte addresses */
        uint32_t ext[32], out[16];
        uint32_t idx[4] = { 0x1000u, 0x1018u, 0x1008u, 0x1030u };
        uint32_t i;
        for (i = 0u; i < 32u; ++i) ext[i] = 0x77000000u + i;
        SW_CHECK(dev->hal->ddr_write(dev->hal->ctx, 0x1000u, ext, sizeof(ext)) == 0);
        SW_CHECK_OK(nma_spad_write(dev, 0x5000u, idx, sizeof(idx)));
        SW_CHECK_OK(nma_dma_gather(dev, 0x1000u, 0x8000u, 0x5000u, 2u, 4u, 8u, 100000u));
        SW_CHECK_OK(nma_spad_read(dev, 0x8000u, out, 8u * 4u));
        SW_CHECK(out[0] == ext[0] && out[1] == ext[1]);
        SW_CHECK(out[2] == ext[6] && out[3] == ext[7]);
        SW_CHECK(out[4] == ext[2] && out[5] == ext[3]);
        SW_CHECK(out[6] == ext[12] && out[7] == ext[13]);
        break;
    }
    case 10: case 11: {
        /* Queued DMA 0x60 1D load & store */
        uint32_t src[32], dst[32];
        nma_desc_t d[2];
        nma_completion_t cpls[2];
        uint16_t tids[2];
        uint32_t i;
        uint32_t words = (case_id == 10u) ? 16u : 32u;
        for (i = 0u; i < words; ++i) { src[i] = 0x33000000u + i; dst[i] = 0u; }
        SW_CHECK(dev->hal->ddr_write(dev->hal->ctx, 0x100003000ULL, src, words * 4u) == 0);
        nma_desc_init_qdma_1d(&d[0], 0u, 0x100003000ULL, 0x8000u, (uint16_t)words, 0, 0, 0u, 1u, 0u);
        nma_desc_init_qdma_1d(&d[1], 0u, 0x100004000ULL, 0x8000u, (uint16_t)words, 1, 0, 1u, 0u, 1u);
        SW_CHECK_OK(nma_submit_batch(dev, d, 2u, tids));
        SW_CHECK_OK(nma_wait_all(dev, 2u, cpls, 100000u));
        SW_CHECK(dev->hal->ddr_read(dev->hal->ctx, 0x100004000ULL, dst, words * 4u) == 0);
        SW_CHECK(memcmp(src, dst, words * 4u) == 0);
        break;
    }
    case 12: {
        /* Queued DMA 0x60 1D load & store with 64-bit external address and 4KiB crossing */
        uint32_t ext[64], out[64];
        nma_desc_t d[2];
        nma_completion_t cpls[2];
        uint16_t tids[2];
        uint32_t i;
        for (i = 0u; i < 64u; ++i) { ext[i] = 0x99000000u + i; out[i] = 0u; }
        SW_CHECK(dev->hal->ddr_write(dev->hal->ctx, 0x100002fc0ULL, ext, sizeof(ext)) == 0);
        nma_desc_init_qdma_1d(&d[0], 0u, 0x100002fc0ULL, 0x8000u, 64u, 0, 0, 0u, 1u, 0u);
        nma_desc_init_qdma_1d(&d[1], 0u, 0x100004fc0ULL, 0x8000u, 64u, 1, 0, 1u, 0u, 1u);
        SW_CHECK_OK(nma_submit_batch(dev, d, 2u, tids));
        SW_CHECK_OK(nma_wait_all(dev, 2u, cpls, 100000u));
        SW_CHECK(dev->hal->ddr_read(dev->hal->ctx, 0x100004fc0ULL, out, sizeof(out)) == 0);
        SW_CHECK(memcmp(ext, out, sizeof(ext)) == 0);
        break;
    }
    case 13: {
        /* Queued DMA 0x60 INT4 block-exponent expansion (flags[1]) */
        uint32_t sb[64];
        uint8_t exp_bytes[480], got_bytes[480];
        nma_desc_t d;
        nma_completion_t cpl;
        uint16_t tid = 0u;
        uint32_t i;
        for (i = 0u; i < 4u; ++i) sb[i] = 0x10210120u; /* shifts 0,2,1,0,1,2,0,1 */
        for (i = 4u; i < 64u; ++i) sb[i] = 0x12345678u + i * 0x01010101u;
        nma_golden_expand_i4_superblock(sb, exp_bytes);
        SW_CHECK(dev->hal->ddr_write(dev->hal->ctx, 0x5000u, sb, sizeof(sb)) == 0);
        nma_desc_init_qdma_1d(&d, 0u, 0x5000u, 0x8000u, 64u, 0, 1, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK_OK(nma_wait(dev, tid, &cpl, 100000u));
        SW_CHECK_OK(nma_spad_read(dev, 0x8000u, got_bytes, sizeof(got_bytes)));
        SW_CHECK(memcmp(exp_bytes, got_bytes, sizeof(exp_bytes)) == 0);
        break;
    }
    case 14: case 15: case 16: case 17: {
        /* 4-bank SPAD addressing & neighbor integrity (banks 0..3) */
        uint32_t bank = case_id - 14u;
        uint32_t base = 0x10000u + bank * 4u;
        uint32_t guard_pre = 0xdead0000u + bank;
        uint32_t guard_post = 0xbeef0000u + bank;
        uint32_t val = 0u;
        SW_CHECK_OK(nma_spad_write32(dev, base - 4u, guard_pre));
        SW_CHECK_OK(nma_spad_write32(dev, base + 4u, guard_post));
        SW_CHECK_OK(nma_spad_write32(dev, base, 0xcafe0000u + bank));
        SW_CHECK_OK(nma_spad_read32(dev, base - 4u, &val)); SW_CHECK(val == guard_pre);
        SW_CHECK_OK(nma_spad_read32(dev, base, &val));      SW_CHECK(val == 0xcafe0000u + bank);
        SW_CHECK_OK(nma_spad_read32(dev, base + 4u, &val)); SW_CHECK(val == guard_post);
        break;
    }
    case 18: {
        /* Last word of 512 KiB SPAD */
        uint32_t last_addr = dev->caps.spad_bytes - 4u;
        uint32_t val = 0u;
        SW_CHECK_OK(nma_spad_write32(dev, last_addr, 0x5120cafeu));
        SW_CHECK_OK(nma_spad_read32(dev, last_addr, &val));
        SW_CHECK(val == 0x5120cafeu);
        break;
    }
    case 19: {
        /* SPAD protection allow case: R0 covers CMDQ+CPLQ+data */
        nma_desc_t d;
        nma_completion_t cpl;
        uint16_t tid = 0u;
        nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);
        SW_CHECK_OK(nma_set_spad_region(dev, 0u, 0x0000u, 0x9000u,
                                        NMA_PERM_READ | NMA_PERM_WRITE | NMA_PERM_EXEC | NMA_PERM_ENABLE));
        SW_CHECK_OK(nma_spad_write32(dev, 0x4000u, 0x01020304u));
        SW_CHECK_OK(nma_spad_write32(dev, 0x4040u, 0x01010101u));
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK_OK(nma_wait(dev, tid, &cpl, 50000u));
        SW_CHECK(cpl.result == 10u);
        SW_CHECK_OK(nma_set_spad_region(dev, 0u, 0u, 0u, 0u));
        break;
    }
    case 20: {
        /* SPAD protection deny on compute dst (read-only region) */
        nma_desc_t d;
        nma_completion_t cpl;
        uint16_t tid = 0u;
        nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
        SW_CHECK_OK(nma_spad_write32(dev, 0x4000u, 0x01020304u));
        SW_CHECK_OK(nma_spad_write32(dev, 0x4040u, 0x01010101u));
        /* R0: CMDQ+CPLQ RWX, R1: 0x4000..0x4080 RO, 0x4080 denied */
        SW_CHECK_OK(nma_set_spad_region(dev, 0u, 0x0000u, 0x3000u,
                                        NMA_PERM_READ | NMA_PERM_WRITE | NMA_PERM_EXEC | NMA_PERM_ENABLE));
        SW_CHECK_OK(nma_set_spad_region(dev, 1u, 0x4000u, 0x4080u,
                                        NMA_PERM_READ | NMA_PERM_ENABLE));
        nma_desc_init_compute(&d, NMA_OP_VDOT_INT8, 0u, 0x4000u, 0x4040u, 0u, 0x4080u,
                              1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
        SW_CHECK_OK(nma_submit(dev, &d, &tid));
        SW_CHECK(nma_wait(dev, tid, &cpl, 50000u) == NMA_ERR_HW_ERROR);
        SW_CHECK_OK(nma_set_spad_region(dev, 0u, 0u, 0u, 0u));
        SW_CHECK_OK(nma_set_spad_region(dev, 1u, 0u, 0u, 0u));
        SW_CHECK_OK(nma_recover(dev, 50000u));
        break;
    }
    case 21: {
        /* SPAD protection deny on DMA load */
        uint32_t src[4] = {1u, 2u, 3u, 4u};
        SW_CHECK(dev->hal->ddr_write(dev->hal->ctx, 0x1000u, src, sizeof(src)) == 0);
        SW_CHECK_OK(nma_set_spad_region(dev, 0u, 0x0000u, 0x4000u,
                                        NMA_PERM_READ | NMA_PERM_WRITE | NMA_PERM_ENABLE));
        SW_CHECK(nma_dma_load(dev, 0x1000u, 0x8000u, 4u, 50000u) == NMA_ERR_DMA_ERROR);
        SW_CHECK_OK(nma_set_spad_region(dev, 0u, 0u, 0u, 0u));
        SW_CHECK_OK(nma_recover(dev, 50000u));
        break;
    }
    case 22: {
        /* DMA read/write with AXI4 backpressure */
        nma_dpi_sv_cfg_axi_slave(2u, 2u, 2u, 2u, 1u, 0u, -1, -1, -1, 0u, 0u);
        int rc = run_dma_1d_roundtrip(dev, 0x1000u, 0x2000u, 0x4000u, 32u);
        nma_dpi_sv_cfg_axi_slave(0u, 0u, 1u, 0u, 0u, 0u, -1, -1, -1, 0u, 0u);
        return rc;
    }
    case 23: {
        /* DMA read with OoO read responses */
        nma_dpi_sv_cfg_axi_slave(0u, 0u, 1u, 0u, 0u, 1u, -1, -1, -1, 0u, 0u);
        int rc = run_dma_1d_roundtrip(dev, 0x1000u, 0x2000u, 0x4000u, 128u);
        nma_dpi_sv_cfg_axi_slave(0u, 0u, 1u, 0u, 0u, 0u, -1, -1, -1, 0u, 0u);
        return rc;
    }
    case 24: {
        /* Neighbor data corruption check across DMA load */
        uint32_t sentinel = 0x11223344u;
        uint32_t val = 0u;
        SW_CHECK_OK(nma_spad_write32(dev, 0x7ffcu, sentinel));
        SW_CHECK_OK(nma_spad_write32(dev, 0x8040u, sentinel));
        if (run_dma_1d_roundtrip(dev, 0x1000u, 0x2000u, 0x8000u, 16u) != 0)
            return 1;
        SW_CHECK_OK(nma_spad_read32(dev, 0x7ffcu, &val)); SW_CHECK(val == sentinel);
        SW_CHECK_OK(nma_spad_read32(dev, 0x8040u, &val)); SW_CHECK(val == sentinel);
        break;
    }
    }
    return 0;
}
