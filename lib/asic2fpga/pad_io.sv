// FPGA replacement for an ASIC bidirectional IO pad. Pad-library controls such as drive
// strength, pull and Schmitt trigger have no meaning here: set them in the XDC/QSF.
//   VENDOR = "xilinx" : IOBUF.   Anything else: plain tri-state, which Vivado and Quartus both map to the IO buffer.
`default_nettype none
module pad_io #(
  parameter string VENDOR = "generic"
) (
  inout  wire       pad_io,   // top-level port
  input  wire logic oe_i,     // 1 = drive
  input  wire logic out_i,
  output      logic in_o
);
  if (VENDOR == "xilinx") begin : g_xilinx
    IOBUF u_iobuf (.IO(pad_io), .I(out_i), .T(~oe_i), .O(in_o));
  end else begin : g_generic
    assign pad_io = oe_i ? out_i : 1'bz;
    assign in_o   = pad_io;
  end
endmodule
`default_nettype wire
