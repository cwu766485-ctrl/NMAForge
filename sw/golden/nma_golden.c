#include "nma_golden.h"
#include <limits.h>
#include <string.h>

static int64_t arith_rshift64(int64_t v, uint8_t shift)
{
    if (shift == 0u)
        return v;
    if (shift >= 63u)
        return (v < 0) ? -1 : 0;
    if (v >= 0)
        return v >> shift;
    /* Arithmetic shift right (floor toward -infinity, matching Verilog >>>) */
    return -(((-v) + ((int64_t)1 << shift) - 1) >> shift);
}

int32_t nma_golden_clamp_i32(int64_t v)
{
    if (v > (int64_t)INT32_MAX)
        return INT32_MAX;
    if (v < (int64_t)INT32_MIN)
        return INT32_MIN;
    return (int32_t)v;
}

int8_t nma_golden_sat_i8(int64_t v)
{
    if (v > 127)
        return 127;
    if (v < -128)
        return -128;
    return (int8_t)v;
}

int32_t nma_golden_post_op_i32(int64_t acc, uint8_t shift, uint8_t activation)
{
    int64_t shifted = arith_rshift64(acc, (uint8_t)(shift & 31u));
    int64_t act = shifted;
    if (activation == 1u) {
        if (act < 0)
            act = 0;
    } else if (activation == 2u) {
        if (act < 0)
            act = 0;
        else if (act > 6)
            act = 6;
    }
    return nma_golden_clamp_i32(act);
}

int32_t nma_golden_vdot_i8(const int8_t *a, const int8_t *b, size_t n_elems,
                           uint8_t shift, uint8_t activation)
{
    int64_t acc = 0;
    size_t i;
    for (i = 0u; i < n_elems; ++i)
        acc += (int64_t)a[i] * (int64_t)b[i];
    return nma_golden_post_op_i32(acc, shift, activation);
}

void nma_golden_gemv_i8(const int8_t *a_row_major, const int8_t *b_vec,
                        const int32_t *bias, int32_t *out,
                        uint32_t m, uint32_t k_elems,
                        uint8_t shift, uint8_t activation)
{
    uint32_t r, k;
    for (r = 0u; r < m; ++r) {
        int64_t acc = bias ? (int64_t)bias[r] : 0;
        const int8_t *row = a_row_major + (size_t)r * k_elems;
        for (k = 0u; k < k_elems; ++k)
            acc += (int64_t)row[k] * (int64_t)b_vec[k];
        out[r] = nma_golden_post_op_i32(acc, shift, activation);
    }
}

void nma_golden_gemm_i8(const int8_t *a, const int8_t *b, const int32_t *bias,
                        int32_t *c, uint32_t m, uint32_t n, uint32_t k_elems,
                        uint8_t shift, uint8_t activation,
                        int accumulate, const int32_t *c_old)
{
    uint32_t r, col, k;
    for (r = 0u; r < m; ++r) {
        for (col = 0u; col < n; ++col) {
            int64_t acc = bias ? (int64_t)bias[col] : 0;
            int32_t r_val;
            for (k = 0u; k < k_elems; ++k)
                acc += (int64_t)a[(size_t)r * k_elems + k] *
                       (int64_t)b[(size_t)k * n + col];
            r_val = nma_golden_post_op_i32(acc, shift, activation);
            if (accumulate && c_old) {
                int64_t sum = (int64_t)c_old[(size_t)r * n + col] + (int64_t)r_val;
                c[(size_t)r * n + col] = nma_golden_clamp_i32(sum);
            } else {
                c[(size_t)r * n + col] = r_val;
            }
        }
    }
}

