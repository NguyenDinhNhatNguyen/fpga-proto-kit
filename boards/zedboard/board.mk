# Avnet/Digilent ZedBoard. Pins from Digilent digilent-xdc/Zedboard-Master.xdc (MIT).
VENDOR        := xilinx
PART          := xc7z020clg484-1
BOARD_CLK_MHZ := 100
BOARD_CONSTR  := $(BOARD_DIR)/pins.xdc
# UART: PL has no USB-UART on ZedBoard; use a 3.3 V USB-UART dongle on Pmod JA (JA1 = FPGA TX, JA2 = FPGA RX).
