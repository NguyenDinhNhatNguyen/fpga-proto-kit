# fpga-proto-kit: one command line for every board, tool and design.
#   make check  BOARD=arty_a7_35 PROJ=examples/ibex_uart_soc      filelist check + elaboration
#   make bit    BOARD=zedboard FREQ=50 FW=hello.vmem               synth + impl + bitstream
#   make matrix BOARD=zedboard FREQS=20,40,80 VARIANTS=a,b JOBS=2  one build per pair, then summary
#   make sim    FW=hello.vmem                                      Verilator run of SIM_TOP
#   make report                                                    summary of every run in out/
# Override any board value on the command line (PART=..., BOARD_CONSTR=/private/pins.xdc).

SHELL     := bash
KIT       :=$(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
PYTHON    ?= python3
BOARD     ?= arty_a7_35
PROJ      ?= examples/ibex_uart_soc
BOARD_DIR := $(KIT)/boards/$(BOARD)
PROJ_DIR  := $(abspath $(PROJ))

include $(BOARD_DIR)/board.mk
include $(PROJ_DIR)/proj.mk

VARIANT   ?=
RUN       := $(TOP)_$(BOARD)_$(FREQ)MHz$(if $(VARIANT),_$(VARIANT))
OUT_DIR   ?= $(KIT)/out/$(RUN)
FL_TCL    := $(OUT_DIR)/filelist.tcl
CONSTRS   ?= $(BOARD_CONSTR) $(PROJ_CONSTR)
GENERICS  ?= $(PROJ_GENERICS)
EXTRA_DEFINES ?= $(if $(filter xilinx,$(VENDOR)),FPGA_XILINX,FPGA_INTEL)
export PART FAMILY TOP OUT_DIR FL_TCL CONSTRS GENERICS EXTRA_DEFINES

.PHONY: filelist check synth impl bit sim matrix report clean help
help:
	@sed -n '2,8p' $(KIT)/Makefile

filelist:
	@mkdir -p $(OUT_DIR)
	$(PYTHON) $(KIT)/flow/common/filelist.py check $(FILELIST)
	$(PYTHON) $(KIT)/flow/common/filelist.py tcl $(FILELIST) -o $(FL_TCL)

check synth impl bit: filelist
ifeq ($(VENDOR),xilinx)
	cd $(OUT_DIR) && STEP=$@ vivado -mode batch -nojournal -tempDir $(OUT_DIR)/tmp -log vivado.log \
	    -source $(KIT)/flow/vivado/build.tcl
else ifeq ($(VENDOR),intel)
	cd $(OUT_DIR) && STEP=$@ quartus_sh -t $(KIT)/flow/quartus/build.tcl 2>&1 | tee quartus.log; exit $${PIPESTATUS[0]}
else
	$(error VENDOR '$(VENDOR)' must be xilinx or intel: set it in $(BOARD_DIR)/board.mk)
endif
	@if [ $@ != check ]; then $(PYTHON) $(KIT)/flow/common/summary.py $(OUT_DIR); fi

SIM_DIR := $(KIT)/out/sim_$(SIM_TOP)
sim:
	@mkdir -p $(SIM_DIR)
	$(PYTHON) $(KIT)/flow/common/filelist.py flat $(SIM_FILELIST) -o $(SIM_DIR)/sim.f
	verilator --binary --timing --timescale 1ns/1ps -j 0 -Wno-fatal --top-module $(SIM_TOP) $(SIM_PARAMS) \
	    -Mdir $(SIM_DIR)/obj -f $(SIM_DIR)/sim.f -o Vsim
	$(SIM_DIR)/obj/Vsim

FREQS    ?= $(FREQ)
VARIANTS ?=
JOBS     ?= 2
matrix:
	$(PYTHON) $(KIT)/flow/common/matrix.py --freq $(FREQS) --variant "$(VARIANTS)" --jobs $(JOBS) \
	    --out $(KIT)/out/matrix_$(TOP)_$(BOARD) -- $(MAKE) -C $(KIT) bit BOARD=$(BOARD) PROJ=$(PROJ_DIR)

report:
	$(PYTHON) $(KIT)/flow/common/summary.py $(KIT)/out

clean:
	rm -rf $(KIT)/out
