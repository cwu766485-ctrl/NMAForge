#ifndef NMA_MODELS_H
#define NMA_MODELS_H

#include <stdint.h>
#include "nma_runtime.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint32_t n_layers;
    uint32_t d_model;
    uint32_t n_heads;
    uint32_t d_ff;
    uint32_t seq_len;
    uint32_t vocab_size;
    uint8_t  qkv_shift;
    uint8_t  qk_shift;
    uint8_t  av_shift;
    uint8_t  out_shift;
    uint8_t  up_shift;
    uint8_t  req_shift;
    uint8_t  down_shift;
    uint8_t  lm_shift;
} nma_gpt2_cfg_t;

typedef struct {
    int8_t  *wq;      /* [n_layers * d_model * d_model] */
    int8_t  *wk;      /* [n_layers * d_model * d_model] */
    int8_t  *wv;      /* [n_layers * d_model * d_model] */
    int8_t  *wo;      /* [n_layers * d_model * d_model] */
    int8_t  *w_up;    /* [n_layers * d_model * d_ff] */
    int8_t  *w_down;  /* [n_layers * d_ff * d_model] */
    int32_t *gamma1;  /* [n_layers * d_model] (Q15) */
    int32_t *beta1;   /* [n_layers * d_model] */
    int32_t *gamma2;  /* [n_layers * d_model] (Q15) */
    int32_t *beta2;   /* [n_layers * d_model] */
} nma_gpt2_layer_weights_t;

typedef struct {
    nma_gpt2_cfg_t cfg;
    int8_t  *tok_emb;   /* [vocab_size * d_model] */
    int8_t  *pos_emb;   /* [seq_len * d_model] */
    int32_t *gamma_f;   /* [d_model] (Q15) */
    int32_t *beta_f;    /* [d_model] */
    int8_t  *lm_head;   /* [d_model * vocab_size] */
    nma_gpt2_layer_weights_t layers;
} nma_gpt2_weights_t;

typedef struct {
    uint32_t img_h;
    uint32_t img_w;
    uint32_t in_channels;
    uint32_t patch_size;
    uint32_t n_layers;
    uint32_t d_model;
    uint32_t n_heads;
    uint32_t d_ff;
    uint32_t num_classes;
    uint8_t  patch_shift;
    uint8_t  qkv_shift;
    uint8_t  qk_shift;
    uint8_t  av_shift;
    uint8_t  out_shift;
    uint8_t  up_shift;
    uint8_t  req_shift;
    uint8_t  down_shift;
    uint8_t  cls_shift;
} nma_vit_cfg_t;

typedef struct {
    nma_vit_cfg_t cfg;
    int8_t  *patch_proj; /* [patch_dim * d_model] */
    int32_t *pos_emb;    /* [num_patches * d_model] (INT32 added via residual) */
    int8_t  *wq;         /* [n_layers * d_model * d_model] */
    int8_t  *wk;         /* [n_layers * d_model * d_model] */
    int8_t  *wv;         /* [n_layers * d_model * d_model] */
    int8_t  *wo;         /* [n_layers * d_model * d_model] */
    int8_t  *w_up;       /* [n_layers * d_model * d_ff] */
    int8_t  *w_down;     /* [n_layers * d_ff * d_model] */
    int32_t *gamma1;     /* [n_layers * d_model] (Q15) */
    int32_t *beta1;      /* [n_layers * d_model] */
    int32_t *gamma2;     /* [n_layers * d_model] (Q15) */
    int32_t *beta2;      /* [n_layers * d_model] */
    int32_t *gamma_f;    /* [d_model] (Q15) */
    int32_t *beta_f;     /* [d_model] */
    int8_t  *cls_head;   /* [d_model * num_classes] */
} nma_vit_weights_t;

