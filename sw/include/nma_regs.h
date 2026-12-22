#ifndef NMA_REGS_H
#define NMA_REGS_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#ifndef NMA_BASE_ADDR_DEFAULT
#define NMA_BASE_ADDR_DEFAULT 0xA0000000u
#endif

#define NMA_SPAD_WINDOW          0x00010000u
#define NMA_SPAD_BYTES_512K      0x00080000u
#define NMA_SPAD_BYTES_256K      0x00040000u
#define NMA_SPAD_BYTES_128K      0x00020000u

#define NMA_VERSION_A10          0x1000000au
#define NMA_ABI_MAJOR            7u
#define NMA_ABI_MINOR            4u
#define NMA_DESC_BYTES           64u
#define NMA_COMPLETION_BYTES     16u

/* CSR Byte Offsets (rtl/control/axi_lite/ai_accel_regs.v) */
#define NMA_REG_CTRL             0x000u
#define NMA_REG_STATUS           0x004u
#define NMA_REG_OP               0x008u
#define NMA_REG_SRC0             0x00cu
#define NMA_REG_SRC1             0x010u
#define NMA_REG_DST              0x014u
#define NMA_REG_LENGTH           0x018u
#define NMA_REG_M                0x01cu
#define NMA_REG_N                0x020u
#define NMA_REG_K                0x024u
#define NMA_REG_QUANT            0x028u
#define NMA_REG_RESULT           0x02cu
#define NMA_REG_ERROR            0x030u
#define NMA_REG_CYCLES           0x034u
#define NMA_REG_ELEMENTS         0x038u
#define NMA_REG_IRQ_STATUS       0x03cu
#define NMA_REG_IRQ_ENABLE       0x040u
#define NMA_REG_VERSION          0x044u
#define NMA_REG_CAP              0x048u

#define NMA_REG_CMD_BASE         0x080u
#define NMA_REG_CMD_HI           0x084u
#define NMA_REG_CMD_SIZE         0x088u
#define NMA_REG_CMD_HEAD         0x08cu
#define NMA_REG_CPL_BASE         0x090u
#define NMA_REG_CPL_HI           0x094u
#define NMA_REG_CPL_SIZE         0x098u
#define NMA_REG_CPL_TAIL         0x09cu
#define NMA_REG_DOORBELL         0x0a0u
#define NMA_REG_ABORT            0x0a4u
#define NMA_REG_WATCHDOG         0x0a8u
#define NMA_REG_CMD_CTRL         0x0acu
#define NMA_REG_DMA_CTRL         0x0b0u
#define NMA_REG_DMA_STATUS       0x0b4u
#define NMA_REG_DMA_EXT          0x0b8u
#define NMA_REG_DMA_SPAD         0x0bcu
#define NMA_REG_DMA_LEN          0x0c0u
#define NMA_REG_DMA_ERROR        0x0c4u
#define NMA_REG_CMD_TAIL         0x0c8u
#define NMA_REG_CPL_HEAD         0x0ccu
#define NMA_REG_QUEUE_STATUS     0x0d0u

#define NMA_REG_R0_BASE          0x0d4u
#define NMA_REG_R0_LIMIT         0x0d8u
#define NMA_REG_R0_PERM          0x0dcu
#define NMA_REG_R1_BASE          0x0e0u
#define NMA_REG_R1_LIMIT         0x0e4u
#define NMA_REG_R1_PERM          0x0e8u
#define NMA_REG_R2_BASE          0x0ecu
#define NMA_REG_R2_LIMIT         0x0f0u
#define NMA_REG_R2_PERM          0x0f4u
#define NMA_REG_R3_BASE          0x0f8u
#define NMA_REG_R3_LIMIT         0x0fcu
#define NMA_REG_R3_PERM          0x100u

#define NMA_REG_DMA_ROW_WORDS    0x104u
#define NMA_REG_DMA_ROW_COUNT    0x108u
#define NMA_REG_DMA_EXT_STRIDE   0x10cu
#define NMA_REG_DMA_SPAD_STRIDE  0x110u
#define NMA_REG_BIAS_BASE        0x114u
#define NMA_REG_POST_CTRL        0x118u

#define NMA_REG_TILE_CTRL        0x120u
#define NMA_REG_TILE_COUNT       0x124u
#define NMA_REG_TILE_EXT_IN      0x128u
#define NMA_REG_TILE_EXT_OUT     0x12cu
#define NMA_REG_TILE_EXT_IN_STRIDE  0x130u
#define NMA_REG_TILE_EXT_OUT_STRIDE 0x134u
#define NMA_REG_TILE_BUF0        0x138u
#define NMA_REG_TILE_BUF1        0x13cu
#define NMA_REG_TILE_IN_WORDS    0x140u
#define NMA_REG_TILE_OUT_WORDS   0x144u
#define NMA_REG_TILE_OUT_OFFSET  0x148u
#define NMA_REG_PERF_TOTAL       0x14cu
#define NMA_REG_PERF_DMA         0x150u
#define NMA_REG_PERF_COMPUTE     0x154u
#define NMA_REG_PERF_OVERLAP     0x158u
#define NMA_REG_PERF_STALL       0x15cu
#define NMA_REG_TILE_COMPLETED   0x160u