/* Pure integer IEEE-754 BF16 x BF16 -> FP32 */
uint32_t nma_golden_bf16_mul_fp32(uint16_t a, uint16_t b)
{
    uint32_t a_exp = (uint32_t)((a >> 7) & 0xffu);
    uint32_t b_exp = (uint32_t)((b >> 7) & 0xffu);
    uint32_t a_frac = (uint32_t)(a & 0x7fu);
    uint32_t b_frac = (uint32_t)(b & 0x7fu);
    uint32_t r_sign = (uint32_t)(((a >> 15) ^ (b >> 15)) & 1u);
    uint32_t a_sig, b_sig, prod, norm_sig;
    int32_t a_scale, b_scale, prod_scale, prod_msb, r_exp;
    int i;

    if ((a_exp == 0xffu && a_frac != 0u) || (b_exp == 0xffu && b_frac != 0u))
        return 0x7fc00000u;
    if ((a_exp == 0xffu && b_exp == 0u && b_frac == 0u) ||
        (b_exp == 0xffu && a_exp == 0u && a_frac == 0u))
        return 0x7fc00000u;
    if (a_exp == 0xffu || b_exp == 0xffu)
        return (r_sign << 31) | 0x7f800000u;

    if (a_exp == 0u) {
        a_sig = a_frac;
        a_scale = -133;
    } else {
        a_sig = 0x80u | a_frac;
        a_scale = (int32_t)a_exp - 134;
    }
    if (b_exp == 0u) {
        b_sig = b_frac;
        b_scale = -133;
    } else {
        b_sig = 0x80u | b_frac;
        b_scale = (int32_t)b_exp - 134;
    }
    if (a_sig == 0u || b_sig == 0u)
        return r_sign << 31;

    prod = a_sig * b_sig;
    prod_scale = a_scale + b_scale;
    prod_msb = 0;
    for (i = 0; i < 16; ++i) {
        if (prod & (1u << i))
            prod_msb = i;
    }
    r_exp = prod_scale + prod_msb;
    if (r_exp >= 128)
        return (r_sign << 31) | 0x7f800000u;
    if (r_exp >= -126) {
        int32_t sh = 23 - prod_msb;
        norm_sig = (sh >= 0) ? (prod << sh) : (prod >> (-sh));
        return (r_sign << 31) | ((uint32_t)(r_exp + 127) << 23) | (norm_sig & 0x7fffffu);
    } else {
        int32_t sub_shift = -126 - r_exp;
        int32_t rshift = prod_msb + sub_shift - 23;
        uint32_t mant;
        if (rshift <= 0) {
            mant = prod << (-rshift);
        } else if (rshift >= 31) {
            mant = 0u;
        } else {
            uint32_t rem_mask = (1u << rshift) - 1u;
            uint32_t rem = prod & rem_mask;
            uint32_t half = 1u << (rshift - 1);
            mant = prod >> rshift;
            if (rem > half || (rem == half && (mant & 1u)))
                mant++;
        }
        if (mant >= (1u << 23))
            return (r_sign << 31) | (1u << 23);
        return (r_sign << 31) | (mant & 0x7fffffu);
    }
}

/* Pure integer IEEE-754 FP16 x FP16 -> FP32 (matching ai_fp16_mul_fp32.v) */
uint32_t nma_golden_fp16_mul_fp32(uint16_t a, uint16_t b)
{
    uint32_t a_exp = (uint32_t)((a >> 10) & 0x1fu);
    uint32_t b_exp = (uint32_t)((b >> 10) & 0x1fu);
    uint32_t a_frac = (uint32_t)(a & 0x3ffu);
    uint32_t b_frac = (uint32_t)(b & 0x3ffu);
    uint32_t r_sign = (uint32_t)(((a >> 15) ^ (b >> 15)) & 1u);
    uint32_t a_sig, b_sig, prod, norm_sig;
    int32_t a_scale, b_scale, prod_scale, prod_msb, r_exp;
    int i;

    if ((a_exp == 0x1fu && a_frac != 0u) || (b_exp == 0x1fu && b_frac != 0u))
        return 0x7fc00000u;
    if ((a_exp == 0x1fu && b_exp == 0u && b_frac == 0u) ||
        (b_exp == 0x1fu && a_exp == 0u && a_frac == 0u))
        return 0x7fc00000u;
    if (a_exp == 0x1fu || b_exp == 0x1fu)
        return (r_sign << 31) | 0x7f800000u;

    if (a_exp == 0u) {
        a_sig = a_frac;
        a_scale = -24;
    } else {
        a_sig = 0x400u | a_frac;
        a_scale = (int32_t)a_exp - 25;
    }
    if (b_exp == 0u) {
        b_sig = b_frac;
        b_scale = -24;
    } else {
        b_sig = 0x400u | b_frac;
        b_scale = (int32_t)b_exp - 25;
    }
    if (a_sig == 0u || b_sig == 0u)
        return r_sign << 31;

    prod = a_sig * b_sig;
    prod_scale = a_scale + b_scale;
    prod_msb = 0;
    for (i = 0; i < 22; ++i) {
        if (prod & (1u << i))
            prod_msb = i;
    }
    r_exp = prod_scale + prod_msb;
    norm_sig = prod << (23 - prod_msb);
    return (r_sign << 31) | ((uint32_t)(r_exp + 127) << 23) | (norm_sig & 0x7fffffu);
}

