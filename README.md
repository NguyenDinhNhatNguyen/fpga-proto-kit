# fpga-proto-kit

Command-line flow for putting an ASIC design (or any RTL) on an FPGA board, the same way on every
board and tool: filelist in, timing summary out.

- One `make` interface for Vivado (non-project) and Quartus: `check`, `synth`, `impl`, `bit`, `sim`, `matrix`, `report`.
- Filelists in the usual simulator `.f` format (`-f/-F`, `+incdir+`, `+define+`, `${ENV}`), checked for
  missing files, duplicates and leftover git conflict markers before every build.
- Build matrix: one build per frequency x variant, in parallel, each in its own `out/<run>/`, then one
  `summary.md` with WNS/TNS/WHS/THS and critical warnings per run.
- `lib/asic2fpga/`: FPGA stand-ins for ASIC parts (SRAM macro, ICG clock gate, IO pad, PLL, reset synchronizer).
- `examples/ibex_uart_soc/`: Ibex v2.1.0 + RAM + UART + LEDs + timer, runs firmware from `riscv-bringup-fw`.

## Quick start

Run inside the `eda-env` container (Verilator, FuseSoC, Python), with Vivado or Quartus on `PATH` for builds.

```bash
cd examples/ibex_uart_soc && python3 fetch_ibex.py && cd ../..   # once: Ibex v2.1.0 + its filelists
make check BOARD=arty_a7_35                                       # filelist check + elaboration
make bit   BOARD=arty_a7_35 FREQ=50 FW=../riscv-bringup-fw/build/ibex_uart_soc/hello/app.vmem
make sim   FW=../riscv-bringup-fw/build/ibex_uart_soc/hello/app.vmem
make matrix BOARD=zedboard FREQS=25,50,100 JOBS=3
```

Windows: Vivado stops with `[Common 17-1373]` when its temporary path passes about 260 characters.
Keep the kit in a short folder, or give a short output folder: `make bit OUT_DIR=C:/fpk/run1`.

Results: `out/<top>_<board>_<freq>MHz[_<variant>]/` holds `vivado.log`, `timing_summary.rpt`,
`methodology.rpt`, `util.rpt`, the bitstream and `summary.md`.

## Your own design

1. Write a filelist (`my.f`) and a `proj.mk` next to it, like `examples/ibex_uart_soc/proj.mk`:
   `TOP`, `FILELIST`, `PROJ_CONSTR` (extra XDC/SDC), `SIM_TOP`, `SIM_FILELIST`, `PROJ_GENERICS`.
2. Use the kit port names on the FPGA top (`clk_i`, `rst_btn_i`, `uart_tx_o`, `uart_rx_i`, `led_o[3:0]`),
   or give your own pin file with `BOARD_CONSTR=...`.
3. `make check PROJ=path/to/your/proj BOARD=...`

## Boards

| Board | Vendor | Part | Pin source |
|---|---|---|---|
| `zedboard` | xilinx | xc7z020clg484-1 | Digilent `Zedboard-Master.xdc` (MIT). UART on Pmod JA1/JA2 through a 3.3 V USB-UART dongle |
| `arty_a7_35` | xilinx | xc7a35ticsg324-1L | Digilent `Arty-A7-35-Master.xdc` (MIT) |
| `_template` | TBD | TBD | Copy it. For boards whose pins you cannot publish, keep the pin file outside this repo: `BOARD_CONSTR=/private/pins.xdc PART=... VENDOR=xilinx` |

No Intel board is included yet: add one from the vendor's official pin file. The Quartus flow
(`flow/quartus/build.tcl`) has not been run yet.

## asic2fpga

| File | Replaces | FPGA mapping |
|---|---|---|
| `sram_dp.sv` | SRAM macro (1 or 2 ports, byte write) | inferred block RAM, `$readmemh` init |
| `clk_gate.sv` | ICG cell | `BUFGCE` (xilinx), no gate (`none`), latch+AND for simulation (`generic`) |
| `prim_clock_gating.sv` | lowRISC `prim_clock_gating` | `clk_gate` chosen by `FPGA_XILINX` / `FPGA_INTEL` define |
| `pad_io.sv` | bidirectional pad | `IOBUF` or tri-state |
| `clk_pll.sv` | PLL | 7-series `MMCME2_BASE` (VCO = IN_MHZ x 10) or pass-through |
| `sync_reset.sv` | reset synchronizer | async assert, sync release after PLL lock |

