#include "nma_driver.h"
#include <string.h>

static uint32_t hal_rd32(nma_dev_t *dev, uint32_t offset)
{
    return dev->hal->read32(dev->hal->ctx, offset);
}

static void hal_wr32(nma_dev_t *dev, uint32_t offset, uint32_t val)
{
    dev->hal->write32(dev->hal->ctx, offset, val);
}

static uint64_t hal_now(nma_dev_t *dev)
{
    if (dev->hal->get_time)
        return dev->hal->get_time(dev->hal->ctx);
    return 0u;
}

static void hal_delay(nma_dev_t *dev, uint32_t ticks)
{
    if (dev->hal->delay_ticks)
        dev->hal->delay_ticks(dev->hal->ctx, ticks);
}

static uint32_t ring_next(uint32_t ptr, uint32_t size)
{
    if (size == 0u)
        return 0u;
    return (ptr + 1u >= size) ? 0u : (ptr + 1u);
}

static int span_fits(uint64_t addr, uint64_t bytes)
{
    return bytes != 0u && bytes - 1u <= UINT64_MAX - addr;
}

static int spans_overlap(uint64_t a, uint64_t as, uint64_t b, uint64_t bs)
{
    return a <= b ? b - a < as : a - b < bs;
}

static int id_pending(const nma_dev_t *dev, uint16_t id)
{
    return (dev->pending_ids[id / 8u] & (1u << (id % 8u))) != 0u;
}

static void set_id_pending(nma_dev_t *dev, uint16_t id, int pending)
{
    uint8_t mask = (uint8_t)(1u << (id % 8u));
    if (pending) dev->pending_ids[id / 8u] |= mask;
    else dev->pending_ids[id / 8u] &= (uint8_t)~mask;
}

static int is_timed_out(nma_dev_t *dev, uint64_t start_tick, uint32_t poll_iters,
                        uint32_t timeout_ticks)
{
    if (timeout_ticks == 0u)
        return 0;
    if (dev->hal->get_time) {
        uint64_t now = hal_now(dev);
        return (now - start_tick) >= (uint64_t)timeout_ticks;
    }
    return poll_iters >= timeout_ticks;
}

const char *nma_status_str(nma_status_t st)
{
    switch (st) {
    case NMA_OK:              return "NMA_OK";
    case NMA_ERR_INVAL:       return "NMA_ERR_INVAL";
    case NMA_ERR_ALIGN:       return "NMA_ERR_ALIGN";
    case NMA_ERR_RANGE:       return "NMA_ERR_RANGE";
    case NMA_ERR_BUSY:        return "NMA_ERR_BUSY";
    case NMA_ERR_TIMEOUT:     return "NMA_ERR_TIMEOUT";
    case NMA_ERR_QUEUE_FULL:  return "NMA_ERR_QUEUE_FULL";
    case NMA_ERR_HW_ERROR:    return "NMA_ERR_HW_ERROR";
    case NMA_ERR_DMA_ERROR:   return "NMA_ERR_DMA_ERROR";
    case NMA_ERR_UNSUPPORTED: return "NMA_ERR_UNSUPPORTED";
    case NMA_ERR_BUS:         return "NMA_ERR_BUS";
    case NMA_ERR_STATE:       return "NMA_ERR_STATE";
    default:                  return "NMA_ERR_UNKNOWN";
    }
}

void nma_config_default(nma_config_t *cfg)
{
    if (!cfg)
        return;
    memset(cfg, 0, sizeof(*cfg));
    cfg->cmdq_base            = 0x00000000u;
    cfg->cmdq_size            = 32u;
    cfg->cplq_base            = 0x00002000u;
    cfg->cplq_size            = 32u;
    cfg->watchdog_limit       = 0u;
    cfg->cmdq_external        = 0u;
    cfg->event_on_complete    = 0u;
    cfg->irq_enable           = 1u;
    cfg->dma_read_outstanding = 4u;
}

nma_status_t nma_reg_read(nma_dev_t *dev, uint32_t offset, uint32_t *val)
{
    if (!dev || !dev->hal || !dev->hal->read32 || !val)
        return NMA_ERR_INVAL;
    if (offset & 3u)
        return NMA_ERR_ALIGN;
    if (dev->hal->read32_checked) {
        if (dev->hal->read32_checked(dev->hal->ctx, offset, val) != 0)
            return NMA_ERR_BUS;
        return NMA_OK;
    }
    *val = hal_rd32(dev, offset);
    return NMA_OK;
}

nma_status_t nma_reg_write(nma_dev_t *dev, uint32_t offset, uint32_t val)
{
    if (!dev || !dev->hal || !dev->hal->write32)
        return NMA_ERR_INVAL;
    if (offset & 3u)
        return NMA_ERR_ALIGN;
    if (dev->hal->write32_checked) {
        if (dev->hal->write32_checked(dev->hal->ctx, offset, val) != 0)
            return NMA_ERR_BUS;
        return NMA_OK;
    }
    hal_wr32(dev, offset, val);
    return NMA_OK;
}

nma_status_t nma_probe(nma_dev_t *dev, nma_caps_t *caps)
{
    nma_caps_t local;
    if (!dev || !dev->hal || !dev->hal->read32)
        return NMA_ERR_INVAL;
    memset(&local, 0, sizeof(local));
    local.version    = hal_rd32(dev, NMA_REG_VERSION);
    local.cap        = hal_rd32(dev, NMA_REG_CAP);
    local.cap2       = hal_rd32(dev, NMA_REG_CAP2);
    local.abi_info   = hal_rd32(dev, NMA_REG_ABI_INFO);
    local.spad_bytes = hal_rd32(dev, NMA_REG_SPAD_INFO);

    local.abi_major  = (uint8_t)(local.abi_info & 0xffu);
    local.abi_minor  = (uint8_t)((local.abi_info >> 8) & 0xffu);
    local.desc_bytes = (uint8_t)((local.abi_info >> 16) & 0xffu);
    local.cpl_bytes  = (uint8_t)((local.abi_info >> 24) & 0xffu);

    local.has_tensor_matrix = (local.cap & NMA_CAP_TENSOR_MATRIX) ? 1u : 0u;
    local.has_tensor_sfu    = (local.cap & NMA_CAP_TENSOR_SFU) ? 1u : 0u;
    local.has_addr64        = (local.cap2 & NMA_CAP2_ADDR64) ? 1u : 0u;
    local.has_bf16          = (local.cap2 & NMA_CAP2_BF16_DOT_ACC_FP32) ? 1u : 0u;
    local.has_fp16          = (local.cap2 & NMA_CAP2_FP16_DOT_ACC_FP32) ? 1u : 0u;
    local.has_qdma          = (local.cap2 & NMA_CAP2_QUEUED_DMA) ? 1u : 0u;
    local.has_gemm_acc      = (local.cap2 & NMA_CAP2_GEMM_ACC) ? 1u : 0u;
    local.has_int4_expand   = (local.cap2 & NMA_CAP2_DMA_EXPAND_I4) ? 1u : 0u;
    local.has_cnm           = (local.cap2 & NMA_CAP2_BANKED_CNM) ? 1u : 0u;

    dev->caps = local;
    if (caps)
        *caps = local;
    return NMA_OK;
}

