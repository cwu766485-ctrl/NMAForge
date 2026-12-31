/* Replay RC1b model vectors through the host HAL. Mock ticks are synthetic. */
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "nma_benchmark.h"
#include "nma_hal_mock.h"
#include "nma_golden.h"
#include "nma_models.h"
#include "nma_regs.h"
#include "model_fixture.h"
#include "model_image.h"
#ifdef NMA_PHASE13
#include "nma_rows.h"
#include "nma_resident.h"
#endif

extern int nma_model_whole_gemm;
extern unsigned nma_model_direct_calls;

enum { GPT2, VIT, MODEL_COUNT };
enum { DIRECT, LN, LN_SM, FFN, ATTENTION, PREPACK };
static const char *const model_names[] = {"TinyGPT2", "TinyViT"};
static const char *const mode_names[] = {"DIRECT", "LN", "LN_SM", "FFN", "ATTENTION", "PREPACK"};
static nma_mock_ctx_t mock;
static nma_hal_t hal, raw_hal;
static struct {
    unsigned enabled, invalid;
    uint32_t cmd_tail, cpl_head;
    uint32_t submits, descriptors, retire_writes, retired;
    uint32_t max_batch, max_outstanding;
    uint32_t dma_load_starts, dma_store_starts;
    uint32_t qdma_loads, qdma_stores;
    uint64_t dma_read_bytes, dma_write_bytes;
    uint32_t mmio_reads, mmio_writes;
} transactions;
static nma_dev_t dev;
static nma_rt_ctx_t rt;
static nma_gpt2_weights_t gpt;
static nma_vit_weights_t vit;
static uint8_t input_copy[sizeof(rc_image)];
static int32_t output[4096], layers[4096];

#define REQUIRE(expression) do {                                                \
    if (!(expression)) {                                                        \
        fprintf(stderr, "FAIL %s:%d: %s\n", __func__, __LINE__, #expression);    \
        return 1;                                                               \
    }                                                                           \
} while (0)

static uint64_t mock_ticks(void *context)
{
    return ++((nma_mock_ctx_t *)context)->ticks;
}

/* Read audit data through the underlying mock so inspection adds no host transactions. */
static uint32_t inspect_mmio(void *context, uint32_t offset)
{
    uint32_t value = 0;
    if (raw_hal.read32_checked(context, offset, &value))
        transactions.invalid = 1;
    return value;
}

static uint32_t ring_distance(uint32_t previous, uint32_t next, uint32_t size)
{
    if (previous >= size || next >= size) {
        transactions.invalid = 1;
        return 0;
    }
    return next >= previous ? next - previous : size - previous + next;
}

static void record_dma(int queued, int store, uint32_t words, uint32_t rows)
{
    const uint64_t bytes = (uint64_t)words * (rows ? rows : 1u) * 4u;
    if (store) {
        if (queued)
            ++transactions.qdma_stores;
        else
            ++transactions.dma_store_starts;
        transactions.dma_write_bytes += bytes;
    } else {
        if (queued)
            ++transactions.qdma_loads;
        else
            ++transactions.dma_load_starts;
        transactions.dma_read_bytes += bytes;
    }
}

static void record_submit(void *context, uint32_t next)
{
    const uint32_t size = dev.cfg.cmdq_size;
    const uint32_t count = ring_distance(transactions.cmd_tail, next, size);
    uint32_t slot = transactions.cmd_tail;

    ++transactions.submits;
    transactions.descriptors += count;
    if (count > transactions.max_batch)
        transactions.max_batch = count;
    uint32_t outstanding = transactions.descriptors - transactions.retired;
    if (outstanding > transactions.max_outstanding)
        transactions.max_outstanding = outstanding;

    /* The fixture config uses the SPAD command ring. Decode published QDMA commands. */
    for (uint32_t i = 0; i < count; ++i) {
        const uint32_t address = NMA_SPAD_WINDOW + (uint32_t)dev.cfg.cmdq_base +
                                 slot * NMA_DESC_BYTES;
        if ((inspect_mmio(context, address) & 0xffu) == NMA_OP_DMA_COPY) {
            const uint32_t rows = inspect_mmio(context, address + 5u * 4u) & 0xffffu;
            const uint32_t words = inspect_mmio(context, address + 6u * 4u) & 0xffffu;
            const uint32_t flags = inspect_mmio(context, address + 7u * 4u);
            if (flags & NMA_DESC_F_DMA_EXPAND_I4)
                transactions.invalid = 1;
            record_dma(1, flags & NMA_DESC_F_DMA_STORE, words, rows);
        }
        slot = (slot + 1u) % size;
    }
    transactions.cmd_tail = next;
}