## Example SoC memory map (`examples/ibex_uart_soc`)

| Address | Block |
|---|---|
| `0x0000_0000` | RAM, 64 KiB (reset PC `0x80`) |
| `0x1000_0000` | UART: `+0` TX, `+4` STATUS (bit0 TX_BUSY, bit1 RX_VALID), `+8` RX. 115200 8N1 |
| `0x1000_1000` | LED[3:0] |
| `0x1000_2000` | MTIME lo/hi, `+8` MTIMECMP lo/hi (timer IRQ) |
| `0x1000_3000` | SIM_CTRL: write ends a simulation with that exit code |

## Tests

```bash
python3 -m pytest -q tests                      # filelist, matrix, summary
iverilog -g2012 -DSYNTHESIS -o /tmp/p examples/ibex_uart_soc/tb/tb_soc_periph.sv \
    examples/ibex_uart_soc/rtl/soc_periph.sv && vvp -n /tmp/p   # peripheral self-check
```

`fetch_ibex.py` clones Ibex v2.1.0 and runs lowRISC's FuseSoC fork (installed into
`build/venv-lowrisc`, as Ibex's `python-requirements.txt` asks) to write `ibex_sim.f` and `ibex_fpga.f`.

## Verified

- `pytest`: 12/12 (filelist, matrix, summary).
- `tb_soc_periph` on Icarus: 13/13 checks.
- Ibex SoC in Verilator 5.020 with firmware from `riscv-bringup-fw`: `hello` 6/6, `timer_irq` 2/2,
  no Verilator warnings in the kit's own files.
- Vivado 2025.2 (Windows), Ibex SoC at 50 MHz with `hello` in RAM, `check` then `bit`, no errors or
  critical warnings:

  | Board | WNS | WHS | LUT | FF |
  |---|---|---|---|---|
  | `arty_a7_35` | +2.388 ns | +0.123 ns | 3223 (15.5%) | 2091 (5.0%) |
  | `zedboard` | +2.401 ns | +0.086 ns | 3222 (6.1%) | 2091 (2.0%) |

  Methodology warnings left on purpose: SYNTH-15/SYNTH-6 (64 KiB RAM is 16K deep, so Vivado splits it
  without byte-write and without an output register; Ibex needs one-cycle reads), LUTAR-1 (button OR
  PLL-unlocked into the reset synchronizer's CLR), and unused `be_i[3:1]` in `soc_periph`.
- `summary.py` checked against real Vivado 2025.2 `timing_summary.rpt` and `methodology.rpt`.

Simulation note: Ibex flops reset on `negedge rst_ni`. A reset that is low from time 0 gives the
simulator no edge, so the core starts in User mode. The testbench presses reset after a few clocks,
like the board button. On the FPGA the reset pin of the flops acts on the level, so this does not apply.

## Not verified yet

- The bitstreams on a real board (UART output, LEDs).
- Vivado was run through the same Tcl and environment as the Makefile, but not through `make`
  itself (no `make` on that Windows machine). Linux + `make bit` not run yet.
- Quartus flow and its `.sta.summary` parsing: never run.
- UltraScale+ / Versal parts: `clk_pll` has only a 7-series MMCM branch.

## License

Apache License 2.0, see [LICENSE](LICENSE). Copyright 2026 Nguyễn Đình Nhật Nguyên.

Third-party content:
- Ibex (lowRISC, Apache-2.0) is not stored here. `fetch_ibex.py` clones it into `third_party/`.
- `lib/asic2fpga/prim_clock_gating.sv` keeps the port list of lowRISC `prim_clock_gating` (Apache-2.0).
- Pin lines in `boards/arty_a7_35/pins.xdc` and `boards/zedboard/pins.xdc` come from Digilent master XDC
  files (MIT License, Copyright (c) 2017 Digilent).
