// Based on the course template core_tb.v (prof. Mingu Kang @VVIP Lab, UCSD ECE).
// Part 1: squeezed VGG16 layer features[27] (8 in-ch, 8 out-ch, 3x3, 4x4 fmap padded to 6x6) on an 8x8 array.
// Stages:
//   1. L1 (xmem) load: activations (36 words) and, per kij, weights (8 words)
//   2. L0 load of weights -> 3. kernel load into PEs
//   4. L0 load of activations -> 5. execution
//   6. OFIFO -> psum SRAM (pmem)
// +alpha (WINDOW=1, default): a kernel position only uses the 4x4 window of the padded input that
//   starts at (ky, kx), so each pass streams those 16 vectors instead of all 36. -DWINDOW=0 = all 36.
//   7. SFU accumulation -> pmem[1024+onij]   8. SFU ReLU -> pmem[1536+onij]
// POWER_VCD: 10 ns clock (100 MHz, as in corelet.sdc) and a VCD of corelet only, for Quartus power analysis
`ifdef POWER_VCD
`timescale 10ns/1ns
`else
`timescale 1ns/1ps
`endif

module core_tb;

parameter bw       = 4;
parameter psum_bw  = 16;
parameter len_kij  = 9;
parameter len_onij = 16;
parameter col      = 8;
parameter row      = 8;
parameter len_nij  = 36;
parameter inst_bw  = 37;
parameter len_k    = 3;    // kernel width / height
parameter len_o    = 4;    // output feature map width / height
parameter len_p    = 6;    // padded input width / height

parameter ACC_BASE  = 1024;   // accumulated psum region in pmem
parameter RELU_BASE = 1536;   // ReLU output region in pmem

reg clk = 0;
reg reset = 1;

wire [inst_bw-1:0] inst_q;

reg [bw*row-1:0] D_xmem_q = 0;
reg CEN_xmem = 1, WEN_xmem = 1;  reg [10:0] A_xmem = 0;
reg CEN_xmem_q = 1, WEN_xmem_q = 1;  reg [10:0] A_xmem_q = 0;
reg CEN_pmem = 1, WEN_pmem = 1;  reg [10:0] A_pmem = 0;
reg CEN_pmem_q = 1, WEN_pmem_q = 1;  reg [10:0] A_pmem_q = 0;
reg ofifo_rd_q = 0, ififo_wr_q = 0, ififo_rd_q = 0, l0_rd_q = 0, l0_wr_q = 0;
reg execute_q = 0, load_q = 0, acc_q = 0;
reg sfu_wb_q = 0, relu_en_q = 0, acc_clr_q = 0;

reg [bw*row-1:0] D_xmem;
reg [psum_bw*col-1:0] answer;
reg ofifo_rd, ififo_wr, ififo_rd, l0_rd, l0_wr, execute, load, acc;
reg sfu_wb, relu_en, acc_clr;
reg [8*40:1] w_file_name;
wire ofifo_valid;
wire [col*psum_bw-1:0] sfp_out;

integer x_file, x_scan_file;
integer w_file, w_scan_file;
integer acc_file, acc_scan_file;
integer out_file, out_scan_file;
integer captured_data;
integer t, i, j, kij;
integer error, n_checked;
integer cycle, stage_start;
// +alpha: pruned-kij skipping and switching statistics
`ifndef ZG
`define ZG 1
`endif
`ifndef WINDOW
`define WINDOW 1
`endif
parameter len_pass = (`WINDOW != 0) ? len_onij : len_nij;   // vectors streamed per kij
integer kij_file, kij_scan_file, n_active;
reg kij_active [0:len_kij-1];
reg [31:0] kij_flag;
reg stats_on = 0;
integer tg_areg = 0, tg_amul = 0, tg_prod = 0, tg_out = 0, n_mac_slots = 0, n_zero_ops = 0;
reg [10:0] acc_addr [0:len_onij*len_kij-1];

