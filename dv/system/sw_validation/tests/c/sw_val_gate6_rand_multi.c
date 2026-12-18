#include "sw_val_common.h"

int sw_val_run_gate6(nma_dev_t *dev, uint32_t seed, uint32_t case_id)
{
    uint32_t rng = seed ^ (case_id * 0x85ebca6bu) ^ 0xc3c3c3c3u;
    nma_config_t cfg;
    nma_desc_t batch[6];
    nma_completion_t cpls[6];
    uint16_t tids[6];
    uint32_t i;
    int event_on_complete = (case_id & 1u) != 0u;
    uint32_t ar_gap = sw_prng(&rng) % 3u;
    uint32_t aw_gap = sw_prng(&rng) % 3u;
    uint32_t r_gap  = sw_prng(&rng) % 3u;
    uint32_t w_gap  = sw_prng(&rng) % 3u;
    uint32_t ooo    = (sw_prng(&rng) & 1u);

    /* Configure external DDR CMDQ + small ring to force wrap & live CMD_TAIL append without SPAD conflict */
    nma_config_default(&cfg);
    cfg.cmdq_external = 1u;
    cfg.cmdq_base = 0x100008000ULL;
    cfg.cmdq_size = 8u;
    cfg.cplq_size = 8u;
    cfg.event_on_complete = event_on_complete ? 1u : 0u;
    SW_CHECK_OK(nma_init(dev, dev->hal, &cfg));

    nma_dpi_sv_set_test_ctrl(0u, 0u, 1u);
    nma_dpi_sv_cfg_axi_slave(ar_gap, aw_gap, r_gap, w_gap, 1u, ooo, -1, -1, -1, 0u, 0u);

    /* Prepare data for 4 concurrent engines + queued DMA 0x60:
     * 0: QDMA 0x60 load 16 words DDR 0x1000 -> SPAD 0x8000 (sig=1)
     * 1: Matrix 0x30 4x4x4 GEMM on 0x4000/0x4100 -> 0x4200 (sig=2)
     * 2: CNM 0x20 VDOT on 0x4400/0x4500 -> 0x4600 (sig=4)
     * 3: FP16 0x51 dot on 0x4800/0x4900 -> 0x4a00 (sig=8)
     * 4: SFU 0x34 Residual on 0x4200 + 0x4600 -> 0x4c00 (wait=2|4, clear=2|4, sig=16)
     * 5: QDMA 0x60 store 16 words SPAD 0x8000 -> DDR 0x2000 (wait=1, clear=1)
     */
    {
        uint32_t dma_src[16], dma_dst[16];
        int8_t a4[16], b4[16], cnm_a[16], cnm_b[16];
        uint32_t at4[4], bt4[4];
        int32_t gemm_exp[16], res_exp[4], res_got[4];
        uint16_t fa[4] = { 0x3c00u, 0x4000u, 0x4200u, 0x4400u };
        uint16_t fb[4] = { 0x3c00u, 0x3c00u, 0x3c00u, 0x3c00u };
        uint32_t fp_exp = nma_golden_fp16_dot_fp32(fa, fb, 4u);
        uint32_t fp_got = 0u;
        int32_t cnm_exp;

        for (i = 0u; i < 16u; ++i) {
            dma_src[i] = sw_prng(&rng);
            dma_dst[i] = 0u;
            a4[i] = (int8_t)sw_rand_range(&rng, -16, 15);
            b4[i] = (int8_t)sw_rand_range(&rng, -16, 15);
            cnm_a[i] = (int8_t)sw_rand_range(&rng, -16, 15);
            cnm_b[i] = (int8_t)sw_rand_range(&rng, -16, 15);
        }
        nma_golden_gemm_i8(a4, b4, NULL, gemm_exp, 4u, 4u, 4u, 0u, 0u, 0, NULL);
        cnm_exp = nma_golden_vdot_i8(cnm_a, cnm_b, 16u, 0u, 0u);
        {
            int32_t cnm_vec[4] = { cnm_exp, cnm_exp, cnm_exp, cnm_exp };
            nma_golden_residual_i32(gemm_exp, cnm_vec, res_exp, 4u, 0u);
            SW_CHECK_OK(nma_spad_write(dev, 0x4600u, cnm_vec, sizeof(cnm_vec)));
        }
        sw_pack_matrix_a_tile(a4, 4u, 4u, at4);
        sw_pack_matrix_b_tile(b4, 4u, 4u, bt4);
        SW_CHECK(dev->hal->ddr_write(dev->hal->ctx, 0x1000u, dma_src, sizeof(dma_src)) == 0);
        SW_CHECK_OK(nma_spad_write(dev, 0x4000u, at4, sizeof(at4)));
        SW_CHECK_OK(nma_spad_write(dev, 0x4100u, bt4, sizeof(bt4)));
        SW_CHECK_OK(nma_spad_write(dev, 0x4400u, cnm_a, sizeof(cnm_a)));
        SW_CHECK_OK(nma_spad_write(dev, 0x4500u, cnm_b, sizeof(cnm_b)));
        SW_CHECK_OK(nma_spad_write(dev, 0x4800u, fa, sizeof(fa)));
        SW_CHECK_OK(nma_spad_write(dev, 0x4900u, fb, sizeof(fb)));

        nma_desc_init_qdma_1d(&batch[0], 0u, 0x1000u, 0x8000u, 16u, 0, 0, 0u, 1u, 0u);
        nma_desc_init_compute(&batch[1], NMA_OP_TENSOR_GEMM, 0u, 0x4000u, 0x4100u, 0u, 0x4200u,
                              4u, 4u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 2u, 0u);
        nma_desc_init_compute(&batch[2], NMA_OP_BANKED_VDOT, 0u, 0x4400u, 0x4500u, 0u, 0x4600u,
                              1u, 1u, 1u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 4u, 0u);
        nma_desc_init_fp_dot(&batch[3], NMA_OP_FP16_DOT_ACC_FP32, 0u, 0x4800u, 0x4900u, 0x4a00u,
                             4u, 0u, 8u, 0u);
        nma_desc_init_compute(&batch[4], NMA_OP_RESIDUAL_I32, 0u, 0x4200u, 0x4600u, 0u, 0x4c00u,
                              1u, 1u, 4u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 6u, 16u, 6u);
        nma_desc_init_qdma_1d(&batch[5], 0u, 0x2000u, 0x8000u, 16u, 1, 0, 1u, 0u, 1u);

        /* Submit in two splits to test live CMD_TAIL append + ring wrap */
        SW_CHECK_OK(nma_submit_batch(dev, &batch[0], 3u, &tids[0]));
        SW_CHECK_OK(nma_submit_batch(dev, &batch[3], 3u, &tids[3]));
        SW_CHECK_OK(nma_wait_all(dev, 6u, cpls, 200000u));

        /* Run a second wrap-around batch */
        SW_CHECK_OK(nma_submit_batch(dev, &batch[0], 4u, &tids[0]));
        SW_CHECK_OK(nma_wait_all(dev, 4u, cpls, 200000u));

        SW_CHECK_OK(nma_spad_read(dev, 0x4c00u, res_got, sizeof(res_got)));
        SW_CHECK(memcmp(res_exp, res_got, sizeof(res_exp)) == 0);
        SW_CHECK_OK(nma_spad_read32(dev, 0x4a00u, &fp_got));
        SW_CHECK(fp_got == fp_exp);
        SW_CHECK(dev->hal->ddr_read(dev->hal->ctx, 0x2000u, dma_dst, sizeof(dma_dst)) == 0);
        SW_CHECK(memcmp(dma_src, dma_dst, sizeof(dma_src)) == 0);
    }

    nma_dpi_sv_cfg_axi_slave(0u, 0u, 1u, 0u, 0u, 0u, -1, -1, -1, 0u, 0u);
    nma_config_default(&cfg);
    SW_CHECK_OK(nma_init(dev, dev->hal, &cfg));
    return 0;
}