static nma_status_t program_queues_and_ctrl(nma_dev_t *dev)
{
    const nma_config_t *cfg = &dev->cfg;
    uint32_t cmd_ctrl = 0u;
    uint32_t dma_cfg = 0u;

    if (cfg->cmdq_external)
        cmd_ctrl |= NMA_CMD_CTRL_EXTERNAL;
    if (cfg->event_on_complete)
        cmd_ctrl |= NMA_CMD_CTRL_EVENT_ON_COMPLETE;

    hal_wr32(dev, NMA_REG_CMD_BASE, (uint32_t)(cfg->cmdq_base & 0xffffffffu));
    hal_wr32(dev, NMA_REG_CMD_HI, (uint32_t)(cfg->cmdq_base >> 32));
    hal_wr32(dev, NMA_REG_CMD_SIZE, cfg->cmdq_size);
    hal_wr32(dev, NMA_REG_CMD_HEAD, 0u);
    hal_wr32(dev, NMA_REG_CMD_TAIL, 0u);
    hal_wr32(dev, NMA_REG_CMD_CTRL, cmd_ctrl);

    hal_wr32(dev, NMA_REG_CPL_BASE, cfg->cplq_base);
    hal_wr32(dev, NMA_REG_CPL_HI, 0u);
    hal_wr32(dev, NMA_REG_CPL_SIZE, cfg->cplq_size);
    hal_wr32(dev, NMA_REG_CPL_TAIL, 0u);
    hal_wr32(dev, NMA_REG_CPL_HEAD, 0u);

    hal_wr32(dev, NMA_REG_WATCHDOG, cfg->watchdog_limit);
    hal_wr32(dev, NMA_REG_IRQ_STATUS, 1u);
    hal_wr32(dev, NMA_REG_IRQ_ENABLE, cfg->irq_enable ? 1u : 0u);
    hal_wr32(dev, NMA_REG_STATUS, NMA_STATUS_DONE | NMA_STATUS_ERROR);
    hal_wr32(dev, NMA_REG_DMA_STATUS, NMA_DMA_STATUS_DONE | NMA_DMA_STATUS_ERROR);

    dma_cfg = NMA_DMA_CFG_RD_OUTSTANDING(
        cfg->dma_read_outstanding ? cfg->dma_read_outstanding : 4u);
    hal_wr32(dev, NMA_REG_DMA_CFG, dma_cfg);

    dev->sw_cmdq_tail = 0u;
    dev->sw_cplq_head = 0u;
    memset(dev->pending_ids, 0, sizeof(dev->pending_ids));
    dev->generation++;
    dev->recovery_required = 0;
    return NMA_OK;
}

nma_status_t nma_init(nma_dev_t *dev, const nma_hal_t *hal, const nma_config_t *cfg)
{
    nma_config_t local_cfg;
    nma_dev_t candidate;
    nma_status_t st;
    uint64_t cmdq_bytes;
    uint64_t cplq_bytes;
    uint32_t st_reg;
    uint32_t dma_reg;

    if (!dev || !hal || !hal->read32 || !hal->write32)
        return NMA_ERR_INVAL;

    if (cfg) local_cfg = *cfg;
    else nma_config_default(&local_cfg);
    memset(&candidate, 0, sizeof(candidate));
    candidate.hal = hal;
    candidate.next_task_id = 1u;


    if (local_cfg.cmdq_size < 2u || local_cfg.cplq_size < 2u)
        return NMA_ERR_INVAL;
    if ((local_cfg.cmdq_base & 63u) != 0u || (local_cfg.cplq_base & 63u) != 0u)
        return NMA_ERR_ALIGN;
    if (local_cfg.dma_read_outstanding > 4u)
        return NMA_ERR_INVAL;

    st = nma_probe(&candidate, NULL);
    if (st != NMA_OK)
        return st;

    if (candidate.caps.version != NMA_VERSION_A10 || candidate.caps.spad_bytes == 0u)
        return NMA_ERR_UNSUPPORTED;

    cplq_bytes = (uint64_t)local_cfg.cplq_size * NMA_COMPLETION_BYTES;
    if ((uint64_t)local_cfg.cplq_base + cplq_bytes > (uint64_t)candidate.caps.spad_bytes)
        return NMA_ERR_RANGE;

    cmdq_bytes = (uint64_t)local_cfg.cmdq_size * NMA_DESC_BYTES;
    if (!span_fits(local_cfg.cmdq_base, cmdq_bytes)) return NMA_ERR_RANGE;
    if (!local_cfg.cmdq_external) {
        if ((local_cfg.cmdq_base >> 32) != 0u)
            return NMA_ERR_RANGE;
        if (local_cfg.cmdq_base + cmdq_bytes > (uint64_t)candidate.caps.spad_bytes ||
            spans_overlap(local_cfg.cmdq_base, cmdq_bytes, local_cfg.cplq_base, cplq_bytes))
            return NMA_ERR_RANGE;
    } else {
        uint64_t mapped;
        if (!candidate.hal->ddr_write) return NMA_ERR_INVAL;
        if (candidate.hal->ddr_map &&
            candidate.hal->ddr_map(candidate.hal->ctx, local_cfg.cmdq_base, cmdq_bytes, &mapped) != 0)
            return NMA_ERR_RANGE;
    }

    st_reg = hal_rd32(&candidate, NMA_REG_STATUS);
    dma_reg = hal_rd32(&candidate, NMA_REG_DMA_STATUS);
    if ((st_reg & NMA_STATUS_BUSY) || (dma_reg & NMA_DMA_STATUS_BUSY))
        return NMA_ERR_BUSY;

    *dev = candidate;
    dev->cfg = local_cfg;
    st = program_queues_and_ctrl(dev);
    if (st != NMA_OK)
        return st;

    dev->initialized = 1u;
    return NMA_OK;
}

nma_status_t nma_reset(nma_dev_t *dev, int hard_reset)
{
    nma_status_t st;
    if (!dev || !dev->hal)
        return NMA_ERR_INVAL;

    if (hard_reset) {
        if (!dev->hal->hw_reset)
            return NMA_ERR_UNSUPPORTED;
        if (dev->hal->hw_reset(dev->hal->ctx, 8u, 0) != 0)
            return NMA_ERR_BUS;
        st = nma_probe(dev, NULL);
        if (st != NMA_OK)
            return st;
        if (dev->initialized)
            return program_queues_and_ctrl(dev);
        return NMA_OK;
    }

    return nma_recover(dev, 1000000u);
}

static nma_status_t check_spad_range(const nma_dev_t *dev, uint32_t addr, uint64_t bytes)
{
    if (!dev || !dev->initialized)
        return NMA_ERR_STATE;
    if ((addr & 3u) != 0u)
        return NMA_ERR_ALIGN;
    if (bytes == 0u)
        return NMA_ERR_INVAL;
    if (addr > dev->caps.spad_bytes || bytes > (uint64_t)dev->caps.spad_bytes - addr)
        return NMA_ERR_RANGE;
    return NMA_OK;
}