static uint32_t shift_right_jam28(uint32_t val, int32_t amount)
{
    uint32_t jam = 0u;
    uint32_t shifted;
    int32_t k;
    if (amount >= 28) {
        jam = (val != 0u) ? 1u : 0u;
        shifted = 0u;
    } else if (amount <= 0) {
        shifted = val;
    } else {
        shifted = val >> amount;
        for (k = 0; k < amount; ++k) {
            if (val & (1u << k))
                jam = 1u;
        }
    }
    return shifted | jam;
}

/* Pure integer IEEE-754 FP32 add with RNE (matching ai_fp32_add.v) */
uint32_t nma_golden_fp32_add(uint32_t a_bits, uint32_t b_bits)
{
    uint32_t sign_a = (a_bits >> 31) & 1u;
    uint32_t sign_b = (b_bits >> 31) & 1u;
    uint32_t exp_a_f = (a_bits >> 23) & 0xffu;
    uint32_t exp_b_f = (b_bits >> 23) & 0xffu;
    uint32_t frac_a = a_bits & 0x7fffffu;
    uint32_t frac_b = b_bits & 0x7fffffu;
    int a_nan = (exp_a_f == 0xffu) && (frac_a != 0u);
    int b_nan = (exp_b_f == 0xffu) && (frac_b != 0u);
    int a_inf = (exp_a_f == 0xffu) && (frac_a == 0u);
    int b_inf = (exp_b_f == 0xffu) && (frac_b == 0u);
    int a_zero = (exp_a_f == 0u) && (frac_a == 0u);
    int b_zero = (exp_b_f == 0u) && (frac_b == 0u);
    uint32_t sig_a = (exp_a_f ? (1u << 23) : 0u) | frac_a;
    uint32_t sig_b = (exp_b_f ? (1u << 23) : 0u) | frac_b;
    int32_t exp_a = (exp_a_f == 0u) ? -126 : ((int32_t)exp_a_f - 127);
    int32_t exp_b = (exp_b_f == 0u) ? -126 : ((int32_t)exp_b_f - 127);
    uint32_t large_ext, small_raw, small_ext, work_ext;
    int32_t large_exp, exp_work;
    uint32_t res_sign;
    uint32_t guard, round_bit, sticky, lsb, round_inc, rounded_sig;

    if (a_nan || b_nan || (a_inf && b_inf && sign_a != sign_b))
        return 0x7fc00000u;
    if (a_inf)
        return (sign_a << 31) | 0x7f800000u;
    if (b_inf)
        return (sign_b << 31) | 0x7f800000u;
    if (a_zero && b_zero)
        return (sign_a & sign_b) << 31;
    if (a_zero)
        return b_bits;
    if (b_zero)
        return a_bits;

    if (exp_a > exp_b || (exp_a == exp_b && sig_a >= sig_b)) {
        large_ext = sig_a << 3;
        small_raw = sig_b << 3;
        large_exp = exp_a;
        res_sign = sign_a;
    } else {
        large_ext = sig_b << 3;
        small_raw = sig_a << 3;
        large_exp = exp_b;
        res_sign = sign_b;
    }
    small_ext = shift_right_jam28(small_raw, large_exp - ((exp_a > exp_b || (exp_a == exp_b && sig_a >= sig_b)) ? exp_b : exp_a));

    if (sign_a == sign_b) {
        uint32_t add_ext = large_ext + small_ext;
        if (add_ext & (1u << 27)) {
            work_ext = shift_right_jam28(add_ext, 1);
            exp_work = large_exp + 1;
        } else {
            work_ext = add_ext;
            exp_work = large_exp;
        }
    } else {
        uint32_t diff_ext = large_ext - small_ext;
        int32_t norm_shift = 0;
        int32_t max_sub_shift;
        int k;
        if (diff_ext == 0u)
            return 0u;
        for (k = 26; k >= 0; --k) {
            if (diff_ext & (1u << k)) {
                norm_shift = 26 - k;
                break;
            }
        }
        max_sub_shift = large_exp + 126;
        if (norm_shift <= max_sub_shift) {
            work_ext = diff_ext << norm_shift;
            exp_work = large_exp - norm_shift;
        } else {
            work_ext = diff_ext << max_sub_shift;
            exp_work = -126;
        }
    }

    guard     = (work_ext >> 2) & 1u;
    round_bit = (work_ext >> 1) & 1u;
    sticky    = work_ext & 1u;
    lsb       = (work_ext >> 3) & 1u;
    round_inc = (guard && (round_bit || sticky || lsb)) ? 1u : 0u;
    rounded_sig = ((work_ext >> 3) & 0xffffffu) + round_inc;

    if (rounded_sig & (1u << 24)) {
        rounded_sig >>= 1;
        exp_work += 1;
    }

    if (exp_work > 127)
        return (res_sign << 31) | 0x7f800000u;
    if ((rounded_sig & (1u << 23)) == 0u)
        return (res_sign << 31) | (rounded_sig & 0x7fffffu);
    return (res_sign << 31) | ((uint32_t)(exp_work + 127) << 23) | (rounded_sig & 0x7fffffu);
}

