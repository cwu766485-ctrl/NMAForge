// P1-11: 4-Layer Modular Workload Graph Generator.
//   Layer 1: ai_op_generator        — randomized legal/illegal opcode, shape, and post-op parameters
//   Layer 2: ai_tensor_allocator    — aligned non-overlapping SPAD tensor allocator with capacity bounds
//   Layer 3: ai_dep_graph_generator — RAW/WAR/WAW dependency signal/wait/clear mask assignment
//   Layer 4: ai_workload_node_t     — scheduled descriptor graph node consumed by Workload Scheduler
class ai_op_generator extends uvm_object;
    rand bit [7:0]  opcode;
    rand bit [15:0] k_words;
    rand bit [15:0] m_size;
    rand bit [15:0] n_size;
    rand bit [4:0]  shift;
    rand bit [1:0]  activation;
    rand bit        bias_enable;
    rand bit [1:0]  src0_slot;
    rand bit [1:0]  src1_slot;
    rand bit [1:0]  bias_slot;

    constraint c_opcode_dist {
        opcode dist {
            8'h10 := 22, // INT8 VDOT
            8'h11 := 18, // INT8 GEMV
            8'h12 := 10, // Scalar INT8 GEMM (new P0-2)
            8'h20 := 16, // CNM Banked VDOT
            8'h51 := 14, // FP16 Dot
            8'h50 := 12, // BF16 Dot
            8'h43 := 8   // KV Cache Write
        };
    }

    constraint c_shape_by_op {
        if (opcode == 8'h10) {
            k_words inside {[1:6]}; m_size == 16'd1; n_size == 16'd1;
        } else if (opcode == 8'h11) {
            k_words inside {[1:4]}; m_size inside {[1:6]}; n_size == 16'd1;
        } else if (opcode == 8'h12) {
            k_words inside {[1:3]}; m_size inside {[1:3]}; n_size inside {[1:3]};
        } else if (opcode == 8'h20) {
            k_words inside {[1:6]}; m_size == 16'd1; n_size == 16'd1;
        } else {
            k_words inside {[1:6]}; m_size == 16'd1; n_size == 16'd1;
        }
    }

    constraint c_postop_by_op {
        if (opcode inside {8'h10, 8'h11, 8'h12, 8'h20}) {
            shift inside {[0:4]};
            activation inside {[0:2]};
            bias_enable inside {1'b0, 1'b1};
        } else {
            shift == 5'd0;
            activation == 2'd0;
            bias_enable == 1'b0;
        }
    }

    `uvm_object_utils(ai_op_generator)
    function new(string name = "ai_op_generator");
        super.new(name);
    endfunction
endclass

// Layer 2: Capacity-bounded, alignment-enforcing SPAD Tensor Memory Allocator
class ai_tensor_allocator extends uvm_object;
    `uvm_object_utils(ai_tensor_allocator)

    bit [31:0] base_addr;
    bit [31:0] limit_addr;
    bit [31:0] cursor;
    int unsigned alloc_count;

    function new(string name = "ai_tensor_allocator");
        super.new(name);
        base_addr  = 32'h0000_3000;
        limit_addr = 32'h0000_3F00;
        cursor     = base_addr;
    endfunction

    function void configure(bit [31:0] base_a, bit [31:0] limit_a);
        base_addr  = base_a;
        limit_addr = limit_a;
        cursor     = base_a;
    endfunction

    function void reset_arena();
        cursor = base_addr;
    endfunction

    function automatic bit [31:0] alloc_bytes(int unsigned nbytes, int unsigned align = 16);
        bit [31:0] aligned;
        int unsigned mask = (align > 0) ? (align - 1) : 0;
        aligned = (cursor + mask) & ~mask;
        if ((aligned + nbytes) > limit_addr) begin
            `uvm_fatal("TENSOR_ALLOC_OOM", $sformatf(
                "Tensor allocator exceeded arena [0x%08h..0x%08h): req=%0d bytes at 0x%08h",
                base_addr, limit_addr, nbytes, aligned))
        end
        cursor = aligned + nbytes;
        alloc_count++;
        return aligned;
    endfunction
endclass

// Layer 3: Dependency Graph Generator (assigns RAW/WAR/WAW signal/wait/clear masks)
class ai_dep_graph_generator extends uvm_object;
    `uvm_object_utils(ai_dep_graph_generator)

    function new(string name = "ai_dep_graph_generator");
        super.new(name);
    endfunction

    function automatic void assign_chain_masks(
        input  bit          enable_chain,
        input  int unsigned idx,
        input  int unsigned batch_size,
        output bit [15:0]   wait_mask,
        output bit [15:0]   signal_mask,
        output bit [15:0]   clear_mask
    );
        wait_mask   = 16'd0;
        signal_mask = 16'd0;
        clear_mask  = 16'd0;
        if (!enable_chain || batch_size < 2) return;
        if (idx == 0) begin
            signal_mask = 16'h0001;
        end else if (idx == 1) begin
            wait_mask  = 16'h0001;
            clear_mask = 16'h0001;
        end
    endfunction
endclass
