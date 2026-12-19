#include <stdio.h>
#include <string.h>
#include "nma_operators.h"
#include "nma_golden.h"
#include "nma_hal_mock.h"

#define RT_CHECK(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        return 1; \
    } \
} while (0)

static int test_spad_allocator(nma_dev_t *dev)
{
    nma_spad_alloc_t a;
    uint32_t p1 = 0u, p2 = 0u, m;
    RT_CHECK(nma_spad_alloc_init(&a, dev) == NMA_OK);
    RT_CHECK(a.base >= 0x2000u + 32u * 16u);
    m = nma_spad_alloc_mark(&a);
    RT_CHECK(nma_spad_alloc_bytes(&a, 128u, 64u, &p1) == NMA_OK);
    RT_CHECK((p1 & 63u) == 0u);
    RT_CHECK(nma_spad_alloc_bytes(&a, 256u, 16u, &p2) == NMA_OK);
    RT_CHECK(p2 >= p1 + 128u);
    RT_CHECK(nma_spad_alloc_bytes(&a, a.limit, 16u, &p2) == NMA_ERR_RANGE);
    nma_spad_alloc_release(&a, m);
    RT_CHECK(a.cursor == m);
    return 0;
}

static int test_p0_operators_and_fallback(void)
{
    nma_mock_ctx_t ctx;
    nma_hal_t hal;
    nma_dev_t dev;
    nma_rt_ctx_t rt;
    int8_t a[20 * 20], b[20 * 20];
    int32_t c[20 * 20], exp[20 * 20];
    uint32_t i;

    nma_hal_mock_init(&ctx, &hal, NMA_SPAD_BYTES_512K, 1u);
    RT_CHECK(nma_init(&dev, &hal, NULL) == NMA_OK);
    RT_CHECK(nma_rt_init(&rt, &dev, NMA_POLICY_HW_OR_CPU_FALLBACK) == NMA_OK);

    if (test_spad_allocator(&dev) != 0)
        return 1;

    /* Tiled 20x20x20 GEMM (exercises M/N/K tiling + flags[7] acc) */
    for (i = 0u; i < 400u; ++i) {
        a[i] = (int8_t)((int32_t)(i % 9u) - 4);
        b[i] = (int8_t)((int32_t)((i * 3u) % 7u) - 3);
    }
    nma_golden_gemm_i8(a, b, NULL, exp, 20u, 20u, 20u, 0u, 0u, 0, NULL);
    RT_CHECK(nma_op_int8_gemm(&rt, a, b, NULL, c, 20u, 20u, 20u, 0u, 0u, 0) == NMA_OK);
    RT_CHECK(memcmp(c, exp, sizeof(exp)) == 0);
    RT_CHECK(rt.stats.hw_ops == 1u && rt.stats.tiles_executed == 8u);

    /* Non-multiple-of-4 shape triggers CPU fallback */
    nma_golden_gemm_i8(a, b, NULL, exp, 5u, 5u, 5u, 0u, 0u, 0, NULL);
    RT_CHECK(nma_op_int8_gemm(&rt, a, b, NULL, c, 5u, 5u, 5u, 0u, 0u, 0) == NMA_OK);
    RT_CHECK(memcmp(c, exp, 25u * 4u) == 0);
    RT_CHECK(rt.stats.cpu_fallback_ops == 1u);

    /* HW_ONLY rejects non-multiple-of-4 shape */
    rt.policy = NMA_POLICY_HW_ONLY;
    RT_CHECK(nma_op_int8_gemm(&rt, a, b, NULL, c, 5u, 5u, 5u, 0u, 0u, 0) == NMA_ERR_UNSUPPORTED);

    /* FP16 & BF16 Dot */
    {
        uint16_t fa[4] = { 0x3c00u, 0x4000u, 0x4200u, 0x4400u };
        uint16_t fb[4] = { 0x3c00u, 0x3c00u, 0x3c00u, 0x3c00u };
        uint16_t ba[4] = { 0x3f80u, 0x4000u, 0x4040u, 0x4080u };
        uint16_t bb[4] = { 0x3f80u, 0x3f80u, 0x3f80u, 0x3f80u };
        uint32_t fres = 0u, bres = 0u;
        RT_CHECK(nma_op_fp16_dot(&rt, fa, fb, 4u, &fres) == NMA_OK);
        RT_CHECK(fres == nma_golden_fp16_dot_fp32(fa, fb, 4u));
        RT_CHECK(nma_op_bf16_dot(&rt, ba, bb, 4u, &bres) == NMA_OK);
        RT_CHECK(bres == nma_golden_bf16_dot_fp32(ba, bb, 4u));
    }

    /* P2 Attention & FFN in CPU_ONLY mode vs golden */
    {
        int8_t x[16], wq[16], wk[16], wv[16], wo[16], wu[32], wd[32];
        int32_t out_att[16], exp_att[16], out_ffn[16], exp_ffn[16];
        for (i = 0u; i < 16u; ++i) {
            x[i] = (int8_t)(i + 1u);
            wq[i] = (i % 5u == 0u) ? 2 : 1;
            wk[i] = (i % 3u == 0u) ? -1 : 1;
            wv[i] = 1;
            wo[i] = 1;
        }
        for (i = 0u; i < 32u; ++i) { wu[i] = 1; wd[i] = 1; }
        rt.policy = NMA_POLICY_CPU_ONLY;
        nma_golden_attention_i8(x, wq, wk, wv, wo, 4u, 4u, 2u, 2u, 2u, 1u, exp_att);
        RT_CHECK(nma_op_attention(&rt, x, wq, wk, wv, wo, 4u, 4u, 2u, 2u, 2u, 1u, out_att) == NMA_OK);
        RT_CHECK(memcmp(out_att, exp_att, sizeof(exp_att)) == 0);

        nma_golden_ffn_i8(x, wu, wd, NULL, NULL, NULL, 4u, 4u, 8u, 1u, 1u, 1u, 0, exp_ffn);
        RT_CHECK(nma_op_ffn(&rt, x, wu, wd, NULL, NULL, NULL, 4u, 4u, 8u, 1u, 1u, 1u, 0, out_ffn) == NMA_OK);
        RT_CHECK(memcmp(out_ffn, exp_ffn, sizeof(exp_ffn)) == 0);
    }

    printf("PASS: test_runtime_operators (allocator + tiled GEMM + FP + P2 + fallback)\n");
    return 0;
}

