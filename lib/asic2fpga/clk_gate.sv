// FPGA replacement for an ASIC integrated clock gating cell (ICG).
//   VENDOR = "xilinx"  : BUFGCE, glitch-free, stays on the global clock network.
//   VENDOR = "none"    : no gate, clk_o = clk_i. Use when the gated domain is small or the
//                        tool keeps flagging the gate; the logic then runs every cycle.
//   VENDOR = "generic" : latch + AND, same as the ASIC cell. For simulation only: on an FPGA it
//                        puts a LUT on the clock path (Vivado TIMING-14 style warnings).
// Intel parts: use "none", or instantiate ALTCLKCTRL here once you pick a device family.
`default_nettype none
module clk_gate #(
  parameter string VENDOR = "generic"
) (
  input  wire logic clk_i,
  input  wire logic en_i,
  input  wire logic test_en_i,
  output      logic clk_o
);
  if (VENDOR == "xilinx") begin : g_xilinx
    BUFGCE u_bufgce (.I(clk_i), .CE(en_i | test_en_i), .O(clk_o));
  end else if (VENDOR == "none") begin : g_none
    logic unused_en;
    assign unused_en = en_i ^ test_en_i;
    assign clk_o = clk_i;
  end else begin : g_generic
    logic en_latch;
    always_latch begin
      if (!clk_i) en_latch = en_i | test_en_i;
    end
    assign clk_o = clk_i & en_latch;
  end
endmodule
`default_nettype wire
