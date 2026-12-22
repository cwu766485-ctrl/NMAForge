from pathlib import Path
import sys,shutil
out=Path(sys.argv[1])
def change(p,a,b):
    p=Path(p);s=p.read_text();assert a in s,(p,a);p.write_text(s.replace(a,b,1))
for name in ['ai_tensor_sfu_core.v','ai_tensor_sfu_stream.v']:
    shutil.copyfile(out/'module_src'/name,Path('rtl/compute/sfu')/name)
for p in ['rtl/control/descriptor/ai_accel_opcode_decode.v','rtl/control/descriptor/ai_descriptor_validator.v']:
    change(p,"(op >= 8'h32) && (op <= 8'h3b);","(op >= 8'h32) && (op <= 8'h3b)\n`ifdef AI_ENABLE_SFU_GELU_RQ\n                          || (op == 8'h3c)\n`endif\n                          ;")
p='rtl/control/descriptor/ai_descriptor_validator.v'
change(p,"((op >= 8'h30) && (op <= 8'h3b)) ||","((op >= 8'h30) && (op <= 8'h3b)) ||\n`ifdef AI_ENABLE_SFU_GELU_RQ\n                      (op == 8'h3c) ||\n`endif")
change(p,'    assign descriptor_invalid =','''    wire [32:0] fusion_s_end = {1'b0,src0} + ({17'd0,length} << 2);
    wire [32:0] fusion_d_end = {1'b0,dst} + {17'd0,length};
    wire fusion_fields_valid = (op != 8'h3c) ||
        ((version == 8'd7) && (flags == 8'h90) && !bias_enable &&
         (src1 == 0) && (bias_base == 0) && (m_size == 1) && (n_size == 1) &&
         (length >= 4) && (length <= 1024) && (length[1:0] == 0) &&
         (activation == 0) && (aux0 == 0) && (src0_stride == 0) &&
         (src1_stride == 0) && (dst_stride == 0) &&
         (batch_count == 0) && (head_count == 0) &&
         (fusion_s_end <= 33'd524288) && (fusion_d_end <= 33'd524288) &&
         ((fusion_s_end <= {1'b0,dst}) || (fusion_d_end <= {1'b0,src0})));
    assign descriptor_invalid = !fusion_fields_valid ||''')
p='rtl/control/queue/ai_parallel_compute_dispatcher.v'
change(p,"else if (op >= 8'h32 && op <= 8'h3b) engine_for_op = 3'd4;",'''else if (op >= 8'h32 && op <= 8'h3b) engine_for_op = 3'd4;
`ifdef AI_ENABLE_SFU_GELU_RQ
            else if (op == 8'h3c) engine_for_op = 3'd4;
`endif''')
p='rtl/control/axi_lite/ai_accel_regs.v'
change(p,"CAP2:reg_rsp_rdata={20'd0, (ENABLE_CNM != 0), 11'h7ff};",'''CAP2:reg_rsp_rdata={
`ifdef AI_ENABLE_SFU_GELU_RQ
            19'd0, 1'b1,
`else
            20'd0,
`endif
            (ENABLE_CNM != 0), 11'h7ff};''')
# Independent reference composition: call existing two predictors, preserving all existing branches.
p='dv/uvm/env/model/ai_golden_model_registry.svh'
change(p,"            8'h36, 8'h37, 8'h38, 8'h39:",'''            8'h36, 8'h37, 8'h38, 8'h39,
            8'h3c:''')
change(p,"            8'h36: begin",'''            8'h3c: begin
                bit [7:0] local_mem[longint unsigned];
                ai_expected_result gelu;
                longint unsigned pos;
                for (int i = 0; i < 4*int'(length); i++) begin
                    pos = longint'(src0)+i;
                    if(mem.exists(pos)) local_mem[pos]=mem[pos];
                end
                gelu=predict_sfu_activation(local_mem,task_id,0,src0,src0,length,0);
                if(!gelu.supported) return gelu;
                foreach(gelu.expected_writes[i]) begin
                    for(int j=0;j<4;j++)
                        local_mem[longint'(gelu.expected_writes[i].addr)+j] =
                            gelu.expected_writes[i].data[j*8+:8];
                end
                return predict_sfu_byte_mode(local_mem,task_id,8'h36,src0,0,dst,
                    length,m_size,n_size,shift,flags);
            end
            8'h36: begin''')
p='dv/uvm/env/scoreboard/ai_compute_cluster_scoreboard.svh'
change(p,"8'h36, 8'h37, 8'h38, 8'h39:","8'h36, 8'h37, 8'h38, 8'h39, 8'h3c:")
p='dv/uvm/env/model/ai_descriptor_predictor.svh'
change(p,"8'h40, 8'h41, 8'h42, 8'h43, 8'h44,",'''`ifdef AI_ENABLE_SFU_GELU_RQ
            8'h3c,
`endif
            8'h40, 8'h41, 8'h42, 8'h43, 8'h44,''')
