#ifndef NMA_OPERATORS_H
#define NMA_OPERATORS_H

#include <stdint.h>
#include "nma_runtime.h"

#ifdef __cplusplus
extern "C" {
#endif

/* ============================================================================
 * P0 Operators (Matrix, GEMV, VDOT, FP16/BF16 Dot)
 * ========================================================================== */

/* M3/M4 resident GEMM -> optional GELU -> packed requant. */
nma_status_t nma_op_int8_gemm_post(nma_rt_ctx_t *rt, const int8_t *a, const int8_t *b,
                                  int8_t *out, uint32_t m, uint32_t n, uint32_t k,
                                  uint8_t req_shift, int gelu);

nma_status_t nma_op_int8_gemm(
    nma_rt_ctx_t *rt,
    const int8_t *a, const int8_t *b, const int32_t *bias, int32_t *c,
    uint32_t m, uint32_t n, uint32_t k,
    uint8_t shift, uint8_t activation, int accumulate);

nma_status_t nma_op_int8_gemv(
    nma_rt_ctx_t *rt,
    const int8_t *a_mat, const int8_t *x_vec, const int32_t *bias, int32_t *y,
    uint32_t m, uint32_t k, uint8_t shift, uint8_t activation);

nma_status_t nma_op_int8_vdot(
    nma_rt_ctx_t *rt,
    const int8_t *a, const int8_t *b, uint32_t len,
    uint8_t shift, uint8_t activation, int32_t *out);

nma_status_t nma_op_fp16_dot(
    nma_rt_ctx_t *rt,
    const uint16_t *a, const uint16_t *b, uint32_t len, uint32_t *out_fp32_bits);

nma_status_t nma_op_bf16_dot(
    nma_rt_ctx_t *rt,
    const uint16_t *a, const uint16_t *b, uint32_t len, uint32_t *out_fp32_bits);

/* ============================================================================
 * P1 Operators (CNN Linebuffer, SFU, KV Cache)
 * ========================================================================== */

nma_status_t nma_op_conv3x3(
    nma_rt_ctx_t *rt,
    const int8_t *in_hw, const int8_t *weights_3x3, int32_t *out,
    uint32_t height, uint32_t width);

nma_status_t nma_op_dwconv3x3(
    nma_rt_ctx_t *rt,
    const int8_t *in_chw, const int8_t *weights_c3x3, int32_t *out_chw,
    uint32_t channels, uint32_t height, uint32_t width);

nma_status_t nma_op_sfu_softmax(
    nma_rt_ctx_t *rt, const int32_t *scores_q88, int32_t *out_q15, uint32_t len);

nma_status_t nma_op_sfu_causal_softmax(
    nma_rt_ctx_t *rt, const int32_t *scores_q88, int32_t *out_q15,
    uint32_t len, uint32_t query_idx);

nma_status_t nma_op_sfu_rmsnorm(
    nma_rt_ctx_t *rt, const int32_t *x, const int32_t *gamma_q15,
    int32_t *out, uint32_t len, int32_t eps);

nma_status_t nma_op_sfu_layernorm(
    nma_rt_ctx_t *rt, const int32_t *x, const int32_t *gamma_q15,
    const int32_t *beta, int32_t *out, uint32_t len, int32_t eps);

nma_status_t nma_op_sfu_residual(
    nma_rt_ctx_t *rt, const int32_t *x, const int32_t *y,
    int32_t *out, uint32_t len, uint8_t shift);

nma_status_t nma_op_sfu_gelu(
    nma_rt_ctx_t *rt, const int32_t *x, int32_t *out, uint32_t len);

nma_status_t nma_op_sfu_silu(
    nma_rt_ctx_t *rt, const int32_t *x, int32_t *out, uint32_t len);

nma_status_t nma_op_sfu_requant(
    nma_rt_ctx_t *rt, const int32_t *x, int8_t *out, uint32_t len,
    uint8_t shift, int round_nearest);

nma_status_t nma_op_kv_write(
    nma_rt_ctx_t *rt, const uint32_t *src_words, uint32_t cache_spad_base,
    uint16_t head_idx, uint16_t token_idx, uint16_t len_words,
    uint32_t token_stride, uint32_t head_stride);

nma_status_t nma_op_kv_read(
    nma_rt_ctx_t *rt, uint32_t cache_spad_base, uint32_t *dst_words,
    uint16_t head_idx, uint16_t token_idx, uint16_t len_words,
    uint32_t token_stride, uint32_t head_stride);

/* ============================================================================
 * P2 Composite Transformer Operators (Attention, FFN)
 * ========================================================================== */

nma_status_t nma_op_attention(
    nma_rt_ctx_t *rt,
    const int8_t *x_i8, const int8_t *wq, const int8_t *wk, const int8_t *wv,
    const int8_t *wo, uint32_t seq_len, uint32_t d_model,
    uint8_t qkv_shift, uint8_t qk_shift, uint8_t av_shift, uint8_t out_shift,
    int32_t *out_i32);

nma_status_t nma_op_ffn(
    nma_rt_ctx_t *rt,
    const int8_t *x_i8, const int8_t *w_up, const int8_t *w_down,
    const int32_t *residual_i32, const int32_t *gamma_q15, const int32_t *beta_i32,
    uint32_t seq_len, uint32_t d_model, uint32_t d_ff,
    uint8_t up_shift, uint8_t req_shift, uint8_t down_shift,
    int use_silu, int32_t *out_i32);

#ifdef __cplusplus
}
#endif

#endif /* NMA_OPERATORS_H */
