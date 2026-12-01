// P1-10: Unified Semantic Transaction Event Layer.
// Translates cycle-level observations from AXI-Lite, AXI4, Compute Cluster, and IRQ
// into clean, self-describing semantic transactions (ai_semantic_event) carrying
// (task_uid, epoch, cycle, owner, phase) for Scoreboards, Coverage, and Fault Triggers.
typedef enum int {
    SEM_DESC_FETCH = 0,
    SEM_LAUNCH     = 1,
    SEM_SPAD_READ  = 2,
    SEM_SPAD_WRITE = 3,
    SEM_COMPLETION = 4,
    SEM_FAULT      = 5,
    SEM_RESET      = 6,
    SEM_IRQ        = 7,
    SEM_CSR_ACCESS = 8,
    SEM_DMA_START  = 9,
    SEM_AXI_TXN    = 10
} ai_semantic_event_e;

class ai_semantic_event extends uvm_sequence_item;
    ai_semantic_event_e kind;
    longint unsigned    task_uid;
    bit [15:0]          task_id;
    int unsigned        epoch;
    longint unsigned    cycle;
    bit [2:0]           owner_client;
    bit [7:0]           opcode;
    bit [7:0]           flags;
    bit [63:0]          addr;
    bit [31:0]          data;
    bit [15:0]          m_size;
    bit [15:0]          n_size;
    bit [15:0]          k_or_len;
    bit [4:0]           shift;
    bit [1:0]           activation;
    bit                 bias_enable;
    bit [3:0]           error_code;
    bit                 is_write;
    bit                 irq_level;
    bit [6:0]           engine_busy;
    ai_axi_event_e      axi_kind;
    bit [3:0]           axi_id;
    bit [7:0]           axi_len;
    bit [2:0]           axi_size;
    bit [1:0]           axi_resp;

    `uvm_object_utils(ai_semantic_event)
    function new(string name = "ai_semantic_event");
        super.new(name);
    endfunction
endclass

`uvm_analysis_imp_decl(_sem_axil)
`uvm_analysis_imp_decl(_sem_axi4)
`uvm_analysis_imp_decl(_sem_compute)

