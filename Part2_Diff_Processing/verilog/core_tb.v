// Based on the course template core_tb.v (prof. Mingu Kang @VVIP Lab, UCSD ECE).
// Part 2: differential input processing for video frames on the 8x8 weight-stationary array.
//   W (8x8, 4b) is loaded into the PEs ONCE and kept for every pass.
//   Differential method (5 passes):
//     X0_hi pass (unsigned) : pmem[1792+t]  = (W*X0_hi) << 4
//     X0_lo pass (unsigned) : ymem[t]       = W*X0_lo + pmem[1792+t]          = Y0
//     dX_i pass  (signed)   : pmem[256(i-1)+t] = W*dX_i + ymem[t]             = Y_i     (i = 1..3)
//   Conventional method (8 passes, for comparison): hi + lo pass for every frame X_i -> ymem[256(i+1)+t]
//   Frames are unsigned 8-bit (course update of Nov 23): both X0 nibbles are unsigned 0..15 (act_signed = 0),
//   dX_i = sat4(X_i - X0) in [-8, 7] is signed (act_signed = 1).
//   dX_i = X_i - X0 is computed and saturated by the host (Python), emulating the host/DRAM side.
//   Pass/fail is exact equality with the golden files (y0.txt, y*_recon.txt, y*_ref.txt for the conventional
//   method). Y_i recon vs the full-precision W*X_i is only measured (saturation error), not counted as an error.
// Each pass streams 256 vectors in 4 chunks of 64 (L0 / OFIFO depth 64).
`timescale 1ns/1ps

module core_tb;

parameter bw       = 4;
parameter psum_bw  = 16;
parameter col      = 8;
parameter row      = 8;
parameter inst_bw  = 54;
parameter n_vec    = 256;
parameter chunk    = 64;

parameter W_BASE   = 2040;   // xmem: weights
parameter SCRATCH  = 1792;   // pmem: (W*X_hi) << 4

`ifndef ZG
`define ZG 1
`endif

reg clk = 0;
reg reset = 1;

wire [inst_bw-1:0] inst_q;

reg [bw*row-1:0] D_xmem = 0, D_xmem_q = 0;
reg CEN_xmem = 1, WEN_xmem = 1;  reg [10:0] A_xmem = 0;
reg CEN_xmem_q = 1, WEN_xmem_q = 1;  reg [10:0] A_xmem_q = 0;
reg CEN_pmem = 1, WEN_pmem = 1;  reg [10:0] A_pmem = 0;
reg CEN_pmem_q = 1, WEN_pmem_q = 1;  reg [10:0] A_pmem_q = 0;
reg CEN_ymem = 1, WEN_ymem = 1;  reg [10:0] A_ymem = 0;
reg CEN_ymem_q = 1, WEN_ymem_q = 1;  reg [10:0] A_ymem_q = 0;
reg ofifo_rd = 0, ififo_wr = 0, ififo_rd = 0, l0_rd = 0, l0_wr = 0, execute = 0, load = 0, acc = 0;
reg ofifo_rd_q = 0, ififo_wr_q = 0, ififo_rd_q = 0, l0_rd_q = 0, l0_wr_q = 0, execute_q = 0, load_q = 0, acc_q = 0;
reg sfu_wb = 0, relu_en = 0, acc_clr = 0, act_signed = 0, wp_shift4 = 0;
reg sfu_wb_q = 0, relu_en_q = 0, acc_clr_q = 0, act_signed_q = 0, wp_shift4_q = 0;
reg [1:0] wp_add_sel = 0, wp_add_sel_q = 0;

wire ofifo_valid;
wire [col*psum_bw-1:0] sfp_out;
reg  [col*psum_bw-1:0] answer;
reg  [8*40:1] fname;

integer fd, scan, captured_data;
integer t, c, k, i;
integer error, n_checked;
integer conv_t0;
integer cycle, pass_start, cyc_diff, cyc_conv, cyc_wload, cyc_host_diff, cyc_host_conv, n_pass_diff, n_pass_conv;
reg stats_on = 0;
integer tg_areg = 0, tg_amul = 0, tg_prod = 0, tg_out = 0, n_mac_slots = 0, n_zero_ops = 0;

