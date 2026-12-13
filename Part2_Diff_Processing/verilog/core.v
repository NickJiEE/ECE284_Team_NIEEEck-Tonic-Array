// core (Part 2): corelet + activation/weight SRAM (xmem) + psum SRAM (pmem) + dedicated Y0 SRAM (ymem).
//   xmem [0    .. 1023] : activation chunks (X0 high nibble, X0 low nibble, dX_i), 32b = 8 x 4b
//   xmem [1024 .. 1031] : weights W (one word per output column), loaded ONCE
//   pmem                : scratch (W*X0_hi << 4) and reconstructed Y_i
//   ymem                : Y0 = 16*W*X0_hi + W*X0_lo, reused for all delta frames
module core (clk, inst, ofifo_valid, D_xmem, sfp_out, reset);

  parameter bw      = 4;
  parameter psum_bw = 16;
  parameter col     = 8;
  parameter row     = 8;
  parameter inst_bw = 54;
  parameter ZERO_GATE = 1;   // +alpha: zero-gating PEs (0 = baseline)

  input  clk, reset;
  input  [inst_bw-1:0] inst;
  input  [row*bw-1:0] D_xmem;
  output ofifo_valid;
  output [col*psum_bw-1:0] sfp_out;

  wire [row*bw-1:0]      xmem_q;
  wire [col*psum_bw-1:0] pmem_q, pmem_d;
  wire [col*psum_bw-1:0] ymem_q, ymem_d;

  corelet #(.bw(bw), .psum_bw(psum_bw), .col(col), .row(row), .inst_bw(inst_bw), .ZERO_GATE(ZERO_GATE)) corelet_instance (
    .clk(clk), .reset(reset), .inst(inst),
    .xmem_q(xmem_q), .pmem_q(pmem_q), .pmem_d(pmem_d),
    .ymem_q(ymem_q), .ymem_d(ymem_d),
    .ofifo_valid(ofifo_valid), .sfp_out(sfp_out));

  sram_32b_w2048 xmem_instance (
    .CLK(clk), .D(D_xmem), .Q(xmem_q),
    .CEN(inst[19]), .WEN(inst[18]), .A(inst[17:7]));

  sram_128b_w2048 pmem_instance (
    .CLK(clk), .D(pmem_d), .Q(pmem_q),
    .CEN(inst[32]), .WEN(inst[31]), .A(inst[30:20]));

  sram_128b_w2048 ymem_instance (
    .CLK(clk), .D(ymem_d), .Q(ymem_q),
    .CEN(inst[41]), .WEN(inst[42]), .A(inst[53:43]));

endmodule