static int trace_write_checked(void *context, uint32_t offset, uint32_t value)
{
    const int status = raw_hal.write32_checked(context, offset, value);
    if (status || !transactions.enabled)
        return status;

    ++transactions.mmio_writes;
    if (offset == NMA_REG_CMD_TAIL) {
        record_submit(context, value);
    } else if (offset == NMA_REG_CPL_HEAD) {
        const uint32_t count = ring_distance(transactions.cpl_head, value, dev.cfg.cplq_size);
        ++transactions.retire_writes;
        transactions.retired += count;
        transactions.cpl_head = value;
        if (transactions.retired > transactions.descriptors)
            transactions.invalid = 1;
    } else if (offset == NMA_REG_DMA_CTRL && (value & NMA_DMA_CTRL_START)) {
        const uint32_t rows = inspect_mmio(context, NMA_REG_DMA_ROW_COUNT) & 0xffffu;
        const uint32_t words = inspect_mmio(context, rows ? NMA_REG_DMA_ROW_WORDS :
                                                            NMA_REG_DMA_LEN) & 0xffffu;
        record_dma(0, value & NMA_DMA_CTRL_STORE, words, rows);
    }
    return status;
}

static void trace_write(void *context, uint32_t offset, uint32_t value)
{
    (void)trace_write_checked(context, offset, value);
}

static int trace_read_checked(void *context, uint32_t offset, uint32_t *value)
{
    const int status = raw_hal.read32_checked(context, offset, value);
    if (!status && transactions.enabled)
        ++transactions.mmio_reads;
    return status;
}

static uint32_t trace_read(void *context, uint32_t offset)
{
    uint32_t value = 0;
    (void)trace_read_checked(context, offset, &value);
    return value;
}

static int setup(unsigned mode)
{
    nma_config_t cfg;
    nma_hal_mock_init(&mock, &hal, 128u * 1024u, 0);
    raw_hal = hal;
    hal.read32 = trace_read;
    hal.read32_checked = trace_read_checked;
    hal.write32 = trace_write;
    hal.write32_checked = trace_write_checked;
    hal.get_time = mock_ticks;
    memset(&transactions, 0, sizeof(transactions));
    nma_config_default(&cfg);
    cfg.cmdq_size = 65;
    cfg.cplq_size = 65;
    cfg.event_on_complete = 1;
    REQUIRE(nma_init(&dev, &hal, &cfg) == NMA_OK);
    REQUIRE(dev.caps.spad_bytes == 128u * 1024u && !dev.caps.has_cnm);
    REQUIRE(nma_rt_init(&rt, &dev, NMA_POLICY_HW_ONLY) == NMA_OK);
    rt.timeout_ticks = 100000;
    REQUIRE(nma_rt_configure(&rt, NMA_RT_M3, 256, 64, UINT64_C(0x10000), 0x60000) == NMA_OK);
    rt.spad.guards = 1;
    nma_model_whole_gemm = 1;
    nma_model_direct_calls = 0;
#ifdef NMA_PHASE13
    nma_rows_mode = (int)mode;
    nma_ln_groups = 0;
    nma_sm_groups = 0;
    nma_ffn_groups = 0;
    nma_attn_groups = 0;
    nma_pack_hits = 0;
#else
    (void)mode;
#endif
    return 0;
}

static nma_status_t forward(unsigned model, nma_model_report_t *report)
{
    if (model == VIT)
        return nma_model_tiny_vit_forward_layers(&rt, &vit, rc_image, output, report, layers);
    return nma_model_tiny_gpt2_forward_layers(&rt, &gpt, rc_tokens, output, report, layers);
}

static int equal_vector(const char *label, const int32_t *actual, const int32_t *expected,
                        size_t length)
{
    for (size_t i = 0; i < length; ++i) {
        if (actual[i] != expected[i]) {
            fprintf(stderr, "%s[%zu]: got %" PRId32 ", expected %" PRId32 "\n",
                    label, i, actual[i], expected[i]);
            return 0;
        }
    }
    return 1;
}

