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

/* Research-only thread-local selector. Zero preserves the original API path. */
void nma_r2_select(unsigned variant);
nma_status_t nma_ln_rows(nma_rt_ctx_t *, const int32_t *, const int32_t *,
                         const int32_t *, int32_t *, uint32_t, uint32_t, int32_t);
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

void nma_r3_select(unsigned strategy);
unsigned nma_r3_strategy(void);
void nma_r3_reuse_select(int enable);
int nma_r3_reuse_enabled(void);
nma_status_t nma_r3_softmax(nma_rt_ctx_t *,const int32_t *,int32_t *,int8_t *,uint32_t,uint32_t,int);
nma_status_t nma_r3_head(nma_rt_ctx_t *,const int8_t *,const int8_t *,const int8_t *,
                       int32_t *,int32_t *,int8_t *,int8_t *,uint32_t,uint32_t,uint8_t,int);

/* R5 opt-in resident state. An outer forward owns allocations until end. */
typedef struct {
    unsigned mode, valid, active, transient;
    uint32_t mark, end, generation, x[2];
    unsigned requested, wide_hits, direct_res_hits, resident_ln_hits, fallback_count;
} nma_r5_state_t;
void nma_r5_select(unsigned mode);
unsigned nma_r5_strategy(void);
nma_status_t nma_r5_begin(nma_rt_ctx_t *, nma_r5_state_t *, const int32_t *,
                          uint32_t rows, uint32_t dim, uint32_t ff, uint32_t head);
nma_status_t nma_r5_end(nma_rt_ctx_t *, nma_r5_state_t *, nma_status_t);
nma_status_t nma_r5_ln(nma_rt_ctx_t *, nma_r5_state_t *,const int32_t *,
                       const int32_t *,const int32_t *,int32_t *,int8_t *,uint32_t,uint32_t,int32_t);
nma_status_t nma_r5_projection(nma_rt_ctx_t *,nma_r5_state_t *,const int8_t *,
                       const int8_t *,int32_t *,int32_t *,uint32_t,uint32_t,uint32_t,uint8_t,int);
nma_status_t nma_r5_wide(nma_rt_ctx_t *, const int8_t *,const int8_t *,uint32_t,uint32_t);
nma_status_t nma_r5_residual_spad(nma_rt_ctx_t *,uint32_t,uint32_t,uint32_t,uint8_t);
void nma_r4_select(unsigned v);
unsigned nma_r4_strategy(void);
int nma_r4_ln_enabled(void);
int nma_r4_batch_enabled(void);
void nma_r4_fuse_select(int enable);
int nma_r4_fuse_enabled(void);
void nma_v22_rc_select(unsigned profile, int fuse);
nma_status_t nma_ln_rows_requant_i8(nma_rt_ctx_t *,const int32_t *,const int32_t *,const int32_t *,int32_t *,int8_t *,uint32_t,uint32_t,int32_t);

#ifdef __cplusplus
}
#endif

#endif /* NMA_OPERATORS_H */
