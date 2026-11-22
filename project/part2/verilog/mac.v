// Created by prof. Mingu Kang @VVIP Lab in UCSD ECE department
// Please do not spread this code without permission 
// Part 2: act_signed = 1 -> activation is 4-bit two's complement (X0 high nibble, delta-X)
//         act_signed = 0 -> activation is 4-bit unsigned (X0 low nibble, Part 1 ReLU activations)
module mac (out, a, b, c, act_signed);

parameter bw = 4;
parameter psum_bw = 16;

output signed [psum_bw-1:0] out;
input signed  [bw-1:0] a;  // activation
input signed  [bw-1:0] b;  // weight
input signed  [psum_bw-1:0] c;
input act_signed;


wire signed [2*bw:0] product;
wire signed [psum_bw-1:0] psum;
wire signed [bw:0]   a_pad;

assign a_pad = {act_signed & a[bw-1], a}; // sign- or zero-extend the activation
assign product = a_pad * b;

assign psum = product + c;
assign out = psum;

endmodule