static int test_runtime_modes(void)
{
    nma_mock_ctx_t ctx;
    nma_hal_t hal;
    nma_dev_t dev;
    nma_rt_ctx_t rt;
    nma_config_t cfg;
    int8_t a[400], b[400], q[400], qref[400];
    int32_t c[400], ref[400];
    uint32_t mode, i;
    for (i = 0; i < 400u; ++i) {
        a[i] = (int8_t)((int32_t)(i % 9u) - 4);
        b[i] = (int8_t)((int32_t)(i % 7u) - 3);
    }
    nma_golden_gemm_i8(a, b, NULL, ref, 20, 20, 20, 0, 0, 0, NULL);
    nma_golden_requant_i8(ref, qref, 400, 3, 1);
    for (mode = 0; mode <= NMA_RT_M4; ++mode) {
        uint32_t addr, mark, neighbor;
        uint8_t tail[65], back[65];
        nma_hal_mock_init(&ctx, &hal, NMA_SPAD_BYTES_128K, 0);
        nma_config_default(&cfg);
        cfg.cmdq_size = 65; cfg.cplq_size = 65; cfg.event_on_complete = 1;
        RT_CHECK(nma_init(&dev, &hal, &cfg) == NMA_OK);
        RT_CHECK(nma_rt_init(&rt, &dev, NMA_POLICY_HW_ONLY) == NMA_OK);
        RT_CHECK(nma_rt_configure(&rt, (nma_rt_mode_t)mode, 64, 64, 0x10000u, 0x60000u) == NMA_OK);
        rt.check_alloc_bounds = 1; rt.spad.guards = 1;
        RT_CHECK(nma_op_int8_gemm(&rt, a, b, NULL, c, 20, 20, 20, 0, 0, 0) == NMA_OK);
        RT_CHECK(memcmp(c, ref, sizeof(c)) == 0);
        if (mode >= NMA_RT_M3) {
            RT_CHECK(nma_op_int8_gemm_post(&rt, a, b, q, 20, 20, 20, 3, 0) == NMA_OK);
            RT_CHECK(memcmp(q, qref, sizeof(q)) == 0);
        }
        mark = rt.spad.cursor;
        RT_CHECK(nma_spad_alloc_bytes(&rt.spad, sizeof(tail), 16, &addr) == NMA_OK);
        RT_CHECK(nma_spad_alloc_bytes(&rt.spad, 64, 16, &neighbor) == NMA_OK);
        memset(tail, 0xaf, sizeof(tail));
        RT_CHECK(nma_rt_stage_to_spad(&rt, tail, addr, sizeof(tail)) == NMA_OK);
        RT_CHECK(nma_rt_read_from_spad(&rt, addr, back, sizeof(back)) == NMA_OK);
        RT_CHECK(memcmp(back, tail, sizeof(tail)) == 0);
        RT_CHECK(nma_rt_stage_to_spad(&rt, tail, addr + 4, sizeof(tail)) == NMA_ERR_RANGE);
        RT_CHECK(nma_rt_read_from_spad(&rt, addr, back, 66) == NMA_ERR_RANGE);
        nma_spad_alloc_release(&rt.spad, mark);
        RT_CHECK(!rt.spad.fault && rt.spad.count == 0);
        RT_CHECK(nma_rt_read_from_spad(&rt, addr, back, sizeof(back)) == NMA_ERR_RANGE);
        RT_CHECK(rt.stats.cpu_fallback_ops == 0);
        RT_CHECK(nma_spad_alloc_bytes(&rt.spad, 64, 16, &addr) == NMA_OK);
        RT_CHECK(nma_spad_write32(&dev, addr + 64, 0) == NMA_OK);
        nma_spad_alloc_release(&rt.spad, mark);
        RT_CHECK(rt.spad.fault);
        printf("PASS: runtime M%u mock, GEMM, tail, ownership and corrupted canary\n", mode);
    }
    {
        nma_rt_graph_t g;
        nma_rt_graph_init(&g);
        for (i = 0; i < 16u; ++i) RT_CHECK(nma_rt_graph_alloc_event(&g) == (uint16_t)(1u << i));
        RT_CHECK(nma_rt_graph_alloc_event(&g) == 0);
    }
    return 0;
}

