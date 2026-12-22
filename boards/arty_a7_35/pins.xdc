# Standard kit ports -> Arty A7-35T pins (Digilent Arty-A7-35-Master.xdc, MIT License, Copyright (c) 2017 Digilent).
set_property -dict {PACKAGE_PIN E3  IOSTANDARD LVCMOS33} [get_ports clk_i]
create_clock -name board_clk -period 10.000 [get_ports clk_i]
set_property -dict {PACKAGE_PIN D9  IOSTANDARD LVCMOS33} [get_ports rst_btn_i]
# Master file names are from the USB-UART's view: uart_rxd_out is FPGA TX, uart_txd_in is FPGA RX.
set_property -dict {PACKAGE_PIN D10 IOSTANDARD LVCMOS33} [get_ports uart_tx_o]
set_property -dict {PACKAGE_PIN A9  IOSTANDARD LVCMOS33} [get_ports uart_rx_i]
set_property -dict {PACKAGE_PIN H5  IOSTANDARD LVCMOS33} [get_ports {led_o[0]}]
set_property -dict {PACKAGE_PIN J5  IOSTANDARD LVCMOS33} [get_ports {led_o[1]}]
set_property -dict {PACKAGE_PIN T9  IOSTANDARD LVCMOS33} [get_ports {led_o[2]}]
set_property -dict {PACKAGE_PIN T10 IOSTANDARD LVCMOS33} [get_ports {led_o[3]}]
set_false_path -from [get_ports {rst_btn_i uart_rx_i}]
set_false_path -to   [get_ports {uart_tx_o led_o[*]}]