static int check_model(unsigned model, unsigned mode)
{
    const size_t output_words = model == VIT ? 16u : 4096u;
    const int32_t *golden_output = model == VIT ? rc_vit_logits : rc_gpt_logits;
    const int32_t *golden_layers = model == VIT ? rc_vit_layers : rc_gpt_layers;
    const void *input = model == VIT ? (const void *)rc_image : (const void *)rc_tokens;
    const size_t input_bytes = model == VIT ? sizeof(rc_image) : sizeof(rc_tokens);
    const uint64_t expected_macs = model == VIT ? UINT64_C(3343360) : UINT64_C(3538944);
    nma_model_report_t report = {0};
    nma_hw_perf_t perf;
    unsigned ln = 0, sm = 0, ffn = 0, attention = 0, packs = 0;

    printf("HOST_MOCK %s %s\n", model_names[model], mode_names[mode]);
    REQUIRE(!setup(mode));
    memcpy(input_copy, input, input_bytes);
    memset(output, 0x69, sizeof(output));
    memset(layers, 0x69, sizeof(layers));
#ifdef NMA_PHASE13
    if (mode == PREPACK)
        REQUIRE(nma_prepare_weights(model == GPT2 ? &gpt : NULL,
                                    model == VIT ? &vit : NULL) == NMA_OK);
#endif
    REQUIRE(!dev.cfg.cmdq_external);
    transactions.cmd_tail = inspect_mmio(hal.ctx, NMA_REG_CMD_TAIL);
    transactions.cpl_head = inspect_mmio(hal.ctx, NMA_REG_CPL_HEAD);
    transactions.enabled = 1;
    const nma_status_t status = forward(model, &report);
    transactions.enabled = 0;
    REQUIRE(status == NMA_OK);
    REQUIRE(equal_vector("output", output, golden_output, output_words));
    for (unsigned i = 0; i < 4; ++i) {
        char label[32];
        snprintf(label, sizeof(label), "layer %u", i + 1u);
        REQUIRE(equal_vector(label, layers + i * 1024, golden_layers + i * 1024, 1024));
    }
    for (size_t i = output_words; i < sizeof(output) / sizeof(output[0]); ++i)
        REQUIRE(output[i] == INT32_C(0x69696969));
    REQUIRE(!memcmp(input_copy, input, input_bytes));
    REQUIRE(report.hw_macs == expected_macs && !report.cpu_macs);
    REQUIRE(!rt.stats.gemm_cpu_macs && !rt.stats.cpu_fallback_ops);
    REQUIRE(!rt.spad.fault && !rt.spad.count && rt.spad.cursor == rt.spad.base);
    REQUIRE(rt.spad.total_allocations && rt.spad.guard_checks == 2u * rt.spad.total_allocations);
    nma_bench_perf_read(&dev, &perf);
    REQUIRE(perf.matrix_cycles && perf.matrix_mac_cycles && perf.dma_read_bytes && perf.dma_write_bytes);
#ifdef NMA_PHASE13
    ln = nma_ln_groups;
    sm = nma_sm_groups;
    ffn = nma_ffn_groups;
    attention = nma_attn_groups;
    packs = nma_pack_hits;
    nma_release_weights();
    REQUIRE(ln == (mode >= LN ? 9u : 0u));
    REQUIRE(sm == (mode >= LN_SM ? 16u : 0u));
    REQUIRE(ffn == (mode >= FFN ? 4u : 0u));
    REQUIRE(attention == (mode >= ATTENTION ? 16u : 0u));
    REQUIRE(packs == (mode == PREPACK ? 24u : 0u));
#endif
    REQUIRE(nma_model_direct_calls == 57);
    REQUIRE(!transactions.invalid && transactions.submits && transactions.max_batch);
    REQUIRE(transactions.cmd_tail == inspect_mmio(hal.ctx, NMA_REG_CMD_HEAD));
    REQUIRE(transactions.cpl_head == inspect_mmio(hal.ctx, NMA_REG_CPL_TAIL));
    REQUIRE(transactions.descriptors == transactions.retired);
    /* Some operators call the driver directly, bypassing runtime submission counters. */
    REQUIRE(rt.stats.descriptors == rt.stats.completions);
    REQUIRE(rt.stats.descriptors <= transactions.descriptors);
    REQUIRE(transactions.dma_read_bytes == perf.dma_read_bytes);
    REQUIRE(transactions.dma_write_bytes == perf.dma_write_bytes);
    REQUIRE(!transactions.invalid);
    printf("TRANSACTIONS,%s,%s,%u,%u,%u,%u,%u,%u,%u,%u,%u,%u,%" PRIu32 ",%" PRIu32
           ",%" PRIu64 ",%" PRIu64 ",%u,%u,%" PRIu64 ",%" PRIu64 ",%u,%u,%" PRIu64 ",%" PRIu64 "\n",
           model_names[model], mode_names[mode], transactions.submits, transactions.descriptors,
           transactions.retire_writes, transactions.retired, transactions.max_batch,
           transactions.max_outstanding, transactions.dma_load_starts, transactions.dma_store_starts,
           transactions.qdma_loads, transactions.qdma_stores, perf.dma_read_bytes, perf.dma_write_bytes,
           rt.stats.ddr_host_bytes_in, rt.stats.ddr_host_bytes_out,
           transactions.mmio_reads, transactions.mmio_writes, rt.stats.mmio_bytes_in,
           rt.stats.mmio_bytes_out, rt.spad.highwater - rt.spad.base, rt.stats.ddr_highwater,
           rt.stats.descriptors, rt.stats.completions);
    printf("PASS %s %s direct=%u ln=%u softmax=%u ffn=%u attention=%u pack_hits=%u guard_checks=%u\n",
           model_names[model], mode_names[mode], nma_model_direct_calls,
           ln, sm, ffn, attention, packs, rt.spad.guard_checks);
    return 0;
}

