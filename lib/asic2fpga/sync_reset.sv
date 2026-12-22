// Reset for one clock domain: asserts at once (asynchronously) when rst_i is high or the PLL is
// not locked, releases synchronously STAGES cycles after both are clear. Output is active low,
// the usual polarity of ASIC IP (rst_ni).
`default_nettype none
module sync_reset #(
  parameter int STAGES = 3
) (
  input  wire logic clk_i,
  input  wire logic rst_i,      // active high, asynchronous (button, POR)
  input  wire logic locked_i,   // PLL locked; tie to 1 when there is none
  output      logic rst_no
);
  (* ASYNC_REG = "TRUE" *) logic [STAGES-1:0] sync_q;
  wire arst = rst_i | ~locked_i;
  always_ff @(posedge clk_i or posedge arst) begin
    if (arst) sync_q <= '0;
    else      sync_q <= {sync_q[STAGES-2:0], 1'b1};
  end
  assign rst_no = sync_q[STAGES-1];
endmodule
`default_nettype wire
