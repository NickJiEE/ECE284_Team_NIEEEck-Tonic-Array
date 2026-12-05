// core: corelet + activation/weight SRAM (xmem, 32b x 2048) + psum SRAM (pmem, 128b x 2048).
//   xmem  [0    .. 35  ] : padded input activations (nij = 0..35)
//   xmem  [1024 .. 1031] : weights of the current kij (one word per output column)
//   pmem  [kij*n + v    ] : raw psums from OFIFO (n = vectors per pass: 16 windowed, 36 full)
//   pmem  [1024 + onij ] : accumulated psums (SFU)
//   pmem  [1536 + onij ] : ReLU outputs (SFU)
module core (clk, inst, ofifo_valid, D_xmem, sfp_out, reset);

  parameter bw      = 4;
  parameter psum_bw = 16;
  parameter col     = 8;
  parameter row     = 8;
  parameter inst_bw = 37;
  parameter ZERO_GATE = 1;   // +alpha: zero-gating PEs (0 = baseline)

  input  clk, reset;
  input  [inst_bw-1:0] inst;
  input  [row*bw-1:0] D_xmem;
  output ofifo_valid;
  output [col*psum_bw-1:0] sfp_out;

  wire [row*bw-1:0]      xmem_q;
  wire [col*psum_bw-1:0] pmem_q;
  wire [col*psum_bw-1:0] pmem_d;

  corelet #(.bw(bw), .psum_bw(psum_bw), .col(col), .row(row), .inst_bw(inst_bw), .ZERO_GATE(ZERO_GATE)) corelet_instance (
    .clk(clk), .reset(reset), .inst(inst),
    .xmem_q(xmem_q), .pmem_q(pmem_q), .pmem_d(pmem_d),
    .ofifo_valid(ofifo_valid), .sfp_out(sfp_out));

  sram_32b_w2048 xmem_instance (
    .CLK(clk), .D(D_xmem), .Q(xmem_q),
    .CEN(inst[19]), .WEN(inst[18]), .A(inst[17:7]));

  sram_128b_w2048 pmem_instance (
    .CLK(clk), .D(pmem_d), .Q(pmem_q),
    .CEN(inst[32]), .WEN(inst[31]), .A(inst[30:20]));

endmodule
