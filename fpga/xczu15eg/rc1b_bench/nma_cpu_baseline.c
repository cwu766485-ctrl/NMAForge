#include "nma_benchmark.h"
#include "nma_golden.h"
#include <arm_neon.h>

int nma_model_neon;

void nma_cpu_gemm_i8(const int8_t *a, const int8_t *b, const int32_t *bias,
                     int32_t *c, uint32_t m, uint32_t n, uint32_t k_elems,
                     uint8_t shift, uint8_t activation,
                     int accumulate, const int32_t *c_old)
{
    if (nma_model_neon && !bias && !accumulate && !shift &&
        activation==0 && n%16==0 && k_elems<=4096) {
        for (uint32_t r=0;r<m;++r)
            for (uint32_t col=0;col<n;col+=16) {
                int32x4_t v0=vdupq_n_s32(0),v1=v0,v2=v0,v3=v0;
                for (uint32_t x=0;x<k_elems;++x) {
                    int8x16_t bv=vld1q_s8(b+(size_t)x*n+col);
                    int8x8_t av=vdup_n_s8(a[(size_t)r*k_elems+x]);
                    int16x8_t lo=vmull_s8(av,vget_low_s8(bv));
                    int16x8_t hi=vmull_s8(av,vget_high_s8(bv));
                    v0=vaddw_s16(v0,vget_low_s16(lo));
                    v1=vaddw_s16(v1,vget_high_s16(lo));
                    v2=vaddw_s16(v2,vget_low_s16(hi));
                    v3=vaddw_s16(v3,vget_high_s16(hi));
                }
                int32_t *dst=c+(size_t)r*n+col;
                vst1q_s32(dst,v0);
                vst1q_s32(dst+4,v1);
                vst1q_s32(dst+8,v2);
                vst1q_s32(dst+12,v3);
            }
        return;
    }
    uint32_t i, j, k;
    uint32_t i4 = m & ~3u;
    uint32_t j4 = n & ~3u;

    /* 4x4 register-blocked outer loop for ARMv8/x86 -O3 auto-vectorization */
    for (i = 0u; i < i4; i += 4u) {
        const int8_t *a0 = &a[(size_t)(i + 0u) * k_elems];
        const int8_t *a1 = &a[(size_t)(i + 1u) * k_elems];
        const int8_t *a2 = &a[(size_t)(i + 2u) * k_elems];
        const int8_t *a3 = &a[(size_t)(i + 3u) * k_elems];

        for (j = 0u; j < j4; j += 4u) {
            int64_t s00 = 0, s01 = 0, s02 = 0, s03 = 0;
            int64_t s10 = 0, s11 = 0, s12 = 0, s13 = 0;
            int64_t s20 = 0, s21 = 0, s22 = 0, s23 = 0;
            int64_t s30 = 0, s31 = 0, s32 = 0, s33 = 0;

            for (k = 0u; k < k_elems; ++k) {
                const int8_t *bk = &b[(size_t)k * n + j];
                int32_t va0 = a0[k], va1 = a1[k], va2 = a2[k], va3 = a3[k];
                int32_t vb0 = bk[0], vb1 = bk[1], vb2 = bk[2], vb3 = bk[3];
                s00 += (int64_t)va0 * vb0; s01 += (int64_t)va0 * vb1;
                s02 += (int64_t)va0 * vb2; s03 += (int64_t)va0 * vb3;
                s10 += (int64_t)va1 * vb0; s11 += (int64_t)va1 * vb1;
                s12 += (int64_t)va1 * vb2; s13 += (int64_t)va1 * vb3;
                s20 += (int64_t)va2 * vb0; s21 += (int64_t)va2 * vb1;
                s22 += (int64_t)va2 * vb2; s23 += (int64_t)va2 * vb3;
                s30 += (int64_t)va3 * vb0; s31 += (int64_t)va3 * vb1;
                s32 += (int64_t)va3 * vb2; s33 += (int64_t)va3 * vb3;
            }

            {
                int64_t s[4][4];
                uint32_t ri, cj;
                s[0][0] = s00; s[0][1] = s01; s[0][2] = s02; s[0][3] = s03;
                s[1][0] = s10; s[1][1] = s11; s[1][2] = s12; s[1][3] = s13;
                s[2][0] = s20; s[2][1] = s21; s[2][2] = s22; s[2][3] = s23;
                s[3][0] = s30; s[3][1] = s31; s[3][2] = s32; s[3][3] = s33;
                for (ri = 0u; ri < 4u; ++ri) {
                    for (cj = 0u; cj < 4u; ++cj) {
                        uint32_t rr = i + ri, cc = j + cj;
                        int64_t acc = s[ri][cj] + (bias ? (int64_t)bias[cc] : 0);
                        int32_t r_val = nma_golden_post_op_i32(acc, shift, activation);
                        if (accumulate && c_old) {
                            int64_t sum = (int64_t)c_old[(size_t)rr * n + cc] + (int64_t)r_val;
                            c[(size_t)rr * n + cc] = nma_golden_clamp_i32(sum);
                        } else {
                            c[(size_t)rr * n + cc] = r_val;
                        }
                    }
                }
            }
        }

        for (; j < n; ++j) {
            uint32_t ri;
            for (ri = 0u; ri < 4u; ++ri) {
                uint32_t rr = i + ri;
                int64_t acc = bias ? (int64_t)bias[j] : 0;
                int32_t r_val;
                for (k = 0u; k < k_elems; ++k)
                    acc += (int64_t)a[(size_t)rr * k_elems + k] * (int64_t)b[(size_t)k * n + j];
                r_val = nma_golden_post_op_i32(acc, shift, activation);
                if (accumulate && c_old) {
                    int64_t sum = (int64_t)c_old[(size_t)rr * n + j] + (int64_t)r_val;
                    c[(size_t)rr * n + j] = nma_golden_clamp_i32(sum);
                } else {
                    c[(size_t)rr * n + j] = r_val;
                }
            }
        }
    }

    for (; i < m; ++i) {
        for (j = 0u; j < n; ++j) {
            int64_t acc = bias ? (int64_t)bias[j] : 0;
            int32_t r_val;
            for (k = 0u; k < k_elems; ++k)
                acc += (int64_t)a[(size_t)i * k_elems + k] * (int64_t)b[(size_t)k * n + j];
            r_val = nma_golden_post_op_i32(acc, shift, activation);
            if (accumulate && c_old) {
                int64_t sum = (int64_t)c_old[(size_t)i * n + j] + (int64_t)r_val;
                c[(size_t)i * n + j] = nma_golden_clamp_i32(sum);
            } else {
                c[(size_t)i * n + j] = r_val;
            }
        }
    }
}

void nma_cpu_gemv_i8(const int8_t *a_mat, const int8_t *x_vec, const int32_t *bias,
                     int32_t *y, uint32_t m, uint32_t k_elems,
                     uint8_t shift, uint8_t activation)
{
    uint32_t i, k;
    for (i = 0u; i < m; ++i) {
        const int8_t *row = &a_mat[(size_t)i * k_elems];
        int64_t acc = 0;
        for (k = 0u; k < k_elems; ++k)
            acc += (int64_t)row[k] * (int64_t)x_vec[k];
        if (bias)
            acc += (int64_t)bias[i];
        y[i] = nma_golden_post_op_i32(acc, shift, activation);
    }
}
