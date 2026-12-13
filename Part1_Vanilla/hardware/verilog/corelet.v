// corelet: everything except the SRAMs (this is the block mapped onto the FPGA).
//   L0 (west input, weights and activations) -> 8x8 mac_array -> OFIFO -> psum SRAM
//   psum SRAM -> SFU (accumulate, ReLU) -> psum SRAM / sfp_out
//
// inst bit map (see core_tb.v):
//  [36] acc_clr  [35] relu_en  [34] sfu_wb (psum SRAM D <- SFU output instead of OFIFO)
//  [33] acc      [32] CEN_pmem [31] WEN_pmem [30:20] A_pmem
//  [19] CEN_xmem [18] WEN_xmem [17:7] A_xmem
//  [6] ofifo_rd  [5] ififo_wr  [4] ififo_rd  [3] l0_rd  [2] l0_wr  [1] execute  [0] load
module corelet (clk, reset, inst, xmem_q, pmem_q, pmem_d, ofifo_valid, sfp_out);

  parameter bw      = 4;
  parameter psum_bw = 16;
  parameter col     = 8;
  parameter row     = 8;
  parameter inst_bw = 37;
  parameter ZERO_GATE = 1;   // +alpha: zero-gating PEs (0 = baseline)

  input  clk, reset;
  input  [inst_bw-1:0] inst;
  input  [row*bw-1:0] xmem_q;          // xmem read data (activation or weight word)
  input  [col*psum_bw-1:0] pmem_q;     // psum SRAM read data
  output [col*psum_bw-1:0] pmem_d;     // psum SRAM write data
  output ofifo_valid;
  output [col*psum_bw-1:0] sfp_out;

  wire acc_clr  = inst[36];
  wire relu_en  = inst[35];
  wire sfu_wb   = inst[34];
  wire acc      = inst[33];
  wire ofifo_rd = inst[6];
  wire l0_rd    = inst[3];
  wire l0_wr    = inst[2];
  wire execute  = inst[1];
  wire load     = inst[0];

  wire [row*bw-1:0]      l0_out;
  wire [col*psum_bw-1:0] array_out;
  wire [col-1:0]         array_valid;
  wire [col*psum_bw-1:0] ofifo_out;
  wire l0_full, l0_ready, ofifo_full, ofifo_ready;

  l0 #(.row(row), .bw(bw)) l0_instance (
    .clk(clk), .reset(reset),
    .in(xmem_q), .out(l0_out),
    .rd(l0_rd), .wr(l0_wr),
    .o_full(l0_full), .o_ready(l0_ready));

  mac_array #(.bw(bw), .psum_bw(psum_bw), .col(col), .row(row), .ZERO_GATE(ZERO_GATE)) mac_array_instance (
    .clk(clk), .reset(reset),
    .out_s(array_out),
    .in_w(l0_out),
    .in_n({col*psum_bw{1'b0}}),
    .inst_w({execute, load}),
    .valid(array_valid));

  ofifo #(.col(col), .bw(psum_bw)) ofifo_instance (
    .clk(clk), .reset(reset),
    .in(array_out), .out(ofifo_out),
    .rd(ofifo_rd), .wr(array_valid),
    .o_full(ofifo_full), .o_ready(ofifo_ready), .o_valid(ofifo_valid));

  sfu #(.col(col), .psum_bw(psum_bw)) sfu_instance (
    .clk(clk), .reset(reset),
    .in(pmem_q),
    .acc(acc), .acc_clr(acc_clr), .relu_en(relu_en),
    .out(sfp_out));

  assign pmem_d = sfu_wb ? sfp_out : ofifo_out;

endmodule