uint32_t nma_golden_bf16_dot_fp32(const uint16_t *a, const uint16_t *b, size_t len)
{
    uint32_t acc = 0u;
    size_t i;
    for (i = 0u; i < len; ++i) {
        uint32_t prod = nma_golden_bf16_mul_fp32(a[i], b[i]);
        acc = nma_golden_fp32_add(acc, prod);
    }
    return acc;
}

uint32_t nma_golden_fp16_dot_fp32(const uint16_t *a, const uint16_t *b, size_t len)
{
    uint32_t acc = 0u;
    size_t i;
    for (i = 0u; i < len; ++i) {
        uint32_t prod = nma_golden_fp16_mul_fp32(a[i], b[i]);
        acc = nma_golden_fp32_add(acc, prod);
    }
    return acc;
}

void nma_golden_conv3x3_i8(const int8_t *in_hw, const int8_t *w_3x3,
                           int32_t *out, uint32_t height, uint32_t width)
{
    uint32_t r, c, kr, kc;
    uint32_t out_w = width - 2u;
    for (r = 0u; r + 2u < height; ++r) {
        for (c = 0u; c + 2u < width; ++c) {
            int32_t sum = 0;
            for (kr = 0u; kr < 3u; ++kr) {
                for (kc = 0u; kc < 3u; ++kc) {
                    sum += (int32_t)in_hw[(size_t)(r + kr) * width + (c + kc)] *
                           (int32_t)w_3x3[kr * 3u + kc];
                }
            }
            out[(size_t)r * out_w + c] = sum;
        }
    }
}

static int32_t exp2_pwl_q15(int32_t delta_q8_8)
{
    uint32_t mag, ip, fr, base, nxt;
    if (delta_q8_8 >= 0)
        return 32768;
    mag = (uint32_t)(-delta_q8_8);
    ip = (mag >> 8) & 0xffu;
    fr = mag & 0xffu;
    if (ip >= 15u)
        return 0;
    base = 32768u >> ip;
    nxt = base >> 1;
    return (int32_t)(base - (((base - nxt) * fr) >> 8));
}