#define NMA_REG_SPAD_INFO        0x164u
#define NMA_REG_EVENT_STATUS     0x168u
#define NMA_REG_DMA_CFG          0x16cu
#define NMA_REG_DMA_GATHER_INDEX 0x170u
#define NMA_REG_PERF_CTRL        0x174u
#define NMA_REG_PERF_MATRIX_CYCLES       0x178u
#define NMA_REG_PERF_MATRIX_MAC_CYCLES   0x17cu
#define NMA_REG_PERF_MATRIX_BANKED_STALL 0x180u
#define NMA_REG_PERF_DMA_READ_BYTES      0x184u
#define NMA_REG_PERF_DMA_WRITE_BYTES     0x188u
#define NMA_REG_PERF_DMA_AR_COUNT        0x18cu
#define NMA_REG_PERF_DMA_AW_COUNT        0x190u
#define NMA_REG_PERF_DMA_RD_STATE        0x194u
#define NMA_REG_PERF_DMA_R_STALL         0x198u
#define NMA_REG_DMA_EXT_HI               0x19cu
#define NMA_REG_ABI_INFO                 0x1a0u
#define NMA_REG_ERROR_INFO               0x1a4u
#define NMA_REG_CAP2                     0x1a8u
#define NMA_REG_TILE_EXT_IN_HI           0x1acu
#define NMA_REG_TILE_EXT_OUT_HI          0x1b0u

/* Register Bit Definitions */
#define NMA_CTRL_DIRECT_START    (1u << 0)
#define NMA_CTRL_IRQ_ENABLE      (1u << 1)

#define NMA_STATUS_BUSY          (1u << 0)
#define NMA_STATUS_DONE          (1u << 1)
#define NMA_STATUS_ERROR         (1u << 2)

#define NMA_CMD_CTRL_EXTERNAL          (1u << 0)
#define NMA_CMD_CTRL_EVENT_ON_COMPLETE (1u << 1)

#define NMA_QUEUE_STATUS_CMD_EMPTY (1u << 0)
#define NMA_QUEUE_STATUS_CPL_EMPTY (1u << 1)
#define NMA_QUEUE_STATUS_CPL_FULL  (1u << 2)
#define NMA_QUEUE_STATUS_BUSY      (1u << 3)

#define NMA_DMA_CTRL_START       (1u << 0)
#define NMA_DMA_CTRL_STORE       (1u << 1)
#define NMA_DMA_STATUS_BUSY      (1u << 0)
#define NMA_DMA_STATUS_DONE      (1u << 1)
#define NMA_DMA_STATUS_ERROR     (1u << 2)
#define NMA_DMA_CFG_GATHER       (1u << 0)
#define NMA_DMA_CFG_WIDE128      (1u << 1)
#define NMA_DMA_CFG_RD_OUTSTANDING(n) (((uint32_t)(n) & 7u) << 8)

#define NMA_PERM_READ            (1u << 0)
#define NMA_PERM_WRITE           (1u << 1)
#define NMA_PERM_EXEC            (1u << 2)
#define NMA_PERM_ENABLE          (1u << 3)

#define NMA_PERF_CLEAR           (1u << 0)

/* CAP / CAP2 Bits */
#define NMA_CAP_TENSOR_MATRIX    (1u << 12)
#define NMA_CAP_TENSOR_SFU       (1u << 13)
#define NMA_CAP_DESC_V3          (1u << 14)
#define NMA_CAP_DMA_BURST64      (1u << 15)
#define NMA_CAP_LAYERNORM        (1u << 16)
#define NMA_CAP_MACRO_V4         (1u << 17)
#define NMA_CAP_DMA_GATHER       (1u << 18)
#define NMA_CAP_DMA_RD_OUTSTANDING (1u << 19)
#define NMA_CAP_A5_PERF_MONITOR  (1u << 20)

#define NMA_CAP2_UNIFIED_DMA       (1u << 0)
#define NMA_CAP2_SPAD_LINE128      (1u << 1)
#define NMA_CAP2_MATRIX_LINE_STORE (1u << 2)
#define NMA_CAP2_ADDR64            (1u << 3)
#define NMA_CAP2_DESC_V7           (1u << 4)
#define NMA_CAP2_PACK_I8           (1u << 5)
#define NMA_CAP2_BF16_DOT_ACC_FP32 (1u << 6)
#define NMA_CAP2_FP16_DOT_ACC_FP32 (1u << 7)
#define NMA_CAP2_QUEUED_DMA        (1u << 8)
#define NMA_CAP2_GEMM_ACC          (1u << 9)
#define NMA_CAP2_DMA_EXPAND_I4     (1u << 10)
#define NMA_CAP2_BANKED_CNM        (1u << 11)
#define NMA_CAP2_EXPERIMENT_GELU_RQ (1u << 12)