nma_status_t nma_spad_write32(nma_dev_t *dev, uint32_t spad_addr, uint32_t val)
{
    nma_status_t st = check_spad_range(dev, spad_addr, 4u);
    if (st != NMA_OK)
        return st;
    return nma_reg_write(dev, NMA_SPAD_WINDOW + spad_addr, val);
}

nma_status_t nma_spad_read32(nma_dev_t *dev, uint32_t spad_addr, uint32_t *val)
{
    nma_status_t st;
    if (!val)
        return NMA_ERR_INVAL;
    st = check_spad_range(dev, spad_addr, 4u);
    if (st != NMA_OK)
        return st;
    return nma_reg_read(dev, NMA_SPAD_WINDOW + spad_addr, val);
}

nma_status_t nma_spad_write(nma_dev_t *dev, uint32_t spad_addr, const void *src, size_t bytes)
{
    const uint8_t *p = (const uint8_t *)src;
    nma_status_t st;
    size_t i;
    if (!src || (bytes & 3u) != 0u)
        return NMA_ERR_INVAL;
    st = check_spad_range(dev, spad_addr, (uint64_t)bytes);
    if (st != NMA_OK)
        return st;
    for (i = 0; i < bytes; i += 4u) {
        uint32_t w = (uint32_t)p[i] |
                     ((uint32_t)p[i + 1u] << 8) |
                     ((uint32_t)p[i + 2u] << 16) |
                     ((uint32_t)p[i + 3u] << 24);
        st = nma_reg_write(dev, NMA_SPAD_WINDOW + spad_addr + (uint32_t)i, w);
        if (st != NMA_OK)
            return st;
    }
    return NMA_OK;
}

nma_status_t nma_spad_read(nma_dev_t *dev, uint32_t spad_addr, void *dst, size_t bytes)
{
    uint8_t *p = (uint8_t *)dst;
    nma_status_t st;
    size_t i;
    if (!dst || (bytes & 3u) != 0u)
        return NMA_ERR_INVAL;
    st = check_spad_range(dev, spad_addr, (uint64_t)bytes);
    if (st != NMA_OK)
        return st;
    for (i = 0; i < bytes; i += 4u) {
        uint32_t w = 0u;
        st = nma_reg_read(dev, NMA_SPAD_WINDOW + spad_addr + (uint32_t)i, &w);
        if (st != NMA_OK)
            return st;
        p[i]      = (uint8_t)(w & 0xffu);
        p[i + 1u] = (uint8_t)((w >> 8) & 0xffu);
        p[i + 2u] = (uint8_t)((w >> 16) & 0xffu);
        p[i + 3u] = (uint8_t)((w >> 24) & 0xffu);
    }
    return NMA_OK;
}

nma_status_t nma_set_spad_region(nma_dev_t *dev, uint32_t region_idx,
                                 uint32_t base, uint32_t limit, uint8_t perm)
{
    uint32_t off;
    if (!dev || !dev->initialized)
        return NMA_ERR_STATE;
    if (region_idx > 3u)
        return NMA_ERR_INVAL;
    if (base > limit)
        return NMA_ERR_INVAL;
    off = NMA_REG_R0_BASE + region_idx * 12u;
    hal_wr32(dev, off + 0u, base);
    hal_wr32(dev, off + 4u, limit);
    hal_wr32(dev, off + 8u, (uint32_t)(perm & 0xfu));
    return NMA_OK;
}

static nma_status_t poll_dma_done_impl(nma_dev_t *dev, uint32_t timeout_ticks)
{
    uint64_t start = hal_now(dev);
    uint32_t iters = 0u;
    for (;;) {
        uint32_t ds = hal_rd32(dev, NMA_REG_DMA_STATUS);
        if (ds & NMA_DMA_STATUS_DONE) {
            if (ds & NMA_DMA_STATUS_ERROR)
                return NMA_ERR_DMA_ERROR;
            return NMA_OK;
        }
        if (ds & NMA_DMA_STATUS_ERROR)
            return NMA_ERR_DMA_ERROR;
        if (is_timed_out(dev, start, iters, timeout_ticks))
            return NMA_ERR_TIMEOUT;
        hal_delay(dev, 4u);
        iters++;
    }
}

static nma_status_t poll_dma_done(nma_dev_t *dev, uint32_t timeout_ticks)
{
    uint64_t start = hal_now(dev);
    nma_status_t st = poll_dma_done_impl(dev, timeout_ticks);
    dev->wait_ticks += hal_now(dev) - start;
    return st;
}

static int dma_external_fits(const nma_dev_t *dev, uint64_t addr, uint64_t span)
{
    uint64_t canonical = addr, cmdq = dev->cfg.cmdq_base;
    uint64_t cmd_bytes = (uint64_t)dev->cfg.cmdq_size * NMA_DESC_BYTES;
    if (!span_fits(addr, span)) return 0;
    if (dev->hal->ddr_map) {
        if (dev->hal->ddr_map(dev->hal->ctx, addr, span, &canonical) != 0) return 0;
        if (dev->cfg.cmdq_external &&
            dev->hal->ddr_map(dev->hal->ctx, cmdq, cmd_bytes, &cmdq) != 0) return 0;
    }
    return !dev->cfg.cmdq_external || !spans_overlap(canonical, span, cmdq, cmd_bytes);
}

static nma_status_t check_dma_spad(const nma_dev_t *dev, uint32_t addr, uint64_t bytes)
{
    nma_status_t st = check_spad_range(dev, addr, bytes);
    if (st != NMA_OK) return st;
    if ((!dev->cfg.cmdq_external &&
         spans_overlap(addr, bytes, dev->cfg.cmdq_base, (uint64_t)dev->cfg.cmdq_size * NMA_DESC_BYTES)) ||
        spans_overlap(addr, bytes, dev->cfg.cplq_base, (uint64_t)dev->cfg.cplq_size * NMA_COMPLETION_BYTES))
        return NMA_ERR_RANGE;
    return NMA_OK;
}

static nma_status_t validate_qdma(const nma_dev_t *dev, const nma_desc_t *d)
{
    uint32_t rows = d->word[5] & 0xffffu;
    uint32_t words = d->word[6] & 0xffffu;
    uint64_t ext = ((uint64_t)d->word[2] << 32) | d->word[1];
    uint32_t spad = d->word[4];
    uint64_t ext_span = (uint64_t)words * 4u;
    uint64_t spad_span = ext_span;
    if (!words) return NMA_ERR_INVAL;
    if ((ext & 3u) || (spad & 3u)) return NMA_ERR_ALIGN;
    if (rows) {
        if ((d->word[10] | d->word[12]) & 3u) return NMA_ERR_ALIGN;
        ext_span += (uint64_t)(rows - 1u) * d->word[10];
        spad_span += (uint64_t)(rows - 1u) * d->word[12];
    }
    if (d->word[7] & NMA_DESC_F_DMA_EXPAND_I4) {
        if (rows || (words & 63u) || (ext & 255u) || (spad & 15u) ||
            (d->word[7] & NMA_DESC_F_DMA_STORE)) return NMA_ERR_INVAL;
        spad_span = (uint64_t)(words / 64u) * 480u;
    }
    if (!dma_external_fits(dev, ext, ext_span)) return NMA_ERR_RANGE;
    return check_dma_spad(dev, spad, spad_span);
}