assign inst_q[36]    = acc_clr_q;
assign inst_q[35]    = relu_en_q;
assign inst_q[34]    = sfu_wb_q;
assign inst_q[33]    = acc_q;
assign inst_q[32]    = CEN_pmem_q;
assign inst_q[31]    = WEN_pmem_q;
assign inst_q[30:20] = A_pmem_q;
assign inst_q[19]    = CEN_xmem_q;
assign inst_q[18]    = WEN_xmem_q;
assign inst_q[17:7]  = A_xmem_q;
assign inst_q[6]     = ofifo_rd_q;
assign inst_q[5]     = ififo_wr_q;
assign inst_q[4]     = ififo_rd_q;
assign inst_q[3]     = l0_rd_q;
assign inst_q[2]     = l0_wr_q;
assign inst_q[1]     = execute_q;
assign inst_q[0]     = load_q;

core #(.bw(bw), .psum_bw(psum_bw), .col(col), .row(row), .inst_bw(inst_bw), .ZERO_GATE(`ZG)) core_instance (
  .clk(clk),
  .inst(inst_q),
  .ofifo_valid(ofifo_valid),
  .D_xmem(D_xmem_q),
  .sfp_out(sfp_out),
  .reset(reset));

// one clock: inputs are changed while clk is low, then a rising edge
task tick; begin #0.5 clk = 1'b1; #0.5 clk = 1'b0; end endtask
task idle(input integer n); integer m; begin for (m=0; m<n; m=m+1) tick; end endtask
task skip_header(input integer fd); begin
  x_scan_file = $fscanf(fd, "%s", captured_data);
  x_scan_file = $fscanf(fd, "%s", captured_data);
  x_scan_file = $fscanf(fd, "%s", captured_data);
end endtask
task core_reset; begin
  reset = 1; idle(10); reset = 0; idle(2);