# Independent ABI legality expansion, only for the experimental code.
p='dv/uvm/env/model/ai_descriptor_predictor.svh'
change(p, "        return exp;\n    endfunction\n\n    protected function void enqueue_decoded", """        if (exp.legal && exp.opcode == 8'h3c &&
            (exp.version != 7 || exp.flags != 8'h90 || exp.src1 != 0 ||
             exp.bias_base != 0 || exp.m_size != 1 || exp.n_size != 1 ||
             exp.k_or_len < 4 || exp.k_or_len > 1024 || exp.k_or_len % 4 != 0 ||
             exp.activation != 0 || exp.aux0 != 0 || exp.src0_stride != 0 ||
             exp.src1_stride != 0 || exp.dst_stride != 0 || exp.batch_count != 0 ||
             exp.head_count != 0 ||
             longint'(exp.src0)+4*longint'(exp.k_or_len)>524288 ||
             longint'(exp.dst)+longint'(exp.k_or_len)>524288 ||
             !(longint'(exp.src0)+4*longint'(exp.k_or_len)<=longint'(exp.dst) ||
               longint'(exp.dst)+longint'(exp.k_or_len)<=longint'(exp.src0)))) begin
            exp.legal=0;
            exp.expected_error_code=7;
            exp.illegal_reason="FUSION_FIELDS";
        end
        return exp;
    endfunction

    protected function void enqueue_decoded""")
# Experiment ABI bits outside the existing allocated range.
change('sw/include/nma_regs.h', '#define NMA_CAP2_BANKED_CNM        (1u << 11)', '#define NMA_CAP2_BANKED_CNM        (1u << 11)\n#define NMA_CAP2_EXPERIMENT_GELU_RQ (1u << 12)')
change('sw/include/nma_regs.h', '#define NMA_OP_FFN               0x42u', '#define NMA_OP_EXPERIMENT_GELU_RQ 0x3cu\n#define NMA_OP_FFN               0x42u')
# Runtime explicitly selects fusion only for verified eligible post-op tile, default disabled.
p='sw/operators/nma_ops_matrix.c'
change(p,'                int batched=gelu&&nma_r4_batch_enabled();','''                int fused=gelu&&getenv("NMA_R4_FUSE")&&
                    (rt->dev->caps.cap2 & NMA_CAP2_EXPERIMENT_GELU_RQ)&&((tm*tn)%4u==0);
                if(fused){
                    nma_desc_init_compute(&d,NMA_OP_EXPERIMENT_GELU_RQ,0,cc,0,0,qslot,
                        1,1,(uint16_t)(tm*tn),NMA_DESC_F_PACK_I8|NMA_DESC_F_SFU_LUT_OR_RND,
                        req_shift,0,0,0,0,0,0,0,0,0,0);
                    st=nma_rt_submit_wait(rt,&d,1);
                    if(st==NMA_OK)st=nma_rt_read_from_spad(rt,qslot,q,tm*tn);
                    if(st!=NMA_OK)goto done;
                    for(r=0;r<tm;r++)
                        memcpy(post+(size_t)(mi*16u+r)*n+ni*16u,q+r*tn,tn);
                    rt->stats.intermediate_bytes_saved+=(uint64_t)tm*tn*16u;
                    rt->stats.hw_ops+=2u;
                    printf("[R4_FFN] effective=fused cc=%u q=%u len=%u shift=%u\\n",cc,qslot,tm*tn,req_shift);
                    continue;
                }
                int batched=gelu&&nma_r4_batch_enabled();''')

change(p, "            if(strategy==7u){", """            if(getenv("NMA_R4_FUSE") && (rt->dev->caps.cap2 & NMA_CAP2_EXPERIMENT_GELU_RQ)){
                nma_desc_t fused[2];
                for(slot=0;slot<group;slot++){
                    uint32_t index=ti+slot;
                    uint32_t tm=m-(index/nt)*16u<16u?m-(index/nt)*16u:16u;
                    uint32_t tn=n-(index%nt)*16u<16u?n-(index%nt)*16u:16u;
                    nma_desc_init_compute(fused+slot,NMA_OP_EXPERIMENT_GELU_RQ,0,sp_c+index*C_TILE_BYTES,0,0,sp_q+slot*TILE_BYTES,
                        1,1,(uint16_t)(tm*tn),NMA_DESC_F_PACK_I8|NMA_DESC_F_SFU_LUT_OR_RND,
                        req_shift,0,0,0,0,0,0,0,0,0,0);
                }
                st=nma_rt_submit_wait(rt,fused,2);
                printf("[R4_FFN_GROUP_FUSED] tiles=2\\n");
            }else if(strategy==7u){""")
p=Path('dv/system/sw_validation/tests/c/sw_val_phase6_models.c')
p.write_text(p.read_text()+'\n'+Path('research/v2.2/r4/fusion_direct.inc').read_text())
change('dv/system/sw_validation/dpi/nma_sw_dpi_bridge.c','    if (strcmp(test_name, "r4_ln") == 0) {','''    if (strcmp(test_name, "r4_fusion") == 0) {
        extern int sw_val_run_r4_fusion(nma_dev_t *,uint32_t,uint32_t);
        status=sw_val_run_r4_fusion(&dev,seed,case_id);
    } else if (strcmp(test_name, "r4_ln") == 0) {''')
p=Path('dv/system/sw_validation/tests/c/sw_val_phase6_models.c')
p.write_text(p.read_text()+'\n'+Path('research/v2.2/r4/weight_lifecycle.inc').read_text())
change('dv/system/sw_validation/dpi/nma_sw_dpi_bridge.c','    if (strcmp(test_name, "r4_fusion") == 0) {','''    if (strcmp(test_name, "r4_weight_life") == 0) {
        extern int sw_val_run_r4_weight_life(nma_dev_t *,uint32_t,uint32_t);
        status=sw_val_run_r4_weight_life(&dev,seed,case_id);
    } else if (strcmp(test_name, "r4_fusion") == 0) {''')