static nma_status_t run_dma_1d(nma_dev_t *dev, uint64_t ext_addr, uint32_t spad_addr,
                               uint32_t words, int is_store, uint32_t timeout_ticks)
{
    nma_status_t st;
    uint32_t cfg_reg;

    if (!dev || !dev->initialized || dev->recovery_required)
        return NMA_ERR_STATE;
    if ((ext_addr & 3u) != 0u || (spad_addr & 3u) != 0u)
        return NMA_ERR_ALIGN;
    if (words == 0u || words > 65535u)
        return NMA_ERR_INVAL;
    if (!dma_external_fits(dev, ext_addr, (uint64_t)words * 4u)) return NMA_ERR_RANGE;
    st = check_dma_spad(dev, spad_addr, (uint64_t)words * 4u);
    if (st != NMA_OK)
        return st;
    if ((hal_rd32(dev, NMA_REG_STATUS) & NMA_STATUS_BUSY) ||
        (hal_rd32(dev, NMA_REG_DMA_STATUS) & NMA_DMA_STATUS_BUSY))
        return NMA_ERR_BUSY;

    if (!is_store && dev->hal->cache_flush)
        dev->hal->cache_flush(dev->hal->ctx, ext_addr, (size_t)words * 4u);

    cfg_reg = NMA_DMA_CFG_RD_OUTSTANDING(
        dev->cfg.dma_read_outstanding ? dev->cfg.dma_read_outstanding : 4u);
    hal_wr32(dev, NMA_REG_DMA_CFG, cfg_reg);
    hal_wr32(dev, NMA_REG_DMA_STATUS, NMA_DMA_STATUS_DONE | NMA_DMA_STATUS_ERROR);
    hal_wr32(dev, NMA_REG_DMA_EXT, (uint32_t)(ext_addr & 0xffffffffu));
    hal_wr32(dev, NMA_REG_DMA_EXT_HI, (uint32_t)(ext_addr >> 32));
    hal_wr32(dev, NMA_REG_DMA_SPAD, spad_addr);
    hal_wr32(dev, NMA_REG_DMA_LEN, words);
    hal_wr32(dev, NMA_REG_DMA_ROW_WORDS, 0u);
    hal_wr32(dev, NMA_REG_DMA_ROW_COUNT, 0u);
    hal_wr32(dev, NMA_REG_DMA_EXT_STRIDE, 0u);
    hal_wr32(dev, NMA_REG_DMA_SPAD_STRIDE, 0u);
    hal_wr32(dev, NMA_REG_DMA_CTRL,
             NMA_DMA_CTRL_START | (is_store ? NMA_DMA_CTRL_STORE : 0u));

    st = poll_dma_done(dev, timeout_ticks);
    if (st == NMA_OK && is_store && dev->hal->cache_invalidate)
        dev->hal->cache_invalidate(dev->hal->ctx, ext_addr, (size_t)words * 4u);
    return st;
}

nma_status_t nma_dma_load(nma_dev_t *dev, uint64_t ext_addr, uint32_t spad_addr,
                          uint32_t words, uint32_t timeout_ticks)
{
    return run_dma_1d(dev, ext_addr, spad_addr, words, 0, timeout_ticks);
}

nma_status_t nma_dma_store(nma_dev_t *dev, uint32_t spad_addr, uint64_t ext_addr,
                           uint32_t words, uint32_t timeout_ticks)
{
    return run_dma_1d(dev, ext_addr, spad_addr, words, 1, timeout_ticks);
}

static nma_status_t run_dma_2d(nma_dev_t *dev, uint64_t ext_addr, uint32_t spad_addr,
                               uint16_t row_words, uint16_t row_count,
                               uint32_t ext_stride, uint32_t spad_stride,
                               int is_store, uint32_t timeout_ticks)
{
    nma_status_t st;
    uint64_t spad_span, ext_span;
    uint32_t cfg_reg;

    if (!dev || !dev->initialized || dev->recovery_required)
        return NMA_ERR_STATE;
    if ((ext_addr & 3u) != 0u || (spad_addr & 3u) != 0u ||
        (ext_stride & 3u) != 0u || (spad_stride & 3u) != 0u)
        return NMA_ERR_ALIGN;
    if (row_words == 0u || row_count == 0u)
        return NMA_ERR_INVAL;
    spad_span = (uint64_t)(row_count - 1u) * (uint64_t)spad_stride + (uint64_t)row_words * 4u;
    ext_span = (uint64_t)(row_count - 1u) * ext_stride + (uint64_t)row_words * 4u;
    if (!dma_external_fits(dev, ext_addr, ext_span) || ext_span > SIZE_MAX) return NMA_ERR_RANGE;
    st = check_dma_spad(dev, spad_addr, spad_span);
    if (st != NMA_OK) return st;
    if ((hal_rd32(dev, NMA_REG_STATUS) & NMA_STATUS_BUSY) ||
        (hal_rd32(dev, NMA_REG_DMA_STATUS) & NMA_DMA_STATUS_BUSY))
        return NMA_ERR_BUSY;

    if (!is_store && dev->hal->cache_flush) {
        dev->hal->cache_flush(dev->hal->ctx, ext_addr, (size_t)ext_span);
    }

    cfg_reg = NMA_DMA_CFG_RD_OUTSTANDING(
        dev->cfg.dma_read_outstanding ? dev->cfg.dma_read_outstanding : 4u);
    hal_wr32(dev, NMA_REG_DMA_CFG, cfg_reg);
    hal_wr32(dev, NMA_REG_DMA_STATUS, NMA_DMA_STATUS_DONE | NMA_DMA_STATUS_ERROR);
    hal_wr32(dev, NMA_REG_DMA_EXT, (uint32_t)(ext_addr & 0xffffffffu));
    hal_wr32(dev, NMA_REG_DMA_EXT_HI, (uint32_t)(ext_addr >> 32));
    hal_wr32(dev, NMA_REG_DMA_SPAD, spad_addr);
    hal_wr32(dev, NMA_REG_DMA_LEN, 0u);
    hal_wr32(dev, NMA_REG_DMA_ROW_WORDS, row_words);
    hal_wr32(dev, NMA_REG_DMA_ROW_COUNT, row_count);
    hal_wr32(dev, NMA_REG_DMA_EXT_STRIDE, ext_stride);
    hal_wr32(dev, NMA_REG_DMA_SPAD_STRIDE, spad_stride);
    hal_wr32(dev, NMA_REG_DMA_CTRL,
             NMA_DMA_CTRL_START | (is_store ? NMA_DMA_CTRL_STORE : 0u));

    st = poll_dma_done(dev, timeout_ticks);
    if (st == NMA_OK && is_store && dev->hal->cache_invalidate) {
        dev->hal->cache_invalidate(dev->hal->ctx, ext_addr, (size_t)ext_span);
    }
    return st;
}

