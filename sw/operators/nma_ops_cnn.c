#include "nma_operators.h"
#include "nma_golden.h"
#include <string.h>

static nma_status_t run_conv2d_plane(
    nma_rt_ctx_t *rt, uint8_t op,
    const int8_t *in_hw, const int8_t *w_3x3, int32_t *out,
    uint32_t height, uint32_t width)
{
    uint32_t mark;
    uint32_t sp_in, sp_wt, sp_out;
    uint32_t in_n = height * width;
    uint32_t out_n = (height - 2u) * (width - 2u);
    uint32_t in_w[128 * 128];
    uint32_t wt_w[9];
    uint32_t i;
    nma_desc_t desc;
    nma_completion_t cpl;
    uint16_t tid = 0u;
    nma_status_t st;

    if (height < 3u || width < 3u || width > 128u || in_n > 128u * 128u) {
        if (rt->policy == NMA_POLICY_HW_ONLY)
            return NMA_ERR_UNSUPPORTED;
        nma_golden_conv3x3_i8(in_hw, w_3x3, out, height, width);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }

    if (rt->policy == NMA_POLICY_CPU_ONLY) {
        nma_golden_conv3x3_i8(in_hw, w_3x3, out, height, width);
        rt->stats.cpu_fallback_ops++;
        return NMA_OK;
    }

    for (i = 0u; i < in_n; ++i) in_w[i] = (uint32_t)(int32_t)in_hw[i];
    for (i = 0u; i < 9u; ++i)   wt_w[i] = (uint32_t)(int32_t)w_3x3[i];

    mark = nma_spad_alloc_mark(&rt->spad);
    if (nma_spad_alloc_bytes(&rt->spad, in_n * 4u, 16u, &sp_in) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, 9u * 4u, 16u, &sp_wt) != NMA_OK ||
        nma_spad_alloc_bytes(&rt->spad, out_n * 4u, 16u, &sp_out) != NMA_OK) {
        nma_spad_alloc_release(&rt->spad, mark);
        return NMA_ERR_RANGE;
    }

    st = nma_rt_stage_to_spad(rt, in_w, sp_in, in_n * 4u);
    if (st == NMA_OK) st = nma_rt_stage_to_spad(rt, wt_w, sp_wt, 9u * 4u);
    if (st != NMA_OK) { nma_spad_alloc_release(&rt->spad, mark); return st; }

    nma_desc_init_compute(&desc, op, 0u, sp_in, sp_wt, 0u, sp_out,
                          (uint16_t)height, (uint16_t)width, 0u,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    st = nma_submit(rt->dev, &desc, &tid);
    if (st == NMA_OK) st = nma_wait(rt->dev, tid, &cpl, rt->timeout_ticks);
    if (st == NMA_OK) st = nma_rt_read_from_spad(rt, sp_out, out, out_n * 4u);
    if (st == NMA_OK) {
        rt->stats.hw_ops++;
        rt->stats.tiles_executed++;
    }
    nma_spad_alloc_release(&rt->spad, mark);
    return st;
}

nma_status_t nma_op_conv3x3(
    nma_rt_ctx_t *rt,
    const int8_t *in_hw, const int8_t *weights_3x3, int32_t *out,
    uint32_t height, uint32_t width)
{
    if (!rt || !in_hw || !weights_3x3 || !out)
        return NMA_ERR_INVAL;
    return run_conv2d_plane(rt, NMA_OP_CONV3X3_LINEBUF,
                            in_hw, weights_3x3, out, height, width);
}

nma_status_t nma_op_dwconv3x3(
    nma_rt_ctx_t *rt,
    const int8_t *in_chw, const int8_t *weights_c3x3, int32_t *out_chw,
    uint32_t channels, uint32_t height, uint32_t width)
{
    uint32_t c;
    uint32_t in_plane, out_plane;
    if (!rt || !in_chw || !weights_c3x3 || !out_chw || channels == 0u ||
        height < 3u || width < 3u)
        return NMA_ERR_INVAL;
    in_plane = height * width;
    out_plane = (height - 2u) * (width - 2u);
    for (c = 0u; c < channels; ++c) {
        nma_status_t st = run_conv2d_plane(
            rt, NMA_OP_DWCONV3X3_LINEBUF,
            &in_chw[(size_t)c * in_plane],
            &weights_c3x3[(size_t)c * 9u],
            &out_chw[(size_t)c * out_plane],
            height, width);
        if (st != NMA_OK)
            return st;
    }
    return NMA_OK;
}
