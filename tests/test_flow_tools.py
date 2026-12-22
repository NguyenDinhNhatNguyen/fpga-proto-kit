"""Tests for flow/common. Report samples here are hand-made in the layout of Vivado
report_timing_summary / report_methodology and Quartus .sta.summary; check them once
against a real report from your tool version."""
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "flow" / "common"))
import filelist  # noqa: E402
import matrix  # noqa: E402
import summary  # noqa: E402

VIVADO_TIMING = """\
------------------------------------------------------------------------------------------------
| Design Timing Summary
| ---------------------
------------------------------------------------------------------------------------------------

    WNS(ns)      TNS(ns)  TNS Failing Endpoints  TNS Total Endpoints      WHS(ns)      THS(ns)  THS Failing Endpoints  THS Total Endpoints     WPWS(ns)     TPWS(ns)  TPWS Failing Endpoints  TPWS Total Endpoints
    -------      -------  ---------------------  -------------------      -------      -------  ---------------------  -------------------     --------     --------  ----------------------  --------------------
     -0.277      -12.500                     9                 4000       -0.274       -1.100                      9                 4000        3.750        0.000                       0                  1500
"""

METHODOLOGY = """\
Rule       Severity          Description                  Violations
---------  ----------------  ---------------------------  ----------
TIMING-14  Critical Warning  LUT on the clock tree        1
TIMING-18  Warning           Missing input or output delay  4
"""

QUARTUS_STA = """\
Type  : Slow 1200mV 85C Model Setup 'clk'
Slack : 2.345
TNS   : 0.000

Type  : Fast 1200mV 0C Model Setup 'clk'
Slack : 1.500
TNS   : 0.000

Type  : Slow 1200mV 85C Model Hold 'clk'
Slack : 0.312
TNS   : 0.000
"""


def test_vivado_timing_parsed():
    t = summary.parse_vivado_timing(VIVADO_TIMING)
    assert t == {"wns": -0.277, "tns": -12.5, "whs": -0.274, "ths": -1.1}


def test_vivado_timing_absent():
    assert summary.parse_vivado_timing("no table here") == {}


def test_quartus_takes_worst_corner():
    assert summary.parse_quartus_sta(QUARTUS_STA) == {"wns": 1.5, "tns": 0.0, "whs": 0.312, "ths": 0.0}


def test_methodology_counts_only_critical():
    assert dict(summary.parse_methodology(METHODOLOGY)) == {"TIMING-14": 1}


def test_log_critical_warnings():
    log = "CRITICAL WARNING: [Constraints 18-512] x\nCRITICAL WARNING: [Constraints 18-512] y\nWARNING: [Synth 8-1] z\n"
    assert dict(summary.parse_log_cw(log)) == {"Constraints 18-512": 2}


def test_summary_folder(tmp_path):
    fail = tmp_path / "100MHz"
    fail.mkdir()
    (fail / "timing_summary.rpt").write_text(VIVADO_TIMING)
    (fail / "methodology.rpt").write_text(METHODOLOGY)
    met = tmp_path / "20MHz"
    met.mkdir()
    (met / "top.sta.summary").write_text(QUARTUS_STA)
    (tmp_path / "empty").mkdir()
    assert summary.main([str(tmp_path)]) == 1
    md = (tmp_path / "summary.md").read_text()
    assert "| 100MHz | -0.277 | -12.500 | -0.274 | -1.100 | TIMING-14x1 | FAIL |" in md
    assert "| 20MHz | +1.500 |" in md and "MET" in md
    assert "| empty |" in md and "NO TIMING" in md


METHODOLOGY_2025 = """\
+----------+------------------+--------------------------------------------+--------+
| Rule     | Severity         | Description                                | Checks |
+----------+------------------+--------------------------------------------+--------+
| LUTAR-1  | Warning          | LUT drives async reset alert               | 1      |
| TIMING-14| Critical Warning | LUT on the clock tree                      | 2      |
+----------+------------------+--------------------------------------------+--------+
"""


def test_methodology_vivado_2025_table():
    # Layout copied from a Vivado 2025.2 report_methodology summary (rows changed).
    assert dict(summary.parse_methodology(METHODOLOGY_2025)) == {"TIMING-14": 2}


def test_single_run_folder_with_vivado_tmp_subdir(tmp_path):
    # Vivado leaves tmp/ and .Xil/ inside the run folder: they are not runs.
    (tmp_path / "timing_summary.rpt").write_text(VIVADO_TIMING)
    (tmp_path / "tmp").mkdir()
    summary.main([str(tmp_path)])
    md = (tmp_path / "summary.md").read_text()
    assert f"| {tmp_path.name} | -0.277 |" in md and "| tmp |" not in md