nma_status_t nma_dma_load_2d(nma_dev_t *dev, uint64_t ext_addr, uint32_t spad_addr,
                             uint16_t row_words, uint16_t row_count,
                             uint32_t ext_stride, uint32_t spad_stride,
                             uint32_t timeout_ticks)
{
    return run_dma_2d(dev, ext_addr, spad_addr, row_words, row_count,
                      ext_stride, spad_stride, 0, timeout_ticks);
}

nma_status_t nma_dma_store_2d(nma_dev_t *dev, uint32_t spad_addr, uint64_t ext_addr,
                              uint16_t row_words, uint16_t row_count,
                              uint32_t ext_stride, uint32_t spad_stride,
                              uint32_t timeout_ticks)
{
    return run_dma_2d(dev, ext_addr, spad_addr, row_words, row_count,
                      ext_stride, spad_stride, 1, timeout_ticks);
}

nma_status_t nma_dma_gather(nma_dev_t *dev, uint64_t ext_base, uint32_t spad_addr,
                            uint32_t index_spad_addr, uint16_t row_words,
                            uint16_t row_count, uint32_t spad_stride,
                            uint32_t timeout_ticks)
{
    nma_status_t st;
    uint64_t spad_span;
    uint32_t cfg_reg;

    if (!dev || !dev->initialized || dev->recovery_required)
        return NMA_ERR_STATE;
    if ((ext_base & 3u) != 0u || (spad_addr & 3u) != 0u ||
        (index_spad_addr & 3u) != 0u || (spad_stride & 3u) != 0u)
        return NMA_ERR_ALIGN;
    if (row_words == 0u || row_count == 0u)
        return NMA_ERR_INVAL;
    spad_span = (uint64_t)(row_count - 1u) * (uint64_t)spad_stride + (uint64_t)row_words * 4u;
    st = check_dma_spad(dev, spad_addr, spad_span);
    if (st != NMA_OK) return st;
    st = check_dma_spad(dev, index_spad_addr, (uint64_t)row_count * 4u);
    if (st != NMA_OK) return st;
    if (spans_overlap(spad_addr, spad_span, index_spad_addr, (uint64_t)row_count * 4u))
        return NMA_ERR_RANGE;
    if ((hal_rd32(dev, NMA_REG_STATUS) & NMA_STATUS_BUSY) ||
        (hal_rd32(dev, NMA_REG_DMA_STATUS) & NMA_DMA_STATUS_BUSY))
        return NMA_ERR_BUSY;

    /* Gather entries are absolute 32-bit external byte addresses. Validate
     * each row while the engines are idle, before issuing any DMA request. */
    for (uint32_t row = 0; row < row_count; ++row) {
        uint32_t external;
        st = nma_spad_read32(dev, index_spad_addr + row * 4u, &external);
        if (st != NMA_OK) return st;
        if (external & 3u) return NMA_ERR_ALIGN;
        if (!dma_external_fits(dev, external, (uint64_t)row_words * 4u))
            return NMA_ERR_RANGE;
    }

    cfg_reg = NMA_DMA_CFG_GATHER |
              NMA_DMA_CFG_RD_OUTSTANDING(
                  dev->cfg.dma_read_outstanding ? dev->cfg.dma_read_outstanding : 4u);
    hal_wr32(dev, NMA_REG_DMA_CFG, cfg_reg);
    hal_wr32(dev, NMA_REG_DMA_GATHER_INDEX, index_spad_addr);
    hal_wr32(dev, NMA_REG_DMA_STATUS, NMA_DMA_STATUS_DONE | NMA_DMA_STATUS_ERROR);
    hal_wr32(dev, NMA_REG_DMA_EXT, (uint32_t)(ext_base & 0xffffffffu));
    hal_wr32(dev, NMA_REG_DMA_EXT_HI, (uint32_t)(ext_base >> 32));
    hal_wr32(dev, NMA_REG_DMA_SPAD, spad_addr);
    hal_wr32(dev, NMA_REG_DMA_LEN, 0u);
    hal_wr32(dev, NMA_REG_DMA_ROW_WORDS, row_words);
    hal_wr32(dev, NMA_REG_DMA_ROW_COUNT, row_count);
    hal_wr32(dev, NMA_REG_DMA_EXT_STRIDE, 0u);
    hal_wr32(dev, NMA_REG_DMA_SPAD_STRIDE, spad_stride);
    hal_wr32(dev, NMA_REG_DMA_CTRL, NMA_DMA_CTRL_START);

    st = poll_dma_done(dev, timeout_ticks);
    hal_wr32(dev, NMA_REG_DMA_CFG,
             NMA_DMA_CFG_RD_OUTSTANDING(
                 dev->cfg.dma_read_outstanding ? dev->cfg.dma_read_outstanding : 4u));
    return st;
}

static nma_status_t write_desc_slot(nma_dev_t *dev, uint32_t slot, const nma_desc_t *desc)
{
    uint32_t i;
    if (dev->cfg.cmdq_external) {
        uint64_t addr = dev->cfg.cmdq_base + (uint64_t)slot * NMA_DESC_BYTES;
        if (dev->hal->ddr_write(dev->hal->ctx, addr, desc->word, NMA_DESC_BYTES) != 0)
            return NMA_ERR_BUS;
        if (dev->hal->cache_flush)
            dev->hal->cache_flush(dev->hal->ctx, addr, NMA_DESC_BYTES);
    } else {
        uint32_t base = (uint32_t)dev->cfg.cmdq_base + slot * NMA_DESC_BYTES;
        for (i = 0u; i < 16u; ++i) {
            nma_status_t st = nma_reg_write(dev, NMA_SPAD_WINDOW + base + i * 4u, desc->word[i]);
            if (st != NMA_OK) return st;
        }
    }
    return NMA_OK;
}

static void kick_doorbell_if_needed(nma_dev_t *dev)
{
    uint32_t st = hal_rd32(dev, NMA_REG_STATUS);
    if ((st & NMA_STATUS_BUSY) == 0u) {
        uint32_t head = hal_rd32(dev, NMA_REG_CMD_HEAD);
        if (head != dev->sw_cmdq_tail)
            hal_wr32(dev, NMA_REG_DOORBELL, 1u);
    }
}

nma_status_t nma_submit(nma_dev_t *dev, const nma_desc_t *desc, uint16_t *out_task_id)
{
    return nma_submit_batch(dev, desc, 1u, out_task_id);
}

