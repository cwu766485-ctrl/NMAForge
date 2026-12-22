`timescale 1ns/1ps
module tb_fusion;
reg clk=0, resetn=0,start=0,abort=0;
always #5 clk=~clk;
reg [7:0] op=0;
reg [31:0] src=0,dst=32'h4000,src1=0;
reg [15:0] len=256;
reg [4:0] shift=0;
reg pack=0,act=0,stall=0;
reg [31:0] watchdog=0;
reg [1:0] inject=0;
reg [31:0] inj_read=0;
wire valid,wr,ready,mem_ready,rv,parity,prot,busy,done,error;
reg block_last=0;
wire [31:0] addr,wdata,rdata,cycles,elements,result;
assign ready=mem_ready && !(block_last && wr && addr==dst+len-4);
wire [3:0] code;
ai_tensor_sfu_core #(.ENABLE_SFU_GELU_RQ(
`ifdef R4_OFF
0
`else
1
`endif
)) dut(
.clk(clk),.resetn(resetn),.start(start),.abort(abort),.op_mode(op),
.src0_base(src),.src1_base(src1),.beta_base(32'd0),.beta_enable(1'b0),
.pack_enable(pack),.pack_tile_a(1'b0),.act_flag(act),.input_tile_a(1'b0),.src0_stride(0),
.dst_base(dst),.length(len),.m_size(16'd1),.n_size(16'd1),.scale_shift(shift),.epsilon(0),.watchdog_limit(watchdog),
.spad_valid(valid),.spad_write(wr),.spad_addr(addr),.spad_wdata(wdata),.spad_ready(ready),
.spad_rsp_valid(rv),.spad_rdata(rdata),.spad_parity_error(parity),.spad_protection_error(prot),
.busy(busy),.done(done),.error(error),.error_code(code),.result(result),.cycle_count(cycles),.element_count(elements));
sfu_equiv_spad mem(clk,resetn,valid && !(block_last && wr && addr==dst+len-4),wr,addr,wdata,mem_ready,rv,rdata,parity,prot,inject,inj_read,stall);
integer reads=0,writes=0,rsp=0,water=0;
always @(posedge clk) if(resetn)begin
 if(valid&&ready)begin
   if(op==8'h3c)begin
     if(wr && addr!==dst+4*writes)$fatal(1,"fused write order");
     if(!wr && addr!==src+4*reads)$fatal(1,"fused read order");
   end
   if(wr)writes++;else reads++;
 end
 if(rv)rsp++;
 if(dut.stream_u.fifo_count_r>water)water=dut.stream_u.fifo_count_r;
end
reg held=0,held_w;reg [31:0] held_a,held_d;
always @(posedge clk) if(resetn)begin
 if(held&&busy&&!abort&&!dut.stream_u.error_pending_r&&!dut.stream_u.draining)
  if(!valid||wr!==held_w||addr!==held_a||(wr&&wdata!==held_d))$fatal(1,"held request changed");
 held=valid&&!ready;held_w=wr;held_a=addr;held_d=wdata;
end else held=0;
task automatic launch(input [7:0] operation,input [31:0] a,b,input bit p,q,input integer expected);
 integer timeout;
 begin
  @(negedge clk);op=operation;src=a;dst=b;pack=p;act=q;reads=0;writes=0;rsp=0;water=0;start=1;
  @(negedge clk);start=0;
  timeout=0;
  while(!done&&timeout<20000)begin @(negedge clk);timeout++;end
  if(!done||error!=(expected!=0)||(expected!=0&&code!=expected))$fatal(1,"finish op=%h err=%b code=%d expected=%d",op,error,code,expected);
  if(!error && (reads!=rsp||elements!=len))$fatal(1,"conservation reads=%d rsp=%d elements=%d",reads,rsp,elements);
  @(negedge clk);
 end
endtask
integer fd,rc,cases,c,i,s,old_ticks,new_ticks,old_reads,old_writes;
reg [31:0] vals[0:1023];reg [7:0] ex[0:1023];reg [1023:0] path;
initial begin
 if(!$value$plusargs("VECTORS=%s",path))$fatal(1,"missing vectors");
 fd=$fopen(path,"r");rc=$fscanf(fd,"%d",cases);
 repeat(3)@(negedge clk);resetn=1;
`ifdef R4_OFF
 len=4;shift=2;
 launch(8'h3c,0,'h3000,1,1,2);
 if(reads||writes)$fatal(1,"disabled changed legal code");
 $display("FUSION_DISABLED_PASS zero_io");$finish;
`endif
 if($test$plusargs("FAULT_ONLY"))cases=1;
 for(c=0;c<cases;c++)begin
   rc=$fscanf(fd,"%d",s);shift=s;len=256;stall=(c%7==1);
   for(i=0;i<256;i++)begin
      rc=$fscanf(fd,"%h %h",vals[i],ex[i]);mem.memory[i]=vals[i];
   end
   launch(8'h35,0,32'h1000,0,0,0);
   old_ticks=cycles;old_reads=reads;old_writes=writes;
   launch(8'h36,32'h1000,32'h2000,1,1,0);
   old_ticks+=cycles;old_reads+=reads;old_writes+=writes;
   launch(8'h3c,0,32'h3000,1,1,0);new_ticks=cycles;
   if(reads!=256||writes!=64||old_reads!=512||old_writes!=320)$fatal(1,"traffic");
   for(i=0;i<256;i++)begin
      if(mem.memory['h800+i/4][(i%4)*8+:8]!==ex[i]||
         mem.memory['hc00+i/4][(i%4)*8+:8]!==ex[i])$fatal(1,"word c=%d i=%d shift=%d",c,i,s);
   end
   if(c%56==0)$display("FUSION_CASE shift=%0d stall=%0d old=%0d new=%0d read=%0d write=%0d fifo=%0d",s,stall,old_ticks,new_ticks,reads,writes,water);
   if(!stall&&new_ticks*10>old_ticks*9)$fatal(1,"performance gate");
 end
 stall=0;shift=2;len=4;
 for(i=0;i<4;i++)mem.memory[i]=i*2;
 launch(8'h3c,0,32'h3000,1,1,0);
 if(reads!=4||writes!=1)$fatal(1,"short length");
 // Existing LUT path first rounds input; 2 and 4 map to the same index.
 if(mem.memory['hc00][15:8]!==8'd0||mem.memory['hc00][23:16]!==8'd1)$fatal(1,"counterexample exact");
 src1='h4000;
 for(i=0;i<64;i++)mem.memory['h1000+i]=32'h07070707;
 launch(8'h35,0,'h2000,1,1,0);
 if(mem.memory['h800][15:8]!==mem.memory['h800][23:16])$fatal(1,"LUT collision");
 $display("FUSION_LUT_COUNTEREXAMPLE_PASS x2_x4 shift2 exact=0,1 lut_equal");
 src1=0;
 len=1024;for(i=0;i<1024;i++)mem.memory[i]=0;
 launch(8'h3c,0,32'h3000,1,1,0);
 if(reads!=1024||writes!=256)$fatal(1,"max length");
 for(i=0;i<6;i++)begin
 case(i)0:len=0;1:len=1;2:len=3;3:len=255;4:len=257;5:len=1025;endcase
 launch(8'h3c,0,32'h3000,1,1,1);
 if(reads||writes)$fatal(1,"illegal writes");
 end
 len=256;launch(8'h3c,0,0,1,1,1);
 if(reads||writes)$fatal(1,"alias");
 launch(8'h3c,32'hffff_fffc,32'h3000,1,1,1);
 if(reads||writes)$fatal(1,"wrap");
 inject=1;inj_read=mem.read_index+7;
 launch(8'h3c,0,32'h3000,1,1,5);
 inject=0;launch(8'h3c,0,32'h3000,1,1,0);
 inject=2;inj_read=mem.read_index+7;
 launch(8'h3c,0,32'h3000,1,1,6);
 inject=0;launch(8'h3c,0,32'h3000,1,1,0);
 $display("FUSION_PROT_PASS");
 watchdog=30;launch(8'h3c,0,32'h3000,1,1,4);watchdog=0;
 launch(8'h3c,0,32'h3000,1,1,0);
 // Legal abort with half pack and real outstanding responses.
 @(negedge clk);op=8'h3c;src=0;dst='h3000;len=256;pack=1;act=1;reads=0;writes=0;rsp=0;start=1;
 @(negedge clk);start=0;
 wait(dut.stream_u.ew_elem_r[1:0]==2 && dut.stream_u.outstanding_r!=0);
 @(negedge clk);abort=1;
 @(negedge clk);abort=0;
 wait(done);@(negedge clk);if(!error||code!=3)$fatal(1,"abort err=%b code=%d",error,code);
 @(negedge clk); launch(8'h3c,0,'h3000,1,1,0);
 $display("FUSION_ABORT_PASS partial_pack outstanding");
 // Explicit final word stall, then release and assert no premature done.
 block_last=1;
 fork
   begin launch(8'h3c,0,'h3000,1,1,0);end
   begin wait(valid&&wr&&addr=='h30fc);repeat(12) begin @(negedge clk);if(done||!valid||ready)$fatal(1,"early done");end
     block_last=0;end
 join
 if(writes!=64)$fatal(1,"last word lost");
 $display("FUSION_LAST_STALL_PASS");
 // Reset with live read responses and a partially filled pack.
 @(negedge clk);reads=0;writes=0;rsp=0;start=1;
 @(negedge clk);start=0;
 wait(dut.stream_u.ew_elem_r[1:0]==2 && dut.stream_u.outstanding_r!=0);
 @(negedge clk);resetn=0;repeat(3)@(negedge clk);resetn=1;
 launch(8'h3c,0,'h3000,1,1,0);
 if(writes!=64)$fatal(1,"reset recovery");
 $display("FUSION_RESET_PASS partial_pack outstanding");
 $display("FUSION_PASS cases=%0d",cases);$finish;
end
endmodule