class ai_semantic_event_translator extends uvm_component;
    `uvm_component_utils(ai_semantic_event_translator)

    uvm_analysis_imp_sem_axil    #(ai_axil_item, ai_semantic_event_translator)           axil_imp;
    uvm_analysis_imp_sem_axi4    #(ai_axi4_observed_item, ai_semantic_event_translator)  axi4_imp;
    uvm_analysis_imp_sem_compute #(ai_compute_cluster_obs, ai_semantic_event_translator) compute_imp;
    uvm_analysis_port #(ai_semantic_event) ap;

    virtual ai_sys_ctrl_if sys_vif;

    int unsigned     epoch;
    longint unsigned cycle_cnt;
    longint unsigned next_uid;
    bit              reset_prev;
    bit              irq_prev;
    int unsigned     events_emitted;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        axil_imp    = new("axil_imp", this);
        axi4_imp    = new("axi4_imp", this);
        compute_imp = new("compute_imp", this);
        ap          = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        void'(uvm_config_db#(virtual ai_sys_ctrl_if)::get(this, "", "sys_vif", sys_vif));
    endfunction

    protected function void emit(ai_semantic_event ev);
        ev.epoch = epoch;
        ev.cycle = cycle_cnt;
        events_emitted++;
        ap.write(ev);
    endfunction

    task run_phase(uvm_phase phase);
        ai_semantic_event ev;
        if (sys_vif == null) return;
        forever begin
            @(posedge sys_vif.aclk);
            cycle_cnt++;
            if (sys_vif.aresetn === 1'b1) begin
                if (sys_vif.irq !== irq_prev && !$isunknown(sys_vif.irq)) begin
                    ev = ai_semantic_event::type_id::create("sem_irq");
                    ev.kind      = SEM_IRQ;
                    ev.irq_level = sys_vif.irq;
                    emit(ev);
                    irq_prev = sys_vif.irq;
                end
            end else begin
                irq_prev = 1'b0;
            end
        end
    endtask

    function void write_sem_axil(ai_axil_item tr);
        ai_semantic_event ev;
        if (tr == null) return;
        ev = ai_semantic_event::type_id::create("sem_csr");
        ev.kind     = SEM_CSR_ACCESS;
        ev.is_write = tr.is_write;
        ev.addr     = {32'd0, tr.addr};
        ev.data     = tr.is_write ? tr.data : tr.rdata;
        ev.axi_resp = tr.resp;
        emit(ev);

        if (tr.is_write && tr.addr < CIMFORGE_SPAD_BASE &&
            tr.addr[11:0] == 12'h0b0 && tr.data[0] && tr.resp == 2'b00) begin
            ai_semantic_event dev = ai_semantic_event::type_id::create("sem_dma");
            dev.kind     = SEM_DMA_START;
            dev.is_write = tr.data[1]; // 1=store, 0=load
            dev.data     = tr.data;
            emit(dev);
        end
    endfunction

    function void write_sem_axi4(ai_axi4_observed_item tr);
        ai_semantic_event ev;
        if (tr == null) return;
        ev = ai_semantic_event::type_id::create("sem_axi");
        ev.kind     = SEM_AXI_TXN;
        ev.axi_kind = tr.kind;
        ev.axi_id   = tr.id;
        ev.addr     = tr.addr;
        ev.axi_len  = tr.len;
        ev.axi_size = tr.size;
        ev.axi_resp = tr.resp;
        emit(ev);
    endfunction

    function void write_sem_compute(ai_compute_cluster_obs obs);
        ai_semantic_event ev;
        if (obs == null) return;
        if (obs.reset_active) begin
            if (!reset_prev) begin
                epoch++;
                ev = ai_semantic_event::type_id::create("sem_rst");
                ev.kind        = SEM_RESET;
                ev.engine_busy = obs.engine_busy;
                emit(ev);
            end
            reset_prev = 1'b1;
            return;
        end
        reset_prev = 1'b0;

        if (obs.descriptor_done) begin
            ev = ai_semantic_event::type_id::create("sem_desc");
            ev.kind       = SEM_DESC_FETCH;
            ev.task_uid   = next_uid++;
            ev.task_id    = obs.descriptor_task_id;
            ev.opcode     = obs.descriptor_op;
            ev.error_code = obs.descriptor_error ? 4'd7 : 4'd0;
            emit(ev);
        end
        if (obs.launch_valid) begin
            ev = ai_semantic_event::type_id::create("sem_launch");
            ev.kind        = SEM_LAUNCH;
            ev.task_id     = obs.launch_task_id;
            ev.opcode      = obs.launch_op;
            ev.flags       = obs.launch_flags;
            ev.addr        = {32'd0, obs.launch_dst};
            ev.m_size      = obs.launch_m;
            ev.n_size      = obs.launch_n;
            ev.k_or_len    = (obs.launch_op inside {8'h11, 8'h12, 8'h21, 8'h30, 8'h31}) ? obs.launch_k : obs.launch_length;
            ev.shift       = obs.launch_shift;
            ev.activation  = obs.launch_activation;
            ev.bias_enable = obs.launch_bias_enable;
            ev.engine_busy = obs.engine_busy;
            emit(ev);
        end
        if (obs.selected_spad_valid && obs.selected_spad_ready) begin
            ev = ai_semantic_event::type_id::create("sem_spad");
            ev.kind         = obs.selected_spad_write ? SEM_SPAD_WRITE : SEM_SPAD_READ;
            ev.owner_client = obs.request_client;
            ev.addr         = {32'd0, obs.selected_spad_addr};
            ev.data         = obs.selected_spad_wdata;
            ev.is_write     = obs.selected_spad_write;
            emit(ev);
        end
        if (obs.completion_start) begin
            ev = ai_semantic_event::type_id::create("sem_cpl");
            ev.kind        = (obs.completion_error_code != 4'd0) ? SEM_FAULT : SEM_COMPLETION;
            ev.task_id     = obs.completion_task_id;
            ev.error_code  = obs.completion_error_code;
            ev.data        = obs.completion_result;
            ev.engine_busy = obs.engine_busy;
            emit(ev);
        end else if (obs.event_valid && obs.event_error && obs.event_error_code != 4'd0) begin
            ev = ai_semantic_event::type_id::create("sem_fault");
            ev.kind       = SEM_FAULT;
            ev.error_code = obs.event_error_code;
            emit(ev);
        end
    endfunction

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        if (events_emitted > 0) begin
            `uvm_info("SEMANTIC_LAYER_SUMMARY", $sformatf(
                "events_emitted=%0d epochs=%0d", events_emitted, epoch), UVM_LOW)
        end
    endfunction
endclass