void nma_golden_softmax_q15(const int32_t *scores_q88, int32_t *out_q15, uint32_t len)
{
    int32_t mx;
    uint64_t sum = 0u;
    uint32_t i;
    if (len == 0u)
        return;
    mx = scores_q88[0];
    for (i = 1u; i < len; ++i) {
        if (scores_q88[i] > mx)
            mx = scores_q88[i];
    }
    for (i = 0u; i < len; ++i) {
        out_q15[i] = exp2_pwl_q15(scores_q88[i] - mx);
        sum += (uint64_t)out_q15[i];
    }
    if (sum == 0u)
        return;
    for (i = 0u; i < len; ++i) {
        uint64_t q = ((uint64_t)out_q15[i] << 15) / sum;
        out_q15[i] = (q > 32768u) ? 32768 : (int32_t)q;
    }
}

void nma_golden_causal_softmax_q15(const int32_t *scores_q88, int32_t *out_q15,
                                   uint32_t len, uint32_t query_idx)
{
    uint32_t vis = (query_idx + 1u < len) ? (query_idx + 1u) : len;
    uint32_t i;
    if (len == 0u)
        return;
    nma_golden_softmax_q15(scores_q88, out_q15, vis);
    for (i = vis; i < len; ++i)
        out_q15[i] = 0;
}

static uint32_t isqrt_u64(uint64_t v)
{
    uint64_t x = v;
    uint64_t r = 0u;
    uint64_t bit = (uint64_t)1u << 62;
    while (bit > x)
        bit >>= 2;
    while (bit != 0u) {
        if (x >= r + bit) {
            x -= r + bit;
            r = (r >> 1) + bit;
        } else {
            r >>= 1;
        }
        bit >>= 2;
    }
    return (uint32_t)r;
}

void nma_golden_rmsnorm_q15(const int32_t *x, const int32_t *gamma_q15,
                            int32_t *out, uint32_t len, int32_t eps)
{
    uint64_t sq_sum = 0u;
    uint32_t i;
    uint64_t mean_sq, root, recip;
    int32_t eff_eps = (eps == 0) ? 1 : eps;
    if (len == 0u)
        return;
    for (i = 0u; i < len; ++i) {
        int64_t v = (int64_t)x[i];
        sq_sum += (uint64_t)(v * v);
    }
    mean_sq = sq_sum / (uint64_t)len;
    root = isqrt_u64(mean_sq + (uint64_t)(eff_eps > 0 ? eff_eps : 0));
    if (root == 0u)
        root = 1u;
    recip = ((uint64_t)1u << 30) / root;
    for (i = 0u; i < len; ++i) {
        int64_t scaled = nma_golden_clamp_i32(arith_rshift64((int64_t)x[i] * (int64_t)gamma_q15[i], 15u));
        int64_t norm = arith_rshift64(scaled * (int64_t)recip, 30u);
        out[i] = nma_golden_clamp_i32(norm);
    }
}

void nma_golden_layernorm_q15(const int32_t *x, const int32_t *gamma_q15,
                              const int32_t *beta, int32_t *out,
                              uint32_t len, int32_t eps)
{
    int64_t sum = 0;
    int64_t mean;
    uint64_t var_sum = 0u;
    uint64_t var, root, recip;
    uint32_t i;
    int32_t eff_eps = (eps == 0) ? 1 : eps;
    if (len == 0u)
        return;
    for (i = 0u; i < len; ++i)
        sum += (int64_t)x[i];
    mean = sum / (int64_t)len; /* C11 truncates toward zero, matching RTL */
    for (i = 0u; i < len; ++i) {
        int64_t d = (int64_t)x[i] - mean;
        var_sum += (uint64_t)(d * d);
    }
    var = var_sum / (uint64_t)len;
    root = isqrt_u64(var + (uint64_t)(eff_eps > 0 ? eff_eps : 0));
    if (root == 0u)
        root = 1u;
    recip = ((uint64_t)1u << 30) / root;
    for (i = 0u; i < len; ++i) {
        int64_t d = (int64_t)x[i] - mean;
        int64_t scaled = nma_golden_clamp_i32(arith_rshift64(d * (int64_t)gamma_q15[i], 15u));
        int64_t norm = arith_rshift64(scaled * (int64_t)recip, 30u);
        int64_t with_beta = norm + (beta ? (int64_t)beta[i] : 0);
        out[i] = nma_golden_clamp_i32(with_beta);
    }
}

