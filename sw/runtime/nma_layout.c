#include "nma_runtime.h"
#include <string.h>

size_t nma_layout_matrix_a_bytes(uint32_t rows, uint32_t k_elems)
{
    return (size_t)rows * (size_t)k_elems;
}

size_t nma_layout_matrix_b_bytes(uint32_t k_elems, uint32_t cols)
{
    return (size_t)k_elems * (size_t)cols;
}

void nma_layout_pack_matrix_a(const int8_t *src_rm, uint32_t rows,
                                uint32_t k_elems, uint32_t *dst_words)
{
    uint32_t k_words = k_elems / 4u;
    uint32_t rg, kg, rl;
    for (rg = 0u; rg < rows / 4u; ++rg) {
        for (kg = 0u; kg < k_words; ++kg) {
            for (rl = 0u; rl < 4u; ++rl) {
                uint32_t r = rg * 4u + rl;
                uint32_t k0 = kg * 4u;
                uint32_t w = ((uint32_t)(uint8_t)src_rm[(size_t)r * k_elems + k0 + 0u]) |
                             ((uint32_t)(uint8_t)src_rm[(size_t)r * k_elems + k0 + 1u] << 8) |
                             ((uint32_t)(uint8_t)src_rm[(size_t)r * k_elems + k0 + 2u] << 16) |
                             ((uint32_t)(uint8_t)src_rm[(size_t)r * k_elems + k0 + 3u] << 24);
                dst_words[(size_t)(rg * k_words + kg) * 4u + rl] = w;
            }
        }
    }
}

void nma_layout_pack_matrix_b(const int8_t *src_rm, uint32_t k_elems,
                                uint32_t cols, uint32_t *dst_words)
{
    uint32_t k_words = k_elems / 4u;
    uint32_t cg, kg, cl;
    for (cg = 0u; cg < cols / 4u; ++cg) {
        for (kg = 0u; kg < k_words; ++kg) {
            for (cl = 0u; cl < 4u; ++cl) {
                uint32_t c = cg * 4u + cl;
                uint32_t k0 = kg * 4u;
                uint32_t w = ((uint32_t)(uint8_t)src_rm[(size_t)(k0 + 0u) * cols + c]) |
                             ((uint32_t)(uint8_t)src_rm[(size_t)(k0 + 1u) * cols + c] << 8) |
                             ((uint32_t)(uint8_t)src_rm[(size_t)(k0 + 2u) * cols + c] << 16) |
                             ((uint32_t)(uint8_t)src_rm[(size_t)(k0 + 3u) * cols + c] << 24);
                dst_words[(size_t)(cg * k_words + kg) * 4u + cl] = w;
            }
        }
    }
}

void nma_layout_pack_gemv_a_pad16(const int8_t *src_rm, uint32_t rows,
                                    uint32_t k_elems, int8_t *dst_pad)
{
    uint32_t stride = (k_elems + 15u) & ~15u;
    uint32_t r;
    memset(dst_pad, 0, (size_t)rows * stride);
    for (r = 0u; r < rows; ++r)
        memcpy(&dst_pad[(size_t)r * stride], &src_rm[(size_t)r * k_elems], k_elems);
}

void nma_layout_pack_gemv_b_pad16(const int8_t *src_rm, uint32_t k_elems,
                                    uint32_t cols, int8_t *dst_pad)
{
    uint32_t stride = (cols + 15u) & ~15u;
    uint32_t r;
    memset(dst_pad, 0, (size_t)k_elems * stride);
    for (r = 0u; r < k_elems; ++r)
        memcpy(&dst_pad[(size_t)r * stride], &src_rm[(size_t)r * cols], cols);
}
