// Special function unit: one 16-bit accumulator per column, a shared adder and ReLU on read.
// The operand arrives from the host (FPGA psum SRAM) in two bytes, low byte first.
// shift4 adds (operand << 4), which covers the Part 2 nibble shift-and-add:
//   Y0 = acc((W*X0_hi) << 4) + (W*X0_lo)        Yi = Y0 + (W*dXi)
`default_nettype none

module sfu (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clr,        // clear the selected column
    input  wire        wr_lo,      // latch the low operand byte
    input  wire        wr_hi,      // add {data, low byte} to the selected column
    input  wire        shift4,
    input  wire        col,
    input  wire [7:0]  data,
    output wire [15:0] acc,        // selected column
    output wire [15:0] relu        // selected column, negative values forced to 0
);

  reg [7:0]  lo_q;
  reg [15:0] acc_q [0:1];

  wire [15:0] operand = {data, lo_q};
  wire [15:0] addend  = shift4 ? {operand[11:0], 4'd0} : operand;
  wire [15:0] sum     = acc_q[col] + addend;

  assign acc  = acc_q[col];
  assign relu = acc[15] ? 16'd0 : acc;

  integer i;
  always @(posedge clk) begin
    if (!rst_n) begin
      lo_q <= 8'd0;
      for (i = 0; i < 2; i = i + 1) acc_q[i] <= 16'd0;
    end else begin
      if (wr_lo) lo_q <= data;
      if (clr)        acc_q[col] <= 16'd0;
      else if (wr_hi) acc_q[col] <= sum;
    end
  end

endmodule