static nma_status_t submit_batch(nma_dev_t *dev, const nma_desc_t *descs,
                                 uint32_t count, uint16_t *out_task_ids, int raw)
{
    uint32_t head, tail, used, i, reserved = 0u;
    nma_status_t st = NMA_OK;
    if (!dev || !dev->initialized || dev->recovery_required) return NMA_ERR_STATE;
    if (!descs || !count || count >= 65536u) return NMA_ERR_INVAL;
    head = hal_rd32(dev, NMA_REG_CMD_HEAD);
    tail = dev->sw_cmdq_tail;
    if (head >= dev->cfg.cmdq_size || tail >= dev->cfg.cmdq_size) return NMA_ERR_STATE;
    used = (tail >= head) ? tail - head : dev->cfg.cmdq_size - head + tail;
    if (count > dev->cfg.cmdq_size - 1u - used) return NMA_ERR_QUEUE_FULL;
    /* Validate all ranges before publishing or writing any descriptor. */
    for (i = 0u; i < count; ++i) {
        if (!raw && (descs[i].word[0] & 0xffu) == NMA_OP_DMA_COPY) {
            st = validate_qdma(dev, &descs[i]);
            if (st != NMA_OK) return st;
        }
    }
    {
        uint16_t ids[count];
        for (i = 0u; i < count; ++i) {
            nma_desc_t tmp = descs[i];
            uint16_t tid = (uint16_t)(tmp.word[0] >> 16);
            if (!tid) {
                uint32_t attempts = 0;
                do {
                    tid = dev->next_task_id++;
                    if (!dev->next_task_id) dev->next_task_id = 1;
                    attempts++;
                } while (id_pending(dev, tid) && attempts < 65535u);
            }
            if (id_pending(dev, tid)) { st = NMA_ERR_BUSY; break; }
            set_id_pending(dev, tid, 1);
            ids[reserved++] = tid;
            tmp.word[0] = ((uint32_t)tid << 16) | (tmp.word[0] & 0xffffu);
            st = write_desc_slot(dev, tail, &tmp);
            if (st != NMA_OK) break;
            tail = ring_next(tail, dev->cfg.cmdq_size);
        }
        if (st == NMA_OK) st = nma_reg_write(dev, NMA_REG_CMD_TAIL, tail);
        if (st != NMA_OK) {
            for (i = 0u; i < reserved; ++i) set_id_pending(dev, ids[i], 0);
            return st;
        }
        if (out_task_ids) memcpy(out_task_ids, ids, count * sizeof(*ids));
    }
    dev->sw_cmdq_tail = tail;
    kick_doorbell_if_needed(dev);
    return NMA_OK;
}

nma_status_t nma_submit_batch(nma_dev_t *dev, const nma_desc_t *descs, uint32_t count,
                              uint16_t *out_task_ids)
{
    return submit_batch(dev, descs, count, out_task_ids, 0);
}

nma_status_t nma_submit_raw(nma_dev_t *dev, const nma_desc_t *desc, uint16_t *out_task_id)
{
    return submit_batch(dev, desc, 1u, out_task_id, 1);
}

static nma_status_t poll_owned(nma_dev_t *dev, uint16_t requested, nma_completion_t *cpl, int *completed)
{
    uint32_t tail;
    uint32_t addr;
    uint32_t w0, w1, w2, w3;
    nma_status_t st;

    if (!dev || !dev->initialized || dev->recovery_required)
        return NMA_ERR_STATE;
    if (!cpl || !completed)
        return NMA_ERR_INVAL;

    *completed = 0;
    tail = hal_rd32(dev, NMA_REG_CPL_TAIL);
    if (tail >= dev->cfg.cplq_size || dev->sw_cplq_head >= dev->cfg.cplq_size) return NMA_ERR_STATE;
    if (tail == dev->sw_cplq_head)
        return NMA_OK;

    addr = dev->cfg.cplq_base + dev->sw_cplq_head * NMA_COMPLETION_BYTES;
    st = nma_reg_read(dev, NMA_SPAD_WINDOW + addr, &w0);
    if (st != NMA_OK) return st;
    if (requested && (uint16_t)w0 != requested) return NMA_ERR_BUSY;
    if ((uint16_t)w0 && !id_pending(dev, (uint16_t)w0)) return NMA_ERR_STATE;
    st = nma_reg_read(dev, NMA_SPAD_WINDOW + addr + 4u, &w1);
    if (st == NMA_OK) st = nma_reg_read(dev, NMA_SPAD_WINDOW + addr + 8u, &w2);
    if (st == NMA_OK) st = nma_reg_read(dev, NMA_SPAD_WINDOW + addr + 12u, &w3);
    if (st != NMA_OK) return st;

    if (!(uint16_t)w0 && (w1 & 0xfu) != NMA_CPL_STATUS_ERROR) return NMA_ERR_STATE;
    cpl->task_id       = (uint16_t)(w0 & 0xffffu);
    cpl->status        = (uint8_t)(w1 & 0xfu);
    cpl->error_code    = (uint8_t)((w1 >> 4) & 0xfu);
    cpl->result        = w2;
    cpl->element_count = w3;

    tail = ring_next(dev->sw_cplq_head, dev->cfg.cplq_size);
    st = nma_reg_write(dev, NMA_REG_CPL_HEAD, tail);
    if (st != NMA_OK) return st;
    dev->sw_cplq_head = tail;
    set_id_pending(dev, cpl->task_id, 0);
    *completed = 1;
    return NMA_OK;
}

nma_status_t nma_poll(nma_dev_t *dev, nma_completion_t *cpl, int *completed)
{
    return poll_owned(dev, 0, cpl, completed);
}

static nma_status_t nma_wait_impl(nma_dev_t *dev, uint16_t task_id, nma_completion_t *cpl,
                      uint32_t timeout_ticks)
{
    uint64_t start;
    uint32_t iters = 0u;
    nma_completion_t local_cpl;

    if (!dev || !dev->initialized)
        return NMA_ERR_STATE;

    start = hal_now(dev);
    for (;;) {
        int got = 0;
        uint32_t st_reg = hal_rd32(dev, NMA_REG_STATUS);
        uint32_t qs_reg = hal_rd32(dev, NMA_REG_QUEUE_STATUS);
        /* Avoid SPAD bank conflict with active engines/DMA unless CPLQ is full */
        if ((st_reg & NMA_STATUS_BUSY) == 0u || (qs_reg & NMA_QUEUE_STATUS_CPL_FULL) != 0u) {
            nma_status_t st = poll_owned(dev, task_id, &local_cpl, &got);
            if (st != NMA_OK)
                return st;
            if (got) {
                dev->last_wait_count = 1;
                if (cpl) *cpl = local_cpl;
                return (local_cpl.status != NMA_CPL_STATUS_DONE || local_cpl.error_code) ?
                       NMA_ERR_HW_ERROR : NMA_OK;
            }
            if ((st_reg & NMA_STATUS_BUSY) == 0u && (st_reg & NMA_STATUS_ERROR) != 0u) {
                return NMA_ERR_HW_ERROR;
            }
        }
        if (is_timed_out(dev, start, iters, timeout_ticks))
            return NMA_ERR_TIMEOUT;
        hal_delay(dev, 4u);
        iters++;
    }
}