def _write(p, text):
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(text)
    return p


def test_filelist_nested_defines_incdirs(tmp_path, monkeypatch):
    monkeypatch.setenv("IP_ROOT", str(tmp_path / "ip"))
    _write(tmp_path / "ip/uart.sv", "module uart; endmodule\n")
    _write(tmp_path / "ip/ip.f", "uart.sv  // comment\n+incdir+inc\n")
    (tmp_path / "ip/inc").mkdir()
    _write(tmp_path / "rtl/top.sv", "module top; endmodule\n")
    top = _write(tmp_path / "rtl/top.f",
                 "# top filelist\n+define+FPGA+CLK_MHZ=20\n-F ${IP_ROOT}/ip.f\ntop.sv\n")
    fl = filelist.parse(top)
    assert [f.name for f in fl["files"]] == ["uart.sv", "top.sv"]
    assert fl["incdirs"] == [(tmp_path / "ip/inc").resolve()]
    assert fl["defines"] == {"FPGA": None, "CLK_MHZ": "20"}
    assert filelist.check(fl) == []
    tcl = filelist.to_tcl(fl)
    assert "set FL_DEFINES [list {FPGA} {CLK_MHZ=20}]" in tcl
    flat = filelist.to_flat(fl).splitlines()
    assert flat[0].startswith("+incdir+") and flat[1:3] == ["+define+FPGA", "+define+CLK_MHZ=20"]
    assert flat[3].endswith("/ip/uart.sv") and flat[4].endswith("/rtl/top.sv")


def test_filelist_finds_problems(tmp_path):
    _write(tmp_path / "a.sv", "module a;\n<<<<<<< Updated upstream\nendmodule\n")
    f = _write(tmp_path / "top.f", "a.sv\na.sv\nmissing.sv\n<<<<<<< Updated upstream\n+incdir+nodir\n")
    problems = filelist.check(filelist.parse(f))
    text = "\n".join(problems)
    assert "top.f:4: git conflict marker" in text
    assert "duplicate file" in text
    assert "missing file" in text and "missing.sv" in text
    assert "a.sv:2: git conflict marker" in text
    assert "missing include dir" in text
    assert filelist.main(["check", str(f)]) == 1


def test_filelist_loop_and_undefined_var(tmp_path, monkeypatch):
    _write(tmp_path / "a.f", "-f b.f\n")
    _write(tmp_path / "b.f", "-f a.f\n")
    with pytest.raises(filelist.FilelistError, match="twice"):
        filelist.parse(tmp_path / "a.f")
    monkeypatch.delenv("NOPE_VAR", raising=False)
    _write(tmp_path / "c.f", "${NOPE_VAR}/x.sv\n")
    with pytest.raises(filelist.FilelistError, match="undefined"):
        filelist.parse(tmp_path / "c.f")


def test_matrix_runs_every_pair(tmp_path):
    # Fake build: write a timing report whose WNS depends on FREQ.
    script = _write(tmp_path / "fake_build.py", (
        "import os, pathlib\n"
        "wns = 0.5 if int(os.environ['FREQ']) < 80 else -0.1\n"
        "row = f'  {wns}  0.0  0  1  0.010  0.0  0  1  1.0  0.0  0  1'\n"
        "hdr = '    WNS(ns)      TNS(ns)  TNS Failing Endpoints  TNS Total Endpoints      WHS(ns)      THS(ns)  THS Failing Endpoints  THS Total Endpoints     WPWS(ns)     TPWS(ns)  TPWS Failing Endpoints  TPWS Total Endpoints'\n"
        "pathlib.Path(os.environ['OUT_DIR'], 'timing_summary.rpt').write_text(hdr + '\\n' + row + '\\n')\n"
        "print('variant', os.environ['VARIANT'])\n"))
    out = tmp_path / "out"
    rc = matrix.main(["--freq", "20,100", "--variant", "a,b", "--jobs", "2", "--out", str(out),
                      "--", sys.executable, str(script)])
    assert rc == 1  # 100 MHz runs fail timing
    assert sorted(p.name for p in out.iterdir() if p.is_dir()) == ["100MHz_a", "100MHz_b", "20MHz_a", "20MHz_b"]
    assert "variant b" in (out / "20MHz_b" / "run.log").read_text()
    md = (out / "summary.md").read_text()
    assert "| 20MHz_a | +0.500 |" in md and "| 100MHz_b | -0.100 |" in md
