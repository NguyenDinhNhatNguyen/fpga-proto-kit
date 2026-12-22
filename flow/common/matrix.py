#!/usr/bin/env python3
"""Run one build command for every FREQ x VARIANT pair, in parallel, each in its own out/<run>/ folder.

Example:
  matrix.py --freq 20,40,80,100 --variant small_ram,big_ram --jobs 3 -- make bit BOARD=zedboard
Each run gets the environment FREQ, VARIANT and OUT_DIR, and its output goes to OUT_DIR/run.log.
When all runs end, summary.py writes out/summary.md.
"""
import argparse
import itertools
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import summary  # noqa: E402


def run_name(freq, variant):
    return f"{freq}MHz" + (f"_{variant}" if variant else "")


def run_one(cmd, out_root, freq, variant):
    out_dir = Path(out_root) / run_name(freq, variant)
    out_dir.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, FREQ=str(freq), VARIANT=variant or "", OUT_DIR=str(out_dir.resolve()))
    with (out_dir / "run.log").open("w", encoding="utf-8") as log:
        rc = subprocess.call(cmd, env=env, stdout=log, stderr=subprocess.STDOUT)
    return out_dir.name, rc


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--freq", required=True, help="comma list of MHz values")
    ap.add_argument("--variant", default="", help="comma list of variant names (optional)")
    ap.add_argument("--jobs", type=int, default=2, help="parallel runs (each Vivado run needs RAM)")
    ap.add_argument("--out", default="out")
    ap.add_argument("cmd", nargs=argparse.REMAINDER, help="-- command to run")
    args = ap.parse_args(argv)
    cmd = args.cmd[1:] if args.cmd[:1] == ["--"] else args.cmd
    if not cmd:
        ap.error("give the build command after --")
    freqs = [f.strip() for f in args.freq.split(",") if f.strip()]
    for f in freqs:
        if not f.replace(".", "", 1).isdigit():
            ap.error(f"bad frequency '{f}'")
    variants = [v.strip() for v in args.variant.split(",") if v.strip()] or [""]
    pairs = list(itertools.product(freqs, variants))
    with ThreadPoolExecutor(max_workers=max(1, args.jobs)) as ex:
        results = list(ex.map(lambda p: run_one(cmd, args.out, *p), pairs))
    for name, rc in results:
        print(f"{name}: exit {rc}")
    rows = [summary.collect_run(Path(args.out) / name) for name, _ in results]
    print(summary.write(rows, args.out))
    return 1 if any(rc for _, rc in results) or any(r["status"] == "FAIL" for r in rows) else 0


if __name__ == "__main__":
    sys.exit(main())