static nma_status_t nma_wait_all_impl(nma_dev_t *dev, uint32_t count, nma_completion_t *cpls,
                          uint32_t timeout_ticks)
{
    uint64_t start;
    uint32_t iters = 0u;
    uint32_t done_cnt = 0u;
    nma_status_t first_err = NMA_OK;

    if (!dev || !dev->initialized)
        return NMA_ERR_STATE;
    if (count == 0u)
        return NMA_OK;

    start = hal_now(dev);
    while (done_cnt < count) {
        int got = 0;
        nma_completion_t local_cpl;
        uint32_t st_reg = hal_rd32(dev, NMA_REG_STATUS);
        uint32_t qs_reg = hal_rd32(dev, NMA_REG_QUEUE_STATUS);
        if ((st_reg & NMA_STATUS_BUSY) == 0u || (qs_reg & NMA_QUEUE_STATUS_CPL_FULL) != 0u) {
            nma_status_t st = nma_poll(dev, &local_cpl, &got);
            if (st != NMA_OK)
                return st;
            if (got) {
                if (cpls)
                    cpls[done_cnt] = local_cpl;
                done_cnt++;
                dev->last_wait_count = done_cnt;
                if ((local_cpl.status != NMA_CPL_STATUS_DONE || local_cpl.error_code != 0u) &&
                    first_err == NMA_OK) {
                    first_err = NMA_ERR_HW_ERROR;
                }
                continue;
            }
            if ((st_reg & NMA_STATUS_BUSY) == 0u && (st_reg & NMA_STATUS_ERROR) != 0u) {
                uint32_t head = hal_rd32(dev, NMA_REG_CMD_HEAD);
                if (head == dev->sw_cmdq_tail &&
                    hal_rd32(dev, NMA_REG_CPL_TAIL) == dev->sw_cplq_head)
                    return NMA_ERR_HW_ERROR;
            }
        }
        if (is_timed_out(dev, start, iters, timeout_ticks))
            return NMA_ERR_TIMEOUT;
        hal_delay(dev, 4u);
        iters++;
    }
    return first_err;
}

nma_status_t nma_wait(nma_dev_t *dev, uint16_t task_id, nma_completion_t *cpl,
                      uint32_t timeout_ticks)
{
    uint64_t start;
    nma_status_t st;
    if (!dev || !dev->initialized) return NMA_ERR_STATE;
    start = hal_now(dev);
    dev->last_wait_count = 0;
    st = nma_wait_impl(dev, task_id, cpl, timeout_ticks);
    dev->wait_ticks += hal_now(dev) - start;
    return st;
}

nma_status_t nma_wait_all(nma_dev_t *dev, uint32_t count, nma_completion_t *cpls,
                          uint32_t timeout_ticks)
{
    uint64_t start;
    nma_status_t st;
    if (!dev || !dev->initialized) return NMA_ERR_STATE;
    start = hal_now(dev);
    dev->last_wait_count = 0;
    st = nma_wait_all_impl(dev, count, cpls, timeout_ticks);
    dev->wait_ticks += hal_now(dev) - start;
    return st;
}

nma_status_t nma_get_error(nma_dev_t *dev, nma_error_info_t *info)
{
    if (!dev || !dev->hal || !info)
        return NMA_ERR_INVAL;
    info->status         = hal_rd32(dev, NMA_REG_STATUS);
    info->error_reg      = hal_rd32(dev, NMA_REG_ERROR);
    info->error_info     = hal_rd32(dev, NMA_REG_ERROR_INFO);
    info->error_code     = (uint8_t)(info->error_info & 0xfu);
    info->error_source   = (uint8_t)((info->error_info >> 4) & 0xfu);
    info->dma_status     = hal_rd32(dev, NMA_REG_DMA_STATUS);
    info->dma_error_code = (uint8_t)(hal_rd32(dev, NMA_REG_DMA_ERROR) & 0xfu);
    info->queue_status   = hal_rd32(dev, NMA_REG_QUEUE_STATUS);
    info->event_status   = hal_rd32(dev, NMA_REG_EVENT_STATUS);
    return NMA_OK;
}

nma_status_t nma_recover(nma_dev_t *dev, uint32_t timeout_ticks)
{
    uint64_t start;
    uint32_t iters = 0u;
    uint32_t hw_head;
    uint32_t hw_cpl_tail;

    if (!dev || !dev->hal)
        return NMA_ERR_INVAL;

    dev->recovery_required = 1;
    hal_wr32(dev, NMA_REG_ABORT, 1u);
    start = hal_now(dev);
    for (;;) {
        uint32_t st = hal_rd32(dev, NMA_REG_STATUS);
        uint32_t ds = hal_rd32(dev, NMA_REG_DMA_STATUS);
        if ((st & NMA_STATUS_BUSY) == 0u && (ds & NMA_DMA_STATUS_BUSY) == 0u)
            break;
        /* Explicit recovery abandons queued owners. Free committed CPLQ
         * entries when full so abort retirement cannot deadlock on them. */
        if (hal_rd32(dev, NMA_REG_QUEUE_STATUS) & NMA_QUEUE_STATUS_CPL_FULL) {
            uint32_t tail = hal_rd32(dev, NMA_REG_CPL_TAIL);
            nma_status_t rc = nma_reg_write(dev, NMA_REG_CPL_HEAD, tail);
            if (rc != NMA_OK) return rc;
            dev->sw_cplq_head = tail;
        }
        if (is_timed_out(dev, start, iters, timeout_ticks))
            return NMA_ERR_TIMEOUT;
        hal_delay(dev, 4u);
        iters++;
    }

    hal_wr32(dev, NMA_REG_STATUS, NMA_STATUS_DONE | NMA_STATUS_ERROR);
    hal_wr32(dev, NMA_REG_DMA_STATUS, NMA_DMA_STATUS_DONE | NMA_DMA_STATUS_ERROR);
    hal_wr32(dev, NMA_REG_IRQ_STATUS, 1u);

    hw_head = hal_rd32(dev, NMA_REG_CMD_HEAD);
    hw_cpl_tail = hal_rd32(dev, NMA_REG_CPL_TAIL);
    dev->sw_cmdq_tail = hw_head;
    dev->sw_cplq_head = hw_cpl_tail;
    hal_wr32(dev, NMA_REG_CMD_TAIL, hw_head);
    hal_wr32(dev, NMA_REG_CPL_HEAD, hw_cpl_tail);
    memset(dev->pending_ids, 0, sizeof(dev->pending_ids));
    dev->generation++;
    dev->recovery_required = 0;
    return NMA_OK;
}

nma_status_t nma_perf_clear(nma_dev_t *dev)
{
    if (!dev || !dev->initialized)
        return NMA_ERR_STATE;
    hal_wr32(dev, NMA_REG_PERF_CTRL, NMA_PERF_CLEAR);
    return NMA_OK;
}