void nma_golden_residual_i32(const int32_t *x, const int32_t *y,
                             int32_t *out, uint32_t len, uint8_t shift)
{
    uint32_t i;
    for (i = 0u; i < len; ++i) {
        int64_t s = (int64_t)x[i] + (int64_t)y[i];
        out[i] = nma_golden_clamp_i32(arith_rshift64(s, (uint8_t)(shift & 31u)));
    }
}

void nma_golden_gelu_q8_8(const int32_t *x, int32_t *out, uint32_t len)
{
    uint32_t i;
    for (i = 0u; i < len; ++i) {
        int64_t v = (int64_t)x[i];
        if (v <= -512)
            out[i] = 0;
        else if (v >= 512)
            out[i] = (int32_t)v;
        else
            out[i] = nma_golden_clamp_i32(arith_rshift64(v * (v + 512), 10u));
    }
}

void nma_golden_silu_q8_8(const int32_t *x, int32_t *out, uint32_t len)
{
    uint32_t i;
    for (i = 0u; i < len; ++i) {
        int64_t v = (int64_t)x[i];
        if (v <= -768)
            out[i] = 0;
        else if (v >= 768)
            out[i] = (int32_t)v;
        else
            out[i] = nma_golden_clamp_i32((v * (v + 768)) / 1536);
    }
}

void nma_golden_requant_i8(const int32_t *x, int8_t *out, uint32_t len,
                           uint8_t shift, int round_nearest)
{
    uint32_t i;
    uint8_t sh = (uint8_t)(shift & 31u);
    int64_t bias = (round_nearest && sh > 0u) ? ((int64_t)1 << (sh - 1u)) : 0;
    for (i = 0u; i < len; ++i)
        out[i] = nma_golden_sat_i8(arith_rshift64((int64_t)x[i] + bias, sh));
}

void nma_golden_lut_act(const int32_t *x, const int8_t *lut256,
                        int32_t *out, uint32_t len, uint8_t shift)
{
    uint32_t i;
    uint8_t sh = (uint8_t)(shift & 31u);
    int64_t bias = (sh > 0u) ? ((int64_t)1 << (sh - 1u)) : 0;
    for (i = 0u; i < len; ++i) {
        int8_t code = nma_golden_sat_i8(arith_rshift64((int64_t)x[i] + bias, sh));
        out[i] = (int32_t)lut256[(int)code + 128];
    }
}

void nma_golden_expand_i4_superblock(const uint32_t sb_words[64], uint8_t out_bytes[480])
{
    uint32_t line_idx;
    uint32_t b;
    uint32_t shifts[30];
    for (line_idx = 0u; line_idx < 30u; ++line_idx) {
        uint32_t w = sb_words[line_idx / 8u];
        uint32_t nib = (w >> ((line_idx % 8u) * 4u)) & 0xfu;
        shifts[line_idx] = (nib > 4u) ? 4u : nib;
    }
    for (b = 0u; b < 15u; ++b) {
        const uint32_t *beat = &sb_words[4u * (1u + b)];
        uint32_t half;
        for (half = 0u; half < 2u; ++half) {
            uint32_t out_row = 2u * b + half;
            uint32_t sh = shifts[out_row];
            uint32_t w0 = beat[half * 2u + 0u];
            uint32_t w1 = beat[half * 2u + 1u];
            uint32_t k;
            for (k = 0u; k < 16u; ++k) {
                uint32_t src_w = (k < 8u) ? w0 : w1;
                uint32_t nib = (src_w >> ((k % 8u) * 4u)) & 0xfu;
                int32_t snib = (nib & 8u) ? ((int32_t)nib - 16) : (int32_t)nib;
                int8_t val = nma_golden_sat_i8((int64_t)snib << sh);
                out_bytes[out_row * 16u + k] = (uint8_t)val;
            }
        }
    }
}