end endtask
// xmem address of the v-th activation vector of a pass (padded input is stored row by row)
function [10:0] act_addr(input integer k, input integer v);
  if (`WINDOW != 0)
    act_addr = (v / len_o + k / len_k) * len_p + (v % len_o + k % len_k);
  else
    act_addr = v;
endfunction
task report_stage(input [8*40:1] name); begin
  $display("  [cycles] %0s : %0d", name, cycle - stage_start);
  stage_start = cycle;
end endtask

always @ (posedge clk) cycle = cycle + 1;

initial begin
  D_xmem = 0; CEN_xmem = 1; WEN_xmem = 1; A_xmem = 0;
  ofifo_rd = 0; ififo_wr = 0; ififo_rd = 0; l0_rd = 0; l0_wr = 0;
  execute = 0; load = 0; acc = 0; sfu_wb = 0; relu_en = 0; acc_clr = 0;
  CEN_pmem = 1; WEN_pmem = 1; A_pmem = 0;
  error = 0; n_checked = 0; cycle = 0; stage_start = 0;

  // kij_active.txt: 1 = this kernel position has nonzero weights, 0 = pruned (whole pass skipped)
  kij_file = $fopen("kij_active.txt", "r");
  skip_header(kij_file);
  n_active = 0;
  for (t=0; t<len_kij; t=t+1) begin
    kij_scan_file = $fscanf(kij_file, "%d", kij_flag);
    kij_active[t] = kij_flag[0];
    n_active = n_active + kij_flag[0];
  end
  $fclose(kij_file);
  $display("ZERO_GATE=%0d, WINDOW=%0d (%0d vectors per pass), active kij passes: %0d / %0d",
           `ZG, `WINDOW, len_pass, n_active, len_kij);

`ifdef POWER_VCD
  $dumpfile(`POWER_VCD);
  $dumpvars(0, core_tb.core_instance.corelet_instance);
`else
  $dumpfile("core_tb.vcd");
  $dumpvars(0, core_tb);
`endif

  core_reset;
  stage_start = cycle;

  /////// 1. Activation data writing to L1 (xmem[0..35]) ///////
  x_file = $fopen("activation_tile0.txt", "r");
  skip_header(x_file);
  for (t=0; t<len_nij; t=t+1) begin
    x_scan_file = $fscanf(x_file, "%32b", D_xmem); WEN_xmem = 0; CEN_xmem = 0; A_xmem = t;
    tick;
  end
  WEN_xmem = 1; CEN_xmem = 1; A_xmem = 0;
  tick;
  $fclose(x_file);
  report_stage("activation -> xmem");

  for (kij=0; kij<len_kij; kij=kij+1) if (kij_active[kij]) begin
    $sformat(w_file_name, "weight_itile0_otile0_kij%0d.txt", kij);
    w_file = $fopen(w_file_name, "r");
    skip_header(w_file);

    core_reset;   // clears L0/OFIFO pointers and PE weight-load flags

    /////// 1'. Kernel data writing to L1 (xmem[1024..1031]) ///////
    for (t=0; t<col; t=t+1) begin
      w_scan_file = $fscanf(w_file, "%32b", D_xmem); WEN_xmem = 0; CEN_xmem = 0; A_xmem = 11'b10000000000 + t;
      tick;
    end
    WEN_xmem = 1; CEN_xmem = 1; A_xmem = 0;
    tick;
    $fclose(w_file);

    /////// 2. Kernel data writing to L0 ///////
    // xmem read data appears one cycle after the address, so l0_wr lags the read by one cycle
    for (t=0; t<col+1; t=t+1) begin
      if (t<col) begin CEN_xmem = 0; WEN_xmem = 1; A_xmem = 11'b10000000000 + t; end
      else       begin CEN_xmem = 1; WEN_xmem = 1; end
      l0_wr = (t>0);
      tick;
    end
    l0_wr = 0;

    /////// 3. Kernel loading to PEs ///////
    for (t=0; t<col; t=t+1) begin
      l0_rd = 1; load = 1;
      tick;
    end

    ////// intermission to finish the kernel loading (rows/columns are skewed) ///
    load = 0; l0_rd = 0;
    idle(row + col + 2);

    /////// 4. Activation data writing to L0 ///////
    for (t=0; t<len_pass+1; t=t+1) begin
      if (t<len_pass) begin CEN_xmem = 0; WEN_xmem = 1; A_xmem = act_addr(kij, t); end
      else            begin CEN_xmem = 1; WEN_xmem = 1; end
      l0_wr = (t>0);
      tick;
    end
    l0_wr = 0;

    /////// 5. Execution ///////
    stats_on = 1;          // switching statistics cover the execution window (load phase is identical)
    for (t=0; t<len_pass; t=t+1) begin
      l0_rd = 1; execute = 1;
      tick;
    end
    l0_rd = 0; execute = 0;
    idle(row + col + 2);   // drain the array into OFIFO
    stats_on = 0;

    /////// 6. OFIFO read -> psum SRAM (pmem[kij*len_pass + v]) ///////
    if (!ofifo_valid) begin $display("ERROR: OFIFO empty after execution (kij=%0d)", kij); error = error + 1; end
    for (t=0; t<len_pass; t=t+1) begin
      ofifo_rd = 1; CEN_pmem = 0; WEN_pmem = 0; A_pmem = kij*len_pass + t;
      tick;
    end
    ofifo_rd = 0; CEN_pmem = 1; WEN_pmem = 1; A_pmem = 0;
    tick;
  end  // kij loop
  report_stage("9x(wload+exec+ofifo->pmem)");
  if ($test$plusargs("debug"))
    for (t=0; t<len_kij*len_pass; t=t+1) $display("DBG pmem[%0d] %h", t, core_instance.pmem_instance.memory[t]);

  /////// 7. Accumulation in SFU, store back to pmem[1024+onij] ///////
  if (`WINDOW != 0) begin
    // windowed pass: the psum of output o is vector o of every pass
    j = 0;
    for (i=0; i<len_onij; i=i+1)
      for (kij=0; kij<len_kij; kij=kij+1) if (kij_active[kij]) begin
        acc_addr[j] = kij*len_pass + i;
        j = j + 1;
      end
  end else begin
    acc_file = $fopen("acc_address.txt", "r");
    skip_header(acc_file);
    for (t=0; t<len_onij*n_active; t=t+1) acc_scan_file = $fscanf(acc_file, "%11b", acc_addr[t]);
    $fclose(acc_file);
  end
  if ($test$plusargs("debug")) $display("DBG acc_addr %0d %0d %0d", acc_addr[0], acc_addr[1], acc_addr[9]);

  out_file = $fopen("psum_noRelu.txt", "r");
  skip_header(out_file);
  $display("############ Verification: accumulation (no ReLU) #############");
  for (i=0; i<len_onij; i=i+1) begin
    acc_clr = 1; tick; acc_clr = 0;
    for (j=0; j<n_active+1; j=j+1) begin
      if (j<n_active) begin CEN_pmem = 0; WEN_pmem = 1; A_pmem = acc_addr[i*n_active + j]; end
      else           begin CEN_pmem = 1; WEN_pmem = 1; end
      acc = (j>0);
      tick;
    end
    // store accumulated psum back to pmem
    acc = 0; sfu_wb = 1; relu_en = 0; CEN_pmem = 0; WEN_pmem = 0; A_pmem = ACC_BASE + i;
    tick;
    sfu_wb = 0; CEN_pmem = 1; WEN_pmem = 1;
    tick;   // inst registers in the tb delay everything by one cycle
    out_scan_file = $fscanf(out_file, "%128b", answer);
    n_checked = n_checked + 1;
    if (core_instance.pmem_instance.memory[ACC_BASE+i] == answer)
      $display("%2d-th accumulated psum matched! :D", i);
    else begin
      $display("%2d-th accumulated psum ERROR!!", i);
      $display("pmem  : %128b", core_instance.pmem_instance.memory[ACC_BASE+i]);
      $display("answer: %128b", answer);
      error = error + 1;
    end
  end
  $fclose(out_file);
  report_stage("SFU accumulation + store");

  /////// 8. ReLU in SFU, store back to pmem[1536+onij]; check sfp_out ///////
  out_file = $fopen("psum.txt", "r");
  skip_header(out_file);
  $display("############ Verification: ReLU output (psum.txt) #############");
  for (i=0; i<len_onij; i=i+1) begin
    acc_clr = 1; tick; acc_clr = 0;
    CEN_pmem = 0; WEN_pmem = 1; A_pmem = ACC_BASE + i;       // read accumulated psum
    tick;
    CEN_pmem = 1; acc = 1;                                    // load it into the SFU
    tick;
    acc = 0; relu_en = 1; sfu_wb = 1; CEN_pmem = 0; WEN_pmem = 0; A_pmem = RELU_BASE + i;
    tick;
    sfu_wb = 0; CEN_pmem = 1; WEN_pmem = 1;
    tick;
    out_scan_file = $fscanf(out_file, "%128b", answer);
    n_checked = n_checked + 1;
    if (sfp_out == answer && core_instance.pmem_instance.memory[RELU_BASE+i] == answer)
      $display("%2d-th output featuremap Data matched! :D", i);
    else begin
      $display("%2d-th output featuremap Data ERROR!!", i);
      $display("sfpout: %128b", sfp_out);
      $display("pmem  : %128b", core_instance.pmem_instance.memory[RELU_BASE+i]);
      $display("answer: %128b", answer);
      error = error + 1;
    end
    relu_en = 0;
  end
  $fclose(out_file);
  report_stage("SFU ReLU + store");

  $display("  [cycles] total : %0d", cycle);
`ifdef TOGGLE_STATS
  $display("  [stats] MAC slots executed       : %0d", n_mac_slots);
  $display("  [stats] MACs with a zero operand : %0d (%0d%%)", n_zero_ops, (100*n_zero_ops)/n_mac_slots);
  $display("  [stats] toggles a_q register     : %0d", tg_areg);
  $display("  [stats] toggles multiplier input : %0d", tg_amul);
  $display("  [stats] toggles multiplier output: %0d", tg_prod);
  $display("  [stats] toggles PE psum output   : %0d", tg_out);
`endif
  if (error == 0) begin
    $display("############ No error detected (%0d vectors checked) ##############", n_checked);
    $display("########### Project Completed !! ############");
  end
  else
    $display("############ %0d errors detected ##############", error);

  idle(10);
  #10 $finish;
end

always @ (posedge clk) begin
  D_xmem_q   <= D_xmem;
  CEN_xmem_q <= CEN_xmem;
  WEN_xmem_q <= WEN_xmem;
  A_pmem_q   <= A_pmem;
  CEN_pmem_q <= CEN_pmem;
  WEN_pmem_q <= WEN_pmem;
  A_xmem_q   <= A_xmem;
  ofifo_rd_q <= ofifo_rd;
  acc_q      <= acc;
  ififo_wr_q <= ififo_wr;
  ififo_rd_q <= ififo_rd;
  l0_rd_q    <= l0_rd;
  l0_wr_q    <= l0_wr;
  execute_q  <= execute;
  load_q     <= load;
  sfu_wb_q   <= sfu_wb;
  relu_en_q  <= relu_en;
  acc_clr_q  <= acc_clr;
end

endmodule
