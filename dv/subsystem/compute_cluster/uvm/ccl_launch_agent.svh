typedef uvm_sequencer #(ccl_launch_item) ccl_launch_sequencer;

class ccl_launch_driver extends uvm_driver #(ccl_launch_item);
    `uvm_component_utils(ccl_launch_driver)
    virtual ccl_launch_if vif;
    uvm_analysis_port #(ccl_launch_record) driver_item_ap;
    bit mut_fired = 1'b0;
    function new(string name, uvm_component parent);
        super.new(name, parent);
        driver_item_ap = new("driver_item_ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        if (!uvm_config_db#(virtual ccl_launch_if)::get(this, "", "lif", vif))
            `uvm_fatal("CCL_NOVIF", "ccl_launch_if not set")
    endfunction

    task idle_outputs();
        vif.launch_valid <= 1'b0; vif.core_abort <= 1'b0;
        vif.launch_op <= '0; vif.launch_src0 <= '0; vif.launch_src1 <= '0; vif.launch_dst <= '0;
        vif.launch_length <= '0; vif.launch_m <= '0; vif.launch_n <= '0; vif.launch_k <= '0;
        vif.launch_shift <= '0; vif.launch_activation <= '0; vif.launch_bias_base <= '0;
        vif.launch_bias_enable <= 1'b0; vif.launch_flags <= '0; vif.launch_aux0 <= '0;
        vif.launch_src0_stride <= '0; vif.launch_src1_stride <= '0; vif.launch_dst_stride <= '0;
        vif.launch_instance_count <= 32'd1; vif.watchdog_limit <= '0;
    endtask

    task run_phase(uvm_phase phase);
        idle_outputs();
        vif.aresetn <= 1'b0;
        repeat (10) @(posedge vif.aclk);
        vif.aresetn <= 1'b1;
        repeat (2) @(posedge vif.aclk);
        forever begin
            ccl_launch_item it;
            seq_item_port.get_next_item(it);
            driver_item_ap.write(ccl_launch_record::from_item(it));
            drive(it);
            seq_item_port.item_done();
        end
    endtask

    task drive(ccl_launch_item it);
        int unsigned guard = 0;
        // wait until no engine is starting work; the engine of this op must be idle
        @(vif.drv_cb);
        vif.drv_cb.launch_op <= (stim_mut_id == "M02" && !mut_fired) ? (it.op ^ 8'h01) : it.op;
        vif.drv_cb.launch_src0 <= (stim_mut_id == "M01" && !mut_fired) ? it.src1 : it.src0;
        vif.drv_cb.launch_src1 <= (stim_mut_id == "M01" && !mut_fired) ? it.src0 : it.src1;
        vif.drv_cb.launch_dst <= (stim_mut_id == "M04" && !mut_fired) ? (it.dst + 32'h4) : it.dst;
        vif.drv_cb.launch_length <= it.length;
        vif.drv_cb.launch_m <= (mut_id == "MUT01" && !mut_fired) ? ((it.m == it.n) ? (it.n ^ 16'h1) : it.n) : it.m;
        vif.drv_cb.launch_n <= it.n; vif.drv_cb.launch_k <= it.k;
        vif.drv_cb.launch_shift <= (stim_mut_id == "M03" && !mut_fired) ? (it.shift ^ 5'h01) : it.shift; vif.drv_cb.launch_activation <= it.activation;
        vif.drv_cb.launch_bias_base <= it.bias_base; vif.drv_cb.launch_bias_enable <= it.bias_enable;
        vif.drv_cb.launch_flags <= it.flags; vif.drv_cb.launch_aux0 <= it.aux0;
        vif.drv_cb.launch_src0_stride <= it.src0_stride; vif.drv_cb.launch_src1_stride <= it.src1_stride;
        vif.drv_cb.launch_dst_stride <= it.dst_stride;
        vif.drv_cb.launch_instance_count <= it.instance_count;
        vif.drv_cb.watchdog_limit <= (mut_id == "MUT11" && !mut_fired && it.watchdog != 0) ? 32'd0 : it.watchdog;
        @(vif.drv_cb);
        while (|(vif.drv_cb.engine_busy & engine_mask(it.op))) begin
            @(vif.drv_cb);
            if (++guard > 1_000_000) `uvm_fatal("CCL_DRV", "target engine never became idle")
        end
        if ((mut_id == "MUT02" || stim_mut_id == "M05") && !mut_fired) begin
            mut_fired = 1'b1;
            return;
        end
        vif.drv_cb.launch_valid <= 1'b1;
        if (it.abort_same_edge) vif.drv_cb.core_abort <= 1'b1;
        @(vif.drv_cb);
        vif.drv_cb.launch_valid <= 1'b0;
        if (it.abort_same_edge) vif.drv_cb.core_abort <= 1'b0;
        if (mut_id == "MUT01" || (mut_id == "MUT11" && it.watchdog != 0) ||
            stim_mut_id inside {"M01", "M02", "M03", "M04"}) mut_fired = 1'b1;
        if ((mut_id == "MUT03" || stim_mut_id == "M06") && !mut_fired) begin
            mut_fired = 1'b1;
            @(vif.drv_cb);
            vif.drv_cb.launch_valid <= 1'b1;
            @(vif.drv_cb);
            vif.drv_cb.launch_valid <= 1'b0;
        end
        // TP13: engines must use the fields latched at start, not live ones
        if (scramble_fields) begin
            vif.drv_cb.launch_op <= 8'($urandom); vif.drv_cb.launch_src0 <= $urandom;
            vif.drv_cb.launch_src1 <= $urandom; vif.drv_cb.launch_dst <= $urandom;
            vif.drv_cb.launch_length <= 16'($urandom); vif.drv_cb.launch_m <= 16'($urandom);
            vif.drv_cb.launch_n <= 16'($urandom); vif.drv_cb.launch_k <= 16'($urandom);
            vif.drv_cb.launch_shift <= 5'($urandom); vif.drv_cb.launch_activation <= 2'($urandom);
            vif.drv_cb.launch_bias_base <= $urandom; vif.drv_cb.launch_bias_enable <= 1'($urandom);
            vif.drv_cb.launch_flags <= 8'($urandom); vif.drv_cb.launch_aux0 <= $urandom;
            vif.drv_cb.launch_src0_stride <= $urandom; vif.drv_cb.launch_src1_stride <= $urandom;
            vif.drv_cb.launch_dst_stride <= $urandom; vif.drv_cb.launch_instance_count <= $urandom;
            vif.drv_cb.watchdog_limit <= $urandom;
        end
        if (it.reset_after != 0) begin
            repeat (it.reset_after) @(vif.drv_cb);
            vif.aresetn <= 1'b0;
            repeat (it.reset_cycles) @(posedge vif.aclk);
            vif.aresetn <= 1'b1;
            repeat (2) @(posedge vif.aclk);
            return;
        end
        if (it.abort_after != 0) begin
            repeat (it.abort_after) @(vif.drv_cb);
            vif.drv_cb.core_abort <= 1'b1;
            @(vif.drv_cb);
            vif.drv_cb.core_abort <= 1'b0;
        end
        if (it.wait_done) begin
            guard = 0;
            @(vif.drv_cb);
            while (|(vif.drv_cb.engine_busy & engine_mask(it.op))) begin
                @(vif.drv_cb);
                if (++guard > 5_000_000) `uvm_fatal("CCL_DRV", $sformatf("op 0x%02h did not finish", it.op))
            end
            repeat (2) @(vif.drv_cb);
        end
    endtask
endclass

class ccl_monitor extends uvm_monitor;
    `uvm_component_utils(ccl_monitor)
    virtual ccl_launch_if vif;
    uvm_analysis_port #(ccl_launch_item)   launch_ap;
    uvm_analysis_port #(ccl_launch_record) attempt_ap;
    uvm_analysis_port #(ccl_done_item)     done_ap;
    uvm_analysis_port #(ccl_done_item)     abort_ap;   // engine index -1: abort pulse
    uvm_analysis_port #(ccl_done_item)     reset_ap;   // aresetn asserted
    bit prev_resetn = 1'b0;
    function new(string name, uvm_component parent);
        super.new(name, parent);
        launch_ap  = new("launch_ap", this);
        attempt_ap = new("attempt_ap", this);
        done_ap    = new("done_ap", this);
        abort_ap   = new("abort_ap", this);
        reset_ap   = new("reset_ap", this);
    endfunction
    function void build_phase(uvm_phase phase);
        if (!uvm_config_db#(virtual ccl_launch_if)::get(this, "", "lif", vif))
            `uvm_fatal("CCL_NOVIF", "ccl_launch_if not set")
    endfunction

    task run_phase(uvm_phase phase);
        forever begin
            @(vif.mon_cb);
            if (prev_resetn && !vif.mon_cb.aresetn) begin
                ccl_done_item r = ccl_done_item::type_id::create("reset");
                r.engine = -2; r.done_time = $time; r.edge_n = ccl_mem_pkg::edge_count;
                reset_ap.write(r);
                if (mut_id == "MUT12") begin
                    ccl_done_item stale = ccl_done_item::type_id::create("mut12_stale_done");
                    stale.engine = 0; stale.error = 1'b0; stale.error_code = 4'd0;
                    stale.done_time = $time; stale.edge_n = ccl_mem_pkg::edge_count;
                    done_ap.write(stale);
                end
            end
            prev_resetn = vif.mon_cb.aresetn;
            if (!vif.mon_cb.aresetn) continue;
            if (vif.mon_cb.core_abort) begin
                ccl_done_item a = ccl_done_item::type_id::create("abort");
                a.engine = -1; a.done_time = $time;
                a.edge_n = ccl_mem_pkg::edge_count; a.busy = vif.mon_cb.engine_busy;
                abort_ap.write(a);
            end
            for (int e = 0; e < 7; e++) if (vif.mon_cb.engine_done[e]) begin
                ccl_done_item d = ccl_done_item::type_id::create("done");
                d.engine = e;
                d.error = vif.mon_cb.engine_error[e];
                d.error_code = vif.mon_cb.engine_error_code[e*4 +: 4];
                d.result = vif.mon_cb.engine_result[e*32 +: 32];
                d.cycles = vif.mon_cb.engine_cycle_count[e*32 +: 32];
                d.elements = vif.mon_cb.engine_element_count[e*32 +: 32];
                d.done_time = $time;
                d.edge_n = ccl_mem_pkg::edge_count;
                done_ap.write(d);
            end
            if (vif.mon_cb.launch_valid) begin
                ccl_launch_record rec = ccl_launch_record::type_id::create("attempt");
                rec.op             = vif.mon_cb.launch_op;
                rec.src0           = vif.mon_cb.launch_src0;
                rec.src1           = vif.mon_cb.launch_src1;
                rec.dst            = vif.mon_cb.launch_dst;
                rec.length         = vif.mon_cb.launch_length;
                rec.m              = vif.mon_cb.launch_m;
                rec.n              = vif.mon_cb.launch_n;
                rec.k              = vif.mon_cb.launch_k;
                rec.shift          = vif.mon_cb.launch_shift;
                rec.activation     = vif.mon_cb.launch_activation;
                rec.bias_base      = vif.mon_cb.launch_bias_base;
                rec.bias_enable    = vif.mon_cb.launch_bias_enable;
                rec.flags          = vif.mon_cb.launch_flags;
                rec.aux0           = vif.mon_cb.launch_aux0;
                rec.src0_stride    = vif.mon_cb.launch_src0_stride;
                rec.src1_stride    = vif.mon_cb.launch_src1_stride;
                rec.dst_stride     = vif.mon_cb.launch_dst_stride;
                rec.instance_count = vif.mon_cb.launch_instance_count;
                rec.watchdog       = vif.mon_cb.watchdog_limit;
                rec.core_start     = vif.mon_cb.core_start;
                rec.engine         = -1;
                for (int e = 0; e < 7; e++) if (vif.mon_cb.start_engine[e]) rec.engine = e;
                rec.event_time     = $time;
                attempt_ap.write(rec);
            end
            if (vif.mon_cb.core_start) begin
                ccl_launch_item it = ccl_launch_item::type_id::create("launch");
                it.op = vif.mon_cb.launch_op;
                it.src0 = vif.mon_cb.launch_src0; it.src1 = vif.mon_cb.launch_src1;
                it.dst = vif.mon_cb.launch_dst; it.length = vif.mon_cb.launch_length;
                it.m = vif.mon_cb.launch_m; it.n = vif.mon_cb.launch_n; it.k = vif.mon_cb.launch_k;
                it.shift = vif.mon_cb.launch_shift; it.activation = vif.mon_cb.launch_activation;
                it.bias_base = vif.mon_cb.launch_bias_base; it.bias_enable = vif.mon_cb.launch_bias_enable;
                it.flags = vif.mon_cb.launch_flags; it.aux0 = vif.mon_cb.launch_aux0;
                it.src0_stride = vif.mon_cb.launch_src0_stride;
                it.src1_stride = vif.mon_cb.launch_src1_stride;
                it.dst_stride = vif.mon_cb.launch_dst_stride;
                it.instance_count = vif.mon_cb.launch_instance_count;
                it.watchdog = vif.mon_cb.watchdog_limit;
                it.engine = -1;
                for (int e = 0; e < 7; e++) if (vif.mon_cb.start_engine[e]) it.engine = e;
                it.start_time = $time;
                launch_ap.write(it);
            end
        end
    endtask
endclass

class ccl_launch_agent extends uvm_agent;
    `uvm_component_utils(ccl_launch_agent)
    ccl_launch_sequencer sqr;
    ccl_launch_driver    drv;
    ccl_monitor          mon;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
        sqr = ccl_launch_sequencer::type_id::create("sqr", this);
        drv = ccl_launch_driver::type_id::create("drv", this);
        mon = ccl_monitor::type_id::create("mon", this);
    endfunction
    function void connect_phase(uvm_phase phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction
endclass