typedef struct {
    uint32_t total_ops;
    uint32_t hw_ops;
    uint32_t cpu_ops;
    double   hw_op_ratio_pct;
    double   cpu_op_ratio_pct;
    uint64_t total_macs;
    uint64_t hw_macs;
    uint64_t cpu_macs;
    double   hw_mac_ratio_pct;
    int32_t  max_abs_err;
    double   mean_abs_err;
    uint32_t exact_match_count;
    uint32_t total_outputs;
    int32_t  top1_hw;
    int32_t  top1_ref;
    int      top1_match;
    uint64_t npu_kernel_cycles;
    uint64_t npu_total_ticks;
} nma_model_report_t;

/* Optional layer outputs: caller supplies L * tokens/patches * hidden int32 elements. */
nma_status_t nma_model_tiny_gpt2_forward_layers(
    nma_rt_ctx_t *rt, const nma_gpt2_weights_t *w,
    const uint32_t *tokens, int32_t *logits_out, nma_model_report_t *report, int32_t *layer_outputs);
void nma_model_tiny_gpt2_cpu_ref_layers(const nma_gpt2_weights_t *w,
                                 const uint32_t *tokens,
                                 int32_t *logits_out, int32_t *layer_outputs);

/* Optional layer outputs: caller supplies L * tokens/patches * hidden int32 elements. */
nma_status_t nma_model_tiny_vit_forward_layers(
    nma_rt_ctx_t *rt, const nma_vit_weights_t *w,
    const int8_t *img_chw, int32_t *logits_out, nma_model_report_t *report, int32_t *layer_outputs);
void nma_model_tiny_vit_cpu_ref_layers(const nma_vit_weights_t *w,
                                const int8_t *img_chw,
                                int32_t *logits_out, int32_t *layer_outputs);

/* Default & RTL-simulation configurations */
nma_gpt2_cfg_t nma_gpt2_default_cfg(void);
nma_gpt2_cfg_t nma_gpt2_sim_cfg(void);
nma_vit_cfg_t  nma_vit_default_cfg(void);
nma_vit_cfg_t  nma_vit_sim_cfg(void);

/* Tiny GPT-2 API */
int          nma_gpt2_weights_init(nma_gpt2_weights_t *w, const nma_gpt2_cfg_t *cfg, uint32_t seed);
void         nma_gpt2_weights_free(nma_gpt2_weights_t *w);
nma_status_t nma_model_tiny_gpt2_forward(nma_rt_ctx_t *rt,
                                         const nma_gpt2_weights_t *w,
                                         const uint32_t *tokens,
                                         int32_t *logits_out,
                                         nma_model_report_t *report);
void         nma_model_tiny_gpt2_cpu_ref(const nma_gpt2_weights_t *w,
                                         const uint32_t *tokens,
                                         int32_t *logits_out);

/* Tiny ViT API */
uint32_t     nma_vit_num_patches(const nma_vit_cfg_t *cfg);
uint32_t     nma_vit_patch_dim(const nma_vit_cfg_t *cfg);
int          nma_vit_weights_init(nma_vit_weights_t *w, const nma_vit_cfg_t *cfg, uint32_t seed);
void         nma_vit_weights_free(nma_vit_weights_t *w);
nma_status_t nma_model_tiny_vit_forward(nma_rt_ctx_t *rt,
                                        const nma_vit_weights_t *w,
                                        const int8_t *img_chw,
                                        int32_t *logits_out,
                                        nma_model_report_t *report);
void         nma_model_tiny_vit_cpu_ref(const nma_vit_weights_t *w,
                                        const int8_t *img_chw,
                                        int32_t *logits_out);

/* Compare HW vs independent CPU reference and populate error/top1 fields */
void nma_model_compare_logits(const int32_t *hw_logits, const int32_t *ref_logits,
                              uint32_t rows, uint32_t cols, uint32_t eval_row,
                              nma_model_report_t *report);

#ifdef __cplusplus
}
#endif

#endif /* NMA_MODELS_H */
