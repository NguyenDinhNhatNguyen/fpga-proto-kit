# Project settings read by the kit Makefile (PROJ=examples/ibex_uart_soc).
TOP          := ibex_uart_soc
FILELIST     := $(PROJ_DIR)/fpga.f
PROJ_CONSTR  :=
SIM_TOP      := tb_ibex_uart_soc
SIM_FILELIST := $(PROJ_DIR)/sim.f
FREQ         ?= 50

# Firmware image (.vmem, one 32-bit hex word per line) loaded into the RAM.
FW ?=
VENDOR_PARAM := $(if $(filter xilinx,$(VENDOR)),xilinx,$(if $(filter intel,$(VENDOR)),intel,sim))
PROJ_GENERICS = VENDOR="$(VENDOR_PARAM)" CORE_MHZ=$(FREQ) BOARD_CLK_MHZ=$(BOARD_CLK_MHZ) \
                $(if $(FW),MemInitFile="$(abspath $(FW))")
SIM_PARAMS    = -GCORE_MHZ=$(FREQ) $(if $(FW),-GMemInitFile='"$(abspath $(FW))"')
