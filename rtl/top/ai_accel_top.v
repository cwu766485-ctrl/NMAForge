`timescale 1ns / 1ps

// ============================================================================
// ai_accel_top
// ----------------------------------------------------------------------------
// 当前项目的顶层模块。它把一个“可由 CPU 配置的片上 AI 加速 IP”封装起来：
//
//   1. AXI-Lite slave 作为控制面：
//      CPU 通过该接口读写寄存器，也可以通过 scratchpad window 直接访问片上 SRAM。
//
//   2. AXI master 作为数据面：
//      内部 DMA/外部 descriptor fetch 通过该接口主动访问 DDR/外部 memory。
//
//   3. 内部 scratchpad SRAM：
//      存放 input、weight、output、descriptor 和 completion entry。
//
//   4. INT8 compute core：
//      从 scratchpad 读取 packed INT8 数据，执行 VDOT/GEMV/GEMM_TILE。
//
//   5. descriptor/completion 队列：
//      软件可以提交 descriptor，硬件执行后写 completion，形成更接近真实驱动的
//      “提交任务 -> 硬件执行 -> 完成上报”流程。
// ============================================================================
module ai_accel_top #(
    // Four fixed banks are retained for the bank-local INT8 datapath.  Depth
    // defaults to 32768 words/bank (512 KiB, the Round 35 standard product
    // configuration); 8192/16384 select the 128/256 KiB variants.
    parameter integer SPAD_WORDS_PER_BANK = 32768,
    parameter integer M_AXI_ADDR_WIDTH = 64,
    // AXI4 read/write burst length in 128-bit beats.  SPEC v7.4 fixes the
    // product contract at 16; the DMA beat counters are sized from this
    // parameter so 32/64 can be evaluated (Round 35 bandwidth sweep: 32 beats
    // with four outstanding reads reach ~98% of peak at 50-cycle latency).
    parameter integer DMA_MAX_BURST_BEATS = 16,
    // 0 builds without the bank-local CNM engine (opcodes 0x20/0x21 then
    // complete with ERR_OP; CAP2[11] reads 0). Round 40 measured no decode
    // benefit from it, so a PPA build may drop it.
    parameter integer ENABLE_CNM = 1,
    // 0 drops the Matrix GEMM B-tile cache (32,768 flops). Results are
    // unchanged; B tiles are then always fetched from the scratchpad.
    parameter integer ENABLE_MATRIX_B_CACHE = 1
)(
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 ACLK CLK" *)
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME ACLK, ASSOCIATED_BUSIF S_AXI:M_AXI, ASSOCIATED_RESET aresetn" *)
    input  wire        aclk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 ARESETN RST" *)
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME ARESETN, POLARITY ACTIVE_LOW" *)
    input  wire        aresetn,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWADDR" *)
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI, PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 32, HAS_BURST 0, NUM_READ_OUTSTANDING 1, NUM_WRITE_OUTSTANDING 1" *)
    input  wire [31:0] s_axi_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWVALID" *)
    input  wire        s_axi_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWREADY" *)
    output wire        s_axi_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WDATA" *)
    input  wire [31:0] s_axi_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WSTRB" *)
    input  wire [3:0]  s_axi_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WVALID" *)
    input  wire        s_axi_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WREADY" *)
    output wire        s_axi_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BRESP" *)
    output wire [1:0]  s_axi_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BVALID" *)
    output wire        s_axi_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BREADY" *)
    input  wire        s_axi_bready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARADDR" *)
    input  wire [31:0] s_axi_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARVALID" *)
    input  wire        s_axi_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARREADY" *)
    output wire        s_axi_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RDATA" *)
    output wire [31:0] s_axi_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RRESP" *)
    output wire [1:0]  s_axi_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RVALID" *)
    output wire        s_axi_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RREADY" *)
    input  wire        s_axi_rready,

    (* X_INTERFACE_INFO = "xilinx.com:signal:interrupt:1.0 IRQ INTERRUPT" *)
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME IRQ, SENSITIVITY LEVEL_HIGH" *)
    output wire        irq,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI ARVALID" *)
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXI, PROTOCOL AXI4, DATA_WIDTH 128, ADDR_WIDTH 64, ID_WIDTH 4, HAS_BURST 1, MAX_BURST_LENGTH 16, NUM_READ_OUTSTANDING 4, NUM_WRITE_OUTSTANDING 4, SUPPORTS_NARROW_BURST 1" *)
    output wire        m_axi_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI ARID" *)
    output wire [3:0]  m_axi_arid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI ARADDR" *)
    output wire [M_AXI_ADDR_WIDTH-1:0] m_axi_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI ARLEN" *)
    output wire [7:0]  m_axi_arlen,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI ARSIZE" *)
    output wire [2:0]  m_axi_arsize,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI ARBURST" *)
    output wire [1:0]  m_axi_arburst,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI ARCACHE" *)
    output wire [3:0]  m_axi_arcache,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI ARPROT" *)
    output wire [2:0]  m_axi_arprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI ARQOS" *)
    output wire [3:0]  m_axi_arqos,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI ARLOCK" *)
    output wire        m_axi_arlock,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI ARREADY" *)
    input  wire        m_axi_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI RID" *)
    input  wire [3:0]  m_axi_rid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI RDATA" *)
    input  wire [127:0] m_axi_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI RRESP" *)
    input  wire [1:0]  m_axi_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI RVALID" *)
    input  wire        m_axi_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI RLAST" *)
    input  wire        m_axi_rlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI RREADY" *)
    output wire        m_axi_rready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI AWVALID" *)
    output wire        m_axi_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI AWID" *)
    output wire [3:0]  m_axi_awid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI AWADDR" *)
    output wire [M_AXI_ADDR_WIDTH-1:0] m_axi_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI AWLEN" *)
    output wire [7:0]  m_axi_awlen,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI AWSIZE" *)
    output wire [2:0]  m_axi_awsize,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI AWBURST" *)
    output wire [1:0]  m_axi_awburst,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI AWCACHE" *)
    output wire [3:0]  m_axi_awcache,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI AWPROT" *)
    output wire [2:0]  m_axi_awprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI AWQOS" *)
    output wire [3:0]  m_axi_awqos,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI AWLOCK" *)
    output wire        m_axi_awlock,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI AWREADY" *)
    input  wire        m_axi_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI WVALID" *)
    output wire        m_axi_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI WDATA" *)
    output wire [127:0] m_axi_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI WSTRB" *)
    output wire [15:0] m_axi_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI WLAST" *)
    output wire        m_axi_wlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI WREADY" *)
    input  wire        m_axi_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI BID" *)
    input  wire [3:0]  m_axi_bid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI BRESP" *)
    input  wire [1:0]  m_axi_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI BVALID" *)
    input  wire        m_axi_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI BREADY" *)
    output wire        m_axi_bready
);

    // AXI-Lite 地址空间划分：
    //   0x0000_0000 ~ 0x0000_00ff  -> 寄存器窗口，由 ai_accel_regs 响应
    //   0x0001_0000 ~ SPAD_LIMIT-1 -> 参数化 scratchpad host window
    generate if ((SPAD_WORDS_PER_BANK < 2) || (SPAD_WORDS_PER_BANK > 32768) || ((SPAD_WORDS_PER_BANK & (SPAD_WORDS_PER_BANK-1)) != 0)) begin : invalid_spad_geometry
        initial $fatal(1, "Unsupported top SPAD geometry: power-of-two depth in [2, 32768] required");
    end endgenerate

    localparam [31:0] SPAD_BASE = 32'h0001_0000;
    localparam integer SPAD_BANKS = 4;
    localparam integer SPAD_ROW_BITS = $clog2(SPAD_WORDS_PER_BANK);
    localparam [31:0] SPAD_BYTES = SPAD_BANKS * SPAD_WORDS_PER_BANK * 4;
    localparam [31:0] SPAD_LIMIT = SPAD_BASE + SPAD_BYTES;

    // axi_lite_reg_if 输出的统一内部访问请求。顶层后续根据地址把它分发给
    // “寄存器块”或者“scratchpad host 端口”。
    wire        reg_req_valid_raw;
    wire        reg_req_write_raw;
    wire [31:0] reg_req_addr_raw;
    // AXI interconnects preserve the system address on the slave interface.
    // NMAForge occupies a 1 MiB aperture, so internal register/scratchpad
    // decoding must use the aperture-relative low 20 bits.  Zero-based RTL
    // simulations remain equivalent while mapped FPGA accesses (for example
    // 0xA000_0044) no longer turn a valid read into SLVERR.
    wire [31:0] reg_req_addr_local = {12'd0, reg_req_addr_raw[19:0]};
    wire [31:0] reg_req_wdata_raw;
    wire [3:0]  reg_req_wstrb_raw;
    reg  [31:0] reg_rsp_rdata_mux;
    reg         reg_rsp_error_mux;

    wire        regs_req_valid;
    wire        spad_req_valid;
    wire [31:0] regs_rsp_rdata;
    wire        regs_rsp_error;
    wire [31:0] spad_host_rdata;
    wire        spad_host_error;
    wire        spad_host_parity_error;

    wire        core_start;
    wire        core_abort;
    wire [7:0]  op_mode;
    wire [31:0] src0_base;
    wire [31:0] src1_base;
    wire [31:0] dst_base;
    wire [15:0] length;
    wire [15:0] m_size;
    wire [15:0] n_size;
    wire [15:0] k_words;
    wire [4:0]  scale_shift;
    wire [1:0]  activation;
    wire [31:0] bias_base;
    wire        bias_enable;
    wire [31:0] watchdog_limit;
    wire [31:0] region0_base, region0_limit, region1_base, region1_limit;
    wire [31:0] region2_base, region2_limit, region3_base, region3_limit;
    wire [3:0]  region0_perm, region1_perm, region2_perm, region3_perm;
    wire        direct_start;
    wire        submit;
    wire [63:0] cmdq_base;
    // Compatibility observability aliases used by the existing SVA/testbench.
    wire        cmdq_external;
    wire        cmdq_event_on_complete;
    wire [31:0] cmdq_size;
    wire [31:0] cmdq_tail;
    wire [31:0] cplq_base_cfg;
    wire [31:0] cplq_size;
    wire [31:0] cplq_head;
    wire        cmdq_head_load;
    wire [31:0] cmdq_head_seed;
    wire        cplq_tail_load;
    wire [31:0] cplq_tail_seed;
    wire        dma_start;
    wire        dma_store;
    wire [63:0] dma_ext_addr;
    wire [31:0] dma_spad_addr;
    wire [15:0] dma_length_words;
    wire [15:0] dma_row_words;
    wire [15:0] dma_row_count;
    wire [31:0] dma_ext_stride;
    wire [31:0] dma_spad_stride;
    wire        dma_gather_enable;
    wire [31:0] dma_gather_index_base;
    wire [2:0]  dma_read_outstanding;
    wire        tile_start;
    wire [15:0] tile_count;
    wire [63:0] tile_ext_input_base, tile_ext_output_base;
    wire [31:0] tile_ext_input_stride, tile_ext_output_stride;
    wire [31:0] tile_buffer0_base, tile_buffer1_base, tile_output_offset;
    wire [15:0] tile_input_words, tile_output_words;
    wire        tile_dma_start, tile_dma_store, tile_active;
    wire [63:0] tile_dma_ext_addr;
    wire [31:0] tile_dma_spad_addr;
    wire [15:0] tile_dma_length_words;
    wire [31:0] tile_perf_total, tile_perf_dma, tile_perf_compute;
    wire [31:0] tile_perf_overlap, tile_perf_stall;
    wire [15:0] tile_completed;
    wire perf_clear;
    wire [31:0] perf_matrix_cycles, perf_matrix_mac_cycles, perf_matrix_banked_stall;
    wire [31:0] perf_dma_read_bytes, perf_dma_write_bytes, perf_dma_ar_count, perf_dma_aw_count;
    wire [31:0] perf_dma_r_stall;
    wire [2:0] perf_dma_rd_outstanding, perf_dma_rd_highwater;
    wire        dma_start_mux, dma_store_mux;
    wire [63:0] dma_ext_addr_mux;
    wire [31:0] dma_spad_addr_mux;
    wire [15:0] dma_length_words_mux;
    wire [15:0] dma_row_words_mux, dma_row_count_mux;
    wire [31:0] dma_ext_stride_mux, dma_spad_stride_mux;
    wire dma_gather_enable_mux;
    wire [31:0] dma_gather_index_base_mux;
    wire [2:0] dma_read_outstanding_mux;

    wire        scalar_spad_valid;
    wire        scalar_spad_write;
    wire [31:0] scalar_spad_addr;
    wire [31:0] scalar_spad_wdata;
    wire        fp_spad_valid;
    wire        fp_spad_write;
    wire [31:0] fp_spad_addr;
    wire [31:0] fp_spad_wdata;
    wire        banked_spad_valid;
    wire        banked_spad_write;
    wire [31:0] banked_spad_addr;
    wire [31:0] banked_spad_wdata;
    wire        core_spad_valid;
    wire        core_spad_write;
    wire [31:0] core_spad_addr;
    wire [31:0] core_spad_wdata;
    wire [31:0] core_spad_rdata;
    wire        core_spad_parity_error;
    wire        desc_spad_valid;
    wire [31:0] desc_spad_addr;
    wire        spad_desc_busy;
    wire        spad_desc_done;
    wire        spad_desc_error;
    wire [7:0]  spad_desc_op;
    wire [15:0] spad_desc_task_id;
    wire [31:0] spad_desc_src0_base;
    wire [31:0] spad_desc_src1_base;
    wire [31:0] spad_desc_dst_base;
    wire [15:0] spad_desc_length;
    wire [15:0] spad_desc_m_size;
    wire [15:0] spad_desc_n_size;
    wire [15:0] spad_desc_k_words;
    wire [4:0]  spad_desc_scale_shift;
    wire [1:0]  spad_desc_activation;
    wire [31:0] spad_desc_bias_base;
    wire        spad_desc_bias_enable;
    wire [7:0]  spad_desc_flags;
    wire [31:0] spad_desc_aux0, spad_desc_src0_stride, spad_desc_src1_stride, spad_desc_dst_stride;
    wire [15:0] spad_desc_batch_count, spad_desc_head_count;
    wire [15:0] spad_desc_wait_mask, spad_desc_signal_mask, spad_desc_clear_mask;
    wire [7:0]  spad_desc_version;
    wire        axi_desc_busy;
    wire        axi_desc_done;
    wire        axi_desc_error;
    wire [7:0]  axi_desc_op;
    wire [15:0] axi_desc_task_id;
    wire [31:0] axi_desc_src0_base;
    wire [31:0] axi_desc_src1_base;
    wire [31:0] axi_desc_dst_base;
    wire [15:0] axi_desc_length;
    wire [15:0] axi_desc_m_size;
    wire [15:0] axi_desc_n_size;
    wire [15:0] axi_desc_k_words;
    wire [4:0]  axi_desc_scale_shift;
    wire [1:0]  axi_desc_activation;
    wire [31:0] axi_desc_bias_base;
    wire        axi_desc_bias_enable;
    wire [7:0]  axi_desc_flags;
    wire [31:0] axi_desc_aux0, axi_desc_src0_stride, axi_desc_src1_stride, axi_desc_dst_stride;
    wire [15:0] axi_desc_batch_count, axi_desc_head_count;
    wire [15:0] axi_desc_wait_mask, axi_desc_signal_mask, axi_desc_clear_mask;
    wire [7:0]  axi_desc_version;
    wire        desc_done;
    wire        desc_error;
    wire [7:0]  desc_op;
    wire [15:0] desc_task_id;
    wire [31:0] desc_src0_base;
    wire [31:0] desc_src1_base;
    wire [31:0] desc_dst_base;
    wire [15:0] desc_length;
    wire [15:0] desc_m_size;
    wire [15:0] desc_n_size;
    wire [15:0] desc_k_words;
    wire [4:0]  desc_scale_shift;
    wire [1:0]  desc_activation;
    wire [31:0] desc_bias_base;
    wire        desc_bias_enable;
    wire [7:0]  desc_flags;
    wire [31:0] desc_aux0, desc_src0_stride, desc_src1_stride, desc_dst_stride;
    wire [15:0] desc_batch_count, desc_head_count;
    wire [15:0] desc_wait_mask, desc_signal_mask, desc_clear_mask;
    wire [7:0]  desc_version;
    wire        spad_compute_valid_mux;
    wire        spad_compute_write_mux;
    wire [31:0] spad_compute_addr_mux;
    wire [31:0] spad_compute_wdata_mux;
    wire        cpl_spad_valid;
    wire        cpl_spad_write;
    wire [31:0] cpl_spad_addr;
    wire [31:0] cpl_spad_wdata;
    wire        cpl_busy;
    wire        cpl_done;
    wire        cpl_start;
    wire [31:0] cpl_base;
    wire [31:0] cpl_index;
    wire [15:0] cpl_task_id;
    wire [3:0]  cpl_status;
    wire [3:0]  cpl_error_code;
    wire [31:0] cpl_result;
    wire [31:0] cpl_element_count;
    wire        cpl_prot_allow;
    wire        cpl_protection_error;
    wire [31:0] processor_cmdq_head;
    wire [31:0] processor_cplq_tail;
    wire        processor_busy;
    wire        processor_event_valid;
    wire        processor_event_error;
    wire [3:0]  processor_event_error_code;
    wire [31:0] processor_event_result;
    wire [31:0] processor_event_cycles;
    wire [31:0] processor_event_elements;
    wire        fetch_start;
    wire [63:0] fetch_base;
    wire        fetch_external;
    wire        launch_valid;
    wire [7:0]  launch_op;
    wire [31:0] launch_src0, launch_src1, launch_dst;
    wire [15:0] launch_length, launch_m, launch_n, launch_k;
    wire [4:0]  launch_shift;
    wire [1:0]  launch_activation;
    wire [31:0] launch_bias_base;
    wire        launch_bias_enable;
    wire [7:0]  launch_flags;
    wire [31:0] launch_aux0, launch_src0_stride, launch_src1_stride, launch_dst_stride;
    wire [15:0] launch_batch_count, launch_head_count;
    wire [31:0] launch_instance_count = launch_batch_count * launch_head_count;
    wire [15:0] dependency_events;
    reg parallel_queue_mode_r, legacy_queue_active_r;
    wire parallel_scheduler_ready;
    wire parallel_submit = submit && cmdq_size != 0;
    wire pd_busy, pd_event_valid, pd_event_error, pd_legacy_handoff;
    wire cp_submit = pd_legacy_handoff ||
                     (legacy_queue_active_r ? submit :
                      ((cmdq_size == 0) ? submit : 1'b0));
    wire cp_direct_start = direct_start && !parallel_queue_mode_r &&
                           !legacy_queue_active_r;
    wire cp_tile_start = tile_start && !parallel_queue_mode_r &&
                         !legacy_queue_active_r;
    wire [31:0] cp_cmdq_head, cp_cplq_tail;
    wire cp_busy, cp_event_valid, cp_event_error;
    wire [3:0] cp_event_error_code;
    wire [31:0] cp_event_result, cp_event_cycles, cp_event_elements;
    wire cp_fetch_start, cp_fetch_external, cp_launch_valid, cp_completion_start;
    wire [63:0] cp_fetch_base;
    wire [7:0] cp_launch_op;
    wire [31:0] cp_launch_src0, cp_launch_src1, cp_launch_dst;
    wire [15:0] cp_launch_length, cp_launch_m, cp_launch_n, cp_launch_k;
    wire [4:0] cp_launch_shift;
    wire [1:0] cp_launch_activation;
    wire [31:0] cp_launch_bias_base;
    wire cp_launch_bias_enable;
    wire [7:0] cp_launch_flags;
    wire [31:0] cp_launch_aux0, cp_launch_src0_stride;
    wire [31:0] cp_launch_src1_stride, cp_launch_dst_stride;
    wire [15:0] cp_launch_batch_count, cp_launch_head_count;
    wire [31:0] cp_completion_base, cp_completion_index;
    wire [15:0] cp_completion_task_id;
    wire [3:0] cp_completion_status, cp_completion_error;
    wire [31:0] cp_completion_result, cp_completion_elements;
    wire [15:0] cp_dependency_events;
    wire [3:0] pd_event_error_code;
    wire [31:0] pd_event_result, pd_event_cycles, pd_event_elements;
    wire [15:0] pd_dependency_events;
    wire [31:0] pd_cmdq_head, pd_cplq_tail;
    wire pd_fetch_start, pd_fetch_external, pd_launch_valid, pd_completion_start;
    wire [63:0] pd_fetch_base;
    wire [7:0] pd_launch_op;
    wire [31:0] pd_launch_src0, pd_launch_src1, pd_launch_dst;
    wire [15:0] pd_launch_length, pd_launch_m, pd_launch_n, pd_launch_k;
    wire [4:0] pd_launch_shift;
    wire [1:0] pd_launch_activation;
    wire [31:0] pd_launch_bias_base;
    wire pd_launch_bias_enable;
    wire [7:0] pd_launch_flags;
    wire [31:0] pd_launch_aux0, pd_launch_src0_stride;
    wire [31:0] pd_launch_src1_stride, pd_launch_dst_stride;
    wire [15:0] pd_launch_batch_count, pd_launch_head_count;
    wire [31:0] pd_completion_base, pd_completion_index;
    wire [15:0] pd_completion_task_id;
    wire [3:0] pd_completion_status, pd_completion_error;
    wire [31:0] pd_completion_result, pd_completion_elements;
    wire        arb_desc_ready, arb_cpl_ready, arb_core_ready, arb_banked_ready, arb_dma_ready;
    wire        arb_rsp_valid, arb_rsp_error, arb_rsp_is_line;
    wire [2:0]  arb_rsp_client;
    wire [2:0]  arb_request_client;
    wire [31:0] arb_rsp_rdata;
    wire        desc_rsp_valid, core_rsp_valid, banked_rsp_valid, dma_rsp_valid;
    wire        desc_rsp_error, core_rsp_error, dma_rsp_error;
    wire        arb_banked_valid;
    wire [31:0] arb_banked_addr;
    wire [3:0]  arb_cnm_ready;
    wire [3:0]  cnm_rsp_valid;
    wire [3:0]  arb_cnm_valid;
    wire [31:0] arb_cnm_addr0, arb_cnm_addr1, arb_cnm_addr2, arb_cnm_addr3;
    wire [3:0]  cnm_read_valid;
    wire [31:0] cnm_read_addr0, cnm_read_addr1, cnm_read_addr2, cnm_read_addr3;
    wire [31:0] cnm_data0, cnm_data1, cnm_data2, cnm_data3;
    wire [3:0]  cnm_parity;
    wire        cnm_protection_error;
    wire        dma_spad_valid;
    wire        dma_spad_write;
    wire [31:0] dma_spad_addr_o;
    wire [31:0] dma_spad_wdata;
    wire        dma_spad_line_valid, dma_spad_line_write;
    wire [31:0] dma_spad_line_addr;
    wire [127:0] dma_spad_line_wdata;
    wire [15:0] dma_spad_line_wstrb;
    wire        arb_dma_line_ready, dma_line_rsp_valid;
    wire        matrix_line_valid, matrix_line_write;
    wire [31:0] matrix_line_addr;
    wire [127:0] matrix_line_wdata;
    wire [15:0] matrix_line_wstrb;
    wire        arb_core_line_ready;
    wire        spad_line_valid, spad_line_write;
    wire [31:0] spad_line_addr;
    wire [127:0] spad_line_wdata, spad_line_rdata;
    wire [15:0] spad_line_wstrb;
    wire [3:0] spad_line_parity_error;
    wire        spad_line_raw_error, spad_line_error;
    wire        host_prot_allow;
    wire        compute_prot_allow;
    wire        compute_prot_error;
    wire        line_prot_allow;
    wire        line_prot_error;
    wire        banked_prot_allow;
    wire        banked_protection_error;
    wire        core_spad_error;
    wire        compute_req_execute;

    wire        scalar_busy;
    wire        fp_busy;
    wire        banked_busy;
    wire        matrix_spad_valid, matrix_spad_write;
    wire [31:0] matrix_spad_addr, matrix_spad_wdata;
    wire        matrix_banked_read_valid;
    wire [31:0] matrix_banked_read_addr;
    wire        matrix_busy;
    wire        matrix_perf_mac_active, matrix_perf_banked_wait;
    wire        sfu_spad_valid, sfu_spad_write;
    wire [31:0] sfu_spad_addr, sfu_spad_wdata;
    wire        sfu_busy;
    wire        core_busy;
    wire        core_done;
    wire        core_error;
    wire [3:0]  core_error_code;
    wire [31:0] core_result;
    wire [31:0] core_cycle_count;
    wire [31:0] core_element_count;
    assign parallel_scheduler_ready = !processor_busy && !core_busy &&
                                      !cpl_busy && !legacy_queue_active_r;
    wire [6:0]  engine_busy, engine_done, engine_error;
    wire [27:0] engine_error_code;
    wire [223:0] engine_result, engine_cycle_count, engine_element_count;
    // Queued DMA (CMDQ opcode 0x60) is dispatcher engine 7.
    wire        qdma_launch, qdma_own, qdma_start, qdma_store;
    wire [63:0] qdma_ext_addr;
    wire [31:0] qdma_spad_addr, qdma_ext_stride, qdma_spad_stride;
    wire [15:0] qdma_length_words, qdma_row_words, qdma_row_count;
    wire        qdma_expand_i4, dma_expand_i4_mux;
    wire        qdma_busy, qdma_done, qdma_error;
    wire [3:0]  qdma_error_code;
    wire [31:0] qdma_result, qdma_cycles, qdma_elements;
    wire [6:0] compute_engine_req_valid, compute_engine_req_write;
    wire [223:0] compute_engine_req_addr, compute_engine_req_wdata;
    wire [6:0] compute_engine_ready, compute_engine_rsp_valid;
    wire [6:0] compute_engine_rsp_error, compute_engine_protection_error;
    wire [223:0] compute_engine_rsp_rdata;
    wire        banked_read_valid;
    wire [31:0] banked_read_addr;
    wire        banked_read_valid_legacy;
    wire [31:0] banked_read_addr_legacy;
    wire [31:0] banked_data0, banked_data1, banked_data2, banked_data3;
    wire [3:0] banked_parity;
    wire        banked_op;
    wire        tensor_matrix_op;
    wire        tensor_sfu_op;
    wire        conv_linebuffer_op;
    wire        kv_cache_op;
    wire        launch_opcode_valid;
    wire        launch_int8_op;
    wire        launch_macro_op;
    wire        launch_bf16_dot_op;
    wire        launch_fp16_dot_op;
    wire        conv_spad_valid, conv_spad_write;
    wire [31:0] conv_spad_addr, conv_spad_wdata;
    wire        conv_busy;
    wire        kv_spad_valid, kv_spad_write;
    wire [31:0] kv_spad_addr, kv_spad_wdata;
    wire        kv_busy;
    wire dma_busy, dma_done, dma_error;
    wire [3:0] dma_error_code;
    wire [3:0]  dma_m_axi_arid, dma_m_axi_awid;
    wire        dma_m_axi_arvalid, dma_m_axi_arready, dma_m_axi_rready;
    wire        dma_m_axi_awvalid, dma_m_axi_wvalid, dma_m_axi_bready;
    wire [M_AXI_ADDR_WIDTH-1:0] dma_m_axi_araddr, dma_m_axi_awaddr;
    wire [7:0] dma_m_axi_arlen, dma_m_axi_awlen;
    wire [2:0] dma_m_axi_arsize, dma_m_axi_awsize;
    wire [1:0] dma_m_axi_arburst, dma_m_axi_awburst;
    wire [127:0] dma_m_axi_wdata;
    wire [15:0] dma_m_axi_wstrb;
    wire dma_m_axi_wlast;
    wire [4:0] dma_r_beat_bytes, dma_w_beat_bytes;
    wire        axi_desc_m_axi_arvalid;
    wire [3:0]  axi_desc_m_axi_arid;
    wire [M_AXI_ADDR_WIDTH-1:0] axi_desc_m_axi_araddr;
    wire [7:0]  axi_desc_m_axi_arlen;
    wire [2:0]  axi_desc_m_axi_arsize;
    wire [1:0]  axi_desc_m_axi_arburst;
    wire        axi_desc_m_axi_arready;
    wire        axi_desc_m_axi_rready;

    // DMA-only handshake events are kept separate from the descriptor AXI
    // fetch mux, making bandwidth measurements attributable to payload DMA.
    wire perf_dma_ar_fire = dma_m_axi_arvalid && !axi_desc_busy &&
                            m_axi_arready;
    wire perf_dma_r_fire = m_axi_rvalid && dma_m_axi_rready;
    wire perf_dma_rlast_fire = perf_dma_r_fire && m_axi_rlast;
    wire perf_dma_aw_fire = m_axi_awvalid && m_axi_awready;
    wire perf_dma_w_fire = m_axi_wvalid && m_axi_wready;
    wire perf_dma_r_wait = m_axi_rvalid && (m_axi_rid != 4'd0) &&
                           !dma_m_axi_rready && dma_busy;

    // 地址译码：同一个 AXI-Lite slave 入口，内部拆成寄存器访问和 SRAM 访问。
    assign regs_req_valid = reg_req_valid_raw &&
                            ((reg_req_addr_local < SPAD_BASE) ||
                             (reg_req_addr_local >= SPAD_LIMIT));
    assign spad_req_valid = reg_req_valid_raw &&
                            (reg_req_addr_local >= SPAD_BASE) &&
                            (reg_req_addr_local < SPAD_LIMIT);

    // scratchpad 的内部 compute 端口只有一套，因此 DMA、descriptor fetch、
    // completion writer、compute core 不能同时直接驱动它。控制面保留严格优先级，
    // 数据面采用轮转仲裁：
    //   descriptor fetch > completion writer > round-robin(core/banked/DMA)
    //
    // 这个优先级保证：
    //   - doorbell 后先取任务描述；
    //   - 任务完成后优先写 completion；
    //   - 连续计算流量下 DMA 仍能获得有界的数据面服务机会。
`ifndef NMAFORGE_ENABLE_MEMORY_FABRIC
    ai_spad_arbiter spad_arbiter_u(
        .clk(aclk), .resetn(aresetn),
        .desc_valid(desc_spad_valid), .desc_write(1'b0), .desc_addr(desc_spad_addr), .desc_wdata(32'd0), .desc_ready(arb_desc_ready),
        .cpl_valid(cpl_spad_valid), .cpl_write(cpl_spad_write), .cpl_addr(cpl_spad_addr), .cpl_wdata(cpl_spad_wdata), .cpl_ready(arb_cpl_ready),
        .core_valid(core_spad_valid), .core_write(core_spad_write), .core_addr(core_spad_addr), .core_wdata(core_spad_wdata), .core_ready(arb_core_ready),
        .core_line_valid(matrix_line_valid), .core_line_write(matrix_line_write),
        .core_line_addr(matrix_line_addr), .core_line_wdata(matrix_line_wdata),
        .core_line_wstrb(matrix_line_wstrb), .core_line_ready(arb_core_line_ready),
        .banked_valid(banked_read_valid), .banked_addr(banked_read_addr), .banked_ready(arb_banked_ready),
        .cnm_valid(cnm_read_valid), .cnm_addr0(cnm_read_addr0), .cnm_addr1(cnm_read_addr1),
        .cnm_addr2(cnm_read_addr2), .cnm_addr3(cnm_read_addr3), .cnm_ready(arb_cnm_ready),
        .dma_valid(dma_spad_valid), .dma_write(dma_spad_write), .dma_addr(dma_spad_addr_o), .dma_wdata(dma_spad_wdata), .dma_ready(arb_dma_ready),
        .dma_line_valid(dma_spad_line_valid), .dma_line_write(dma_spad_line_write),
        .dma_line_addr(dma_spad_line_addr), .dma_line_wdata(dma_spad_line_wdata),
        .dma_line_wstrb(dma_spad_line_wstrb), .dma_line_ready(arb_dma_line_ready),
        .spad_valid(spad_compute_valid_mux), .spad_write(spad_compute_write_mux), .spad_addr(spad_compute_addr_mux), .spad_wdata(spad_compute_wdata_mux),
        .spad_line_valid(spad_line_valid), .spad_line_write(spad_line_write),
        .spad_line_addr(spad_line_addr), .spad_line_wdata(spad_line_wdata),
        .spad_line_wstrb(spad_line_wstrb),
        .spad_banked_valid(arb_banked_valid), .spad_banked_addr(arb_banked_addr),
        .spad_cnm_valid(arb_cnm_valid), .spad_cnm_addr0(arb_cnm_addr0),
        .spad_cnm_addr1(arb_cnm_addr1), .spad_cnm_addr2(arb_cnm_addr2), .spad_cnm_addr3(arb_cnm_addr3),
        .spad_rdata(core_spad_rdata), .spad_error(core_spad_error),
        .spad_parity_error(core_spad_parity_error),
        .spad_line_error(spad_line_error),
        .spad_line_parity_error(spad_line_parity_error),
        .rsp_valid(arb_rsp_valid), .rsp_client(arb_rsp_client),
        .rsp_is_line(arb_rsp_is_line), .request_client(arb_request_client),
        .rsp_rdata(arb_rsp_rdata), .rsp_error(arb_rsp_error),
        .cnm_rsp_valid(cnm_rsp_valid)
    );
    // Response tags are emitted by the sole scheduler owner, ai_spad_arbiter.
    // This stateless demux preserves the registered-response routing.
    ai_spad_response_demux response_demux_u(
        .arb_rsp_valid(arb_rsp_valid), .arb_rsp_error(arb_rsp_error),
        .arb_rsp_is_line(arb_rsp_is_line), .arb_rsp_client(arb_rsp_client),
        .desc_rsp_valid(desc_rsp_valid), .core_rsp_valid(core_rsp_valid),
        .banked_rsp_valid(banked_rsp_valid), .dma_rsp_valid(dma_rsp_valid),
        .dma_line_rsp_valid(dma_line_rsp_valid), .desc_rsp_error(desc_rsp_error),
        .core_rsp_error(core_rsp_error), .dma_rsp_error(dma_rsp_error)
    );
    // Keep all launch-path opcode classifications in one stateless decoder.
    // The individual outputs retain the original direct combinational cones.
    ai_accel_opcode_decode launch_opcode_decode_u(
        .op(launch_op), .op_valid(launch_opcode_valid),
        .is_int8(launch_int8_op), .is_banked(banked_op),
        .is_tensor_matrix(tensor_matrix_op), .is_tensor_sfu(tensor_sfu_op),
        .is_cnn_kv(kv_cache_op), .is_macro(launch_macro_op),
        .is_bf16_dot(launch_bf16_dot_op), .is_fp16_dot(launch_fp16_dot_op)
    );
    assign conv_linebuffer_op = launch_int8_op &&
                                ((launch_op == 8'h16) || (launch_op == 8'h17));
    assign core_start = launch_valid && !qdma_launch &&
                        (launch_opcode_valid || launch_macro_op ||
                         launch_bf16_dot_op || launch_fp16_dot_op);
    assign compute_engine_req_valid = {kv_spad_valid, conv_spad_valid,
                                       sfu_spad_valid, matrix_spad_valid,
                                       banked_spad_valid, fp_spad_valid,
                                       scalar_spad_valid};
    assign compute_engine_req_write = {kv_spad_write, conv_spad_write,
                                       sfu_spad_write, matrix_spad_write,
                                       banked_spad_write, fp_spad_write,
                                       scalar_spad_write};
    assign compute_engine_req_addr = {kv_spad_addr, conv_spad_addr,
                                      sfu_spad_addr, matrix_spad_addr,
                                      banked_spad_addr, fp_spad_addr,
                                      scalar_spad_addr};
    assign compute_engine_req_wdata = {kv_spad_wdata, conv_spad_wdata,
                                       sfu_spad_wdata, matrix_spad_wdata,
                                       banked_spad_wdata, fp_spad_wdata,
                                       scalar_spad_wdata};
    ai_compute_spad_mux compute_spad_mux_u(
        .clk(aclk), .resetn(aresetn), .req_valid(compute_engine_req_valid),
        .req_write(compute_engine_req_write), .req_addr(compute_engine_req_addr),
        .req_wdata(compute_engine_req_wdata), .req_ready(compute_engine_ready),
        .spad_valid(core_spad_valid), .spad_write(core_spad_write),
        .spad_addr(core_spad_addr), .spad_wdata(core_spad_wdata),
        .spad_ready(arb_core_ready),
        .spad_protection_error(compute_prot_error && (arb_request_client == 3'd2)),
        .req_protection_error(compute_engine_protection_error),
        .rsp_valid(core_rsp_valid), .rsp_rdata(arb_rsp_rdata),
        .rsp_error(core_rsp_error), .rsp_parity_error(core_spad_parity_error),
        .engine_rsp_valid(compute_engine_rsp_valid),
        .engine_rsp_rdata(compute_engine_rsp_rdata),
        .engine_rsp_error(compute_engine_rsp_error)
    );
    // 0x20/0x21 now use the independent four-lane CNM port.  The legacy
    // common-row banked port remains exclusively for the matrix engine.
    assign banked_read_valid = matrix_busy ? matrix_banked_read_valid : 1'b0;
    // Legacy common-row banked requests are no longer generated by the top
    // level; keep the compatibility address deterministic rather than leaving
    // an undriven wire that can propagate X values into static analysis.
    assign banked_read_addr_legacy = 32'd0;
    assign banked_read_addr = matrix_busy ? matrix_banked_read_addr : banked_read_addr_legacy;
    assign compute_req_execute = (arb_request_client == 3'd2) ||
                                 (arb_request_client == 3'd3);
    assign compute_prot_error = spad_compute_valid_mux &&
                                (!compute_prot_allow ||
                                 (spad_compute_addr_mux > SPAD_BYTES - 32'd4));
    assign banked_protection_error = arb_banked_valid &&
                                     (!banked_prot_allow ||
                                      (arb_banked_addr > SPAD_BYTES - 32'd16));
    assign core_spad_error = compute_prot_error;
    assign spad_line_error = spad_line_raw_error || line_prot_error;
    assign cpl_protection_error = !cpl_prot_allow ||
                                  ((cpl_base + (cpl_index << 4)) >
                                   SPAD_BYTES - 32'd16);

    // This wrapper contains storage and all protection checks.  The arbiter
    // remains outside and is still the only scheduler-port owner.
    ai_accel_spad_subsystem #(
        .BANKS          (SPAD_BANKS),
        .WORDS_PER_BANK (SPAD_WORDS_PER_BANK),
        .ROW_BITS       (SPAD_ROW_BITS),
        .SPAD_BYTES     (SPAD_BYTES)
    ) spad_subsystem_u (
        .clk(aclk), .resetn(aresetn),
        .region0_base(region0_base), .region0_limit(region0_limit), .region0_perm(region0_perm),
        .region1_base(region1_base), .region1_limit(region1_limit), .region1_perm(region1_perm),
        .region2_base(region2_base), .region2_limit(region2_limit), .region2_perm(region2_perm),
        .region3_base(region3_base), .region3_limit(region3_limit), .region3_perm(region3_perm),
        .host_valid(spad_req_valid), .host_write(reg_req_write_raw),
        .host_addr(reg_req_addr_local - SPAD_BASE), .host_wdata(reg_req_wdata_raw),
        .host_wstrb(reg_req_wstrb_raw),
        .compute_valid(spad_compute_valid_mux), .compute_write(spad_compute_write_mux),
        .compute_addr(spad_compute_addr_mux), .compute_wdata(spad_compute_wdata_mux),
        .compute_req_execute(compute_req_execute),
        .line_valid(spad_line_valid), .line_write(spad_line_write),
        .line_addr(spad_line_addr), .line_wdata(spad_line_wdata), .line_wstrb(spad_line_wstrb),
        .line_req_execute(arb_request_client == 3'd2),
        .banked_valid(arb_banked_valid), .banked_addr(arb_banked_addr),
        .cnm_valid(arb_cnm_valid), .cnm_addr0(arb_cnm_addr0), .cnm_addr1(arb_cnm_addr1),
        .cnm_addr2(arb_cnm_addr2), .cnm_addr3(arb_cnm_addr3),
        .cpl_base(cpl_base), .cpl_index(cpl_index),
        .host_rdata(spad_host_rdata), .host_error(spad_host_error),
        .host_parity_error(spad_host_parity_error), .compute_rdata(core_spad_rdata),
        .compute_parity_error(core_spad_parity_error), .line_rdata(spad_line_rdata),
        .line_parity_error(spad_line_parity_error), .line_raw_error(spad_line_raw_error),
        .banked_data0(banked_data0), .banked_data1(banked_data1),
        .banked_data2(banked_data2), .banked_data3(banked_data3),
        .banked_parity_error(banked_parity), .cnm_data0(cnm_data0), .cnm_data1(cnm_data1),
        .cnm_data2(cnm_data2), .cnm_data3(cnm_data3), .cnm_parity_error(cnm_parity),
        .cnm_protection_error(cnm_protection_error),
        .host_prot_allow(host_prot_allow), .compute_prot_allow(compute_prot_allow),
        .line_prot_allow(line_prot_allow), .banked_prot_allow(banked_prot_allow),
        .cpl_prot_allow(cpl_prot_allow)
    );
    assign line_prot_error = spad_line_valid &&
                             (!line_prot_allow ||
                              (spad_line_addr > SPAD_BYTES - 32'd16));
`else
    // The memory fabric preserves the arbiter as the only scheduler-port
    // owner while moving storage/protection wiring out of this integration top.
    ai_accel_memory_fabric #(
        .WORDS_PER_BANK(SPAD_WORDS_PER_BANK), .ROW_BITS(SPAD_ROW_BITS),
        .SPAD_BYTES(SPAD_BYTES)
    ) memory_fabric_u(
        .clk(aclk), .resetn(aresetn),
        .region0_base(region0_base), .region0_limit(region0_limit), .region0_perm(region0_perm),
        .region1_base(region1_base), .region1_limit(region1_limit), .region1_perm(region1_perm),
        .region2_base(region2_base), .region2_limit(region2_limit), .region2_perm(region2_perm),
        .region3_base(region3_base), .region3_limit(region3_limit), .region3_perm(region3_perm),
        .host_valid(spad_req_valid), .host_write(reg_req_write_raw),
        .host_addr(reg_req_addr_local - SPAD_BASE), .host_wdata(reg_req_wdata_raw), .host_wstrb(reg_req_wstrb_raw),
        .host_rdata(spad_host_rdata), .host_error(spad_host_error), .host_parity_error(spad_host_parity_error), .host_prot_allow(host_prot_allow),
        .desc_valid(desc_spad_valid), .desc_addr(desc_spad_addr), .desc_ready(arb_desc_ready),
        .cpl_valid(cpl_spad_valid), .cpl_write(cpl_spad_write), .cpl_addr(cpl_spad_addr), .cpl_wdata(cpl_spad_wdata), .cpl_ready(arb_cpl_ready),
        .core_valid(core_spad_valid), .core_write(core_spad_write), .core_addr(core_spad_addr), .core_wdata(core_spad_wdata), .core_ready(arb_core_ready),
        .core_line_valid(matrix_line_valid), .core_line_write(matrix_line_write), .core_line_addr(matrix_line_addr), .core_line_wdata(matrix_line_wdata), .core_line_wstrb(matrix_line_wstrb), .core_line_ready(arb_core_line_ready),
        .banked_valid(banked_read_valid), .banked_addr(banked_read_addr), .banked_ready(arb_banked_ready),
        .cnm_valid(cnm_read_valid), .cnm_addr0(cnm_read_addr0), .cnm_addr1(cnm_read_addr1), .cnm_addr2(cnm_read_addr2), .cnm_addr3(cnm_read_addr3), .cnm_ready(arb_cnm_ready),
        .dma_valid(dma_spad_valid), .dma_write(dma_spad_write), .dma_addr(dma_spad_addr_o), .dma_wdata(dma_spad_wdata), .dma_ready(arb_dma_ready),
        .dma_line_valid(dma_spad_line_valid), .dma_line_write(dma_spad_line_write), .dma_line_addr(dma_spad_line_addr), .dma_line_wdata(dma_spad_line_wdata), .dma_line_wstrb(dma_spad_line_wstrb), .dma_line_ready(arb_dma_line_ready),
        .cpl_base(cpl_base), .cpl_index(cpl_index), .scheduler_rdata(core_spad_rdata), .scheduler_parity_error(core_spad_parity_error),
        .line_rdata(spad_line_rdata), .line_parity_error(spad_line_parity_error), .line_raw_error(spad_line_raw_error),
        .banked_data0(banked_data0), .banked_data1(banked_data1), .banked_data2(banked_data2), .banked_data3(banked_data3), .banked_parity(banked_parity),
        .cnm_data0(cnm_data0), .cnm_data1(cnm_data1), .cnm_data2(cnm_data2), .cnm_data3(cnm_data3), .cnm_parity(cnm_parity),
        .desc_rsp_valid(desc_rsp_valid), .core_rsp_valid(core_rsp_valid), .banked_rsp_valid(banked_rsp_valid), .dma_rsp_valid(dma_rsp_valid), .dma_line_rsp_valid(dma_line_rsp_valid),
        .desc_rsp_error(desc_rsp_error), .core_rsp_error(core_rsp_error), .dma_rsp_error(dma_rsp_error),
        .request_client(arb_request_client), .rsp_client(arb_rsp_client), .rsp_valid(arb_rsp_valid), .rsp_error(arb_rsp_error), .rsp_is_line(arb_rsp_is_line), .rsp_rdata(arb_rsp_rdata), .cnm_rsp_valid(cnm_rsp_valid),
        .compute_protection_error(compute_prot_error), .banked_protection_error(banked_protection_error), .cnm_protection_error(cnm_protection_error), .line_protection_error(line_prot_error), .cpl_protection_error(cpl_protection_error)
    );
    assign core_spad_error = compute_prot_error;
`endif

    // descriptor 可以来自两个地方：
    //   cmdq_external = 0：descriptor 放在 scratchpad，由 ai_desc_fetch 读取；
    //   cmdq_external = 1：descriptor 放在外部 DDR，由 axi_desc_fetch 经 AXI 读取。
    // 下面这些 mux 把两种来源统一成一套 desc_* 信号送给寄存器控制块。
    // Normalize both descriptor fetch sources before they reach the command
    // processor; source selection ownership remains in that processor.
    ai_descriptor_source_mux descriptor_source_mux_u(
        .select_external(fetch_external),
        .spad_done(spad_desc_done), .spad_error(spad_desc_error),
        .spad_op(spad_desc_op), .spad_task_id(spad_desc_task_id),
        .spad_src0_base(spad_desc_src0_base), .spad_src1_base(spad_desc_src1_base),
        .spad_dst_base(spad_desc_dst_base), .spad_length(spad_desc_length),
        .spad_m_size(spad_desc_m_size), .spad_n_size(spad_desc_n_size),
        .spad_k_words(spad_desc_k_words), .spad_scale_shift(spad_desc_scale_shift),
        .spad_activation(spad_desc_activation), .spad_bias_base(spad_desc_bias_base),
        .spad_bias_enable(spad_desc_bias_enable), .spad_flags(spad_desc_flags),
        .spad_aux0(spad_desc_aux0), .spad_src0_stride(spad_desc_src0_stride),
        .spad_src1_stride(spad_desc_src1_stride), .spad_dst_stride(spad_desc_dst_stride),
        .spad_batch_count(spad_desc_batch_count), .spad_head_count(spad_desc_head_count),
        .spad_wait_mask(spad_desc_wait_mask), .spad_signal_mask(spad_desc_signal_mask),
        .spad_clear_mask(spad_desc_clear_mask), .spad_version(spad_desc_version),
        .axi_done(axi_desc_done), .axi_error(axi_desc_error), .axi_op(axi_desc_op),
        .axi_task_id(axi_desc_task_id), .axi_src0_base(axi_desc_src0_base),
        .axi_src1_base(axi_desc_src1_base), .axi_dst_base(axi_desc_dst_base),
        .axi_length(axi_desc_length), .axi_m_size(axi_desc_m_size),
        .axi_n_size(axi_desc_n_size), .axi_k_words(axi_desc_k_words),
        .axi_scale_shift(axi_desc_scale_shift), .axi_activation(axi_desc_activation),
        .axi_bias_base(axi_desc_bias_base), .axi_bias_enable(axi_desc_bias_enable),
        .axi_flags(axi_desc_flags), .axi_aux0(axi_desc_aux0),
        .axi_src0_stride(axi_desc_src0_stride), .axi_src1_stride(axi_desc_src1_stride),
        .axi_dst_stride(axi_desc_dst_stride), .axi_batch_count(axi_desc_batch_count),
        .axi_head_count(axi_desc_head_count), .axi_wait_mask(axi_desc_wait_mask),
        .axi_signal_mask(axi_desc_signal_mask), .axi_clear_mask(axi_desc_clear_mask),
        .axi_version(axi_desc_version),
        .desc_done(desc_done), .desc_error(desc_error), .desc_op(desc_op),
        .desc_task_id(desc_task_id), .desc_src0_base(desc_src0_base),
        .desc_src1_base(desc_src1_base), .desc_dst_base(desc_dst_base),
        .desc_length(desc_length), .desc_m_size(desc_m_size), .desc_n_size(desc_n_size),
        .desc_k_words(desc_k_words), .desc_scale_shift(desc_scale_shift),
        .desc_activation(desc_activation), .desc_bias_base(desc_bias_base),
        .desc_bias_enable(desc_bias_enable), .desc_flags(desc_flags),
        .desc_aux0(desc_aux0), .desc_src0_stride(desc_src0_stride),
        .desc_src1_stride(desc_src1_stride), .desc_dst_stride(desc_dst_stride),
        .desc_batch_count(desc_batch_count), .desc_head_count(desc_head_count),
        .desc_wait_mask(desc_wait_mask), .desc_signal_mask(desc_signal_mask),
        .desc_clear_mask(desc_clear_mask), .desc_version(desc_version)
    );

    // A2 tile jobs reuse the existing DMA datapath.  While tile_active, DMA
    // ownership belongs to the command processor's ping-pong sub-scheduler;
    // legacy software-triggered DMA retains the same register interface when
    // no tile job is active.
    ai_accel_dma_request_mux dma_request_mux_u(
        .tile_active(tile_active), .dma_start(dma_start), .dma_store(dma_store),
        .dma_ext_addr(dma_ext_addr), .dma_spad_addr(dma_spad_addr),
        .dma_length_words(dma_length_words), .dma_row_words(dma_row_words),
        .dma_row_count(dma_row_count), .dma_ext_stride(dma_ext_stride),
        .dma_spad_stride(dma_spad_stride), .dma_gather_enable(dma_gather_enable),
        .dma_gather_index_base(dma_gather_index_base),
        .dma_read_outstanding(dma_read_outstanding),
        .tile_dma_start(tile_dma_start), .tile_dma_store(tile_dma_store),
        .tile_dma_ext_addr(tile_dma_ext_addr), .tile_dma_spad_addr(tile_dma_spad_addr),
        .tile_dma_length_words(tile_dma_length_words),
        .qdma_own(qdma_own), .qdma_start(qdma_start), .qdma_store(qdma_store),
        .qdma_ext_addr(qdma_ext_addr), .qdma_spad_addr(qdma_spad_addr),
        .qdma_length_words(qdma_length_words), .qdma_row_words(qdma_row_words),
        .qdma_row_count(qdma_row_count), .qdma_ext_stride(qdma_ext_stride),
        .qdma_spad_stride(qdma_spad_stride), .qdma_expand_i4(qdma_expand_i4),
        .dma_expand_i4_mux(dma_expand_i4_mux),
        .dma_start_mux(dma_start_mux), .dma_store_mux(dma_store_mux),
        .dma_ext_addr_mux(dma_ext_addr_mux), .dma_spad_addr_mux(dma_spad_addr_mux),
        .dma_length_words_mux(dma_length_words_mux), .dma_row_words_mux(dma_row_words_mux),
        .dma_row_count_mux(dma_row_count_mux), .dma_ext_stride_mux(dma_ext_stride_mux),
        .dma_spad_stride_mux(dma_spad_stride_mux),
        .dma_gather_enable_mux(dma_gather_enable_mux),
        .dma_gather_index_base_mux(dma_gather_index_base_mux),
        .dma_read_outstanding_mux(dma_read_outstanding_mux)
    );
    // DMA_CFG[1] used to select a second, narrow DMA backend.  It remains a
    // readable compatibility bit in the register file, but all payload modes
    // now use the unified 128-bit tagged DMA.

    // AXI master read channel is shared by two clients:
    //   - axi_desc_fetch 需要从 DDR 读取 descriptor；
    //   - ai_axi128_dma 需要从 DDR 读取 input/weight。
    // 写通道目前只由 DMA 使用。这里读通道优先给 axi_desc_fetch。
    // Descriptor fetch reserves ID 0; payload DMA uses IDs 1..4.  The router
    // retains descriptor-first AR arbitration and DMA-only write ownership.
    ai_accel_axi_fabric #(.AXI_ADDR_WIDTH(M_AXI_ADDR_WIDTH)) axi_fabric_u(
        .desc_busy(axi_desc_busy), .desc_arvalid(axi_desc_m_axi_arvalid), .desc_arid(axi_desc_m_axi_arid), .desc_araddr(axi_desc_m_axi_araddr), .desc_arlen(axi_desc_m_axi_arlen), .desc_arsize(axi_desc_m_axi_arsize), .desc_arburst(axi_desc_m_axi_arburst), .desc_arready(axi_desc_m_axi_arready), .desc_rready(axi_desc_m_axi_rready),
        .dma_arvalid(dma_m_axi_arvalid), .dma_arid(dma_m_axi_arid), .dma_araddr(dma_m_axi_araddr), .dma_arlen(dma_m_axi_arlen), .dma_arsize(dma_m_axi_arsize), .dma_arburst(dma_m_axi_arburst), .dma_arready(dma_m_axi_arready), .dma_rready(dma_m_axi_rready),
        .m_axi_arready(m_axi_arready), .m_axi_rid(m_axi_rid), .m_axi_arvalid(m_axi_arvalid), .m_axi_arid(m_axi_arid), .m_axi_araddr(m_axi_araddr), .m_axi_arlen(m_axi_arlen), .m_axi_arsize(m_axi_arsize), .m_axi_arburst(m_axi_arburst), .m_axi_arcache(m_axi_arcache), .m_axi_arprot(m_axi_arprot), .m_axi_arqos(m_axi_arqos), .m_axi_arlock(m_axi_arlock), .m_axi_rready(m_axi_rready),
        .dma_awid(dma_m_axi_awid), .dma_awvalid(dma_m_axi_awvalid), .dma_awaddr(dma_m_axi_awaddr), .dma_awlen(dma_m_axi_awlen), .dma_awsize(dma_m_axi_awsize), .dma_awburst(dma_m_axi_awburst), .dma_wvalid(dma_m_axi_wvalid), .dma_wdata(dma_m_axi_wdata), .dma_wstrb(dma_m_axi_wstrb), .dma_wlast(dma_m_axi_wlast), .dma_bready(dma_m_axi_bready),
        .m_axi_awid(m_axi_awid), .m_axi_awvalid(m_axi_awvalid), .m_axi_awaddr(m_axi_awaddr), .m_axi_awlen(m_axi_awlen), .m_axi_awsize(m_axi_awsize), .m_axi_awburst(m_axi_awburst), .m_axi_awcache(m_axi_awcache), .m_axi_awprot(m_axi_awprot), .m_axi_awqos(m_axi_awqos), .m_axi_awlock(m_axi_awlock), .m_axi_wvalid(m_axi_wvalid), .m_axi_wdata(m_axi_wdata), .m_axi_wstrb(m_axi_wstrb), .m_axi_wlast(m_axi_wlast), .m_axi_bready(m_axi_bready)
    );

    // AXI-Lite 读响应 mux：
    //   访问 scratchpad window 时返回 SRAM host port 数据；
    //   访问寄存器窗口时返回 ai_accel_regs 数据。
    /* Legacy AXI-Lite wiring retained only as historical reference.
    always @(*) begin
        if (spad_req_valid) begin
            reg_rsp_rdata_mux = spad_host_rdata;
            reg_rsp_error_mux = spad_host_error || spad_host_parity_error || !host_prot_allow;
        end else begin
            reg_rsp_rdata_mux = regs_rsp_rdata;
            reg_rsp_error_mux = regs_rsp_error;
        end
    end

    // AXI-Lite 协议适配层：处理 AW/W/B/AR/R 五个通道，
    // 对内部只暴露一拍 reg_req_valid + 地址/数据/写使能。
    axi_lite_reg_if axi_lite_u(
        .aclk          (aclk),
        .aresetn       (aresetn),
        .s_axi_awaddr  (s_axi_awaddr),
        .s_axi_awvalid (s_axi_awvalid),
        .s_axi_awready (s_axi_awready),
        .s_axi_wdata   (s_axi_wdata),
        .s_axi_wstrb   (s_axi_wstrb),
        .s_axi_wvalid  (s_axi_wvalid),
        .s_axi_wready  (s_axi_wready),
        .s_axi_bresp   (s_axi_bresp),
        .s_axi_bvalid  (s_axi_bvalid),
        .s_axi_bready  (s_axi_bready),
        .s_axi_araddr  (s_axi_araddr),
        .s_axi_arvalid (s_axi_arvalid),
        .s_axi_arready (s_axi_arready),
        .s_axi_rdata   (s_axi_rdata),
        .s_axi_rresp   (s_axi_rresp),
        .s_axi_rvalid  (s_axi_rvalid),
        .s_axi_rready  (s_axi_rready),
        .reg_req_valid (reg_req_valid_raw),
        .reg_req_write (reg_req_write_raw),
        .reg_req_addr  (reg_req_addr_raw),
        .reg_req_wdata (reg_req_wdata_raw),
        .reg_req_wstrb (reg_req_wstrb_raw),
        .reg_rsp_rdata (reg_rsp_rdata_mux),
        .reg_rsp_error (reg_rsp_error_mux)
    ); */
    ai_accel_control_fabric control_fabric_u(
        .aclk(aclk), .aresetn(aresetn),
        .s_axi_awaddr(s_axi_awaddr), .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
        .s_axi_wdata(s_axi_wdata), .s_axi_wstrb(s_axi_wstrb), .s_axi_wvalid(s_axi_wvalid), .s_axi_wready(s_axi_wready),
        .s_axi_bresp(s_axi_bresp), .s_axi_bvalid(s_axi_bvalid), .s_axi_bready(s_axi_bready),
        .s_axi_araddr(s_axi_araddr), .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
        .s_axi_rdata(s_axi_rdata), .s_axi_rresp(s_axi_rresp), .s_axi_rvalid(s_axi_rvalid), .s_axi_rready(s_axi_rready),
        .reg_req_valid(reg_req_valid_raw), .reg_req_write(reg_req_write_raw), .reg_req_addr(reg_req_addr_raw),
        .reg_req_wdata(reg_req_wdata_raw), .reg_req_wstrb(reg_req_wstrb_raw),
        .spad_window_selected(spad_req_valid), .spad_rdata(spad_host_rdata),
        .spad_error(spad_host_error), .spad_parity_error(spad_host_parity_error), .spad_prot_allow(host_prot_allow),
        .regs_rdata(regs_rsp_rdata), .regs_error(regs_rsp_error)
    );

    // 控制/状态寄存器块：
    // 保存 OP/SRC/DST/LENGTH/DMA/CMDQ/CPLQ 配置，接收 core/dma done/error，
    // 产生 core_start、dma_start、doorbell_pulse、IRQ 和 completion 写请求。
    ai_accel_regs #(.SPAD_BYTES(SPAD_BYTES), .ENABLE_CNM(ENABLE_CNM)) regs_u(
        .clk                (aclk),
        .resetn             (aresetn),
        .reg_req_valid      (regs_req_valid),
        .reg_req_write      (reg_req_write_raw),
        .reg_req_addr       (reg_req_addr_local),
        .reg_req_wdata      (reg_req_wdata_raw),
        .reg_req_wstrb      (reg_req_wstrb_raw),
        .reg_rsp_rdata      (regs_rsp_rdata),
        .reg_rsp_error      (regs_rsp_error),
        .processor_busy     (processor_busy),
        .processor_event_valid(processor_event_valid),
        .processor_event_error(processor_event_error),
        .processor_event_error_code(processor_event_error_code),
        .processor_event_result(processor_event_result),
        .processor_event_cycles(processor_event_cycles),
        .processor_event_elements(processor_event_elements),
        .processor_dependency_events(dependency_events),
        .processor_cmdq_head(processor_cmdq_head),
        .processor_cplq_tail(processor_cplq_tail),
        .dma_busy           (dma_busy),
        .dma_done           (dma_done && !qdma_own),
        .dma_error          (dma_error && !qdma_own),
        .dma_error_code     (dma_error_code),
        .direct_start       (direct_start),
        .submit             (submit),
        .core_abort         (core_abort),
        .dma_start          (dma_start),
        .dma_store          (dma_store),
        .dma_ext_addr       (dma_ext_addr),
        .dma_spad_addr      (dma_spad_addr),
        .dma_length_words   (dma_length_words),
        .dma_row_words      (dma_row_words),
        .dma_row_count      (dma_row_count),
        .dma_ext_stride     (dma_ext_stride),
        .dma_spad_stride    (dma_spad_stride),
        .dma_gather_enable  (dma_gather_enable),
        .dma_gather_index_base(dma_gather_index_base),
        .dma_read_outstanding(dma_read_outstanding),
        .op_mode            (op_mode),
        .src0_base          (src0_base),
        .src1_base          (src1_base),
        .dst_base           (dst_base),
        .length             (length),
        .m_size             (m_size),
        .n_size             (n_size),
        .k_words            (k_words),
        .scale_shift        (scale_shift),
        .activation         (activation),
        .watchdog_limit     (watchdog_limit),
        .bias_base          (bias_base),
        .bias_enable        (bias_enable),
        .tile_start         (tile_start),
        .tile_count         (tile_count),
        .tile_ext_input_base(tile_ext_input_base),
        .tile_ext_output_base(tile_ext_output_base),
        .tile_ext_input_stride(tile_ext_input_stride),
        .tile_ext_output_stride(tile_ext_output_stride),
        .tile_buffer0_base  (tile_buffer0_base),
        .tile_buffer1_base  (tile_buffer1_base),
        .tile_output_offset (tile_output_offset),
        .tile_input_words   (tile_input_words),
        .tile_output_words  (tile_output_words),
        .tile_perf_total    (tile_perf_total),
        .tile_perf_dma      (tile_perf_dma),
        .tile_perf_compute  (tile_perf_compute),
        .tile_perf_overlap  (tile_perf_overlap),
        .tile_perf_stall    (tile_perf_stall),
        .tile_completed     (tile_completed),
        .perf_matrix_cycles (perf_matrix_cycles),
        .perf_matrix_mac_cycles(perf_matrix_mac_cycles),
        .perf_matrix_banked_stall(perf_matrix_banked_stall),
        .perf_dma_read_bytes(perf_dma_read_bytes),
        .perf_dma_write_bytes(perf_dma_write_bytes),
        .perf_dma_ar_count (perf_dma_ar_count),
        .perf_dma_aw_count (perf_dma_aw_count),
        .perf_dma_r_stall  (perf_dma_r_stall),
        .perf_dma_rd_outstanding(perf_dma_rd_outstanding),
        .perf_dma_rd_highwater(perf_dma_rd_highwater),
        .perf_clear        (perf_clear),
        .region0_base       (region0_base),
        .region0_limit      (region0_limit),
        .region0_perm       (region0_perm),
        .region1_base       (region1_base),
        .region1_limit      (region1_limit),
        .region1_perm       (region1_perm),
        .region2_base       (region2_base),
        .region2_limit      (region2_limit),
        .region2_perm       (region2_perm),
        .region3_base       (region3_base),
        .region3_limit      (region3_limit),
        .region3_perm       (region3_perm),
        .cmdq_base          (cmdq_base),
        .cmdq_size          (cmdq_size),
        .cmdq_tail          (cmdq_tail),
        .cmdq_external      (cmdq_external),
        .cmdq_event_on_complete(cmdq_event_on_complete),
        .cmdq_head_load     (cmdq_head_load),
        .cmdq_head_seed     (cmdq_head_seed),
        .cplq_base          (cplq_base_cfg),
        .cplq_size          (cplq_size),
        .cplq_head          (cplq_head),
        .cplq_tail_load     (cplq_tail_load),
        .cplq_tail_seed     (cplq_tail_seed),
        .irq                (irq)
    );

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            parallel_queue_mode_r <= 1'b0;
            legacy_queue_active_r <= 1'b0;
        end else begin
            if (pd_legacy_handoff ||
                (parallel_queue_mode_r && !pd_busy && !pd_event_valid))
                parallel_queue_mode_r <= 1'b0;
            else if (submit && cmdq_size != 0 && parallel_scheduler_ready)
                parallel_queue_mode_r <= 1'b1;

            if (legacy_queue_active_r && !cp_busy && !cpl_busy &&
                cp_cmdq_head == cmdq_tail)
                legacy_queue_active_r <= 1'b0;
            else if (pd_legacy_handoff)
                legacy_queue_active_r <= 1'b1;
        end
    end

    assign fetch_start = legacy_queue_active_r ? cp_fetch_start :
                         parallel_queue_mode_r ? pd_fetch_start : cp_fetch_start;
    assign fetch_base = legacy_queue_active_r ? cp_fetch_base :
                        parallel_queue_mode_r ? pd_fetch_base : cp_fetch_base;
    assign fetch_external = legacy_queue_active_r ? cp_fetch_external :
                            parallel_queue_mode_r ? pd_fetch_external : cp_fetch_external;
    assign launch_valid = legacy_queue_active_r ? cp_launch_valid :
                          parallel_queue_mode_r ? pd_launch_valid : cp_launch_valid;
    assign launch_op = legacy_queue_active_r ? cp_launch_op :
                       parallel_queue_mode_r ? pd_launch_op : cp_launch_op;
    assign launch_src0 = legacy_queue_active_r ? cp_launch_src0 :
                         parallel_queue_mode_r ? pd_launch_src0 : cp_launch_src0;
    assign launch_src1 = legacy_queue_active_r ? cp_launch_src1 :
                         parallel_queue_mode_r ? pd_launch_src1 : cp_launch_src1;
    assign launch_dst = legacy_queue_active_r ? cp_launch_dst :
                        parallel_queue_mode_r ? pd_launch_dst : cp_launch_dst;
    assign launch_length = legacy_queue_active_r ? cp_launch_length :
                           parallel_queue_mode_r ? pd_launch_length : cp_launch_length;
    assign launch_m = legacy_queue_active_r ? cp_launch_m :
                      parallel_queue_mode_r ? pd_launch_m : cp_launch_m;
    assign launch_n = legacy_queue_active_r ? cp_launch_n :
                      parallel_queue_mode_r ? pd_launch_n : cp_launch_n;
    assign launch_k = legacy_queue_active_r ? cp_launch_k :
                      parallel_queue_mode_r ? pd_launch_k : cp_launch_k;
    assign launch_shift = legacy_queue_active_r ? cp_launch_shift :
                          parallel_queue_mode_r ? pd_launch_shift : cp_launch_shift;
    assign launch_activation = legacy_queue_active_r ? cp_launch_activation :
                               parallel_queue_mode_r ? pd_launch_activation : cp_launch_activation;
    assign launch_bias_base = legacy_queue_active_r ? cp_launch_bias_base :
                              parallel_queue_mode_r ? pd_launch_bias_base : cp_launch_bias_base;
    assign launch_bias_enable = legacy_queue_active_r ? cp_launch_bias_enable :
                                parallel_queue_mode_r ? pd_launch_bias_enable : cp_launch_bias_enable;
    assign launch_flags = legacy_queue_active_r ? cp_launch_flags :
                         parallel_queue_mode_r ? pd_launch_flags : cp_launch_flags;
    assign launch_aux0 = legacy_queue_active_r ? cp_launch_aux0 :
                         parallel_queue_mode_r ? pd_launch_aux0 : cp_launch_aux0;
    assign launch_src0_stride = legacy_queue_active_r ? cp_launch_src0_stride :
                                parallel_queue_mode_r ? pd_launch_src0_stride : cp_launch_src0_stride;
    assign launch_src1_stride = legacy_queue_active_r ? cp_launch_src1_stride :
                                parallel_queue_mode_r ? pd_launch_src1_stride : cp_launch_src1_stride;
    assign launch_dst_stride = legacy_queue_active_r ? cp_launch_dst_stride :
                               parallel_queue_mode_r ? pd_launch_dst_stride : cp_launch_dst_stride;
    assign launch_batch_count = legacy_queue_active_r ? cp_launch_batch_count :
                                parallel_queue_mode_r ? pd_launch_batch_count : cp_launch_batch_count;
    assign launch_head_count = legacy_queue_active_r ? cp_launch_head_count :
                               parallel_queue_mode_r ? pd_launch_head_count : cp_launch_head_count;
    assign cpl_start = legacy_queue_active_r ? cp_completion_start :
                       parallel_queue_mode_r ? pd_completion_start : cp_completion_start;
    assign cpl_base = legacy_queue_active_r ? cp_completion_base :
                      parallel_queue_mode_r ? pd_completion_base : cp_completion_base;
    assign cpl_index = legacy_queue_active_r ? cp_completion_index :
                       parallel_queue_mode_r ? pd_completion_index : cp_completion_index;
    assign cpl_task_id = legacy_queue_active_r ? cp_completion_task_id :
                         parallel_queue_mode_r ? pd_completion_task_id : cp_completion_task_id;
    assign cpl_status = legacy_queue_active_r ? cp_completion_status :
                        parallel_queue_mode_r ? pd_completion_status : cp_completion_status;
    assign cpl_error_code = legacy_queue_active_r ? cp_completion_error :
                            parallel_queue_mode_r ? pd_completion_error : cp_completion_error;
    assign cpl_result = legacy_queue_active_r ? cp_completion_result :
                        parallel_queue_mode_r ? pd_completion_result : cp_completion_result;
    assign cpl_element_count = legacy_queue_active_r ? cp_completion_elements :
                               parallel_queue_mode_r ? pd_completion_elements : cp_completion_elements;
    assign processor_cmdq_head = legacy_queue_active_r ? cp_cmdq_head : pd_cmdq_head;
    assign processor_cplq_tail = legacy_queue_active_r ? cp_cplq_tail : pd_cplq_tail;
    assign processor_busy = cp_busy || pd_busy;
    assign processor_event_valid = pd_event_valid || cp_event_valid;
    assign processor_event_error = pd_event_valid ? pd_event_error : cp_event_error;
    assign processor_event_error_code = pd_event_valid ? pd_event_error_code : cp_event_error_code;
    assign processor_event_result = pd_event_valid ? pd_event_result : cp_event_result;
    assign processor_event_cycles = pd_event_valid ? pd_event_cycles : cp_event_cycles;
    assign processor_event_elements = pd_event_valid ? pd_event_elements : cp_event_elements;
    assign dependency_events = legacy_queue_active_r ? cp_dependency_events : pd_dependency_events;

    // completion writer：
    // 一次任务结束后，把 task_id/status/error/result/element_count
    // 写成 4 个 word 的 completion entry，放到 scratchpad 的 completion queue。
    ai_completion_writer cpl_writer_u(
        .clk           (aclk),
        .resetn        (aresetn),
        .start         (cpl_start),
        .cplq_base     (cpl_base),
        .cplq_index    (cpl_index),
        .task_id       (cpl_task_id),
        .status        (cpl_status),
        .error_code    (cpl_error_code),
        .result        (cpl_result),
        .element_count (cpl_element_count),
        .spad_valid    (cpl_spad_valid),
        .spad_write    (cpl_spad_write),
        .spad_addr     (cpl_spad_addr),
        .spad_wdata    (cpl_spad_wdata),
        .spad_ready    (arb_cpl_ready),
        .busy          (cpl_busy),
        .done          (cpl_done)
    );

    ai_command_processor command_processor_u(
        .clk(aclk), .resetn(aresetn), .abort(core_abort), .submit(cp_submit), .direct_start(cp_direct_start), .tile_start(cp_tile_start),
        .cmdq_base(cmdq_base), .cmdq_size((legacy_queue_active_r || pd_legacy_handoff) ? cmdq_size : 32'd0),
        .cmdq_tail(cmdq_tail), .desc_external(cmdq_external),
        .cmdq_head_load(cmdq_head_load ||
                        (parallel_queue_mode_r && !pd_legacy_handoff)),
        .cmdq_head_seed(cmdq_head_load ? cmdq_head_seed : pd_cmdq_head),
        .cplq_base(cplq_base_cfg), .cplq_size(cplq_size), .cplq_head(cplq_head), .completion_protected(cpl_protection_error),
        .cplq_tail_load(cplq_tail_load ||
                        (parallel_queue_mode_r && !pd_legacy_handoff)),
        .cplq_tail_seed(cplq_tail_load ? cplq_tail_seed : pd_cplq_tail),
        .dependency_events_load(parallel_queue_mode_r || pd_legacy_handoff),
        .dependency_events_seed(pd_dependency_events),
        .cfg_op(op_mode), .cfg_src0(src0_base), .cfg_src1(src1_base), .cfg_dst(dst_base),
        .cfg_length(length), .cfg_m(m_size), .cfg_n(n_size), .cfg_k(k_words), .cfg_shift(scale_shift), .cfg_activation(activation), .cfg_bias_base(bias_base), .cfg_bias_enable(bias_enable),
        .tile_count(tile_count), .tile_ext_input_base(tile_ext_input_base), .tile_ext_output_base(tile_ext_output_base),
        .tile_ext_input_stride(tile_ext_input_stride), .tile_ext_output_stride(tile_ext_output_stride),
        .tile_buffer0_base(tile_buffer0_base), .tile_buffer1_base(tile_buffer1_base), .tile_output_offset(tile_output_offset),
        .tile_input_words(tile_input_words), .tile_output_words(tile_output_words),
        .fetch_busy(cp_fetch_external ? axi_desc_busy : spad_desc_busy), .fetch_done(desc_done), .fetch_error(desc_error),
        .desc_op(desc_op), .desc_task_id(desc_task_id), .desc_src0(desc_src0_base), .desc_src1(desc_src1_base), .desc_dst(desc_dst_base),
        .desc_length(desc_length), .desc_m(desc_m_size), .desc_n(desc_n_size), .desc_k(desc_k_words), .desc_shift(desc_scale_shift), .desc_activation(desc_activation), .desc_bias_base(desc_bias_base), .desc_bias_enable(desc_bias_enable),
        .desc_flags(desc_flags), .desc_aux0(desc_aux0),
        .desc_src0_stride(desc_src0_stride), .desc_src1_stride(desc_src1_stride), .desc_dst_stride(desc_dst_stride),
        .desc_batch_count(desc_batch_count), .desc_head_count(desc_head_count),
        .desc_wait_mask(desc_wait_mask), .desc_signal_mask(desc_signal_mask),
        .desc_clear_mask(desc_clear_mask), .desc_version(desc_version),
        .compute_busy(core_busy), .compute_done(core_done), .compute_error(core_error), .compute_error_code(core_error_code),
        .compute_result(core_result), .compute_cycles(core_cycle_count), .compute_elements(core_element_count),
        .dma_busy(dma_busy), .dma_done(dma_done), .dma_error(dma_error), .dma_error_code(dma_error_code),
        .completion_busy(cpl_busy), .completion_done(cpl_done), .fetch_start(cp_fetch_start), .fetch_base(cp_fetch_base), .fetch_external(cp_fetch_external),
        .launch_valid(cp_launch_valid), .launch_op(cp_launch_op), .launch_task_id(), .launch_src0(cp_launch_src0), .launch_src1(cp_launch_src1), .launch_dst(cp_launch_dst),
        .launch_length(cp_launch_length), .launch_m(cp_launch_m), .launch_n(cp_launch_n), .launch_k(cp_launch_k), .launch_shift(cp_launch_shift), .launch_activation(cp_launch_activation), .launch_bias_base(cp_launch_bias_base), .launch_bias_enable(cp_launch_bias_enable),
        .launch_flags(cp_launch_flags), .launch_aux0(cp_launch_aux0),
        .launch_src0_stride(cp_launch_src0_stride), .launch_src1_stride(cp_launch_src1_stride), .launch_dst_stride(cp_launch_dst_stride),
        .launch_batch_count(cp_launch_batch_count), .launch_head_count(cp_launch_head_count),
        .tile_dma_start(tile_dma_start), .tile_dma_store(tile_dma_store), .tile_dma_ext_addr(tile_dma_ext_addr), .tile_dma_spad_addr(tile_dma_spad_addr), .tile_dma_length_words(tile_dma_length_words), .tile_active(tile_active),
        .tile_perf_total(tile_perf_total), .tile_perf_dma(tile_perf_dma), .tile_perf_compute(tile_perf_compute), .tile_perf_overlap(tile_perf_overlap), .tile_perf_stall(tile_perf_stall), .tile_completed(tile_completed),
        .completion_start(cp_completion_start), .completion_base(cp_completion_base), .completion_index(cp_completion_index), .completion_task_id(cp_completion_task_id), .completion_status(cp_completion_status), .completion_error(cp_completion_error), .completion_result(cp_completion_result), .completion_elements(cp_completion_elements),
        .cmdq_head(cp_cmdq_head), .cplq_tail(cp_cplq_tail), .busy(cp_busy), .event_valid(cp_event_valid), .event_error(cp_event_error), .event_error_code(cp_event_error_code), .event_result(cp_event_result), .event_cycles(cp_event_cycles), .event_elements(cp_event_elements),
        .dependency_events(cp_dependency_events)
    );

    // 32 in-flight records let compute run ahead of a long queued DMA.
    ai_parallel_compute_dispatcher #(.FIFO_DEPTH(32)) parallel_compute_dispatcher_u(
        .clk(aclk), .resetn(aresetn), .submit(parallel_submit), .abort(core_abort),
        .scheduler_ready(parallel_scheduler_ready), .cmdq_base(cmdq_base),
        .cmdq_size(cmdq_size), .cmdq_tail(cmdq_tail), .desc_external(cmdq_external),
        .event_on_complete(cmdq_event_on_complete),
        .cmdq_head_load(cmdq_head_load), .cmdq_head_seed(cmdq_head_seed),
        .cplq_tail_load(cplq_tail_load), .cplq_tail_seed(cplq_tail_seed),
        .cplq_base(cplq_base_cfg), .cplq_size(cplq_size), .cplq_head(cplq_head),
        .completion_protected(cpl_protection_error),
        .sync_legacy_state(!parallel_queue_mode_r && !legacy_queue_active_r),
        .legacy_cmdq_head(cp_cmdq_head), .legacy_cplq_tail(cp_cplq_tail),
        .legacy_dependency_events(cp_dependency_events),
        .fetch_done(desc_done), .fetch_error(desc_error),
        .desc_op(desc_op), .desc_task_id(desc_task_id), .desc_src0(desc_src0_base),
        .desc_src1(desc_src1_base), .desc_dst(desc_dst_base), .desc_length(desc_length),
        .desc_m(desc_m_size), .desc_n(desc_n_size), .desc_k(desc_k_words),
        .desc_shift(desc_scale_shift), .desc_activation(desc_activation),
        .desc_bias_base(desc_bias_base), .desc_bias_enable(desc_bias_enable),
        .desc_flags(desc_flags), .desc_aux0(desc_aux0),
        .desc_src0_stride(desc_src0_stride), .desc_src1_stride(desc_src1_stride),
        .desc_dst_stride(desc_dst_stride), .desc_batch_count(desc_batch_count),
        .desc_head_count(desc_head_count), .desc_wait_mask(desc_wait_mask),
        .desc_signal_mask(desc_signal_mask), .desc_clear_mask(desc_clear_mask),
        .desc_version(desc_version),
        .engine_busy({qdma_busy, engine_busy}), .engine_done({qdma_done, engine_done}),
        .engine_error({qdma_error, engine_error}),
        .engine_error_code({qdma_error_code, engine_error_code}),
        .engine_result({qdma_result, engine_result}),
        .engine_cycles({qdma_cycles, engine_cycle_count}),
        .engine_elements({qdma_elements, engine_element_count}), .completion_busy(cpl_busy),
        .completion_done(cpl_done), .fetch_start(pd_fetch_start),
        .fetch_base(pd_fetch_base), .fetch_external(pd_fetch_external),
        .launch_valid(pd_launch_valid), .launch_op(pd_launch_op),
        .launch_task_id(), .launch_src0(pd_launch_src0),
        .launch_src1(pd_launch_src1), .launch_dst(pd_launch_dst),
        .launch_length(pd_launch_length), .launch_m(pd_launch_m),
        .launch_n(pd_launch_n), .launch_k(pd_launch_k), .launch_shift(pd_launch_shift),
        .launch_activation(pd_launch_activation), .launch_bias_base(pd_launch_bias_base),
        .launch_bias_enable(pd_launch_bias_enable), .launch_flags(pd_launch_flags),
        .launch_aux0(pd_launch_aux0), .launch_src0_stride(pd_launch_src0_stride),
        .launch_src1_stride(pd_launch_src1_stride), .launch_dst_stride(pd_launch_dst_stride),
        .launch_batch_count(pd_launch_batch_count), .launch_head_count(pd_launch_head_count),
        .completion_start(pd_completion_start), .completion_base(pd_completion_base),
        .completion_index(pd_completion_index), .completion_task_id(pd_completion_task_id),
        .completion_status(pd_completion_status), .completion_error_code(pd_completion_error),
        .completion_result(pd_completion_result), .completion_elements(pd_completion_elements),
        .cmdq_head(pd_cmdq_head), .cplq_tail(pd_cplq_tail), .busy(pd_busy),
        .event_valid(pd_event_valid), .event_error(pd_event_error),
        .event_error_code(pd_event_error_code), .event_result(pd_event_result),
        .event_cycles(pd_event_cycles), .event_elements(pd_event_elements),
        .dependency_events(pd_dependency_events), .legacy_handoff(pd_legacy_handoff)
    );
    // Opcode 0x60 is not a compute-cluster opcode: the parallel dispatcher
    // routes it to the queued DMA engine instead of the cluster start.
    assign qdma_launch = pd_launch_valid && (pd_launch_op == 8'h60) &&
                         parallel_queue_mode_r && !legacy_queue_active_r;

    ai_dma_queue_engine dma_queue_engine_u(
        .clk(aclk), .resetn(aresetn), .abort(core_abort), .launch(qdma_launch),
        .src0(pd_launch_src0), .src1(pd_launch_src1), .dst(pd_launch_dst),
        .length(pd_launch_length), .m_size(pd_launch_m),
        .src0_stride(pd_launch_src0_stride), .dst_stride(pd_launch_dst_stride),
        .flags(pd_launch_flags),
        .dma_busy(dma_busy), .dma_done(dma_done), .dma_error(dma_error),
        .dma_error_code(dma_error_code),
        .own(qdma_own), .dma_start(qdma_start), .dma_store(qdma_store),
        .dma_ext_addr(qdma_ext_addr), .dma_spad_addr(qdma_spad_addr),
        .dma_length_words(qdma_length_words), .dma_row_words(qdma_row_words),
        .dma_row_count(qdma_row_count), .dma_ext_stride(qdma_ext_stride),
        .dma_spad_stride(qdma_spad_stride), .dma_expand_i4(qdma_expand_i4),
        .busy(qdma_busy), .done(qdma_done), .error(qdma_error),
        .error_code(qdma_error_code), .result(qdma_result),
        .cycles(qdma_cycles), .elements(qdma_elements)
    );

    ai_perf_monitor perf_monitor_u(
        .clk(aclk), .resetn(aresetn), .clear(perf_clear),
        .matrix_busy(matrix_busy), .matrix_mac_active(matrix_perf_mac_active),
        .matrix_banked_wait(matrix_perf_banked_wait),
        .dma_ar_fire(perf_dma_ar_fire), .dma_r_fire(perf_dma_r_fire),
        .dma_rlast_fire(perf_dma_rlast_fire), .dma_aw_fire(perf_dma_aw_fire),
        .dma_w_fire(perf_dma_w_fire), .dma_r_stall(perf_dma_r_wait),
        .dma_r_beat_bytes(dma_r_beat_bytes),
        .dma_w_beat_bytes(dma_w_beat_bytes),
        .matrix_cycles(perf_matrix_cycles), .matrix_mac_cycles(perf_matrix_mac_cycles),
        .matrix_banked_stall_cycles(perf_matrix_banked_stall),
        .dma_read_bytes(perf_dma_read_bytes), .dma_write_bytes(perf_dma_write_bytes),
        .dma_ar_count(perf_dma_ar_count), .dma_aw_count(perf_dma_aw_count),
        .dma_r_stall_cycles(perf_dma_r_stall),
        .dma_rd_outstanding(perf_dma_rd_outstanding),
        .dma_rd_outstanding_highwater(perf_dma_rd_highwater)
    );

    // Unified payload DMA:
    //   store=0: DDR -> scratchpad for inputs and weights;
    //   store=1: scratchpad -> DDR for results.
    // Direct, 2D, gather, and tile requests share this 128-bit tagged backend.
    ai_axi128_dma #(.AXI_ADDR_WIDTH(M_AXI_ADDR_WIDTH), .MAX_BURST_BEATS(DMA_MAX_BURST_BEATS)) dma_u(
        .clk(aclk), .resetn(aresetn), .start(dma_start_mux),
        .abort(core_abort), .store(dma_store_mux), .ext_addr(dma_ext_addr_mux),
        .spad_addr(dma_spad_addr_mux), .length_words(dma_length_words_mux),
        .row_words(dma_row_words_mux), .row_count(dma_row_count_mux),
        .ext_stride(dma_ext_stride_mux), .spad_stride(dma_spad_stride_mux),
        .gather_enable(dma_gather_enable_mux),
        .gather_index_base(dma_gather_index_base_mux),
        .read_outstanding(dma_read_outstanding_mux), .expand_i4(dma_expand_i4_mux),
        .busy(dma_busy),
        .done(dma_done), .error(dma_error), .error_code(dma_error_code),
        .spad_valid(dma_spad_valid), .spad_write(dma_spad_write),
        .spad_addr_o(dma_spad_addr_o), .spad_wdata(dma_spad_wdata),
        .spad_ready(arb_dma_ready), .spad_rsp_valid(dma_rsp_valid), .spad_rdata(arb_rsp_rdata),
        .spad_req_error(compute_prot_error &&
                        (arb_request_client == 3'd4)),
        .spad_rsp_error(dma_rsp_error),
        .spad_line_valid(dma_spad_line_valid),
        .spad_line_write(dma_spad_line_write),
        .spad_line_addr(dma_spad_line_addr),
        .spad_line_wdata(dma_spad_line_wdata),
        .spad_line_wstrb(dma_spad_line_wstrb),
        .spad_line_ready(arb_dma_line_ready),
        .spad_line_rsp_valid(dma_line_rsp_valid),
        .spad_line_rdata(spad_line_rdata),
        .spad_line_req_error((line_prot_error || spad_line_raw_error) &&
                             (arb_request_client == 3'd4)),
        .spad_line_rsp_error(dma_line_rsp_valid && arb_rsp_error),
        .spad_line_parity_error(spad_line_parity_error),
        .m_axi_arid(dma_m_axi_arid), .m_axi_arvalid(dma_m_axi_arvalid), .m_axi_araddr(dma_m_axi_araddr),
        .m_axi_arlen(dma_m_axi_arlen), .m_axi_arsize(dma_m_axi_arsize), .m_axi_arburst(dma_m_axi_arburst),
        // The router masks ARREADY while descriptor ID0 owns the read path.
        .m_axi_arready(dma_m_axi_arready),
        .m_axi_rid(m_axi_rid), .m_axi_rdata(m_axi_rdata), .m_axi_rresp(m_axi_rresp), .m_axi_rvalid(m_axi_rvalid), .m_axi_rlast(m_axi_rlast), .m_axi_rready(dma_m_axi_rready),
        .m_axi_awid(dma_m_axi_awid), .m_axi_awvalid(dma_m_axi_awvalid), .m_axi_awaddr(dma_m_axi_awaddr), .m_axi_awlen(dma_m_axi_awlen), .m_axi_awsize(dma_m_axi_awsize), .m_axi_awburst(dma_m_axi_awburst), .m_axi_awready(m_axi_awready),
        .m_axi_wvalid(dma_m_axi_wvalid), .m_axi_wdata(dma_m_axi_wdata), .m_axi_wstrb(dma_m_axi_wstrb), .m_axi_wlast(dma_m_axi_wlast), .m_axi_wready(m_axi_wready),
        .m_axi_bid(m_axi_bid), .m_axi_bresp(m_axi_bresp), .m_axi_bvalid(m_axi_bvalid), .m_axi_bready(dma_m_axi_bready),
        .rd_outstanding(), .rd_highwater(),
        .r_beat_bytes(dma_r_beat_bytes), .w_beat_bytes(dma_w_beat_bytes)
    );

    // 片上 scratchpad SRAM：
    // host 端口给 CPU/AXI-Lite 直接调试或填数据；
    // compute 端口给 DMA、descriptor fetch、completion writer、compute core 复用。

    // 从 scratchpad 取 descriptor。descriptor 本质是一条 64-byte 任务描述，
    // 包含 op/src/dst/length/M/N/K/quant/task_id 等字段。
    ai_desc_fetch desc_fetch_u(
        .clk              (aclk),
        .resetn           (aresetn),
        .start            (fetch_start && !fetch_external),
        .desc_base        (fetch_base[31:0]),
        .spad_ready       (arb_desc_ready),
        .spad_rsp_valid   (desc_rsp_valid),
        .spad_rdata       (arb_rsp_rdata),
        .spad_error       (desc_rsp_error),
        .spad_valid       (desc_spad_valid),
        .spad_addr        (desc_spad_addr),
        .busy             (spad_desc_busy),
        .done             (spad_desc_done),
        .error            (spad_desc_error),
        .desc_op          (spad_desc_op),
        .desc_task_id     (spad_desc_task_id),
        .desc_src0_base   (spad_desc_src0_base),
        .desc_src1_base   (spad_desc_src1_base),
        .desc_dst_base    (spad_desc_dst_base),
        .desc_length      (spad_desc_length),
        .desc_m_size      (spad_desc_m_size),
        .desc_n_size      (spad_desc_n_size),
        .desc_k_words     (spad_desc_k_words),
        .desc_scale_shift (spad_desc_scale_shift),
        .desc_activation  (spad_desc_activation),
        .desc_bias_base   (spad_desc_bias_base),
        .desc_bias_enable (spad_desc_bias_enable),
        .desc_flags       (spad_desc_flags),
        .desc_aux0        (spad_desc_aux0),
        .desc_src0_stride (spad_desc_src0_stride),
        .desc_src1_stride (spad_desc_src1_stride),
        .desc_dst_stride  (spad_desc_dst_stride),
        .desc_batch_count (spad_desc_batch_count),
        .desc_head_count  (spad_desc_head_count),
        .desc_wait_mask   (spad_desc_wait_mask),
        .desc_signal_mask (spad_desc_signal_mask),
        .desc_clear_mask  (spad_desc_clear_mask),
        .desc_version     (spad_desc_version)
    );

    // 从外部 DDR/AXI memory 取 descriptor。适合软件把命令队列放在外部 memory
    // 的场景；该模块只使用 AXI read channel。
    axi_desc_fetch #(.AXI_ADDR_WIDTH(M_AXI_ADDR_WIDTH)) axi_desc_fetch_u(
        .clk              (aclk),
        .resetn           (aresetn),
        .start            (fetch_start && fetch_external),
        .desc_base        (fetch_base),
        .m_axi_arid       (axi_desc_m_axi_arid),
        .m_axi_arvalid    (axi_desc_m_axi_arvalid),
        .m_axi_araddr     (axi_desc_m_axi_araddr),
        .m_axi_arlen      (axi_desc_m_axi_arlen),
        .m_axi_arsize     (axi_desc_m_axi_arsize),
        .m_axi_arburst    (axi_desc_m_axi_arburst),
        .m_axi_arready    (axi_desc_m_axi_arready),
        .m_axi_rid        (m_axi_rid),
        .m_axi_rdata      (m_axi_rdata),
        .m_axi_rresp      (m_axi_rresp),
        .m_axi_rvalid     (m_axi_rvalid),
        .m_axi_rlast      (m_axi_rlast),
        .m_axi_rready     (axi_desc_m_axi_rready),
        .busy             (axi_desc_busy),
        .done             (axi_desc_done),
        .error            (axi_desc_error),
        .desc_op          (axi_desc_op),
        .desc_task_id     (axi_desc_task_id),
        .desc_src0_base   (axi_desc_src0_base),
        .desc_src1_base   (axi_desc_src1_base),
        .desc_dst_base    (axi_desc_dst_base),
        .desc_length      (axi_desc_length),
        .desc_m_size      (axi_desc_m_size),
        .desc_n_size      (axi_desc_n_size),
        .desc_k_words     (axi_desc_k_words),
        .desc_scale_shift (axi_desc_scale_shift),
        .desc_activation  (axi_desc_activation),
        .desc_bias_base   (axi_desc_bias_base),
        .desc_bias_enable (axi_desc_bias_enable),
        .desc_flags       (axi_desc_flags),
        .desc_aux0        (axi_desc_aux0),
        .desc_src0_stride (axi_desc_src0_stride),
        .desc_src1_stride (axi_desc_src1_stride),
        .desc_dst_stride  (axi_desc_dst_stride),
        .desc_batch_count (axi_desc_batch_count),
        .desc_head_count  (axi_desc_head_count),
        .desc_wait_mask   (axi_desc_wait_mask),
        .desc_signal_mask (axi_desc_signal_mask),
        .desc_clear_mask  (axi_desc_clear_mask),
        .desc_version     (axi_desc_version)
    );

    // INT8 计算核心：
    // 根据寄存器或 descriptor 解码后的配置，从 scratchpad 读取 packed INT8 数据，
    // 执行 VDOT/GEMV/GEMM_TILE，并把结果写回 scratchpad。
    // Compute engines are grouped structurally; this top retains launch
    // decoding, scratchpad arbitration and all external integration.
    ai_accel_compute_cluster #(
        .ENABLE_CNM(ENABLE_CNM),
        .ENABLE_MATRIX_B_CACHE(ENABLE_MATRIX_B_CACHE)
    ) compute_cluster_u(
        .aclk(aclk), .aresetn(aresetn), .core_start(core_start),
        .core_abort(core_abort), .banked_op(banked_op),
        .tensor_matrix_op(tensor_matrix_op), .tensor_sfu_op(tensor_sfu_op),
        .conv_linebuffer_op(conv_linebuffer_op), .kv_cache_op(kv_cache_op),
        .launch_op(launch_op), .launch_src0(launch_src0), .launch_src1(launch_src1),
        .launch_dst(launch_dst), .launch_length(launch_length), .launch_m(launch_m),
        .launch_n(launch_n), .launch_k(launch_k), .launch_shift(launch_shift),
        .launch_activation(launch_activation), .launch_bias_base(launch_bias_base),
        .launch_bias_enable(launch_bias_enable), .launch_flags(launch_flags),
        .launch_aux0(launch_aux0), .launch_src0_stride(launch_src0_stride),
        .launch_src1_stride(launch_src1_stride), .launch_dst_stride(launch_dst_stride),
        .launch_instance_count(launch_instance_count), .watchdog_limit(watchdog_limit),
        .arb_cnm_ready(arb_cnm_ready), .cnm_rsp_valid(cnm_rsp_valid),
        .cnm_data0(cnm_data0), .cnm_data1(cnm_data1), .cnm_data2(cnm_data2),
        .cnm_data3(cnm_data3), .cnm_parity(cnm_parity),
        .cnm_protection_error(cnm_protection_error), .banked_data0(banked_data0),
        .banked_data1(banked_data1), .banked_data2(banked_data2),
        .banked_data3(banked_data3), .banked_parity(banked_parity),
        .arb_banked_ready(arb_banked_ready), .banked_rsp_valid(banked_rsp_valid),
        .banked_protection_error(banked_protection_error),
        .engine_core_ready(compute_engine_ready),
        .engine_core_rsp_valid(compute_engine_rsp_valid),
        .engine_core_rsp_rdata(compute_engine_rsp_rdata),
        .engine_core_rsp_error(compute_engine_rsp_error),
        .engine_core_protection_error(compute_engine_protection_error),
        .arb_core_line_ready(arb_core_line_ready),
        .line_prot_error(line_prot_error), .spad_line_raw_error(spad_line_raw_error),
        .cnm_read_valid(cnm_read_valid), .cnm_read_addr0(cnm_read_addr0),
        .cnm_read_addr1(cnm_read_addr1), .cnm_read_addr2(cnm_read_addr2),
        .cnm_read_addr3(cnm_read_addr3), .banked_spad_valid(banked_spad_valid),
        .banked_spad_write(banked_spad_write), .banked_spad_addr(banked_spad_addr),
        .banked_spad_wdata(banked_spad_wdata),
        .matrix_banked_read_valid(matrix_banked_read_valid),
        .matrix_banked_read_addr(matrix_banked_read_addr),
        .matrix_spad_valid(matrix_spad_valid), .matrix_spad_write(matrix_spad_write),
        .matrix_spad_addr(matrix_spad_addr), .matrix_spad_wdata(matrix_spad_wdata),
        .matrix_line_valid(matrix_line_valid), .matrix_line_write(matrix_line_write),
        .matrix_line_addr(matrix_line_addr), .matrix_line_wdata(matrix_line_wdata),
        .matrix_line_wstrb(matrix_line_wstrb), .sfu_spad_valid(sfu_spad_valid),
        .sfu_spad_write(sfu_spad_write), .sfu_spad_addr(sfu_spad_addr),
        .sfu_spad_wdata(sfu_spad_wdata), .conv_spad_valid(conv_spad_valid),
        .conv_spad_write(conv_spad_write), .conv_spad_addr(conv_spad_addr),
        .conv_spad_wdata(conv_spad_wdata), .kv_spad_valid(kv_spad_valid),
        .kv_spad_write(kv_spad_write), .kv_spad_addr(kv_spad_addr),
        .kv_spad_wdata(kv_spad_wdata), .scalar_spad_valid(scalar_spad_valid),
        .scalar_spad_write(scalar_spad_write), .scalar_spad_addr(scalar_spad_addr),
        .scalar_spad_wdata(scalar_spad_wdata),
        .fp_spad_valid(fp_spad_valid), .fp_spad_write(fp_spad_write),
        .fp_spad_addr(fp_spad_addr), .fp_spad_wdata(fp_spad_wdata),
        .scalar_busy(scalar_busy), .fp_busy(fp_busy),
        .banked_busy(banked_busy), .matrix_busy(matrix_busy), .sfu_busy(sfu_busy),
        .conv_busy(conv_busy), .kv_busy(kv_busy), .core_busy(core_busy),
        .core_done(core_done), .core_error(core_error),
        .core_error_code(core_error_code), .core_result(core_result),
        .core_cycle_count(core_cycle_count), .core_element_count(core_element_count),
        .engine_done(engine_done),
        .engine_error(engine_error), .engine_error_code(engine_error_code),
        .engine_result(engine_result), .engine_cycle_count(engine_cycle_count),
        .engine_element_count(engine_element_count),
        .matrix_perf_mac_active(matrix_perf_mac_active),
        .matrix_perf_banked_wait(matrix_perf_banked_wait),
        .cnm_local_accumulate_events(),
        .cnm_global_reduce_events(),
        .cnm_banked_read_issue_events(),
        .cnm_prefetch_events(),
        .cnm_pipeline_compute_events(),
        .cnm_response_wait_cycles()
    );

    // The cluster uses the per-engine busy signals internally. Rebuild the
    // packed view here for the parallel dispatcher and retain its ABI order.
    assign engine_busy = {kv_busy, conv_busy, sfu_busy, matrix_busy,
                          banked_busy, fp_busy, scalar_busy};
endmodule