assign inst_q[53:43] = A_ymem_q;
assign inst_q[42]    = WEN_ymem_q;
assign inst_q[41]    = CEN_ymem_q;
assign inst_q[40:39] = wp_add_sel_q;
assign inst_q[38]    = wp_shift4_q;
assign inst_q[37]    = act_signed_q;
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
  .clk(clk), .inst(inst_q), .ofifo_valid(ofifo_valid), .D_xmem(D_xmem_q), .sfp_out(sfp_out), .reset(reset));

always @ (posedge clk) cycle = cycle + 1;

task tick; begin #0.5 clk = 1'b1; #0.5 clk = 1'b0; end endtask
task idle(input integer n); integer m; begin for (m=0; m<n; m=m+1) tick; end endtask
task skip_header(input integer f); begin
  scan = $fscanf(f, "%s", captured_data); scan = $fscanf(f, "%s", captured_data); scan = $fscanf(f, "%s", captured_data);
end endtask

// host/DRAM -> L1 (xmem): n words from a stimulus file
task load_xmem(input [8*40:1] name, input integer base, input integer n); begin
  fd = $fopen(name, "r");
  if (fd == 0) begin $display("ERROR: cannot open %0s", name); $finish; end
  skip_header(fd);
  for (t=0; t<n; t=t+1) begin
    scan = $fscanf(fd, "%32b", D_xmem); CEN_xmem = 0; WEN_xmem = 0; A_xmem = base + t;
    tick;
  end
  CEN_xmem = 1; WEN_xmem = 1;
  tick;
  $fclose(fd);
end endtask

// xmem -> L0 (read data appears one cycle after the address, so l0_wr lags by one cycle)
task xmem_to_l0(input integer base, input integer n); begin
  for (t=0; t<n+1; t=t+1) begin
    if (t<n) begin CEN_xmem = 0; WEN_xmem = 1; A_xmem = base + t; end
    else     begin CEN_xmem = 1; WEN_xmem = 1; end
    l0_wr = (t>0);
    tick;
  end
  l0_wr = 0;
end endtask

