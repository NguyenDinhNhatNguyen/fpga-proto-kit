# Standard kit ports -> ZedBoard pins (Digilent Zedboard-Master.xdc, MIT License, Copyright (c) 2017 Digilent).
# Bank 13 and 33 are fixed 3.3 V. Bank 34 (BTNC) follows the VADJ jumper; the master file defaults it to 1.8 V.
set_property PACKAGE_PIN Y9   [get_ports clk_i]
set_property IOSTANDARD LVCMOS33 [get_ports clk_i]
create_clock -name board_clk -period 10.000 [get_ports clk_i]

set_property PACKAGE_PIN P16  [get_ports rst_btn_i]
set_property IOSTANDARD LVCMOS18 [get_ports rst_btn_i]

set_property PACKAGE_PIN Y11  [get_ports uart_tx_o]
set_property PACKAGE_PIN AA11 [get_ports uart_rx_i]
set_property IOSTANDARD LVCMOS33 [get_ports {uart_tx_o uart_rx_i}]

set_property PACKAGE_PIN T22  [get_ports {led_o[0]}]
set_property PACKAGE_PIN T21  [get_ports {led_o[1]}]
set_property PACKAGE_PIN U22  [get_ports {led_o[2]}]
set_property PACKAGE_PIN U21  [get_ports {led_o[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_o[*]}]

# Button, UART and LEDs are slow and asynchronous to the core: no I/O timing.
set_false_path -from [get_ports {rst_btn_i uart_rx_i}]
set_false_path -to   [get_ports {uart_tx_o led_o[*]}]
