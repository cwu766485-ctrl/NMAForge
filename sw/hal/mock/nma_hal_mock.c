#include "nma_hal_mock.h"
#include "nma_regs.h"
#include "nma_golden.h"
#include <string.h>

static uint32_t rd_le32(const uint8_t *p)
{
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static void wr_le32(uint8_t *p, uint32_t v)
{
    p[0] = (uint8_t)(v & 0xffu);
    p[1] = (uint8_t)((v >> 8) & 0xffu);
    p[2] = (uint8_t)((v >> 16) & 0xffu);
    p[3] = (uint8_t)((v >> 24) & 0xffu);
}

static uint32_t mock_reg_get(const nma_mock_ctx_t *c, uint32_t off)
{
    return c->regs[off >> 2];
}

static void mock_reg_set(nma_mock_ctx_t *c, uint32_t off, uint32_t val)
{
    c->regs[off >> 2] = val;
}

static void mock_init_regs(nma_mock_ctx_t *c)
{
    memset(c->regs, 0, sizeof(c->regs));
    mock_reg_set(c, NMA_REG_VERSION, NMA_VERSION_A10);
    mock_reg_set(c, NMA_REG_CAP, 0x001fff17u);
    mock_reg_set(c, NMA_REG_CAP2, c->enable_cnm ? 0x00000fffu : 0x000007ffu);
    mock_reg_set(c, NMA_REG_ABI_INFO, 0x10400407u);
    mock_reg_set(c, NMA_REG_SPAD_INFO, c->spad_bytes);
    mock_reg_set(c, NMA_REG_DMA_CFG, 0x00000402u);
    c->hw_cmd_head = 0u;
    c->hw_cpl_tail = 0u;
    c->hw_events = 0u;
}

static void mock_emit_cpl(nma_mock_ctx_t *c, uint16_t task_id, uint8_t status,
                          uint8_t err, uint32_t result, uint32_t elements)
{
    uint32_t cpl_base = mock_reg_get(c, NMA_REG_CPL_BASE);
    uint32_t cpl_size = mock_reg_get(c, NMA_REG_CPL_SIZE);
    uint32_t addr;
    if (cpl_size == 0u)
        return;
    addr = cpl_base + c->hw_cpl_tail * 16u;
    if (addr + 16u <= c->spad_bytes) {
        wr_le32(&c->spad[addr + 0u], (uint32_t)task_id);
        wr_le32(&c->spad[addr + 4u], ((uint32_t)err << 4) | (uint32_t)status);
        wr_le32(&c->spad[addr + 8u], result);
        wr_le32(&c->spad[addr + 12u], elements);
    }
    c->hw_cpl_tail = (c->hw_cpl_tail + 1u >= cpl_size) ? 0u : (c->hw_cpl_tail + 1u);
    mock_reg_set(c, NMA_REG_CPL_TAIL, c->hw_cpl_tail);
}

static void mock_run_dma(nma_mock_ctx_t *c, uint64_t ext_addr, uint32_t spad_addr,
                         uint16_t row_words, uint16_t row_count,
                         uint32_t ext_stride, uint32_t spad_stride,
                         int is_store, int expand_i4, uint8_t *out_err)
{
    uint32_t r, w;
    uint32_t rows = (row_count == 0u) ? 1u : (uint32_t)row_count;
    uint32_t ext_off_base = (uint32_t)(ext_addr & (NMA_MOCK_DDR_MAX_BYTES - 1u));
    *out_err = 0u;

    if (c->inject_dma_err) {
        *out_err = c->inject_dma_err;
        return;
    }

    if (expand_i4) {
        uint32_t n_sb = row_words / 64u;
        uint32_t sb;
        if (is_store || row_count != 0u || (row_words % 64u) != 0u ||
            (spad_addr & 15u) != 0u || (ext_addr & 255u) != 0u) {
            *out_err = NMA_DMA_ERR_CONFIG;
            return;
        }
        if (spad_addr + n_sb * 480u > c->spad_bytes) {
            *out_err = NMA_DMA_ERR_SPAD;
            return;
        }
        for (sb = 0u; sb < n_sb; ++sb) {
            uint32_t sb_words[64];
            uint32_t i;
            for (i = 0u; i < 64u; ++i)
                sb_words[i] = rd_le32(&c->ddr[ext_off_base + sb * 256u + i * 4u]);
            nma_golden_expand_i4_superblock(sb_words, &c->spad[spad_addr + sb * 480u]);
        }
        return;
    }

    for (r = 0u; r < rows; ++r) {
        uint32_t e_row = ext_off_base + r * ext_stride;
        uint32_t s_row = spad_addr + r * spad_stride;
        if (s_row + (uint32_t)row_words * 4u > c->spad_bytes) {
            *out_err = NMA_DMA_ERR_SPAD;
            return;
        }
        for (w = 0u; w < row_words; ++w) {
            if (is_store)
                wr_le32(&c->ddr[e_row + w * 4u], rd_le32(&c->spad[s_row + w * 4u]));
            else
                wr_le32(&c->spad[s_row + w * 4u], rd_le32(&c->ddr[e_row + w * 4u]));
        }
    }
    {
        uint32_t bytes = rows * (uint32_t)row_words * 4u;
        uint32_t dma_cyc = (bytes + 15u) / 16u + 4u;
        if (is_store) {
            mock_reg_set(c, NMA_REG_PERF_DMA_WRITE_BYTES,
                         mock_reg_get(c, NMA_REG_PERF_DMA_WRITE_BYTES) + bytes);
            mock_reg_set(c, NMA_REG_PERF_DMA_AW_COUNT,
                         mock_reg_get(c, NMA_REG_PERF_DMA_AW_COUNT) + rows);
        } else {
            mock_reg_set(c, NMA_REG_PERF_DMA_READ_BYTES,
                         mock_reg_get(c, NMA_REG_PERF_DMA_READ_BYTES) + bytes);
            mock_reg_set(c, NMA_REG_PERF_DMA_AR_COUNT,
                         mock_reg_get(c, NMA_REG_PERF_DMA_AR_COUNT) + rows);
        }
        mock_reg_set(c, NMA_REG_PERF_DMA, mock_reg_get(c, NMA_REG_PERF_DMA) + dma_cyc);
        mock_reg_set(c, NMA_REG_PERF_TOTAL, mock_reg_get(c, NMA_REG_PERF_TOTAL) + dma_cyc);
    }
}

static void mock_exec_desc(nma_mock_ctx_t *c, const uint32_t d[16])
{
    uint8_t op = (uint8_t)(d[0] & 0xffu);
    uint16_t task_id = (uint16_t)(d[0] >> 16);
    uint32_t src0 = d[1];
    uint32_t src1 = d[2];
    uint32_t bias_base = d[3];
    uint32_t dst = d[4];
    uint16_t m = (uint16_t)(d[5] & 0xffffu);
    uint16_t n = (uint16_t)(d[5] >> 16);
    uint16_t k_or_len = (uint16_t)(d[6] & 0xffffu);
    uint8_t flags = (uint8_t)(d[7] & 0xffu);
    uint8_t shift = (uint8_t)(d[9] & 31u);
    uint8_t act = (uint8_t)((d[9] >> 5) & 3u);
    uint8_t ver = (uint8_t)(d[15] & 0xffu);

    if (c->inject_hw_err) {
        mock_emit_cpl(c, task_id, NMA_CPL_STATUS_ERROR, c->inject_hw_err, 0u, 0u);
        mock_reg_set(c, NMA_REG_STATUS, NMA_STATUS_DONE | NMA_STATUS_ERROR);
        mock_reg_set(c, NMA_REG_ERROR, c->inject_hw_err);
        mock_reg_set(c, NMA_REG_ERROR_INFO, (NMA_ERR_SRC_COMMAND << 4) | c->inject_hw_err);
        return;
    }

    if (ver != NMA_DESC_V7 && ver != NMA_DESC_V3 && ver != NMA_DESC_V4 &&
        ver != NMA_DESC_V5 && ver != NMA_DESC_V6) {
        mock_emit_cpl(c, task_id, NMA_CPL_STATUS_ERROR, NMA_HW_ERR_DESC, 0u, 0u);
        return;
    }

    if ((op == NMA_OP_BANKED_VDOT || op == NMA_OP_BANKED_GEMV) && !c->enable_cnm) {
        mock_emit_cpl(c, task_id, NMA_CPL_STATUS_ERROR, NMA_HW_ERR_OP, 0u, 0u);
        mock_reg_set(c, NMA_REG_STATUS, NMA_STATUS_DONE | NMA_STATUS_ERROR);
        mock_reg_set(c, NMA_REG_ERROR, NMA_HW_ERR_OP);
        mock_reg_set(c, NMA_REG_ERROR_INFO, (NMA_ERR_SRC_COMMAND << 4) | NMA_HW_ERR_OP);
        return;
    }

    if (op == NMA_OP_DMA_COPY) {
        uint64_t ext = ((uint64_t)src1 << 32) | (uint64_t)src0;
        uint8_t derr = 0u;
        mock_run_dma(c, ext, dst, k_or_len, m, d[10], d[12],
                     (flags & NMA_DESC_F_DMA_STORE) != 0u,
                     (flags & NMA_DESC_F_DMA_EXPAND_I4) != 0u, &derr);
        if (derr != 0u) {
            mock_emit_cpl(c, task_id, NMA_CPL_STATUS_ERROR, derr,
                          (NMA_ERR_SRC_DMA << 28), 0u);
            mock_reg_set(c, NMA_REG_STATUS, NMA_STATUS_DONE | NMA_STATUS_ERROR);
            mock_reg_set(c, NMA_REG_ERROR, derr);
            mock_reg_set(c, NMA_REG_ERROR_INFO, (NMA_ERR_SRC_DMA << 4) | derr);
        } else {
            mock_emit_cpl(c, task_id, NMA_CPL_STATUS_DONE, 0u, 0u,
                          (m == 0u) ? k_or_len : (uint32_t)m * (uint32_t)k_or_len);
        }
        return;
    }

    if (op == NMA_OP_VDOT_INT8 || op == NMA_OP_BANKED_VDOT) {
        uint32_t words = (op == NMA_OP_BANKED_VDOT) ? ((uint32_t)k_or_len * 4u) : k_or_len;
        int32_t res = nma_golden_vdot_i8((const int8_t *)&c->spad[src0],
                                         (const int8_t *)&c->spad[src1],
                                         (size_t)words * 4u, shift, act);
        wr_le32(&c->spad[dst], (uint32_t)res);
        mock_emit_cpl(c, task_id, NMA_CPL_STATUS_DONE, 0u, (uint32_t)res, 1u);
        return;
    }

    if (op == NMA_OP_FP16_DOT_ACC_FP32 || op == NMA_OP_BF16_DOT_ACC_FP32) {
        uint16_t a_buf[256], b_buf[256];
        uint32_t i;
        uint32_t res;
        for (i = 0u; i < k_or_len && i < 256u; ++i) {
            uint32_t wa = rd_le32(&c->spad[src0 + (i / 2u) * 4u]);
            uint32_t wb = rd_le32(&c->spad[src1 + (i / 2u) * 4u]);
            a_buf[i] = (i & 1u) ? (uint16_t)(wa >> 16) : (uint16_t)(wa & 0xffffu);
            b_buf[i] = (i & 1u) ? (uint16_t)(wb >> 16) : (uint16_t)(wb & 0xffffu);
        }
        res = (op == NMA_OP_FP16_DOT_ACC_FP32)
                  ? nma_golden_fp16_dot_fp32(a_buf, b_buf, k_or_len)
                  : nma_golden_bf16_dot_fp32(a_buf, b_buf, k_or_len);
        wr_le32(&c->spad[dst], res);
        mock_emit_cpl(c, task_id, NMA_CPL_STATUS_DONE, 0u, res, 1u);
        return;
    }

    if (op == NMA_OP_TENSOR_GEMM) {
        /* Unpack 4x4 tile-major A [m, 4*k] and B [4*k, n] */
        uint32_t k_elems = (uint32_t)k_or_len * 4u;
        int8_t a_lin[16384], b_lin[16384];
        int32_t bias_buf[256], c_old[4096], c_out[4096];
        uint32_t r, col, k;
        if (!m || !n || !k_elems ||
            (uint64_t)m * k_elems > sizeof(a_lin) || (uint64_t)n * k_elems > sizeof(b_lin) ||
            n > sizeof(bias_buf) / sizeof(*bias_buf) ||
            (uint32_t)m * n > sizeof(c_out) / sizeof(*c_out) ||
            (uint64_t)src0 + ((m + 3u) & ~3u) * (uint64_t)k_elems > c->spad_bytes ||
            (uint64_t)src1 + ((n + 3u) & ~3u) * (uint64_t)k_elems > c->spad_bytes ||
            (uint64_t)dst + (uint64_t)m * n * 4u > c->spad_bytes ||
            ((flags & NMA_DESC_F_BIAS) && (uint64_t)bias_base + n * 4u > c->spad_bytes)) {
            mock_emit_cpl(c, task_id, NMA_CPL_STATUS_ERROR, NMA_HW_ERR_DESC, 0u, 0u);
            return;
        }
        for (r = 0u; r < m; ++r) {
            for (k = 0u; k < k_or_len; ++k) {
                uint32_t widx = ((r / 4u) * k_or_len + k) * 4u + (r % 4u);
                uint32_t w = rd_le32(&c->spad[src0 + widx * 4u]);
                for (col = 0u; col < 4u; ++col)
                    a_lin[r * k_elems + k * 4u + col] = (int8_t)((w >> (col * 8u)) & 0xffu);
            }
        }
        for (col = 0u; col < n; ++col) {
            for (k = 0u; k < k_or_len; ++k) {
                uint32_t widx = ((col / 4u) * k_or_len + k) * 4u + (col % 4u);
                uint32_t w = rd_le32(&c->spad[src1 + widx * 4u]);
                for (r = 0u; r < 4u; ++r)
                    b_lin[(k * 4u + r) * n + col] = (int8_t)((w >> (r * 8u)) & 0xffu);
            }
        }
        if (flags & NMA_DESC_F_BIAS) {
            for (col = 0u; col < n; ++col)
                bias_buf[col] = (int32_t)rd_le32(&c->spad[bias_base + col * 4u]);
        }
        if (flags & NMA_DESC_F_GEMM_ACC) {
            for (r = 0u; r < (uint32_t)m * (uint32_t)n; ++r)
                c_old[r] = (int32_t)rd_le32(&c->spad[dst + r * 4u]);
        }
        nma_golden_gemm_i8(a_lin, b_lin, (flags & NMA_DESC_F_BIAS) ? bias_buf : NULL,
                           c_out, m, n, k_elems, shift, act,
                           (flags & NMA_DESC_F_GEMM_ACC) != 0u, c_old);
        for (r = 0u; r < (uint32_t)m * (uint32_t)n; ++r)
            wr_le32(&c->spad[dst + r * 4u], (uint32_t)c_out[r]);
        {
            uint32_t mac_cyc = (((uint32_t)m + 3u) / 4u) * (((uint32_t)n + 3u) / 4u) *
                               (uint32_t)k_or_len;
            uint32_t tot_cyc = mac_cyc + 8u;
            mock_reg_set(c, NMA_REG_PERF_MATRIX_MAC_CYCLES,
                         mock_reg_get(c, NMA_REG_PERF_MATRIX_MAC_CYCLES) + mac_cyc);
            mock_reg_set(c, NMA_REG_PERF_MATRIX_CYCLES,
                         mock_reg_get(c, NMA_REG_PERF_MATRIX_CYCLES) + tot_cyc);
            mock_reg_set(c, NMA_REG_PERF_COMPUTE,
                         mock_reg_get(c, NMA_REG_PERF_COMPUTE) + tot_cyc);
            mock_reg_set(c, NMA_REG_PERF_TOTAL,
                         mock_reg_get(c, NMA_REG_PERF_TOTAL) + tot_cyc);
            mock_reg_set(c, NMA_REG_CYCLES, tot_cyc);
        }
        mock_emit_cpl(c, task_id, NMA_CPL_STATUS_DONE, 0u,
                      (uint32_t)c_out[(uint32_t)m * (uint32_t)n - 1u],
                      (uint32_t)m * (uint32_t)n);
        return;
    }

    if (op == NMA_OP_SOFTMAX_Q15 || op == NMA_OP_CAUSAL_SOFTMAX_Q15 ||
        op == NMA_OP_RMSNORM_Q15 || op == NMA_OP_LAYERNORM_Q15 ||
        op == NMA_OP_RESIDUAL_I32 || op == NMA_OP_GELU_Q8_8 ||
        op == NMA_OP_SILU_Q8_8 || op == NMA_OP_REQUANT_I8) {
        int32_t s0[4096], s1[4096], sb[4096], sd[4096];
        uint32_t i, len = k_or_len;
        uint32_t result_bytes = op == NMA_OP_REQUANT_I8 && (flags & NMA_DESC_F_PACK_I8)
                                ? ((len + 3u) & ~3u) : len * 4u;
        if (!len || len > sizeof(s0) / sizeof(*s0) ||
            (uint64_t)src0 + len * 4u > c->spad_bytes ||
            (uint64_t)src1 + len * 4u > c->spad_bytes ||
            (uint64_t)bias_base + len * 4u > c->spad_bytes ||
            (uint64_t)dst + result_bytes > c->spad_bytes) {
            mock_emit_cpl(c, task_id, NMA_CPL_STATUS_ERROR, NMA_HW_ERR_DESC, 0u, 0u);
            return;
        }
        for (i = 0u; i < len; ++i) {
            s0[i] = (int32_t)rd_le32(&c->spad[src0 + i * 4u]);
            if (op == NMA_OP_RESIDUAL_I32 || op == NMA_OP_RMSNORM_Q15 || op == NMA_OP_LAYERNORM_Q15)
                s1[i] = (int32_t)rd_le32(&c->spad[src1 + i * 4u]);
            if (bias_base != 0u) sb[i] = (int32_t)rd_le32(&c->spad[bias_base + i * 4u]);
        }
        if (op == NMA_OP_SOFTMAX_Q15) {
            nma_golden_softmax_q15(s0, sd, len);
        } else if (op == NMA_OP_CAUSAL_SOFTMAX_Q15) {
            nma_golden_causal_softmax_q15(s0, sd, len, d[8]);
        } else if (op == NMA_OP_RMSNORM_Q15) {
            nma_golden_rmsnorm_q15(s0, s1, sd, len, (int32_t)d[8]);
        } else if (op == NMA_OP_LAYERNORM_Q15) {
            nma_golden_layernorm_q15(s0, s1, bias_base ? sb : NULL, sd, len, (int32_t)d[8]);
        } else if (op == NMA_OP_RESIDUAL_I32) {
            nma_golden_residual_i32(s0, s1, sd, len, shift);
        } else if (op == NMA_OP_GELU_Q8_8) {
            nma_golden_gelu_q8_8(s0, sd, len);
        } else if (op == NMA_OP_SILU_Q8_8) {
            nma_golden_silu_q8_8(s0, sd, len);
        } else {
            int8_t req[sizeof(s0) / sizeof(*s0)] = {0};
            nma_golden_requant_i8(s0, req, len, shift, (flags & NMA_DESC_F_SFU_LUT_OR_RND) != 0u);
            if (flags & NMA_DESC_F_PACK_I8) {
                const int tile_a = (flags & NMA_DESC_F_PACK_I8_TILE_A) != 0u;
                if (tile_a && (!m || !n || ((m | n) & 3u) || (uint32_t)m * n != len)) {
                    mock_emit_cpl(c, task_id, NMA_CPL_STATUS_ERROR, NMA_HW_ERR_DESC, 0u, 0u);
                    return;
                }
                for (i = 0u; i < (len + 3u) / 4u; ++i) {
                    uint32_t index = i;
                    if (tile_a) {
                        uint32_t row = (i * 4u) / n;
                        uint32_t word = i % (n / 4u);
                        index = (row / 4u) * n + word * 4u + (row % 4u);
                    }
                    uint32_t pw = ((uint32_t)(uint8_t)req[i * 4u + 0u]) |
                                  ((uint32_t)(uint8_t)req[i * 4u + 1u] << 8) |
                                  ((uint32_t)(uint8_t)req[i * 4u + 2u] << 16) |
                                  ((uint32_t)(uint8_t)req[i * 4u + 3u] << 24);
                    wr_le32(&c->spad[dst + index * 4u], pw);
                }
                mock_emit_cpl(c, task_id, NMA_CPL_STATUS_DONE, 0u, (uint32_t)req[len - 1u], len);
                return;
            }
            for (i = 0u; i < len; ++i) sd[i] = (int32_t)req[i];
        }
        for (i = 0u; i < len; ++i)
            wr_le32(&c->spad[dst + i * 4u], (uint32_t)sd[i]);
        mock_emit_cpl(c, task_id, NMA_CPL_STATUS_DONE, 0u, (uint32_t)sd[len - 1u], len);
        return;
    }

    if (op == NMA_OP_KV_WRITE || op == NMA_OP_KV_READ) {
        uint32_t aux0 = d[8];
        uint32_t head = (aux0 >> 16) & 0xffffu;
        uint32_t tok  = aux0 & 0xffffu;
        uint32_t off  = head * d[11] + tok * d[10];
        uint32_t i;
        for (i = 0u; i < k_or_len; ++i) {
            if (op == NMA_OP_KV_WRITE)
                wr_le32(&c->spad[dst + off + i * 4u], rd_le32(&c->spad[src0 + i * 4u]));
            else
                wr_le32(&c->spad[dst + i * 4u], rd_le32(&c->spad[src0 + off + i * 4u]));
        }
        mock_emit_cpl(c, task_id, NMA_CPL_STATUS_DONE, 0u, 0u, k_or_len);
        return;
    }

    /* Default fallback for other opcodes in mock: mark done cleanly */
    mock_reg_set(c, NMA_REG_PERF_COMPUTE, mock_reg_get(c, NMA_REG_PERF_COMPUTE) + 8u);
    mock_reg_set(c, NMA_REG_PERF_TOTAL, mock_reg_get(c, NMA_REG_PERF_TOTAL) + 8u);
    mock_reg_set(c, NMA_REG_CYCLES, 8u);
    mock_emit_cpl(c, task_id, NMA_CPL_STATUS_DONE, 0u, 0u, k_or_len);
}

static void mock_run_queue(nma_mock_ctx_t *c)
{
    uint32_t cmd_size = mock_reg_get(c, NMA_REG_CMD_SIZE);
    uint32_t cmd_tail = mock_reg_get(c, NMA_REG_CMD_TAIL);
    uint32_t cmd_ctrl = mock_reg_get(c, NMA_REG_CMD_CTRL);
    uint64_t cmd_base = ((uint64_t)mock_reg_get(c, NMA_REG_CMD_HI) << 32) |
                        (uint64_t)mock_reg_get(c, NMA_REG_CMD_BASE);
    uint32_t steps = 0u;

    if (c->inject_timeout) {
        mock_reg_set(c, NMA_REG_STATUS, NMA_STATUS_BUSY);
        return;
    }

    if (cmd_size == 0u)
        return;

    if (c->hw_cmd_head == cmd_tail) {
        mock_reg_set(c, NMA_REG_STATUS, NMA_STATUS_DONE | NMA_STATUS_ERROR);
        mock_reg_set(c, NMA_REG_ERROR, NMA_HW_ERR_EMPTY);
        mock_reg_set(c, NMA_REG_ERROR_INFO, (NMA_ERR_SRC_COMMAND << 4) | NMA_HW_ERR_EMPTY);
        mock_reg_set(c, NMA_REG_IRQ_STATUS, 1u);
        return;
    }

    while (c->hw_cmd_head != cmd_tail && steps < cmd_size) {
        uint32_t d[16];
        uint32_t i;
        if (cmd_ctrl & NMA_CMD_CTRL_EXTERNAL) {
            uint64_t addr = (cmd_base + (uint64_t)c->hw_cmd_head * 64u) &
                            (NMA_MOCK_DDR_MAX_BYTES - 1u);
            for (i = 0u; i < 16u; ++i)
                d[i] = rd_le32(&c->ddr[addr + i * 4u]);
        } else {
            uint32_t addr = (uint32_t)cmd_base + c->hw_cmd_head * 64u;
            for (i = 0u; i < 16u; ++i)
                d[i] = rd_le32(&c->spad[addr + i * 4u]);
        }
        c->hw_cmd_head = (c->hw_cmd_head + 1u >= cmd_size) ? 0u : (c->hw_cmd_head + 1u);
        mock_reg_set(c, NMA_REG_CMD_HEAD, c->hw_cmd_head);
        mock_exec_desc(c, d);
        steps++;
    }
    if ((mock_reg_get(c, NMA_REG_STATUS) & NMA_STATUS_ERROR) == 0u)
        mock_reg_set(c, NMA_REG_STATUS, NMA_STATUS_DONE);
    mock_reg_set(c, NMA_REG_IRQ_STATUS, 1u);
}

static int mock_read32_checked(void *vctx, uint32_t offset, uint32_t *val)
{
    nma_mock_ctx_t *c = (nma_mock_ctx_t *)vctx;
    if (c->inject_bus_err)
        return -1;
    if (offset >= NMA_SPAD_WINDOW) {
        uint32_t soff = offset - NMA_SPAD_WINDOW;
        if (soff + 4u > c->spad_bytes)
            return -1;
        *val = rd_le32(&c->spad[soff]);
        return 0;
    }
    if (offset >= 0x200u || (offset & 3u) != 0u)
        return -1;
    if (offset == NMA_REG_QUEUE_STATUS) {
        uint32_t cmd_size = mock_reg_get(c, NMA_REG_CMD_SIZE);
        uint32_t cpl_size = mock_reg_get(c, NMA_REG_CPL_SIZE);
        uint32_t cmd_tail = mock_reg_get(c, NMA_REG_CMD_TAIL);
        uint32_t cpl_head = mock_reg_get(c, NMA_REG_CPL_HEAD);
        uint32_t qs = 0u;
        if (cmd_size != 0u && c->hw_cmd_head == cmd_tail)
            qs |= NMA_QUEUE_STATUS_CMD_EMPTY;
        if (cpl_size != 0u && cpl_head == c->hw_cpl_tail)
            qs |= NMA_QUEUE_STATUS_CPL_EMPTY;
        if (cpl_size != 0u && (((c->hw_cpl_tail + 1u >= cpl_size) ? 0u : (c->hw_cpl_tail + 1u)) == cpl_head))
            qs |= NMA_QUEUE_STATUS_CPL_FULL;
        if (mock_reg_get(c, NMA_REG_STATUS) & NMA_STATUS_BUSY)
            qs |= NMA_QUEUE_STATUS_BUSY;
        *val = qs;
        return 0;
    }
    *val = mock_reg_get(c, offset);
    return 0;
}

static uint32_t mock_read32(void *vctx, uint32_t offset)
{
    uint32_t val = 0u;
    (void)mock_read32_checked(vctx, offset, &val);
    return val;
}

static int mock_write32_checked(void *vctx, uint32_t offset, uint32_t val)
{
    nma_mock_ctx_t *c = (nma_mock_ctx_t *)vctx;
    if (c->inject_bus_err)
        return -1;
    if (offset >= NMA_SPAD_WINDOW) {
        uint32_t soff = offset - NMA_SPAD_WINDOW;
        if (soff + 4u > c->spad_bytes)
            return -1;
        wr_le32(&c->spad[soff], val);
        return 0;
    }
    if (offset >= 0x200u || (offset & 3u) != 0u)
        return -1;

    switch (offset) {
    case NMA_REG_STATUS:
        mock_reg_set(c, NMA_REG_STATUS, mock_reg_get(c, NMA_REG_STATUS) & ~(val & 6u));
        if (val & NMA_STATUS_ERROR) {
            mock_reg_set(c, NMA_REG_ERROR, 0u);
            mock_reg_set(c, NMA_REG_ERROR_INFO, 0u);
        }
        return 0;
    case NMA_REG_DMA_STATUS:
        mock_reg_set(c, NMA_REG_DMA_STATUS,
                     mock_reg_get(c, NMA_REG_DMA_STATUS) & ~(val & 6u));
        if (val & NMA_DMA_STATUS_ERROR)
            mock_reg_set(c, NMA_REG_DMA_ERROR, 0u);
        return 0;
    case NMA_REG_IRQ_STATUS:
        mock_reg_set(c, NMA_REG_IRQ_STATUS,
                     mock_reg_get(c, NMA_REG_IRQ_STATUS) & ~(val & 1u));
        return 0;
    case NMA_REG_ABORT:
        if (val & 1u)
            mock_reg_set(c, NMA_REG_STATUS, mock_reg_get(c, NMA_REG_STATUS) & ~NMA_STATUS_BUSY);
        return 0;
    case NMA_REG_CMD_HEAD:
        c->hw_cmd_head = val;
        mock_reg_set(c, NMA_REG_CMD_HEAD, val);
        return 0;
    case NMA_REG_CPL_TAIL:
        c->hw_cpl_tail = val;
        mock_reg_set(c, NMA_REG_CPL_TAIL, val);
        return 0;
    case NMA_REG_DOORBELL:
        mock_run_queue(c);
        return 0;
    case NMA_REG_PERF_CTRL:
        if (val & 1u) {
            uint32_t p;
            for (p = NMA_REG_PERF_TOTAL; p <= NMA_REG_PERF_STALL; p += 4u)
                mock_reg_set(c, p, 0u);
            for (p = NMA_REG_PERF_MATRIX_CYCLES; p <= NMA_REG_PERF_DMA_R_STALL; p += 4u)
                mock_reg_set(c, p, 0u);
        }
        return 0;
    case NMA_REG_DMA_CTRL:
        mock_reg_set(c, NMA_REG_DMA_CTRL, val & NMA_DMA_CTRL_STORE);
        if (val & NMA_DMA_CTRL_START) {
            if (c->inject_timeout) {
                mock_reg_set(c, NMA_REG_DMA_STATUS, NMA_DMA_STATUS_BUSY);
            } else {
                uint64_t ext = ((uint64_t)mock_reg_get(c, NMA_REG_DMA_EXT_HI) << 32) |
                               (uint64_t)mock_reg_get(c, NMA_REG_DMA_EXT);
                uint32_t sp = mock_reg_get(c, NMA_REG_DMA_SPAD);
                uint16_t rc = (uint16_t)mock_reg_get(c, NMA_REG_DMA_ROW_COUNT);
                uint16_t rw = rc ? (uint16_t)mock_reg_get(c, NMA_REG_DMA_ROW_WORDS)
                                 : (uint16_t)mock_reg_get(c, NMA_REG_DMA_LEN);
                uint8_t derr = 0u;
                mock_run_dma(c, ext, sp, rw, rc,
                             mock_reg_get(c, NMA_REG_DMA_EXT_STRIDE),
                             mock_reg_get(c, NMA_REG_DMA_SPAD_STRIDE),
                             (val & NMA_DMA_CTRL_STORE) != 0u, 0, &derr);
                if (derr) {
                    mock_reg_set(c, NMA_REG_DMA_STATUS, NMA_DMA_STATUS_DONE | NMA_DMA_STATUS_ERROR);
                    mock_reg_set(c, NMA_REG_DMA_ERROR, derr);
                } else {
                    mock_reg_set(c, NMA_REG_DMA_STATUS, NMA_DMA_STATUS_DONE);
                }
            }
        }
        return 0;
    case NMA_REG_VERSION:
    case NMA_REG_CAP:
    case NMA_REG_CAP2:
    case NMA_REG_ABI_INFO:
    case NMA_REG_SPAD_INFO:
    case NMA_REG_QUEUE_STATUS:
    case NMA_REG_ERROR:
    case NMA_REG_ERROR_INFO:
    case NMA_REG_DMA_ERROR:
        return -1;
    default:
        mock_reg_set(c, offset, val);
        return 0;
    }
}

static void mock_write32(void *vctx, uint32_t offset, uint32_t val)
{
    (void)mock_write32_checked(vctx, offset, val);
}

static uint64_t mock_get_time(void *vctx)
{
    nma_mock_ctx_t *c = (nma_mock_ctx_t *)vctx;
    return c->ticks;
}

static void mock_delay_ticks(void *vctx, uint32_t ticks)
{
    nma_mock_ctx_t *c = (nma_mock_ctx_t *)vctx;
    c->ticks += (uint64_t)(ticks ? ticks : 1u);
}

static int mock_ddr_map(void *ctx, uint64_t addr, uint64_t bytes, uint64_t *canonical)
{
    uint64_t off = addr & (NMA_MOCK_DDR_MAX_BYTES - 1u);
    (void)ctx;
    if (!canonical || off > NMA_MOCK_DDR_MAX_BYTES ||
        !bytes || bytes > NMA_MOCK_DDR_MAX_BYTES - off) return -1;
    *canonical = off;
    return 0;
}

static int mock_ddr_write(void *vctx, uint64_t addr, const void *src, size_t bytes)
{
    nma_mock_ctx_t *c = (nma_mock_ctx_t *)vctx;
    uint64_t off;
    if (mock_ddr_map(vctx, addr, bytes, &off) != 0)
        return -1;
    memcpy(&c->ddr[off], src, bytes);
    return 0;
}

static int mock_ddr_read(void *vctx, uint64_t addr, void *dst, size_t bytes)
{
    nma_mock_ctx_t *c = (nma_mock_ctx_t *)vctx;
    uint64_t off;
    if (mock_ddr_map(vctx, addr, bytes, &off) != 0)
        return -1;
    memcpy(dst, &c->ddr[off], bytes);
    return 0;
}

static int mock_hw_reset(void *vctx, uint32_t hold_cycles, int reset_ddr)
{
    nma_mock_ctx_t *c = (nma_mock_ctx_t *)vctx;
    c->ticks += (uint64_t)hold_cycles;
    c->reset_count++;
    c->last_reset_ddr = reset_ddr ? 1u : 0u;
    mock_init_regs(c);
    if (reset_ddr)
        memset(c->ddr, 0, sizeof(c->ddr));
    return 0;
}

void nma_hal_mock_init(nma_mock_ctx_t *ctx, nma_hal_t *hal,
                       uint32_t spad_bytes, uint8_t enable_cnm)
{
    memset(ctx, 0, sizeof(*ctx));
    ctx->spad_bytes = spad_bytes ? spad_bytes : NMA_SPAD_BYTES_512K;
    ctx->enable_cnm = enable_cnm ? 1u : 0u;
    mock_init_regs(ctx);

    memset(hal, 0, sizeof(*hal));
    hal->ctx            = ctx;
    hal->read32         = mock_read32;
    hal->write32        = mock_write32;
    hal->read32_checked = mock_read32_checked;
    hal->write32_checked= mock_write32_checked;
    hal->get_time       = mock_get_time;
    hal->delay_ticks    = mock_delay_ticks;
    hal->ddr_map = mock_ddr_map;
    hal->ddr_write      = mock_ddr_write;
    hal->ddr_read       = mock_ddr_read;
    hal->hw_reset       = mock_hw_reset;
}
