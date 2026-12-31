#ifndef NMA_RESIDENT_H
#define NMA_RESIDENT_H
#include "nma_rows.h"
#include "nma_models.h"

/* Single-owner experimental forward pass, 16 tokens, hidden 64, FFN 256. */
extern unsigned nma_ffn_groups, nma_attn_groups, nma_pack_hits;
extern unsigned nma_model_direct_calls;
extern int nma_model_whole_gemm;
nma_status_t nma_prepare_weights(const nma_gpt2_weights_t *gpt, const nma_vit_weights_t *vit);
void nma_release_weights(void);
nma_status_t nma_resident_ffn(nma_rt_ctx_t *, const int8_t *, const int8_t *, const int8_t *,
                              int32_t *, uint8_t, uint8_t);
nma_status_t nma_resident_qkv(nma_rt_ctx_t *, const int8_t *, const int8_t *, const int8_t *,
                              const int8_t *, int8_t *, int8_t *, int8_t *, uint8_t);
nma_status_t nma_resident_head(nma_rt_ctx_t *, const int8_t *, const int8_t *, const int8_t *,
                               int8_t *, int, uint8_t);
nma_status_t nma_resident_output(nma_rt_ctx_t *, const int8_t *, const int8_t *, int32_t *, uint8_t);
#endif
