// OFIFO: one depth-64 FIFO per array column. Column c is written when valid[c] is high
// (columns are skewed in time); all columns are read together once every column has data.
module ofifo (clk, in, out, rd, wr, o_full, reset, o_ready, o_valid);

  parameter col = 8;
  parameter bw  = 16;

  input  clk;
  input  [col-1:0] wr;
  input  rd;
  input  reset;
  input  [col*bw-1:0] in;
  output [col*bw-1:0] out;
  output o_full;
  output o_ready;
  output o_valid;

  wire [col-1:0] empty;
  wire [col-1:0] full;

  genvar i;

  assign o_ready = ~(|full);
  assign o_full  = |full;
  assign o_valid = ~(|empty);       // a full row of outputs is available

  generate
  for (i=0; i<col; i=i+1) begin : col_num
    fifo_depth64 #(.bw(bw)) fifo_instance (
      .rd_clk(clk),
      .wr_clk(clk),
      .rd(rd & o_valid),            // pop all columns together (head is shown combinationally)
      .wr(wr[i]),
      .o_empty(empty[i]),
      .o_full(full[i]),
      .in(in[bw*(i+1)-1:bw*i]),
      .out(out[bw*(i+1)-1:bw*i]),
      .reset(reset));
  end
  endgenerate

endmodule