#ifdef NMA_PHASE13
static int check_row_boundaries(void)
{
    int32_t x[16 * 64], gamma[64], beta[64], q15[16 * 64], expected[16 * 64];
    int8_t i8[16 * 64], expected_i8[16 * 64];

    for (unsigned i = 0; i < 16 * 64; ++i)
        x[i] = (int32_t)((i * 359u + 404u) % 8192u) - 4096;
    for (unsigned j = 0; j < 64; ++j) {
        gamma[j] = 32768 - (int32_t)(j * 109u);
        beta[j] = (int32_t)(j * 73u) - 1500;
    }
    REQUIRE(!setup(LN_SM));
    REQUIRE(nma_rows_layernorm(&rt, x, gamma, beta, q15, i8) == NMA_ERR_INVAL);
    for (unsigned row = 0; row < 16; ++row)
        nma_golden_layernorm_q15(x + row * 64, gamma, beta, expected + row * 64, 64, 1);
    REQUIRE(nma_rows_layernorm(&rt, x, gamma, beta, q15, NULL) == NMA_OK);
    REQUIRE(equal_vector("LN with beta", q15, expected, 16 * 64));
    for (unsigned row = 0; row < 16; ++row)
        nma_golden_layernorm_q15(x + row * 64, gamma, NULL, expected + row * 64, 64, 1);
    nma_golden_requant_i8(expected, expected_i8, 16 * 64, 1, 1);
    REQUIRE(nma_rows_layernorm(&rt, x, gamma, NULL, NULL, i8) == NMA_OK);
    REQUIRE(!memcmp(i8, expected_i8, sizeof(i8)));
    REQUIRE(nma_ln_groups == 2u);

    for (int causal = 0; causal <= 1; ++causal) {
        for (unsigned row = 0; row < 16; ++row) {
            if (causal)
                nma_golden_causal_softmax_q15(x + row * 16, expected + row * 16, 16, row);
            else
                nma_golden_softmax_q15(x + row * 16, expected + row * 16, 16);
        }
        nma_golden_requant_i8(expected, expected_i8, 16 * 16, 9, 1);
        REQUIRE(nma_rows_softmax(&rt, x, i8, causal) == NMA_OK);
        REQUIRE(!memcmp(i8, expected_i8, 16 * 16));
    }
    REQUIRE(nma_sm_groups == 2u);
    REQUIRE(!rt.spad.fault && !rt.spad.count && rt.spad.guard_checks == 2u * rt.spad.total_allocations);

    REQUIRE(!setup(LN_SM));
    rt.batch_size = 15;
    REQUIRE(nma_rows_softmax(&rt, x, i8, 0) == NMA_ERR_UNSUPPORTED);
    REQUIRE(!rt.spad.total_allocations && !nma_sm_groups);

    REQUIRE(!setup(LN_SM));
    memset(i8, 0x69, sizeof(i8));
    mock.inject_hw_err = NMA_HW_ERR_OP;
    REQUIRE(nma_rows_softmax(&rt, x, i8, 1) != NMA_OK);
    for (size_t i = 0; i < sizeof(i8); ++i)
        REQUIRE(i8[i] == INT8_C(0x69));
    REQUIRE(rt.spad.fault && rt.spad.count && !nma_sm_groups && !rt.stats.cpu_fallback_ops);
    REQUIRE(nma_rows_softmax(&rt, x, i8, 1) == NMA_ERR_UNSUPPORTED);
    puts("PASS row formats, bounds and failed-batch output preservation");
    return 0;
}

