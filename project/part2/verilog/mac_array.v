// Created by prof. Mingu Kang @VVIP Lab in UCSD ECE department
// Please do not spread this code without permission 
module mac_array (clk, reset, out_s, in_w, in_n, inst_w, valid, act_signed);

  parameter bw = 4;
  parameter psum_bw = 16;
  parameter col = 8;
  parameter row = 8;
  parameter ZERO_GATE = 1;

  input  clk, reset;
  output [psum_bw*col-1:0] out_s;
  input  [row*bw-1:0] in_w; // inst[1]:execute, inst[0]: kernel loading
  input  [1:0] inst_w;
  input  act_signed;     // Part 2: signed / unsigned activation mode
  input  [psum_bw*col-1:0] in_n;
  output [col-1:0] valid;

  wire [psum_bw*col*(row+1)-1:0] temp;        // psum chain, north to south
  wire [col*row-1:0]             valid_temp;  // valid vector of every row
  reg  [2*row-1:0]               inst_w_temp; // inst_w shift register, one stage per row

  assign temp[psum_bw*col-1:0] = in_n;
  assign out_s = temp[psum_bw*col*(row+1)-1:psum_bw*col*row];
  assign valid = valid_temp[col*row-1:col*(row-1)];   // last row only

  genvar i;
  generate
  for (i=1; i < row+1 ; i=i+1) begin : row_num
      mac_row #(.bw(bw), .psum_bw(psum_bw), .col(col), .ZERO_GATE(ZERO_GATE)) mac_row_instance (
         .act_signed(act_signed),
         .clk(clk),
         .reset(reset),
         .in_w(in_w[bw*i-1:bw*(i-1)]),
         .inst_w(inst_w_temp[2*i-1:2*(i-1)]),
         .in_n(temp[psum_bw*col*i-1:psum_bw*col*(i-1)]),
         .out_s(temp[psum_bw*col*(i+1)-1:psum_bw*col*i]),
         .valid(valid_temp[col*i-1:col*(i-1)])
      );
  end
  endgenerate

  integer k;
  always @ (posedge clk) begin
   // inst_w flows to row0 to row7
    if (reset == 1)
      inst_w_temp <= 0;
    else begin
      inst_w_temp[1:0] <= inst_w;
      for (k=1; k < row; k=k+1)
        inst_w_temp[2*k +: 2] <= inst_w_temp[2*(k-1) +: 2];
    end
  end

endmodule
