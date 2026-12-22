// Simulation: Ibex with the generic (latch) clock gate from FuseSoC, the asic2fpga models, SoC and testbench.
-F ibex_sim.f
../../lib/asic2fpga/clk_gate.sv
../../lib/asic2fpga/clk_pll.sv
../../lib/asic2fpga/sync_reset.sv
../../lib/asic2fpga/sram_dp.sv
rtl/soc_periph.sv
rtl/ibex_uart_soc.sv
tb/tb_ibex_uart_soc.sv
