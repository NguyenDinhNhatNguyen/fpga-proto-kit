// Peripherals of the example SoC on one Ibex-style data port (req/gnt/rvalid, gnt same cycle,
// rvalid one cycle later). Offsets inside the 0x1000_0000 region, word access:
//   0x0000 UART_TX     W   write a byte to send (write only when TX_BUSY = 0)
//   0x0004 UART_STATUS R   bit0 TX_BUSY, bit1 RX_VALID
//   0x0008 UART_RX     R   received byte; reading clears RX_VALID
//   0x1000 LED         RW  bits [3:0] drive led_o
//   0x2000 MTIME_LO    RW  free-running counter, +1 per core clock
//   0x2004 MTIME_HI    RW
//   0x2008 MTIMECMP_LO RW  timer IRQ while MTIME >= MTIMECMP (reset all ones)
//   0x200C MTIMECMP_HI RW
//   0x3000 SIM_CTRL    W   simulation only: ends the run with exit code = written value
// Any other offset returns err.
`default_nettype none
module soc_periph #(
  parameter int CORE_MHZ = 50,
  parameter int BAUD     = 115200
) (
  input  wire logic        clk_i,
  input  wire logic        rst_ni,
  input  wire logic        req_i,
  input  wire logic        we_i,
  input  wire logic [3:0]  be_i,
  input  wire logic [15:0] addr_i,     // offset inside the region
  input  wire logic [31:0] wdata_i,
  output      logic        rvalid_o,
  output      logic [31:0] rdata_o,
  output      logic        err_o,
  output      logic        uart_tx_o,
  input  wire logic        uart_rx_i,
  output      logic [3:0]  led_o,
  output      logic        timer_irq_o
);
  localparam int Div = CORE_MHZ * 1_000_000 / BAUD;  // core cycles per UART bit
  localparam int Cw  = $clog2(Div + 1);

  logic wr, rd;
  assign wr = req_i & we_i;
  assign rd = req_i & ~we_i;

  // ---------------- UART TX: 8N1, LSB first ----------------
  logic [9:0]   tx_shift_q;
  logic [3:0]   tx_bits_q;
  logic [Cw-1:0] tx_cnt_q;
  logic         tx_busy;
  assign tx_busy = tx_bits_q != 0;
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      tx_shift_q <= '1; tx_bits_q <= '0; tx_cnt_q <= '0;
    end else if (wr && addr_i == 16'h0000 && be_i[0] && !tx_busy) begin
      tx_shift_q <= {1'b1, wdata_i[7:0], 1'b0};
      tx_bits_q  <= 4'd10;
      tx_cnt_q   <= Cw'(Div - 1);
    end else if (tx_busy) begin
      if (tx_cnt_q == 0) begin
        tx_shift_q <= {1'b1, tx_shift_q[9:1]};
        tx_bits_q  <= tx_bits_q - 1'b1;
        tx_cnt_q   <= Cw'(Div - 1);
      end else begin
        tx_cnt_q <= tx_cnt_q - 1'b1;
      end
    end
  end
  assign uart_tx_o = tx_shift_q[0];

  // ---------------- UART RX: sample mid-bit, 1-byte buffer ----------------
  (* ASYNC_REG = "TRUE" *) logic [1:0] rx_sync_q;
  logic [3:0]   rx_bits_q;     // 0 = idle, else bits left incl. stop
  logic [Cw-1:0] rx_cnt_q;
  logic [7:0]   rx_shift_q, rx_data_q;
  logic         rx_valid_q;
  logic         rx_pop;
  assign rx_pop = rd && addr_i == 16'h0008;
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      rx_sync_q <= '1; rx_bits_q <= '0; rx_cnt_q <= '0;
      rx_shift_q <= '0; rx_data_q <= '0; rx_valid_q <= 1'b0;
    end else begin
      rx_sync_q <= {rx_sync_q[0], uart_rx_i};
      if (rx_pop) rx_valid_q <= 1'b0;
      if (rx_bits_q == 0) begin
        if (!rx_sync_q[1]) begin          // start bit edge: wait half a bit, then check it
          rx_bits_q <= 4'd10;
          rx_cnt_q  <= Cw'(Div / 2);
        end
      end else if (rx_cnt_q != 0) begin
        rx_cnt_q <= rx_cnt_q - 1'b1;
      end else begin
        rx_cnt_q  <= Cw'(Div - 1);
        rx_bits_q <= rx_bits_q - 1'b1;
        if (rx_bits_q == 10) begin
          if (rx_sync_q[1]) rx_bits_q <= '0;                 // line high again: glitch, not a start bit
        end else if (rx_bits_q > 1) rx_shift_q <= {rx_sync_q[1], rx_shift_q[7:1]};
        else if (rx_sync_q[1]) begin                               // valid stop bit
          rx_data_q  <= rx_shift_q;
          rx_valid_q <= 1'b1;
        end
      end
    end
  end

  // ---------------- LED ----------------
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) led_o <= '0;
    else if (wr && addr_i == 16'h1000 && be_i[0]) led_o <= wdata_i[3:0];
  end

  // ---------------- machine timer ----------------
  logic [63:0] mtime_q, mtimecmp_q;
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      mtime_q <= '0; mtimecmp_q <= '1;
    end else begin
      mtime_q <= mtime_q + 1'b1;
      if (wr) unique case (addr_i)
        16'h2000: mtime_q[31:0]     <= wdata_i;
        16'h2004: mtime_q[63:32]    <= wdata_i;
        16'h2008: mtimecmp_q[31:0]  <= wdata_i;
        16'h200C: mtimecmp_q[63:32] <= wdata_i;
        default: ;
      endcase
    end
  end
  assign timer_irq_o = mtime_q >= mtimecmp_q;

  // ---------------- read data and error, one cycle later ----------------
  logic        hit;
  logic [31:0] rdata_d;
  always_comb begin
    hit = 1'b1;
    rdata_d = '0;
    case (addr_i)
      16'h0000: hit = we_i;
      16'h0004: rdata_d = {30'b0, rx_valid_q, tx_busy};
      16'h0008: rdata_d = {24'b0, rx_data_q};
      16'h1000: rdata_d = {28'b0, led_o};
      16'h2000: rdata_d = mtime_q[31:0];
      16'h2004: rdata_d = mtime_q[63:32];
      16'h2008: rdata_d = mtimecmp_q[31:0];
      16'h200C: rdata_d = mtimecmp_q[63:32];
      16'h3000: hit = we_i;
      default:  hit = 1'b0;
    endcase
  end
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      rvalid_o <= 1'b0; rdata_o <= '0; err_o <= 1'b0;
    end else begin
      rvalid_o <= req_i;
      rdata_o  <= rdata_d;
      err_o    <= req_i & ~hit;
    end
  end

`ifndef SYNTHESIS
  always_ff @(posedge clk_i) begin
    if (rst_ni && wr && addr_i == 16'h3000) begin
      $display("SIM_EXIT %0d", wdata_i);
      if (wdata_i == 0) $finish; else $fatal(1, "firmware reported failure %0d", wdata_i);
    end
  end
`endif
endmodule
`default_nettype wire
