// Weight-stationary processing element with optional zero gating.
//   load : w <= w_in                    (weights shift west to east)
//   step : a <= a_in                    (activations shift west to east)
//   c_out = c_in + a * w                (combinational; the array registers it going south)
// ZERO_GATE = 1: a zero activation only sets the flag z (the activation register holds its value),
// and a zero flag or zero weight isolates the multiplier inputs and bypasses the adder.
`default_nettype none

module pe #(
    parameter ZERO_GATE = 1
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        load,
    input  wire        step,
    input  wire        act_signed,   // 1: activation is two's complement, 0: unsigned
    input  wire [3:0]  w_in,
    output reg  [3:0]  w_out,
    input  wire [3:0]  a_in,
    input  wire        z_in,         // a_in is zero
    output reg  [3:0]  a_out,
    output reg         z_out,
    input  wire [15:0] c_in,
    output wire [15:0] c_out
);

  wire gate = (ZERO_GATE != 0) && (z_out || (w_out == 4'd0));

  wire signed [4:0] a_mul   = gate ? 5'sd0 : $signed({act_signed & a_out[3], a_out});
  wire signed [3:0] w_mul   = gate ? 4'sd0 : $signed(w_out);
  wire signed [8:0] product = a_mul * w_mul;

  assign c_out = gate ? c_in : c_in + {{7{product[8]}}, product};

  always @(posedge clk) begin
    if (!rst_n) begin
      w_out <= 4'd0;
      a_out <= 4'd0;
      z_out <= 1'b0;
    end else begin
      if (load)
        w_out <= w_in;
      if (step) begin
        z_out <= (ZERO_GATE != 0) && z_in;
        if ((ZERO_GATE == 0) || !z_in)
          a_out <= a_in;
      end
    end
  end

endmodule
