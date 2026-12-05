// Special function unit: per-column accumulator + ReLU.
//   acc_clr : accum <= 0
//   acc     : accum <= accum + in        (in = psum SRAM read data)
//   relu_en : out = max(accum, 0) else out = accum
module sfu (clk, reset, in, acc, acc_clr, relu_en, out);

  parameter col     = 8;
  parameter psum_bw = 16;

  input  clk, reset;
  input  acc, acc_clr, relu_en;
  input  [col*psum_bw-1:0] in;
  output [col*psum_bw-1:0] out;

  reg signed [psum_bw-1:0] accum [col-1:0];

  genvar i;
  generate
  for (i=0; i<col; i=i+1) begin : col_num
    wire signed [psum_bw-1:0] in_c = in[psum_bw*(i+1)-1:psum_bw*i];

    always @ (posedge clk) begin
      if (reset | acc_clr)
        accum[i] <= 0;
      else if (acc)
        accum[i] <= accum[i] + in_c;
    end

    assign out[psum_bw*(i+1)-1:psum_bw*i] = (relu_en && accum[i][psum_bw-1]) ? {psum_bw{1'b0}} : accum[i];
  end
  endgenerate

endmodule