static int test_v21_policy(void)
{
    nma_mock_ctx_t ctx;
    nma_hal_t hal;
    nma_dev_t dev;
    nma_rt_ctx_t rt;
    nma_config_t cfg;
    int8_t a[16 * 64], b[64 * 64], q[16 * 64], qref[16 * 64];
    int32_t c[16 * 64], ref[16 * 64];
    const uint32_t sizes[] = {3, 5};
    uint32_t addr, mark, original_highwater;
    nma_hal_mock_init(&ctx, &hal, NMA_SPAD_BYTES_128K, 0);
    nma_config_default(&cfg);
    cfg.cmdq_size = 65; cfg.cplq_size = 65; cfg.event_on_complete = 1;
    RT_CHECK(nma_init(&dev, &hal, &cfg) == NMA_OK);
    RT_CHECK(nma_rt_init(&rt, &dev, NMA_POLICY_HW_ONLY) == NMA_OK);
    RT_CHECK(rt.gemm_policy == NMA_GEMM_LEGACY);
    RT_CHECK(nma_rt_configure(&rt, NMA_RT_M3, 256, 64, 0x10000u, 0x60000u) == NMA_OK);
    RT_CHECK(nma_rt_set_gemm_policy(&rt, (nma_gemm_policy_t)99) == NMA_ERR_INVAL);
    rt.spad.guards = 1;
    mark = rt.spad.cursor;
    original_highwater = rt.spad.highwater;
    RT_CHECK(nma_spad_alloc_preflight(&rt.spad, sizes, 2, 16) == NMA_OK);
    RT_CHECK(rt.spad.cursor == mark && rt.spad.count == 0 && rt.spad.highwater == original_highwater);
    for (uint32_t i = 0; i < NMA_SPAD_MAX_OBJECTS - 1u; ++i)
        RT_CHECK(nma_spad_alloc_bytes(&rt.spad, 4, 4, &addr) == NMA_OK);
    RT_CHECK(nma_spad_alloc_preflight(&rt.spad, sizes, 2, 16) == NMA_ERR_RANGE);
    RT_CHECK(nma_rt_set_gemm_policy(&rt, NMA_GEMM_AUTO) == NMA_ERR_STATE);
    nma_spad_alloc_release(&rt.spad, mark);
    RT_CHECK(!rt.spad.count && !rt.spad.fault);

    for (uint32_t i = 0; i < sizeof(a); ++i) a[i] = (int8_t)((int32_t)(i % 19u) - 9);
    for (uint32_t i = 0; i < sizeof(b); ++i) b[i] = (int8_t)((int32_t)(i % 23u) - 11);
    nma_golden_gemm_i8(a, b, NULL, ref, 16, 64, 64, 0, 0, 0, NULL);
    nma_golden_requant_i8(ref, qref, 1024, 3, 1);
    for (unsigned i = NMA_GEMM_LEGACY; i <= NMA_GEMM_AUTO; ++i) {
        RT_CHECK(nma_rt_set_gemm_policy(&rt, (nma_gemm_policy_t)i) == NMA_OK);
        RT_CHECK(nma_op_int8_gemm(&rt, a, b, NULL, c, 16, 64, 64, 0, 0, 0) == NMA_OK);
        RT_CHECK(memcmp(c, ref, sizeof(c)) == 0);
        RT_CHECK(nma_op_int8_gemm_post(&rt, a, b, q, 16, 64, 64, 3, 0) == NMA_OK);
        RT_CHECK(memcmp(q, qref, sizeof(q)) == 0);
        RT_CHECK(rt.spad.cursor == mark && !rt.spad.count && !rt.spad.fault);
    }

    /* Explicit policies return RANGE when the configured mode cannot fit.
     * AUTO can use a smaller resident set, without changing the caller mode. */
    rt.spad.limit = mark + 5500;
    RT_CHECK(nma_rt_set_gemm_policy(&rt, NMA_GEMM_ROLL_K64) == NMA_OK);
    RT_CHECK(nma_op_int8_gemm(&rt, a, b, NULL, c, 16, 64, 64, 0, 0, 0) == NMA_ERR_RANGE);
    RT_CHECK(!rt.spad.count && rt.spad.cursor == mark);
    RT_CHECK(nma_rt_set_gemm_policy(&rt, NMA_GEMM_AUTO) == NMA_OK);
    RT_CHECK(nma_op_int8_gemm(&rt, a, b, NULL, c, 16, 64, 64, 0, 0, 0) == NMA_OK);
    RT_CHECK(memcmp(c, ref, sizeof(c)) == 0 && rt.stats.gemm_mode_calls[NMA_RT_M4] == 1);
    rt.spad.limit = mark + 3600;
    RT_CHECK(nma_op_int8_gemm_post(&rt, a, b, q, 16, 64, 64, 3, 0) == NMA_OK);
    RT_CHECK(memcmp(q, qref, sizeof(q)) == 0 && rt.stats.gemm_mode_calls[NMA_RT_M2] == 1);
    RT_CHECK(rt.mode == NMA_RT_M3 && !rt.spad.count && !rt.spad.fault && !rt.ddr_cursor);
    rt.spad.limit = mark + 2048;
    RT_CHECK(nma_op_int8_gemm(&rt, a, b, NULL, c, 16, 64, 64, 0, 0, 0) == NMA_ERR_RANGE);
    RT_CHECK(!rt.spad.count && rt.spad.cursor == mark && !rt.spad.fault);
    RT_CHECK(rt.stats.descriptors == rt.stats.completions && !rt.stats.cpu_fallback_ops);
    printf("PASS: V2.1 policies, preflight object count, adaptive M3/M4/M2 and rollback\n");
    return 0;
}

int main(void)
{
    if (test_p0_operators_and_fallback()) return 1;
    if (test_runtime_modes()) return 1;
    return test_v21_policy();
}
