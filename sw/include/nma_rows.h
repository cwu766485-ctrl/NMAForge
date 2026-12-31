#ifndef NMA_ROWS_H
#define NMA_ROWS_H

#include "nma_runtime.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Experimental Phase 13 controls. Counters are reset by the caller. */
extern int nma_rows_mode;
extern unsigned nma_ln_groups;
extern unsigned nma_sm_groups;

int nma_rows_enabled(const nma_rt_ctx_t *rt, int minimum_mode,
                     uint32_t rows, uint32_t cols);

/* Each operation consumes sixteen row-major rows. LayerNorm uses 64
 * columns and epsilon 1. Request exactly one output. INT8 applies the
 * model's standard rounding and shift of 1.
 */
nma_status_t nma_rows_layernorm(nma_rt_ctx_t *rt, const int32_t *x,
                                const int32_t *gamma, const int32_t *beta,
                                int32_t *q15_out, int8_t *i8_out);

/* Softmax uses 16 columns and produces INT8 via rounding and shift of 9. */
nma_status_t nma_rows_softmax(nma_rt_ctx_t *rt, const int32_t *scores,
                              int8_t *prob_i8, int causal);

#ifdef __cplusplus
}
#endif

#endif
