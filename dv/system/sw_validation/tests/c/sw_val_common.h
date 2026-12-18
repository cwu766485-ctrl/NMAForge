#ifndef SW_VAL_COMMON_H
#define SW_VAL_COMMON_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "nma_driver.h"
#include "nma_golden.h"
#include "nma_hal_dpi.h"

#define SW_CHECK(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "SW_VAL_FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        return 1; \
    } \
} while (0)

#define SW_CHECK_OK(expr) do { \
    nma_status_t _st = (expr); \
    if (_st != NMA_OK) { \
        fprintf(stderr, "SW_VAL_FAIL %s:%d: %s -> %s\n", \
                __FILE__, __LINE__, #expr, nma_status_str(_st)); \
        return 1; \
    } \
} while (0)

static inline uint32_t sw_prng(uint32_t *state)
{
    uint32_t x = *state;
    if (x == 0u)
        x = 0x9e3779b9u;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *state = x;
    return x;
}

static inline int32_t sw_rand_range(uint32_t *rng, int32_t lo, int32_t hi)
{
    uint32_t span = (uint32_t)(hi - lo + 1);
    return lo + (int32_t)(sw_prng(rng) % span);
}

static inline void sw_pack_matrix_a_tile(const int8_t *a, uint32_t m, uint32_t k_elems,
                                         uint32_t *out_words)
{
    uint32_t k_words = k_elems / 4u;
    uint32_t rg, kg, rl;
    for (rg = 0u; rg < m / 4u; ++rg) {
        for (kg = 0u; kg < k_words; ++kg) {
            for (rl = 0u; rl < 4u; ++rl) {
                uint32_t r = rg * 4u + rl;
                uint32_t k0 = kg * 4u;
                uint32_t w = ((uint32_t)(uint8_t)a[r * k_elems + k0 + 0u]) |
                             ((uint32_t)(uint8_t)a[r * k_elems + k0 + 1u] << 8) |
                             ((uint32_t)(uint8_t)a[r * k_elems + k0 + 2u] << 16) |
                             ((uint32_t)(uint8_t)a[r * k_elems + k0 + 3u] << 24);
                out_words[(rg * k_words + kg) * 4u + rl] = w;
            }
        }
    }
}

static inline void sw_pack_matrix_b_tile(const int8_t *b, uint32_t k_elems, uint32_t n,
                                         uint32_t *out_words)
{
    uint32_t k_words = k_elems / 4u;
    uint32_t cg, kg, cl;
    for (cg = 0u; cg < n / 4u; ++cg) {
        for (kg = 0u; kg < k_words; ++kg) {
            for (cl = 0u; cl < 4u; ++cl) {
                uint32_t c = cg * 4u + cl;
                uint32_t k0 = kg * 4u;
                uint32_t w = ((uint32_t)(uint8_t)b[(k0 + 0u) * n + c]) |
                             ((uint32_t)(uint8_t)b[(k0 + 1u) * n + c] << 8) |
                             ((uint32_t)(uint8_t)b[(k0 + 2u) * n + c] << 16) |
                             ((uint32_t)(uint8_t)b[(k0 + 3u) * n + c] << 24);
                out_words[(cg * k_words + kg) * 4u + cl] = w;
            }
        }
    }
}

#endif /* SW_VAL_COMMON_H */