// one pass over the 256 vectors at xmem[xbase..]
//   add_sel: 0 = none, 1 = + pmem[src_base+v], 2 = + ymem[src_base+v]
//   dst    : 0 = pmem[dst_base+v], 1 = ymem[dst_base+v]
task run_pass(input [8*24:1] name, input integer xbase, input sgn, input shift4, input [1:0] add_sel,
              input integer src_base, input dst, input integer dst_base);
  integer v;
  begin
  pass_start = cycle;
  act_signed = sgn; wp_shift4 = shift4; wp_add_sel = add_sel;
  for (c=0; c<n_vec/chunk; c=c+1) begin
    xmem_to_l0(xbase + c*chunk, chunk);
    stats_on = 1;
    for (t=0; t<chunk; t=t+1) begin l0_rd = 1; execute = 1; tick; end
    l0_rd = 0; execute = 0;
    idle(row + col + 2);                                     // drain the array into OFIFO
    stats_on = 0;
    if (!ofifo_valid) begin $display("ERROR: OFIFO empty (%0s chunk %0d)", name, c); error = error + 1; end
    // OFIFO -> write-path SFU -> destination; the addend is read one cycle ahead (SRAM read latency)
    for (k=0; k<chunk+1; k=k+1) begin
      v = c*chunk + k;
      CEN_pmem = 1; WEN_pmem = 1; CEN_ymem = 1; WEN_ymem = 1; ofifo_rd = 0;
      if (k<chunk && add_sel == 2'd1) begin CEN_pmem = 0; A_pmem = src_base + v; end
      if (k<chunk && add_sel == 2'd2) begin CEN_ymem = 0; A_ymem = src_base + v; end
      if (k>0) begin
        ofifo_rd = 1;
        if (dst == 0) begin CEN_pmem = 0; WEN_pmem = 0; A_pmem = dst_base + v - 1; end
        else          begin CEN_ymem = 0; WEN_ymem = 0; A_ymem = dst_base + v - 1; end
      end
      tick;
    end
    ofifo_rd = 0; CEN_pmem = 1; WEN_pmem = 1; CEN_ymem = 1; WEN_ymem = 1;
  end
  tick; tick;                                                // let the last write land (tb inst registers)
  $display("  pass %-22s : %0d cycles", name, cycle - pass_start);
  end
endtask

// compare n words of a 128b SRAM against an expected-output file
task check(input [8*24:1] name, input bank, input integer base, input [8*40:1] file, input integer n);
  integer bad;
  reg [col*psum_bw-1:0] got;
  begin
  bad = 0;
  fd = $fopen(file, "r");
  skip_header(fd);
  for (t=0; t<n; t=t+1) begin
    scan = $fscanf(fd, "%128b", answer);
    got = bank ? core_instance.ymem_instance.memory[base+t] : core_instance.pmem_instance.memory[base+t];
    if (got !== answer) begin
      if (bad < 3) $display("    mismatch %0s vec %0d\n      got   : %h\n      answer: %h", name, t, got, answer);
      bad = bad + 1;
    end
  end
  $fclose(fd);
  n_checked = n_checked + n;
  error = error + bad;
  $display("  check %-26s vs %-14s : %0d / %0d vectors match", name, file, n - bad, n);
  end
endtask

// error of the reconstructed Y_i in pmem against the full-precision reference W*X_i (per 16b element)
task measure(input [8*24:1] name, input integer base, input [8*40:1] file, input integer n);
  integer j, d, max_err, n_exact;
  real    sse;
  reg [col*psum_bw-1:0] got;
  reg signed [psum_bw-1:0] eg, ea;
  begin
  max_err = 0; n_exact = 0; sse = 0.0;
  fd = $fopen(file, "r");
  skip_header(fd);
  for (t=0; t<n; t=t+1) begin
    scan = $fscanf(fd, "%128b", answer);
    got = core_instance.pmem_instance.memory[base+t];
    for (j=0; j<col; j=j+1) begin
      eg = got[psum_bw*j +: psum_bw]; ea = answer[psum_bw*j +: psum_bw];
      d = eg - ea; if (d < 0) d = -d;
      if (d > max_err) max_err = d;
      if (d == 0) n_exact = n_exact + 1;
      sse = sse + d*d;
    end
  end
  $fclose(fd);
  $display("  %-26s : max |err| %0d, MSE %0.3f, exact elements %0d / %0d", name, max_err, sse/(n*col), n_exact, n*col);
  end
endtask

task stats_report(input [8*24:1] name); begin
`ifdef TOGGLE_STATS
  $display("  [stats] %-14s zero-operand MACs %0d/%0d (%0d%%), mult-in toggles %0d, mult-out toggles %0d",
           name, n_zero_ops, n_mac_slots, (100*n_zero_ops)/n_mac_slots, tg_amul, tg_prod);
`endif
  tg_areg = 0; tg_amul = 0; tg_prod = 0; tg_out = 0; n_mac_slots = 0; n_zero_ops = 0;
end endtask

initial begin
  error = 0; n_checked = 0; cycle = 0;
  $dumpfile("core_tb.vcd");
  $dumpvars(0, core_tb);

  reset = 1; idle(10); reset = 0; idle(2);
  $display("ZERO_GATE=%0d", `ZG);

  /////// weights: host -> xmem -> L0 -> PEs, ONCE for all passes ///////
  pass_start = cycle;
  load_xmem("weight.txt", W_BASE, col);
  xmem_to_l0(W_BASE, col);
  for (t=0; t<col; t=t+1) begin l0_rd = 1; load = 1; tick; end
  load = 0; l0_rd = 0;
  idle(row + col + 2);
  cyc_wload = cycle - pass_start;
  $display("weight load (once): %0d cycles", cyc_wload);

  /////// differential method ///////
  $display("############ Differential method ############");
  pass_start = cycle;
  load_xmem("x0_hi.txt", 0,    n_vec);
  load_xmem("x0_lo.txt", 256,  n_vec);
  load_xmem("dx1.txt",   512,  n_vec);
  load_xmem("dx2.txt",   768,  n_vec);
  load_xmem("dx3.txt",   1024, n_vec);
  cyc_host_diff = cycle - pass_start;
  cyc_diff = cycle;
  run_pass("X0 high nibble",   0,    0, 1, 2'd0, 0,       0, SCRATCH);  stats_report("X0_hi");
  run_pass("X0 low nibble",    256,  0, 0, 2'd1, SCRATCH, 1, 0);        stats_report("X0_lo");
  run_pass("dX1",              512,  1, 0, 2'd2, 0,       0, 0);        stats_report("dX1");
  run_pass("dX2",              768,  1, 0, 2'd2, 0,       0, 256);      stats_report("dX2");
  run_pass("dX3",              1024, 1, 0, 2'd2, 0,       0, 512);      stats_report("dX3");
  cyc_diff = cycle - cyc_diff;
  n_pass_diff = 5;

  $display("############ Verification (differential) ############");
  check("Y0 (ymem)",           1, 0,   "y0.txt",       n_vec);
  check("Y1 recon (pmem)",     0, 0,   "y1_recon.txt", n_vec);
  check("Y2 recon (pmem)",     0, 256, "y2_recon.txt", n_vec);
  check("Y3 recon (pmem)",     0, 512, "y3_recon.txt", n_vec);
  $display("############ Reconstruction error vs full-precision W*X_i (measured, not a pass/fail check) ############");
  measure("Y1 recon vs W*X1", 0,   "y1_ref.txt", n_vec);
  measure("Y2 recon vs W*X2", 256, "y2_ref.txt", n_vec);
  measure("Y3 recon vs W*X3", 512, "y3_ref.txt", n_vec);

  /////// conventional method (same loaded W) ///////
  $display("############ Conventional method ############");
  cyc_conv = 0; cyc_host_conv = 0;
  for (i=0; i<4; i=i+1) begin
    pass_start = cycle;
    $sformat(fname, "x%0d_hi.txt", i); load_xmem(fname, 1280, n_vec);
    $sformat(fname, "x%0d_lo.txt", i); load_xmem(fname, 1536, n_vec);
    cyc_host_conv = cyc_host_conv + cycle - pass_start;
    conv_t0 = cycle;
    run_pass("X_i high nibble", 1280, 0, 1, 2'd0, 0,       0, SCRATCH);          stats_report("X_i hi");
    run_pass("X_i low nibble",  1536, 0, 0, 2'd1, SCRATCH, 1, 256*(i+1));        stats_report("X_i lo");
    cyc_conv = cyc_conv + cycle - conv_t0;
  end
  n_pass_conv = 8;
  $display("############ Verification (conventional) ############");
  check("Y0 conv (ymem)", 1, 256,  "y0_ref.txt", n_vec);
  check("Y1 conv (ymem)", 1, 512,  "y1_ref.txt", n_vec);
  check("Y2 conv (ymem)", 1, 768,  "y2_ref.txt", n_vec);
  check("Y3 conv (ymem)", 1, 1024, "y3_ref.txt", n_vec);

  $display("############ Summary ############");
  $display("  weight loads           : 1 (kept in PEs for all %0d passes)", n_pass_diff + n_pass_conv);
  $display("  conventional           : %0d passes, %0d compute cycles, %0d host->L1 cycles", n_pass_conv, cyc_conv, cyc_host_conv);
  $display("  differential           : %0d passes, %0d compute cycles, %0d host->L1 cycles", n_pass_diff, cyc_diff, cyc_host_diff);
  $display("  compute cycle reduction: %0d%%", (100*(cyc_conv - cyc_diff))/cyc_conv);
  if (error == 0) $display("############ No error detected (%0d vectors checked) ##############", n_checked);
  else            $display("############ %0d errors detected ##############", error);
  idle(10);
  #10 $finish;
end

always @ (posedge clk) begin
  D_xmem_q     <= D_xmem;
  CEN_xmem_q   <= CEN_xmem;   WEN_xmem_q <= WEN_xmem;   A_xmem_q <= A_xmem;
  CEN_pmem_q   <= CEN_pmem;   WEN_pmem_q <= WEN_pmem;   A_pmem_q <= A_pmem;
  CEN_ymem_q   <= CEN_ymem;   WEN_ymem_q <= WEN_ymem;   A_ymem_q <= A_ymem;
  ofifo_rd_q   <= ofifo_rd;   ififo_wr_q <= ififo_wr;   ififo_rd_q <= ififo_rd;
  l0_rd_q      <= l0_rd;      l0_wr_q    <= l0_wr;
  execute_q    <= execute;    load_q     <= load;       acc_q <= acc;
  sfu_wb_q     <= sfu_wb;     relu_en_q  <= relu_en;    acc_clr_q <= acc_clr;
  act_signed_q <= act_signed; wp_shift4_q <= wp_shift4; wp_add_sel_q <= wp_add_sel;
end

endmodule
