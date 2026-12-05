// corelet (Part 2): everything except the SRAMs (this is the block mapped onto the FPGA).
//   L0 (west input) -> 8x8 mac_array (signed/unsigned activation mode, zero gating) -> OFIFO
//   OFIFO -> write-path SFU -> psum SRAM (pmem) or Y0 SRAM (ymem)
//   pmem  -> SFU (accumulate, ReLU) -> pmem / sfp_out            (Part 1 path, unchanged)
//
// Write-path SFU (Part 2, per column, 16b):
//   wp_out = (wp_shift4 ? OFIFO << 4 : OFIFO) + { 0 | pmem_q | ymem_q }   (wp_add_sel = 0 / 1 / 2)
//   X0 high nibble pass : wp_out = (W*X0_hi) << 4               -> pmem scratch
//   X0 low  nibble pass : wp_out = W*X0_lo + pmem_q             -> ymem   (Y0)
//   delta pass          : wp_out = W*dX_i  + ymem_q (= Y0)      -> pmem   (Y_i)
//
// inst bit map (see core_tb.v):
//  [53:43] A_ymem [42] WEN_ymem [41] CEN_ymem [40:39] wp_add_sel [38] wp_shift4 [37] act_signed
//  [36] acc_clr  [35] relu_en  [34] sfu_wb (pmem D <- accumulate/ReLU SFU instead of the write path)
//  [33] acc      [32] CEN_pmem [31] WEN_pmem [30:20] A_pmem
//  [19] CEN_xmem [18] WEN_xmem [17:7] A_xmem
//  [6] ofifo_rd  [5] ififo_wr  [4] ififo_rd  [3] l0_rd  [2] l0_wr  [1] execute  [0] load
module corelet (clk, reset, inst, xmem_q, pmem_q, pmem_d, ymem_q, ymem_d, ofifo_valid, sfp_out);

  parameter bw      = 4;
  parameter psum_bw = 16;
  parameter col     = 8;
  parameter row     = 8;
  parameter inst_bw = 54;
  parameter ZERO_GATE = 1;   // +alpha: zero-gating PEs (0 = baseline)

  input  clk, reset;
  input  [inst_bw-1:0] inst;
  input  [row*bw-1:0] xmem_q;          // xmem read data (activation or weight word)
  input  [col*psum_bw-1:0] pmem_q;     // psum SRAM read data
  output [col*psum_bw-1:0] pmem_d;     // psum SRAM write data
  input  [col*psum_bw-1:0] ymem_q;     // Y0 SRAM read data
  output [col*psum_bw-1:0] ymem_d;     // Y0 SRAM write data
  output ofifo_valid;
  output [col*psum_bw-1:0] sfp_out;

  wire [1:0] wp_add_sel = inst[40:39];
  wire wp_shift4  = inst[38];
  wire act_signed = inst[37];
  wire acc_clr    = inst[36];
  wire relu_en    = inst[35];
  wire sfu_wb     = inst[34];
  wire acc        = inst[33];
  wire ofifo_rd   = inst[6];
  wire l0_rd      = inst[3];
  wire l0_wr      = inst[2];
  wire execute    = inst[1];
  wire load       = inst[0];

  wire [row*bw-1:0]      l0_out;
  wire [col*psum_bw-1:0] array_out;
  wire [col-1:0]         array_valid;
  wire [col*psum_bw-1:0] ofifo_out;
  wire [col*psum_bw-1:0] wp_out;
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
    .valid(array_valid),
    .act_signed(act_signed));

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

  // write-path SFU: nibble shift-and-add and Y0 + W*dX reconstruction
  genvar i;
  generate
  for (i=0; i<col; i=i+1) begin : wp_col
    wire signed [psum_bw-1:0] o  = ofifo_out[psum_bw*(i+1)-1:psum_bw*i];
    wire signed [psum_bw-1:0] os = wp_shift4 ? (o <<< 4) : o;
    wire signed [psum_bw-1:0] ad = (wp_add_sel == 2'd1) ? pmem_q[psum_bw*(i+1)-1:psum_bw*i] :
                                   (wp_add_sel == 2'd2) ? ymem_q[psum_bw*(i+1)-1:psum_bw*i] : {psum_bw{1'b0}};
    assign wp_out[psum_bw*(i+1)-1:psum_bw*i] = os + ad;
  end
  endgenerate

  assign pmem_d = sfu_wb ? sfp_out : wp_out;
  assign ymem_d = wp_out;

endmodule