/* Opcodes */
#define NMA_OP_VDOT_INT8         0x10u
#define NMA_OP_GEMV_INT8         0x11u
#define NMA_OP_GEMM_INT8         0x12u
#define NMA_OP_CONV1X1_INT8      0x13u
#define NMA_OP_CONV3X3_INT8      0x14u
#define NMA_OP_DWCONV3X3_INT8    0x15u
#define NMA_OP_CONV3X3_LINEBUF   0x16u
#define NMA_OP_DWCONV3X3_LINEBUF 0x17u
#define NMA_OP_BANKED_VDOT       0x20u
#define NMA_OP_BANKED_GEMV       0x21u
#define NMA_OP_TENSOR_GEMM       0x30u
#define NMA_OP_BATCH_GEMM        0x31u
#define NMA_OP_SOFTMAX_Q15       0x32u
#define NMA_OP_RMSNORM_Q15       0x33u
#define NMA_OP_RESIDUAL_I32      0x34u
#define NMA_OP_GELU_Q8_8         0x35u
#define NMA_OP_REQUANT_I8        0x36u
#define NMA_OP_SILU_Q8_8         0x37u
#define NMA_OP_LAYERNORM_Q15     0x38u
#define NMA_OP_CAUSAL_SOFTMAX_Q15 0x39u
#define NMA_OP_QKV_PROJ          0x40u
#define NMA_OP_MHA               0x41u
#define NMA_OP_EXPERIMENT_GELU_RQ 0x3cu
#define NMA_OP_FFN               0x42u
#define NMA_OP_KV_WRITE          0x43u
#define NMA_OP_KV_READ           0x44u
#define NMA_OP_BF16_DOT_ACC_FP32 0x50u
#define NMA_OP_FP16_DOT_ACC_FP32 0x51u
#define NMA_OP_TENSOR_GEMV_KFOLD 0x52u
#define NMA_OP_TENSOR_GEMM_REQUANT_TILE_A 0x53u
#define NMA_OP_DMA_COPY          0x60u

/* Descriptor Versions & Flags */
#define NMA_DESC_V3              3u
#define NMA_DESC_V4              4u
#define NMA_DESC_V5              5u
#define NMA_DESC_V6              6u
#define NMA_DESC_V7              7u

#define NMA_DESC_F_BIAS          (1u << 0)
#define NMA_DESC_F_DMA_STORE     (1u << 0)
#define NMA_DESC_F_KV_MATB_APPEND (1u << 0)
#define NMA_DESC_F_TRANSPOSE_A   (1u << 1)
#define NMA_DESC_F_DMA_EXPAND_I4 (1u << 1)
#define NMA_DESC_F_KV_QK_COMPAT  (1u << 1)
#define NMA_DESC_F_TRANSPOSE_B   (1u << 2)
#define NMA_DESC_F_MACRO_EXTERNAL (1u << 3)
#define NMA_DESC_F_PACK_I8       (1u << 4)
#define NMA_DESC_F_PACK_I8_TILE_A (1u << 5)
#define NMA_DESC_F_LN_TILE_A     (1u << 6)
#define NMA_DESC_F_GEMM_ACC      (1u << 7)
#define NMA_DESC_F_SFU_LUT_OR_RND (1u << 7)

#define NMA_ACT_NONE             0u
#define NMA_ACT_RELU             1u
#define NMA_ACT_RELU6            2u

/* Completion Status & Error Codes */
#define NMA_CPL_STATUS_DONE      1u
#define NMA_CPL_STATUS_ERROR     2u

#define NMA_HW_ERR_NONE          0u
#define NMA_HW_ERR_CONFIG        1u
#define NMA_HW_ERR_OP            2u
#define NMA_HW_ERR_ABORT         3u
#define NMA_HW_ERR_WATCHDOG      4u
#define NMA_HW_ERR_PARITY        5u
#define NMA_HW_ERR_FETCH         6u
#define NMA_HW_ERR_DESC          7u
#define NMA_HW_ERR_EMPTY         8u
#define NMA_HW_ERR_CPL           9u
#define NMA_HW_ERR_PROT          10u
#define NMA_HW_ERR_DEPENDENCY    12u

#define NMA_DMA_ERR_NONE         0u
#define NMA_DMA_ERR_CONFIG       1u
#define NMA_DMA_ERR_AXI_RD       2u
#define NMA_DMA_ERR_AXI_WR       3u
#define NMA_DMA_ERR_SPAD         4u
#define NMA_DMA_ERR_ABORT        5u

#define NMA_ERR_SRC_NONE         0u
#define NMA_ERR_SRC_COMMAND      1u
#define NMA_ERR_SRC_DMA          2u

typedef struct {
    uint32_t word[16];
} nma_desc_t;

typedef struct {
    uint32_t task_id;
    uint32_t status_error;
    uint32_t result;
    uint32_t element_count;
} nma_completion_raw_t;

typedef struct {
    uint16_t task_id;
    uint8_t  status;
    uint8_t  error_code;
    uint32_t result;
    uint32_t element_count;
} nma_completion_t;

#ifdef __cplusplus
}
#endif

#endif /* NMA_REGS_H */
