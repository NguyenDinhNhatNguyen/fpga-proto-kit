// FPGA replacement for an ASIC dual-port SRAM macro: two read/write ports, byte write enables,
// one-cycle synchronous read. Written in the true-dual-port-with-byte-write style that Vivado
// and Quartus infer as block RAM. Contents start from INIT_FILE ($readmemh) when given:
// the one initial block here is allowed on FPGA, it is the RAM init value.
// Single-port use: tie port B off (b_en_i = 0).
`default_nettype none
module sram_dp #(
  parameter int    Width    = 32,
  parameter int    Depth    = 1024,
  parameter string INIT_FILE = "",
  localparam int   Aw = $clog2(Depth),
  localparam int   Bw = Width / 8
) (
  input  wire logic          clk_i,
  // port A
  input  wire logic          a_en_i,
  input  wire logic [Bw-1:0] a_we_i,     // byte write enables, 0 = read
  input  wire logic [Aw-1:0] a_addr_i,
  input  wire logic [Width-1:0] a_wdata_i,
  output      logic [Width-1:0] a_rdata_o,
  // port B
  input  wire logic          b_en_i,
  input  wire logic [Bw-1:0] b_we_i,
  input  wire logic [Aw-1:0] b_addr_i,
  input  wire logic [Width-1:0] b_wdata_i,
  output      logic [Width-1:0] b_rdata_o
);
  logic [Width-1:0] mem [Depth];

  initial begin
    if (Width % 8 != 0) $fatal(1, "sram_dp: Width must be a multiple of 8");
    if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
  end

  always_ff @(posedge clk_i) begin
    if (a_en_i) begin
      for (int i = 0; i < Bw; i++)
        if (a_we_i[i]) mem[a_addr_i][i*8 +: 8] <= a_wdata_i[i*8 +: 8];
      a_rdata_o <= mem[a_addr_i];
    end
  end

  always_ff @(posedge clk_i) begin
    if (b_en_i) begin
      for (int i = 0; i < Bw; i++)
        if (b_we_i[i]) mem[b_addr_i][i*8 +: 8] <= b_wdata_i[i*8 +: 8];
      b_rdata_o <= mem[b_addr_i];
    end
  end
endmodule
`default_nettype wire
