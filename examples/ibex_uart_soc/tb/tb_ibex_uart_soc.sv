// Testbench: clock at CORE_MHZ, reset pulse, UART line decoder that prints every byte the SoC
// sends. The run ends when firmware writes SIM_CTRL (soc_periph prints SIM_EXIT and ends it),
// or fails after TIMEOUT_US.
`timescale 1ns/1ps
module tb_ibex_uart_soc #(
  parameter int    CORE_MHZ    = 50,
  parameter int    BAUD        = 115200,
  parameter int    TIMEOUT_US  = 500000,   // 115200 baud: about 87 us per character
  parameter string MemInitFile = ""
);
  localparam real ClkNs = 1000.0 / CORE_MHZ;
  localparam real BitNs = 1.0e9 / BAUD;

  // Reset starts released and is pressed later, like the board button: Ibex flops reset on
  // negedge rst_ni, and a reset that is low from time 0 gives the simulator no edge at all.
  logic clk = 1'b0, rst = 1'b0, tx, rx = 1'b1;
  logic [3:0] led;
  always #(ClkNs / 2) clk = ~clk;

  ibex_uart_soc #(.VENDOR("sim"), .BOARD_CLK_MHZ(CORE_MHZ), .CORE_MHZ(CORE_MHZ), .MemInitFile(MemInitFile)) dut (
    .clk_i(clk), .rst_btn_i(rst), .uart_tx_o(tx), .uart_rx_i(rx), .led_o(led)
  );

  initial begin
    if (MemInitFile == "") $fatal(1, "set MemInitFile to the firmware .vmem");
    #(ClkNs * 10) rst = 1'b1;   // sync_reset output is high by now, so this makes a falling edge
    #(ClkNs * 20) rst = 1'b0;
    #(TIMEOUT_US * 1000.0);
    $fatal(1, "TIMEOUT after %0d us", TIMEOUT_US);
  end

  // UART decoder: start bit, 8 data bits LSB first, stop bit.
  initial begin
    byte c;
    forever begin
      @(negedge tx);
      #(BitNs * 1.5);
      for (int i = 0; i < 8; i++) begin
        c[i] = tx;
        #(BitNs);
      end
      if (tx !== 1'b1) $display("\nTB: UART framing error");
      $write("%c", c);
      $fflush();
    end
  end
endmodule
