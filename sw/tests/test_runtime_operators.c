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

int main(void)
{
    return test_p0_operators_and_fallback();
}
