# Copy this folder to boards/<name>/ and fill every TBD from the board's official pin file or schematic.
# Boards whose pins you cannot publish: keep pins out of this repo and point at your local file:
#   make bit BOARD=_template PART=<part> VENDOR=xilinx BOARD_CONSTR=/path/to/private/pins.xdc
# The top must use the kit port names: clk_i, rst_btn_i, uart_tx_o, uart_rx_i, led_o[3:0].

# xilinx | intel
VENDOR        := TBD
# Vivado part name, or Quartus device name
PART          := TBD
# Quartus only, e.g. Cyclone IV E
FAMILY        := TBD
BOARD_CLK_MHZ := TBD
# xilinx: one or more .xdc. intel: a .tcl of set_location_assignment lines, plus a .sdc
BOARD_CONSTR  := $(BOARD_DIR)/pins.xdc
