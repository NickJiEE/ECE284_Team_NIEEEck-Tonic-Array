/*
 * Tiny Tapeout top level: 2x2 systolic array + SFU, driven by an FPGA host that holds the SRAMs.
 * The host drives clk and presents a command with its data before each rising edge.
 *
 *   ui_in        data byte
 *   uo_out       result byte (combinational from the command and select pins)
 *   uio[2:0] in  command
 *   uio[3]   in  command valid (state changes only when 1; reads do not need it)
 *   uio[4]   out ack: toggles after every accepted command except NOP
 *   uio[5]   in  EXEC: signed activations.  ACC_HI: shift operand left by 4
 *   uio[6]   in  read: 1 = high byte
 *   uio[7]   in  column select (SFU and reads)
 */
`default_nettype none

module tt_um_bdawg4113_systolic2x2 (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

  localparam CMD_NOP     = 3'd0,
             CMD_LOAD_W  = 3'd1,   // ui = {w[1][c], w[0][c]}; send column 1 first, then column 0
             CMD_EXEC    = 3'd2,   // ui = {row 1 activation, row 0 activation}, rows skewed by host
             CMD_ACC_LO  = 3'd3,
             CMD_ACC_HI  = 3'd4,
             CMD_CLR     = 3'd5,
             CMD_RD_ACC  = 3'd6,
             CMD_RD_RELU = 3'd7;   // any other command reads the array psum

  wire [2:0] cmd    = uio_in[2:0];
  wire       valid  = uio_in[3];
  wire       mode   = uio_in[5];
  wire       hi_sel = uio_in[6];
  wire       col    = uio_in[7];

  wire load  = valid && (cmd == CMD_LOAD_W);
  wire step  = valid && (cmd == CMD_EXEC);

  // the activation format is remembered so psums can be read after the mode pin changes
  reg act_signed_q, ack_q;
  always @(posedge clk) begin
    if (!rst_n) begin
      act_signed_q <= 1'b0;
      ack_q        <= 1'b0;
    end else begin
      if (step)                      act_signed_q <= mode;
      if (valid && (cmd != CMD_NOP)) ack_q <= ~ack_q;
    end
  end

  wire [31:0] psum;
  wire [15:0] acc, relu;

  systolic2x2 u_array (
      .clk(clk), .rst_n(rst_n), .load(load), .step(step), .act_signed(act_signed_q),
      .in(ui_in), .psum(psum));

  sfu u_sfu (
      .clk(clk), .rst_n(rst_n),
      .clr  (valid && (cmd == CMD_CLR)),
      .wr_lo(valid && (cmd == CMD_ACC_LO)),
      .wr_hi(valid && (cmd == CMD_ACC_HI)),
      .shift4(mode), .col(col), .data(ui_in), .acc(acc), .relu(relu));

  wire [15:0] rd = (cmd == CMD_RD_ACC)  ? acc  :
                   (cmd == CMD_RD_RELU) ? relu :
                   col ? psum[31:16] : psum[15:0];

  assign uo_out  = hi_sel ? rd[15:8] : rd[7:0];
  assign uio_out = {3'd0, ack_q, 4'd0};
  assign uio_oe  = 8'b0001_0000;

  // List all unused inputs to prevent warnings
  wire _unused = &{ena, uio_in[4], 1'b0};

endmodule
