// 2x2 weight-stationary systolic array. All state holds unless load or step is high.
// The host skews the rows: in step s, a_in carries row 0 of vector s and row 1 of vector s-1.
// After step s, psum[col 0] belongs to vector s-1 and psum[col 1] to vector s-2.
`default_nettype none

module systolic2x2 #(
    parameter ZERO_GATE = 1
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        load,
    input  wire        step,
    input  wire        act_signed,
    input  wire [7:0]  in,          // {row 1, row 0}: activations (step) or weights (load)
    output wire [31:0] psum         // {col 1, col 0}
);

  wire [3:0]  a    [0:1][0:2];      // [row][col boundary]
  wire        z    [0:1][0:2];
  wire [3:0]  w    [0:1][0:2];
  wire [15:0] c_out[0:1][0:1];
  reg  [15:0] c_mid[0:1];           // psum register between row 0 and row 1

  genvar r, c;
  generate
    for (r = 0; r < 2; r = r + 1) begin : g_row
      assign a[r][0] = in[4*r +: 4];
      assign w[r][0] = in[4*r +: 4];
      assign z[r][0] = (in[4*r +: 4] == 4'd0);   // zero detect once per row, at the west edge

      for (c = 0; c < 2; c = c + 1) begin : g_col
        pe #(.ZERO_GATE(ZERO_GATE)) u_pe (
            .clk(clk), .rst_n(rst_n), .load(load), .step(step), .act_signed(act_signed),
            .w_in(w[r][c]), .w_out(w[r][c+1]),
            .a_in(a[r][c]), .z_in(z[r][c]), .a_out(a[r][c+1]), .z_out(z[r][c+1]),
            .c_in((r == 0) ? 16'd0 : c_mid[c]), .c_out(c_out[r][c]));
      end
    end

    for (c = 0; c < 2; c = c + 1) begin : g_south
      always @(posedge clk) begin
        if (!rst_n)    c_mid[c] <= 16'd0;
        else if (step) c_mid[c] <= c_out[0][c];
      end
      assign psum[16*c +: 16] = c_out[1][c];
    end
  endgenerate

endmodule