void nma_golden_attention_i8(
    const int8_t *x_i8, const int8_t *wq, const int8_t *wk, const int8_t *wv,
    const int8_t *wo, uint32_t seq_len, uint32_t d_model,
    uint8_t qkv_shift, uint8_t qk_shift, uint8_t av_shift, uint8_t out_shift,
    int32_t *out_i32)
{
    int32_t q32[1024], k32[1024], v32[1024], s32[1024], p32[1024], av32[1024];
    int8_t q8[1024], k8[1024], v8[1024], p8[1024], av8[1024];
    uint32_t r, c;

    nma_golden_gemm_i8(x_i8, wq, NULL, q32, seq_len, d_model, d_model, 0u, 0u, 0, NULL);
    nma_golden_gemm_i8(x_i8, wk, NULL, k32, seq_len, d_model, d_model, 0u, 0u, 0, NULL);
    nma_golden_gemm_i8(x_i8, wv, NULL, v32, seq_len, d_model, d_model, 0u, 0u, 0, NULL);
    nma_golden_requant_i8(q32, q8, seq_len * d_model, qkv_shift, 0);
    nma_golden_requant_i8(k32, k8, seq_len * d_model, qkv_shift, 0);
    nma_golden_requant_i8(v32, v8, seq_len * d_model, qkv_shift, 0);

    /* Q * K^T */
    {
        int8_t kt8[1024];
        for (r = 0u; r < seq_len; ++r)
            for (c = 0u; c < d_model; ++c)
                kt8[c * seq_len + r] = k8[r * d_model + c];
        nma_golden_gemm_i8(q8, kt8, NULL, s32, seq_len, seq_len, d_model, qk_shift, 0u, 0, NULL);
    }

    for (r = 0u; r < seq_len; ++r) {
        nma_golden_causal_softmax_q15(&s32[r * seq_len], &p32[r * seq_len], seq_len, r);
        nma_golden_requant_i8(&p32[r * seq_len], &p8[r * seq_len], seq_len, 8u, 0);
    }

    nma_golden_gemm_i8(p8, v8, NULL, av32, seq_len, d_model, seq_len, 0u, 0u, 0, NULL);
    nma_golden_requant_i8(av32, av8, seq_len * d_model, av_shift, 0);
    nma_golden_gemm_i8(av8, wo, NULL, out_i32, seq_len, d_model, d_model, out_shift, 0u, 0, NULL);
}

void nma_golden_ffn_i8(
    const int8_t *x_i8, const int8_t *w_up, const int8_t *w_down,
    const int32_t *residual_i32, const int32_t *gamma_q15, const int32_t *beta_i32,
    uint32_t seq_len, uint32_t d_model, uint32_t d_ff,
    uint8_t up_shift, uint8_t req_shift, uint8_t down_shift,
    int use_silu, int32_t *out_i32)
{
    int32_t up32[2048], act32[2048], down32[2048], res32[2048];
    int8_t act8[2048];
    uint32_t r;

    nma_golden_gemm_i8(x_i8, w_up, NULL, up32, seq_len, d_ff, d_model, up_shift, 0u, 0, NULL);
    if (use_silu)
        nma_golden_silu_q8_8(up32, act32, seq_len * d_ff);
    else
        nma_golden_gelu_q8_8(up32, act32, seq_len * d_ff);
    nma_golden_requant_i8(act32, act8, seq_len * d_ff, req_shift, 0);
    nma_golden_gemm_i8(act8, w_down, NULL, down32, seq_len, d_model, d_ff, down_shift, 0u, 0, NULL);

    if (residual_i32) {
        nma_golden_residual_i32(down32, residual_i32, res32, seq_len * d_model, 0u);
    } else {
        memcpy(res32, down32, (size_t)(seq_len * d_model) * sizeof(int32_t));
    }

    if (gamma_q15) {
        for (r = 0u; r < seq_len; ++r) {
            if (beta_i32)
                nma_golden_layernorm_q15(&res32[r * d_model], gamma_q15, beta_i32,
                                         &out_i32[r * d_model], d_model, 1);
            else
                nma_golden_rmsnorm_q15(&res32[r * d_model], gamma_q15,
                                       &out_i32[r * d_model], d_model, 1);
        }
    } else {
        memcpy(out_i32, res32, (size_t)(seq_len * d_model) * sizeof(int32_t));
    }
}
