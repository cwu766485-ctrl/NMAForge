#ifndef NMA_GOLDEN_H
#define NMA_GOLDEN_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Independent C11 Golden Reference Models for NMAForge (ABI v7.4).
 * Pure mathematical implementations of RTL contracts — never shares
 * descriptor-encoding or driver logic.
 */

int32_t nma_golden_post_op_i32(int64_t acc, uint8_t shift, uint8_t activation);
int8_t  nma_golden_sat_i8(int64_t v);
int32_t nma_golden_clamp_i32(int64_t v);

/* INT8 Scalar / CNM / Matrix Ops */
int32_t nma_golden_vdot_i8(const int8_t *a, const int8_t *b, size_t n_elems,
                           uint8_t shift, uint8_t activation);

void nma_golden_gemv_i8(const int8_t *a_row_major, const int8_t *b_vec,
                        const int32_t *bias, int32_t *out,
                        uint32_t m, uint32_t k_elems,
                        uint8_t shift, uint8_t activation);

void nma_golden_gemm_i8(const int8_t *a, const int8_t *b, const int32_t *bias,
                        int32_t *c, uint32_t m, uint32_t n, uint32_t k_elems,
                        uint8_t shift, uint8_t activation,
                        int accumulate, const int32_t *c_old);

/* Pure integer IEEE-754 FP16 / BF16 dot-to-FP32 (matches RTL non-fused acc) */
uint32_t nma_golden_bf16_mul_fp32(uint16_t a, uint16_t b);
uint32_t nma_golden_fp16_mul_fp32(uint16_t a, uint16_t b);
uint32_t nma_golden_fp32_add(uint32_t a, uint32_t b);
uint32_t nma_golden_bf16_dot_fp32(const uint16_t *a, const uint16_t *b, size_t len);
uint32_t nma_golden_fp16_dot_fp32(const uint16_t *a, const uint16_t *b, size_t len);

/* CNN Linebuffer 3x3 (valid padding, stride 1) */
void nma_golden_conv3x3_i8(const int8_t *in_hw, const int8_t *w_3x3,
                           int32_t *out, uint32_t height, uint32_t width);

/* SFU Q15 / Q8.8 / INT32 Operators */
void nma_golden_softmax_q15(const int32_t *scores_q88, int32_t *out_q15, uint32_t len);
void nma_golden_causal_softmax_q15(const int32_t *scores_q88, int32_t *out_q15,
                                   uint32_t len, uint32_t query_idx);
void nma_golden_rmsnorm_q15(const int32_t *x, const int32_t *gamma_q15,
                            int32_t *out, uint32_t len, int32_t eps);
void nma_golden_layernorm_q15(const int32_t *x, const int32_t *gamma_q15,
                              const int32_t *beta, int32_t *out,
                              uint32_t len, int32_t eps);
void nma_golden_residual_i32(const int32_t *x, const int32_t *y,
                             int32_t *out, uint32_t len, uint8_t shift);
void nma_golden_gelu_q8_8(const int32_t *x, int32_t *out, uint32_t len);
void nma_golden_silu_q8_8(const int32_t *x, int32_t *out, uint32_t len);
void nma_golden_lut_act(const int32_t *x, const int8_t *lut256,
                        int32_t *out, uint32_t len, uint8_t shift);
void nma_golden_requant_i8(const int32_t *x, int8_t *out, uint32_t len,
                           uint8_t shift, int round_nearest);

/* INT4 Block-Exponent Superblock Expand (1 superblock = 256B -> 480B) */
void nma_golden_expand_i4_superblock(const uint32_t sb_words[64], uint8_t out_bytes[480]);

/* Composite Attention & FFN Golden Models */
void nma_golden_attention_i8(
    const int8_t *x_i8, const int8_t *wq, const int8_t *wk, const int8_t *wv,
    const int8_t *wo, uint32_t seq_len, uint32_t d_model,
    uint8_t qkv_shift, uint8_t qk_shift, uint8_t av_shift, uint8_t out_shift,
    int32_t *out_i32);

void nma_golden_ffn_i8(
    const int8_t *x_i8, const int8_t *w_up, const int8_t *w_down,
    const int32_t *residual_i32, const int32_t *gamma_q15, const int32_t *beta_i32,
    uint32_t seq_len, uint32_t d_model, uint32_t d_ff,
    uint8_t up_shift, uint8_t req_shift, uint8_t down_shift,
    int use_silu, int32_t *out_i32);

#ifdef __cplusplus
}
#endif

#endif /* NMA_GOLDEN_H */
