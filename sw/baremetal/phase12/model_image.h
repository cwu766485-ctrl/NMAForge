#ifndef NMA_RC_MODEL_IMAGE_H
#define NMA_RC_MODEL_IMAGE_H
#include "nma_models.h"
#include <stddef.h>
/* Canonical little-endian byte stream of quantized model tensors. */
static inline uint32_t rc_crc(uint32_t crc, const void *data, size_t n)
{
    const unsigned char *p = data;
    for (size_t i = 0; i < n; ++i) {
        crc ^= p[i];
        for (unsigned b = 0; b < 8; ++b)
            crc = (crc >> 1) ^ (0xedb88320u & (0u - (crc & 1u)));
    }
    return crc;
}
#define RC_GPT_TENSORS(X,w) \
 X((w)->tok_emb,16384) X((w)->pos_emb,1024) X((w)->gamma_f,64) X((w)->beta_f,64) X((w)->lm_head,16384) \
 X((w)->layers.wq,16384) X((w)->layers.wk,16384) X((w)->layers.wv,16384) X((w)->layers.wo,16384) \
 X((w)->layers.w_up,65536) X((w)->layers.w_down,65536) \
 X((w)->layers.gamma1,256) X((w)->layers.beta1,256) X((w)->layers.gamma2,256) X((w)->layers.beta2,256)
#define RC_VIT_TENSORS(X,w) \
 X((w)->patch_proj,4096) X((w)->pos_emb,1024) X((w)->wq,16384) X((w)->wk,16384) X((w)->wv,16384) X((w)->wo,16384) \
 X((w)->w_up,65536) X((w)->w_down,65536) X((w)->gamma1,256) X((w)->beta1,256) X((w)->gamma2,256) X((w)->beta2,256) \
 X((w)->gamma_f,64) X((w)->beta_f,64) X((w)->cls_head,1024)
#define RC_CRC_TENSOR(p,n) crc = rc_crc(crc, p, (n) * sizeof(*(p)));
static inline uint32_t rc_gpt_crc(const nma_gpt2_weights_t *w) { uint32_t crc=~0u; RC_GPT_TENSORS(RC_CRC_TENSOR,w) return ~crc; }
static inline uint32_t rc_vit_crc(const nma_vit_weights_t *w) { uint32_t crc=~0u; RC_VIT_TENSORS(RC_CRC_TENSOR,w) return ~crc; }
#undef RC_CRC_TENSOR
#endif
