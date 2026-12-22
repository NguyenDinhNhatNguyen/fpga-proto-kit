// Drop-in for lowRISC prim_clock_gating (same ports and parameters) that routes through clk_gate,
// so Ibex and other lowRISC IP get a BUFGCE (or no gate) on FPGA instead of a latch.
// Put this file in the FPGA filelist in place of the generated prim_clock_gating.
`default_nettype none
module prim_clock_gating #(
  parameter bit NoFpgaGate    = 1'b0,
  parameter bit FpgaBufGlobal = 1'b1
) (
  input  wire logic clk_i,
  input  wire logic en_i,
  input  wire logic test_en_i,
  output      logic clk_o
);
`ifdef FPGA_XILINX
  localparam string Vendor = NoFpgaGate ? "none" : "xilinx";
`elsif FPGA_INTEL
  localparam string Vendor = "none";
`else
  localparam string Vendor = "generic";
`endif
  logic unused_param;
  assign unused_param = FpgaBufGlobal;
  clk_gate #(.VENDOR(Vendor)) u_gate (.clk_i, .en_i, .test_en_i, .clk_o);
endmodule
`default_nettype wire
