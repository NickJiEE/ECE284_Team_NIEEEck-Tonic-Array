// Created by prof. Mingu Kang @VVIP Lab in UCSD ECE department
// Please do not spread this code without permission
//
// +alpha: zero-gating PE (ZERO_GATE = 1)
//  * A 1-bit zero flag (in_z/out_z) travels east with the activation. When the incoming activation is
//    zero, the activation register a_q is NOT updated (no toggling of a_q, of the multiplier input, or of
//    the eastward activation bus); only the flag z_q is set.
//  * When the stored weight is zero, the multiplier operand is isolated (forced to 0).
//  * In both cases the PE bypasses the MAC: out_s = c (psum from north), which is the exact result.
// ZERO_GATE = 0 gives the original PE (baseline for comparison).
module mac_tile (clk, out_s, in_w, out_e, in_n, inst_w, inst_e, reset, in_z, out_z, act_signed);

parameter bw = 4;
parameter psum_bw = 16;
parameter ZERO_GATE = 1;

output [psum_bw-1:0] out_s;
input  [bw-1:0] in_w; // inst[1]:execute, inst[0]: kernel loading
output [bw-1:0] out_e;
input  [1:0] inst_w;
output [1:0] inst_e;
input  [psum_bw-1:0] in_n;
input  clk;
input  reset;
input  in_z;          // incoming activation is zero (from west tile, or computed from L0 at column 0)
output out_z;
input  act_signed;    // Part 2: activation format (static during a pass)

reg  [1:0] inst_q;
reg  [bw-1:0] a_q;           // activation latch
reg  [bw-1:0] b_q;           // weight latch
reg  [psum_bw-1:0] c_q;      // psum latch (from north)
reg  load_ready_q;           // 1: this tile has not loaded its weight yet
reg  z_q;                    // activation in a_q position is zero (a_q itself holds an old value)
wire [psum_bw-1:0] mac_out;

wire w_zero  = (ZERO_GATE != 0) && (b_q == {bw{1'b0}});
wire gate    = (ZERO_GATE != 0) && (z_q | w_zero);
wire [bw-1:0] a_mul = w_zero ? {bw{1'b0}} : a_q;     // operand isolation

assign out_e  = a_q;
assign out_z  = z_q;
assign inst_e = inst_q;
assign out_s  = gate ? c_q : mac_out;

mac #(.bw(bw), .psum_bw(psum_bw)) mac_instance (
        .a(a_mul),
        .b(b_q),
        .c(c_q),
	.out(mac_out),
        .act_signed(act_signed)
);

always @ (posedge clk) begin
  if (reset == 1) begin
    inst_q[1:0]  <= 2'b00;
    load_ready_q <= 1'b1;
    z_q          <= 1'b0;
  end
  else begin
    inst_q[1] <= inst_w[1];            // execution always flows east
    c_q       <= in_n;                 // psum from north

    if (inst_w[0]) begin               // kernel loading: weights move west to east
      a_q <= in_w;
      z_q <= 1'b0;
    end
    else if (inst_w[1]) begin          // execution: activations move west to east
      if ((ZERO_GATE != 0) && in_z)
        z_q <= 1'b1;                   // hold a_q, only the flag moves
      else begin
        a_q <= in_w;
        z_q <= 1'b0;
      end
    end

    if (inst_w[0] & load_ready_q) begin  // first kernel-load value stays here
      b_q          <= in_w;
      load_ready_q <= 1'b0;
    end

    if (load_ready_q == 1'b0)          // forward kernel load only after own load
      inst_q[0] <= inst_w[0];
  end
end

`ifdef TOGGLE_STATS
// simulation-only switching statistics, accumulated in the testbench
reg [bw-1:0]      a_q_prev, a_mul_prev;
reg [2*bw:0]      prod_prev;
reg [psum_bw-1:0] out_prev;
always @ (posedge clk) begin
  if (core_tb.stats_on) begin
    core_tb.tg_areg = core_tb.tg_areg + $countones(a_q ^ a_q_prev);
    core_tb.tg_amul = core_tb.tg_amul + $countones(a_mul ^ a_mul_prev);
    core_tb.tg_prod = core_tb.tg_prod + $countones(mac_instance.product ^ prod_prev);
    core_tb.tg_out  = core_tb.tg_out  + $countones(out_s ^ out_prev);
    if (inst_q[1]) begin
      core_tb.n_mac_slots = core_tb.n_mac_slots + 1;
      if (gate || (ZERO_GATE == 0 && (b_q == 0 || a_q == 0))) core_tb.n_zero_ops = core_tb.n_zero_ops + 1;
    end
  end
  a_q_prev   <= a_q;
  a_mul_prev <= a_mul;
  prod_prev  <= mac_instance.product;
  out_prev   <= out_s;
end
`endif

endmodule
