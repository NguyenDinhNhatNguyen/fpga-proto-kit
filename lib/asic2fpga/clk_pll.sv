// FPGA replacement for an ASIC PLL: one output clock at OUT_MHZ from a board clock at IN_MHZ.
//   VENDOR = "xilinx7" : 7-series MMCME2_BASE. VCO = IN_MHZ * VCO_MULT (default 10 -> 1000 MHz for
//                        a 100 MHz board clock); OUT_MHZ must divide the VCO exactly, 1..128.
//                        Check the VCO range for your speed grade in the part's datasheet (DS181/DS182...).
//   anything else      : pass-through (clk_o = clk_i, locked_o = 1). Use in simulation, where the
//                        testbench drives clk_i at OUT_MHZ, or when the board clock is the core clock.
// UltraScale (MMCME4) and Versal (MMCME5), and Intel PLLs: add a branch, or generate the vendor IP
// and wrap it here with the same ports.
`default_nettype none
module clk_pll #(
  parameter string VENDOR   = "none",
  parameter int    IN_MHZ   = 100,
  parameter int    OUT_MHZ  = 50,
  parameter int    VCO_MULT = 10
) (
  input  wire logic clk_i,
  input  wire logic rst_i,      // active high
  output      logic clk_o,
  output      logic locked_o
);
  if (VENDOR == "xilinx7") begin : g_xilinx7
    localparam int VcoMhz = IN_MHZ * VCO_MULT;
    localparam int OutDiv = VcoMhz / OUT_MHZ;
    if (OutDiv * OUT_MHZ != VcoMhz || OutDiv < 1 || OutDiv > 128) begin : g_bad
      $error("clk_pll: OUT_MHZ=%0d does not divide VCO %0d MHz into 1..128", OUT_MHZ, VcoMhz);
    end
    logic clkfb, clk_unbuf;
    MMCME2_BASE #(
      .CLKIN1_PERIOD   (1000.0 / IN_MHZ),
      .CLKFBOUT_MULT_F (real'(VCO_MULT)),
      .DIVCLK_DIVIDE   (1),
      .CLKOUT0_DIVIDE_F(real'(OutDiv))
    ) u_mmcm (
      .CLKIN1(clk_i), .RST(rst_i), .PWRDWN(1'b0),
      .CLKFBIN(clkfb), .CLKFBOUT(clkfb), .CLKFBOUTB(),
      .CLKOUT0(clk_unbuf), .CLKOUT0B(), .CLKOUT1(), .CLKOUT1B(), .CLKOUT2(), .CLKOUT2B(),
      .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
      .LOCKED(locked_o)
    );
    BUFG u_bufg (.I(clk_unbuf), .O(clk_o));
  end else begin : g_pass
    logic unused_rst;
    assign unused_rst = rst_i;
    assign clk_o    = clk_i;
    assign locked_o = 1'b1;
  end
endmodule
`default_nettype wire
