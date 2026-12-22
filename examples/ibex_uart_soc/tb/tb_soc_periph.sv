// Self-checking test of soc_periph alone (no CPU, runs on Icarus or Verilator):
// TX frame on the line, RX of a byte driven on the line, LED, timer IRQ, error on bad offset.
`timescale 1ns/1ps
module tb_soc_periph;
  localparam int CORE_MHZ = 10, BAUD = 1_000_000;   // 10 cycles per bit keeps the run short
  localparam real BitNs = 1000.0;
  logic clk = 0, rst_n = 0, req = 0, we = 0, rvalid, err, tx, rx = 1, irq;
  logic [3:0] be = 4'hF, led;
  logic [15:0] addr = 0;
  logic [31:0] wdata = 0, rdata;
  int errors = 0;
  always #50 clk = ~clk;

  soc_periph #(.CORE_MHZ(CORE_MHZ), .BAUD(BAUD)) dut (
    .clk_i(clk), .rst_ni(rst_n), .req_i(req), .we_i(we), .be_i(be), .addr_i(addr), .wdata_i(wdata),
    .rvalid_o(rvalid), .rdata_o(rdata), .err_o(err), .uart_tx_o(tx), .uart_rx_i(rx), .led_o(led), .timer_irq_o(irq));

  task automatic bus(input logic w, input logic [15:0] a, input logic [31:0] d, output logic [31:0] q, output logic e);
    @(negedge clk); req = 1; we = w; addr = a; wdata = d;
    @(negedge clk); req = 0; we = 0;
    q = rdata; e = err;
    if (!rvalid) begin $display("FAIL: no rvalid for 0x%h", a); errors++; end
  endtask

  task automatic check(input string what, input logic [31:0] got, input logic [31:0] exp);
    if (got !== exp) begin $display("FAIL: %s got 0x%h exp 0x%h", what, got, exp); errors++; end
    else $display("PASS: %s", what);
  endtask

  // Line decoder runs all the time, so it never misses a start bit.
  logic [7:0] seen; logic seen_stop; int frames = 0;
  initial forever begin
    @(negedge tx); #(BitNs * 1.5);
    for (int i = 0; i < 8; i++) begin seen[i] = tx; #(BitNs); end
    seen_stop = tx; frames++;
  end

  logic [31:0] q; logic e;
  initial begin
    repeat (3) @(negedge clk); rst_n = 1;

    // TX: send 0xA5, decode it from the line
    bus(1, 16'h0000, 32'hA5, q, e);
    bus(0, 16'h0004, 0, q, e); check("TX_BUSY set after write", q[0], 1);
    #(BitNs * 11);
    check("one TX frame", frames, 1);
    check("TX byte on the line", seen, 8'hA5);
    check("TX stop bit", seen_stop, 1);
    bus(0, 16'h0004, 0, q, e); check("TX_BUSY clear after frame", q[0], 0);

    // RX: drive 0x3C on the line
    rx = 0; #(BitNs);
    for (int i = 0; i < 8; i++) begin rx = 8'h3C >> i; #(BitNs); end
    rx = 1; #(BitNs * 2);
    bus(0, 16'h0004, 0, q, e); check("RX_VALID set", q[1], 1);
    bus(0, 16'h0008, 0, q, e); check("RX byte", q[7:0], 8'h3C);
    bus(0, 16'h0004, 0, q, e); check("RX_VALID clear after read", q[1], 0);

    // LED
    bus(1, 16'h1000, 32'h5, q, e); check("LED pins", led, 4'h5);

    // Timer: IRQ off at reset, on once MTIMECMP is passed
    check("timer IRQ low after reset", irq, 0);
    bus(1, 16'h200C, 0, q, e);
    bus(1, 16'h2008, 0, q, e);
    @(negedge clk); check("timer IRQ when MTIME >= MTIMECMP", irq, 1);

    // Error on an unmapped offset
    bus(0, 16'h0100, 0, q, e); check("err on unmapped offset", e, 1);
    bus(0, 16'h1000, 0, q, e); check("no err on LED", e, 0);

    if (errors == 0) $display("TEST PASSED");
    else $display("TEST FAILED: %0d errors", errors);
    $finish;
  end
endmodule
