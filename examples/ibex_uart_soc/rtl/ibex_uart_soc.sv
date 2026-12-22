// Example SoC for the kit: Ibex v2.1.0 + on-chip RAM + UART + LEDs + machine timer.
// Ports use the kit's standard board names, so it builds on any board folder.
// Memory map:  0x0000_0000 RAM (RAM_KIB, code and data; reset PC = 0x80)
//              0x1000_0000 peripherals (see soc_periph.sv)
// VENDOR: "xilinx" (MMCM + BUFGCE), "intel" or "sim" (no PLL: core runs on the board clock).
`default_nettype none
module ibex_uart_soc #(
  parameter string VENDOR        = "sim",
  parameter int    BOARD_CLK_MHZ = 100,
  parameter int    CORE_MHZ      = 50,
  parameter int    RAM_KIB       = 64,
  parameter string MemInitFile   = ""
) (
  input  wire logic       clk_i,
  input  wire logic       rst_btn_i,
  output      logic       uart_tx_o,
  input  wire logic       uart_rx_i,
  output      logic [3:0] led_o
);
  localparam int Words = RAM_KIB * 256;
  localparam int Aw    = $clog2(Words);

  // ---------------- clock and reset ----------------
  logic clk, locked, rst_n;
  clk_pll #(
    .VENDOR (VENDOR == "xilinx" ? "xilinx7" : "none"),
    .IN_MHZ (BOARD_CLK_MHZ),
    .OUT_MHZ(CORE_MHZ)
  ) u_pll (.clk_i, .rst_i(rst_btn_i), .clk_o(clk), .locked_o(locked));
  sync_reset u_rst (.clk_i(clk), .rst_i(rst_btn_i), .locked_i(locked), .rst_no(rst_n));

  // ---------------- core ----------------
  logic        instr_req, instr_gnt, instr_rvalid, instr_err;
  logic [31:0] instr_addr, instr_rdata;
  logic        data_req, data_gnt, data_rvalid, data_we, data_err;
  logic [3:0]  data_be;
  logic [31:0] data_addr, data_wdata, data_rdata;
  logic        timer_irq;

  ibex_top #(
    .DmHaltAddr     (32'h0000_0000),
    .DmExceptionAddr(32'h0000_0000)
  ) u_ibex (
    .clk_i                 (clk),
    .rst_ni                (rst_n),
    .test_en_i             (1'b0),
    .scan_rst_ni           (1'b1),
    .ram_cfg_i             (prim_ram_1p_pkg::RAM_1P_CFG_DEFAULT),
    .hart_id_i             (32'b0),
    .boot_addr_i           (32'h0000_0000),
    .instr_req_o           (instr_req),
    .instr_gnt_i           (instr_gnt),
    .instr_rvalid_i        (instr_rvalid),
    .instr_addr_o          (instr_addr),
    .instr_rdata_i         (instr_rdata),
    .instr_rdata_intg_i    ('0),
    .instr_err_i           (instr_err),
    .data_req_o            (data_req),
    .data_gnt_i            (data_gnt),
    .data_rvalid_i         (data_rvalid),
    .data_we_o             (data_we),
    .data_be_o             (data_be),
    .data_addr_o           (data_addr),
    .data_wdata_o          (data_wdata),
    .data_wdata_intg_o     (),
    .data_rdata_i          (data_rdata),
    .data_rdata_intg_i     ('0),
    .data_err_i            (data_err),
    .irq_software_i        (1'b0),
    .irq_timer_i           (timer_irq),
    .irq_external_i        (1'b0),
    .irq_fast_i            (15'b0),
    .irq_nm_i              (1'b0),
    .scramble_key_valid_i  ('0),
    .scramble_key_i        ('0),
    .scramble_nonce_i      ('0),
    .scramble_req_o        (),
    .debug_req_i           (1'b0),
    .crash_dump_o          (),
    .double_fault_seen_o   (),
    .fetch_enable_i        (ibex_pkg::IbexMuBiOn),
    .alert_minor_o         (),
    .alert_major_internal_o(),
    .alert_major_bus_o     (),
    .core_sleep_o          ()
  );

  // ---------------- decode: RAM at 0x0, peripherals at 0x1000_0000 ----------------
  logic instr_in_ram, data_in_ram, data_in_periph;
  assign instr_in_ram   = instr_addr[31:Aw+2] == '0;
  assign data_in_ram    = data_addr[31:Aw+2] == '0;
  assign data_in_periph = data_addr[31:16] == 16'h1000;

  // Every request is granted at once and answered one cycle later.
  assign instr_gnt = instr_req;
  assign data_gnt  = data_req;

  logic [31:0] ram_a_rdata, ram_b_rdata;
  sram_dp #(.Width(32), .Depth(Words), .INIT_FILE(MemInitFile)) u_ram (
    .clk_i    (clk),
    .a_en_i   (instr_req & instr_in_ram),
    .a_we_i   (4'b0),
    .a_addr_i (instr_addr[Aw+1:2]),
    .a_wdata_i('0),
    .a_rdata_o(ram_a_rdata),
    .b_en_i   (data_req & data_in_ram),
    .b_we_i   (data_we ? data_be : 4'b0),
    .b_addr_i (data_addr[Aw+1:2]),
    .b_wdata_i(data_wdata),
    .b_rdata_o(ram_b_rdata)
  );

  logic        per_rvalid, per_err;
  logic [31:0] per_rdata;
  soc_periph #(.CORE_MHZ(CORE_MHZ)) u_periph (
    .clk_i      (clk),
    .rst_ni     (rst_n),
    .req_i      (data_req & data_in_periph),
    .we_i       (data_we),
    .be_i       (data_be),
    .addr_i     (data_addr[15:0]),
    .wdata_i    (data_wdata),
    .rvalid_o   (per_rvalid),
    .rdata_o    (per_rdata),
    .err_o      (per_err),
    .uart_tx_o,
    .uart_rx_i,
    .led_o,
    .timer_irq_o(timer_irq)
  );

  logic instr_ok_q, data_ram_q, data_bad_q;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      instr_rvalid <= 1'b0; instr_ok_q <= 1'b0; data_ram_q <= 1'b0; data_bad_q <= 1'b0;
    end else begin
      instr_rvalid <= instr_req;
      instr_ok_q   <= instr_in_ram;
      data_ram_q   <= data_req & data_in_ram;
      data_bad_q   <= data_req & ~data_in_ram & ~data_in_periph;
    end
  end
  assign instr_rdata = ram_a_rdata;
  assign instr_err   = instr_rvalid & ~instr_ok_q;
  assign data_rvalid = data_ram_q | data_bad_q | per_rvalid;
  assign data_rdata  = data_ram_q ? ram_b_rdata : per_rdata;
  assign data_err    = data_bad_q | per_err;
endmodule
`default_nettype wire
