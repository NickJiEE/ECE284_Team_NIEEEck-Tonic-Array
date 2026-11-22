// L0: one depth-64 FIFO per array row. A whole 32b word (8 rows x 4b) is written at once.
// Read is row-staggered (row i starts i cycles after row 0) to match the one-cycle-per-row
// inst_w skew inside mac_array, so the data of row i meets its instruction.
module l0 (clk, in, out, rd, wr, o_full, reset, o_ready);

  parameter row = 8;
  parameter bw  = 4;

  input  clk;
  input  wr;
  input  rd;
  input  reset;
  input  [row*bw-1:0] in;
  output [row*bw-1:0] out;
  output o_full;
  output o_ready;

  wire [row-1:0] empty;
  wire [row-1:0] full;
  reg  [row-1:0] rd_en;

  genvar i;

  assign o_ready = ~(|full);
  assign o_full  = |full;

  generate
  for (i=0; i<row; i=i+1) begin : row_num
    fifo_depth64 #(.bw(bw)) fifo_instance (
      .rd_clk(clk),
      .wr_clk(clk),
      .rd(rd_en[i]),
      .wr(wr),
      .o_empty(empty[i]),
      .o_full(full[i]),
      .in(in[bw*(i+1)-1:bw*i]),
      .out(out[bw*(i+1)-1:bw*i]),
      .reset(reset));
  end
  endgenerate

  // version 2: read one row at a time (staggered)
  always @ (posedge clk) begin
    if (reset)
      rd_en <= {row{1'b0}};
    else
      rd_en <= {rd_en[row-2:0], rd};
  end

endmodule
