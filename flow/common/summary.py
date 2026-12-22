#!/usr/bin/env python3
"""Collect timing and critical warnings of every run under an output folder into summary.md and summary.csv.

A run is a sub-folder holding at least one of:
  timing_summary.rpt   Vivado report_timing_summary  (Design Timing Summary table)
  methodology.rpt      Vivado report_methodology      (rule summary table)
  *.sta.summary        Quartus TimeQuest summary      (Type/Slack/TNS blocks)
  *.log                tool logs, scanned for 'CRITICAL WARNING: [ID]' (Vivado) and 'Critical Warning (ID)' (Quartus)
"""
import argparse
import csv
import re
import sys
from collections import Counter
from pathlib import Path

FIELDS = ["run", "wns", "tns", "whs", "ths", "critical_warnings", "status"]


def parse_vivado_timing(text):
    """Return {'wns','tns','whs','ths'} as floats from the Design Timing Summary table, or {} if absent."""
    lines = text.splitlines()
    for i, line in enumerate(lines):
        if "WNS(ns)" in line and "WHS(ns)" in line:
            names = re.split(r"\s{2,}", line.strip())
            for vals_line in lines[i + 1:i + 4]:
                vals = vals_line.split()
                if vals and set(vals[0]) != {"-"} and len(vals) >= len(names):
                    row = dict(zip(names, vals))
                    return {k: _num(row.get(n)) for k, n in
                            (("wns", "WNS(ns)"), ("tns", "TNS(ns)"), ("whs", "WHS(ns)"), ("ths", "THS(ns)"))}
    return {}


def parse_quartus_sta(text):
    """Worst setup/hold slack and TNS over all corners and clocks of a .sta.summary file."""
    res = {}
    kind = None
    for line in text.splitlines():
        key, _, val = (s.strip() for s in line.partition(":"))
        if key == "Type":
            kind = "setup" if "Setup" in val else "hold" if "Hold" in val else None
        elif kind and key in ("Slack", "TNS"):
            v = _num(val)
            if v is None:
                continue
            name = {"setup": {"Slack": "wns", "TNS": "tns"}, "hold": {"Slack": "whs", "TNS": "ths"}}[kind][key]
            res[name] = v if name not in res else min(res[name], v)
    return res


def parse_methodology(text):
    """Counter of rule IDs with severity Critical Warning from the report_methodology summary table."""
    c = Counter()
    for m in re.finditer(r"^\|?\s*([A-Z][A-Z0-9]*-\d+)\s*\|?\s*Critical Warning\s*\|?\s*.*?\|?\s*(\d+)\s*\|?\s*$",
                         text, re.MULTILINE):
        c[m.group(1)] += int(m.group(2))
    return c


def parse_log_cw(text):
    c = Counter(re.findall(r"^CRITICAL WARNING: \[([^\]]+)\]", text, re.MULTILINE))
    c.update(re.findall(r"^Critical Warning \((\d+)\)", text, re.MULTILINE))
    return c


def _num(s):
    try:
        return float(s)
    except (TypeError, ValueError):
        return None


SCRATCH_DIRS = {"tmp"}   # Vivado -tempDir; hidden ones such as .Xil are skipped too


def is_run(d):
    d = Path(d)
    return any((d / n).is_file() for n in ("timing_summary.rpt", "methodology.rpt", "run.log")) \
        or any(d.glob("*.sta.summary"))


def collect_run(run_dir):
    run_dir = Path(run_dir)
    row = {"run": run_dir.name}
    t = run_dir / "timing_summary.rpt"
    if t.is_file():
        row.update(parse_vivado_timing(t.read_text(errors="replace")))
    for s in run_dir.glob("*.sta.summary"):
        row.update(parse_quartus_sta(s.read_text(errors="replace")))
    cw = Counter()
    m = run_dir / "methodology.rpt"
    if m.is_file():
        cw.update(parse_methodology(m.read_text(errors="replace")))
    for log in run_dir.glob("*.log"):
        cw.update(parse_log_cw(log.read_text(errors="replace")))
    row["critical_warnings"] = " ".join(f"{k}x{v}" for k, v in sorted(cw.items()))
    if row.get("wns") is None and row.get("whs") is None:
        row["status"] = "NO TIMING"
    elif (row.get("wns") or 0) < 0 or (row.get("whs") or 0) < 0:
        row["status"] = "FAIL"
    else:
        row["status"] = "MET"
    return row


def write(rows, out_dir):
    out_dir = Path(out_dir)
    with (out_dir / "summary.csv").open("w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=FIELDS)
        w.writeheader()
        for r in rows:
            w.writerow({k: r.get(k, "") for k in FIELDS})
    fmt = lambda v: "" if v is None else (f"{v:+.3f}" if isinstance(v, float) else str(v))
    md = ["| " + " | ".join(FIELDS) + " |", "|" + "---|" * len(FIELDS)]
    md += ["| " + " | ".join(fmt(r.get(k)) for k in FIELDS) + " |" for r in rows]
    (out_dir / "summary.md").write_text("\n".join(md) + "\n", encoding="utf-8")
    return "\n".join(md)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("out_dir", help="folder whose sub-folders are runs (or a single run folder)")
    args = ap.parse_args(argv)
    out = Path(args.out_dir)
    if not out.is_dir():
        print(f"ERROR: not a folder: {out}", file=sys.stderr)
        return 2
    # Every subfolder is a run (an empty one is a crashed build), except tool scratch folders.
    runs = [out] if is_run(out) else sorted(
        d for d in out.iterdir() if d.is_dir() and d.name not in SCRATCH_DIRS and not d.name.startswith("."))
    if not runs:
        print(f"ERROR: no reports under {out}", file=sys.stderr)
        return 2
    rows = [collect_run(d) for d in runs]
    print(write(rows, out))
    return 1 if any(r["status"] == "FAIL" for r in rows) else 0


if __name__ == "__main__":
    sys.exit(main())