nma_status_t nma_perf_read(nma_dev_t *dev, nma_perf_counters_t *perf)
{
    if (!dev || !dev->initialized || !perf)
        return NMA_ERR_INVAL;
    perf->matrix_cycles       = hal_rd32(dev, NMA_REG_PERF_MATRIX_CYCLES);
    perf->matrix_mac_cycles   = hal_rd32(dev, NMA_REG_PERF_MATRIX_MAC_CYCLES);
    perf->matrix_banked_stall = hal_rd32(dev, NMA_REG_PERF_MATRIX_BANKED_STALL);
    perf->dma_read_bytes      = hal_rd32(dev, NMA_REG_PERF_DMA_READ_BYTES);
    perf->dma_write_bytes     = hal_rd32(dev, NMA_REG_PERF_DMA_WRITE_BYTES);
    perf->dma_ar_count        = hal_rd32(dev, NMA_REG_PERF_DMA_AR_COUNT);
    perf->dma_aw_count        = hal_rd32(dev, NMA_REG_PERF_DMA_AW_COUNT);
    perf->dma_rd_state        = hal_rd32(dev, NMA_REG_PERF_DMA_RD_STATE);
    perf->dma_r_stall         = hal_rd32(dev, NMA_REG_PERF_DMA_R_STALL);
    perf->last_cmd_cycles     = hal_rd32(dev, NMA_REG_CYCLES);
    perf->last_cmd_elements   = hal_rd32(dev, NMA_REG_ELEMENTS);
    return NMA_OK;
}

nma_status_t nma_irq_ack(nma_dev_t *dev)
{
    if (!dev || !dev->hal)
        return NMA_ERR_INVAL;
    hal_wr32(dev, NMA_REG_IRQ_STATUS, 1u);
    return NMA_OK;
}

void nma_desc_zero(nma_desc_t *desc)
{
    if (desc)
        memset(desc, 0, sizeof(*desc));
}

void nma_desc_set_task_id(nma_desc_t *desc, uint16_t task_id)
{
    if (!desc)
        return;
    desc->word[0] = ((uint32_t)task_id << 16) | (desc->word[0] & 0xffffu);
}

void nma_desc_set_events(nma_desc_t *desc, uint16_t wait_mask,
                         uint16_t signal_mask, uint16_t clear_mask)
{
    if (!desc)
        return;
    desc->word[14] = ((uint32_t)signal_mask << 16) | wait_mask;
    desc->word[15] = ((uint32_t)clear_mask << 16) | (desc->word[15] & 0xffffu);
}

void nma_desc_init_compute(
    nma_desc_t *desc, uint8_t op, uint16_t task_id,
    uint32_t src0, uint32_t src1, uint32_t bias_base, uint32_t dst,
    uint16_t m, uint16_t n, uint16_t k_or_length, uint8_t flags,
    uint8_t shift, uint8_t activation, uint32_t aux0,
    uint32_t src0_stride, uint32_t src1_stride, uint32_t dst_stride,
    uint16_t batch_count, uint16_t head_count,
    uint16_t wait_mask, uint16_t signal_mask, uint16_t clear_mask)
{
    nma_desc_zero(desc);
    desc->word[0]  = ((uint32_t)task_id << 16) | op;
    desc->word[1]  = src0;
    desc->word[2]  = src1;
    desc->word[3]  = bias_base;
    desc->word[4]  = dst;
    desc->word[5]  = ((uint32_t)n << 16) | m;
    desc->word[6]  = k_or_length;
    desc->word[7]  = flags;
    desc->word[8]  = aux0;
    desc->word[9]  = ((uint32_t)(activation & 3u) << 5) | (shift & 31u);
    desc->word[10] = src0_stride;
    desc->word[11] = src1_stride;
    desc->word[12] = dst_stride;
    desc->word[13] = ((uint32_t)head_count << 16) | batch_count;
    desc->word[14] = ((uint32_t)signal_mask << 16) | wait_mask;
    desc->word[15] = ((uint32_t)clear_mask << 16) | NMA_DESC_V7;
}

void nma_desc_init_fp_dot(
    nma_desc_t *desc, uint8_t op, uint16_t task_id,
    uint32_t src0, uint32_t src1, uint32_t dst, uint16_t length,
    uint16_t wait_mask, uint16_t signal_mask, uint16_t clear_mask)
{
    nma_desc_init_compute(desc, op, task_id, src0, src1, 0u, dst,
                          1u, 1u, length, 0u, 0u, NMA_ACT_NONE, 0u,
                          0u, 0u, 0u, 0u, 0u, wait_mask, signal_mask, clear_mask);
}

void nma_desc_init_qdma_1d(
    nma_desc_t *desc, uint16_t task_id,
    uint64_t ext_addr, uint32_t spad_addr, uint16_t words, int is_store,
    int expand_i4, uint16_t wait_mask, uint16_t signal_mask, uint16_t clear_mask)
{
    uint8_t flags = (uint8_t)((is_store ? NMA_DESC_F_DMA_STORE : 0u) |
                              (expand_i4 ? NMA_DESC_F_DMA_EXPAND_I4 : 0u));
    nma_desc_init_compute(
        desc, NMA_OP_DMA_COPY, task_id,
        (uint32_t)(ext_addr & 0xffffffffu), (uint32_t)(ext_addr >> 32),
        0u, spad_addr, 0u, 0u, words, flags, 0u, 0u, 0u,
        0u, 0u, 0u, 0u, 0u, wait_mask, signal_mask, clear_mask);
}

void nma_desc_init_qdma_2d(
    nma_desc_t *desc, uint16_t task_id,
    uint64_t ext_addr, uint32_t spad_addr, uint16_t row_words, uint16_t row_count,
    uint32_t ext_stride, uint32_t spad_stride, int is_store,
    uint16_t wait_mask, uint16_t signal_mask, uint16_t clear_mask)
{
    uint8_t flags = is_store ? NMA_DESC_F_DMA_STORE : 0u;
    nma_desc_init_compute(
        desc, NMA_OP_DMA_COPY, task_id,
        (uint32_t)(ext_addr & 0xffffffffu), (uint32_t)(ext_addr >> 32),
        0u, spad_addr, row_count, 0u, row_words, flags, 0u, 0u, 0u,
        ext_stride, 0u, spad_stride, 0u, 0u, wait_mask, signal_mask, clear_mask);
}

void nma_desc_init_macro_v7(
    nma_desc_t *desc, uint8_t op, uint16_t task_id,
    uint64_t child_desc_base, uint16_t child_count, int child_external,
    uint16_t wait_mask, uint16_t signal_mask, uint16_t clear_mask)
{
    nma_desc_zero(desc);
    desc->word[0]  = ((uint32_t)task_id << 16) | op;
    desc->word[1]  = (uint32_t)(child_desc_base & 0xffffffffu);
    desc->word[2]  = (uint32_t)(child_desc_base >> 32);
    desc->word[6]  = child_count;
    desc->word[7]  = child_external ? NMA_DESC_F_MACRO_EXTERNAL : 0u;
    desc->word[14] = ((uint32_t)signal_mask << 16) | wait_mask;
    desc->word[15] = ((uint32_t)clear_mask << 16) | NMA_DESC_V7;
}