static int check_prepack_negative(void)
{
    nma_model_report_t report = {0};

    REQUIRE(!setup(PREPACK));
    REQUIRE(nma_prepare_weights(NULL, NULL) == NMA_ERR_INVAL);
    REQUIRE(forward(GPT2, &report) == NMA_ERR_STATE);
    REQUIRE(!nma_pack_hits && !report.cpu_macs && !rt.stats.cpu_fallback_ops);
    REQUIRE(!rt.spad.count && !rt.spad.fault);

    REQUIRE(!setup(PREPACK));
    REQUIRE(nma_prepare_weights(NULL, &vit) == NMA_OK);
    REQUIRE(forward(GPT2, &report) == NMA_ERR_STATE);
    REQUIRE(!nma_pack_hits && !rt.spad.count && !rt.spad.fault);
    nma_release_weights();
    puts("PASS missing and mismatched prepacked weights rejected");
    return 0;
}
#endif

static int check_negatives(void)
{
    nma_model_report_t report = {0};
    uint32_t address, mark;

    REQUIRE(!setup(DIRECT));
    mark = nma_spad_alloc_mark(&rt.spad);
    REQUIRE(nma_spad_alloc_bytes(&rt.spad, 16, 16, &address) == NMA_OK);
    REQUIRE(nma_spad_write32(&dev, address + 16u, 0u) == NMA_OK);
    nma_spad_alloc_release(&rt.spad, mark);
    REQUIRE(rt.spad.fault && rt.spad.count == 1u);
    puts("PASS corrupt SPAD guard detected");

    REQUIRE(!setup(DIRECT));
    mock.inject_hw_err = NMA_HW_ERR_OP;
    REQUIRE(forward(GPT2, &report) != NMA_OK);
    REQUIRE(!report.cpu_macs && !rt.stats.cpu_fallback_ops && !nma_model_direct_calls);
    puts("PASS injected command failure propagated without fallback");
    return 0;
}

int main(int argc, char **argv)
{
    char *end;
    unsigned long max_mode;
    nma_gpt2_cfg_t gpt_cfg = nma_gpt2_default_cfg();
    nma_vit_cfg_t vit_cfg = nma_vit_default_cfg();
    REQUIRE(argc == 2);
    max_mode = strtoul(argv[1], &end, 10);
    REQUIRE(end != argv[1] && !*end && max_mode <= PREPACK);
#ifndef NMA_PHASE13
    REQUIRE(max_mode == DIRECT);
#endif
    REQUIRE(nma_gpt2_weights_init(&gpt, &gpt_cfg, RC_SEED) == NMA_OK);
    REQUIRE(nma_vit_weights_init(&vit, &vit_cfg, RC_SEED) == NMA_OK);
    REQUIRE(rc_gpt_crc(&gpt) == RC_GPT_CRC && rc_vit_crc(&vit) == RC_VIT_CRC);
    printf("HOST_MOCK fixture_seed=%u weights_crc=%08x/%08x\n",
           RC_SEED, RC_GPT_CRC, RC_VIT_CRC);
    puts("TRANSACTIONS,model,mode,cmd_tail_writes,descriptors,cpl_head_writes,retired,"
         "max_batch_descriptors,max_outstanding_descriptors,dma_load_starts,dma_store_starts,"
         "qdma_load_descriptors,qdma_store_descriptors,dma_read_bytes,dma_write_bytes,"
         "host_ddr_write_bytes,host_ddr_read_bytes,mmio_reads,mmio_writes,"
         "runtime_mmio_payload_write_bytes,runtime_mmio_payload_read_bytes,"
         "spad_allocator_highwater_bytes,ddr_allocator_highwater_bytes,"
         "runtime_descriptors,runtime_completions");
    for (unsigned model = 0; model < MODEL_COUNT; ++model)
        for (unsigned mode = DIRECT; mode <= max_mode; ++mode)
            REQUIRE(!check_model(model, mode));
    REQUIRE(!check_negatives());
#ifdef NMA_PHASE13
    if (max_mode >= LN_SM)
        REQUIRE(!check_row_boundaries());
    if (max_mode >= PREPACK)
        REQUIRE(!check_prepack_negative());
#endif
    nma_gpt2_weights_free(&gpt);
    nma_vit_weights_free(&vit);
    return 0;
}
