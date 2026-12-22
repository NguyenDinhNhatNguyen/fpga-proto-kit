#!/usr/bin/env python3
"""Read a simulator-style filelist (.f) and check it, or turn it into Tcl for the build flow.

Supported lines:  path/to/file.sv   +incdir+dir1+dir2   +define+A=1+B   -f other.f   -F other.f
Comments start with // or #. ${VAR} and $VAR are expanded from the environment.
Relative paths resolve against the folder of the .f file that holds them
(the -F convention; used for -f too so a filelist works from any working dir).
"""
import argparse
import os
import re
import sys
from pathlib import Path

CONFLICT_RE = re.compile(r"^(<<<<<<<|=======|>>>>>>>)( |$)")


class FilelistError(Exception):
    pass


def _expand(token, base):
    token = os.path.expandvars(token)
    if "$" in token:
        raise FilelistError(f"undefined environment variable in '{token}'")
    p = Path(token)
    return p if p.is_absolute() else (base / p)


def parse(path, _seen=None):
    """Return {'files': [Path], 'incdirs': [Path], 'defines': {name: value|None}, 'issues': [str]}."""
    path = Path(path).resolve()
    seen = _seen if _seen is not None else set()
    if path in seen:
        raise FilelistError(f"filelist included twice (loop?): {path}")
    seen.add(path)
    if not path.is_file():
        raise FilelistError(f"filelist not found: {path}")

    out = {"files": [], "incdirs": [], "defines": {}, "issues": []}
    base = path.parent
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    i = 0
    while i < len(lines):
        raw = lines[i]
        lineno = i + 1
        i += 1
        if CONFLICT_RE.match(raw):
            out["issues"].append(f"{path}:{lineno}: git conflict marker")
            continue
        line = re.split(r"//|#", raw, maxsplit=1)[0].strip()
        if not line:
            continue
        tokens = line.split()
        j = 0
        while j < len(tokens):
            tok = tokens[j]
            j += 1
            if tok.startswith("+incdir+"):
                for d in filter(None, tok[len("+incdir+"):].split("+")):
                    out["incdirs"].append(_expand(d, base).resolve())
            elif tok.startswith("+define+"):
                for d in filter(None, tok[len("+define+"):].split("+")):
                    name, _, value = d.partition("=")
                    out["defines"][name] = value if _ else None
            elif tok in ("-f", "-F"):
                if j >= len(tokens):
                    raise FilelistError(f"{path}:{lineno}: {tok} without a file")
                sub = parse(_expand(tokens[j], base), seen)
                j += 1
                out["files"] += sub["files"]
                out["incdirs"] += sub["incdirs"]
                out["defines"].update(sub["defines"])
                out["issues"] += sub["issues"]
            elif tok.startswith("-") or tok.startswith("+"):
                out["issues"].append(f"{path}:{lineno}: unsupported option '{tok}' ignored")
            else:
                out["files"].append(_expand(tok, base).resolve())
    return out


def check(fl):
    """Return a list of problems: parse issues, missing or duplicate files, conflict markers in sources."""
    problems = list(fl["issues"])
    seen = set()
    for f in fl["files"]:
        if f in seen:
            problems.append(f"duplicate file: {f}")
            continue
        seen.add(f)
        if not f.is_file():
            problems.append(f"missing file: {f}")
            continue
        with f.open(encoding="utf-8", errors="replace") as fh:
            for n, line in enumerate(fh, 1):
                if CONFLICT_RE.match(line):
                    problems.append(f"{f}:{n}: git conflict marker")
                    break
    for d in fl["incdirs"]:
        if not d.is_dir():
            problems.append(f"missing include dir: {d}")
    return problems


def _tcl_list(items):
    return " ".join("{" + str(x).replace("\\", "/") + "}" for x in items)


def to_tcl(fl):
    """Tcl variables the vendor build scripts source: FL_FILES, FL_INCDIRS, FL_DEFINES (NAME or NAME=VALUE)."""
    defs = [k if v is None else f"{k}={v}" for k, v in fl["defines"].items()]
    files = list(dict.fromkeys(fl["files"]))
    return (f"set FL_FILES [list {_tcl_list(files)}]\n"
            f"set FL_INCDIRS [list {_tcl_list(dict.fromkeys(fl['incdirs']))}]\n"
            f"set FL_DEFINES [list {_tcl_list(defs)}]\n")


def to_flat(fl):
    lines = [f"+incdir+{d.as_posix()}" for d in dict.fromkeys(fl["incdirs"])]
    lines += [f"+define+{k}" + ("" if v is None else f"={v}") for k, v in fl["defines"].items()]
    lines += [f.as_posix() for f in dict.fromkeys(fl["files"])]
    return "\n".join(lines) + "\n"


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("check", help="report missing/duplicate files and conflict markers; exit 1 on any")
    c.add_argument("filelist")
    t = sub.add_parser("tcl", help="write the filelist as Tcl variables")
    t.add_argument("filelist")
    t.add_argument("-o", "--output", required=True)
    fl_ = sub.add_parser("flat", help="write one flat .f with absolute paths (for Verilator, Icarus, VCS)")
    fl_.add_argument("filelist")
    fl_.add_argument("-o", "--output", required=True)
    args = ap.parse_args(argv)
    try:
        fl = parse(args.filelist)
    except FilelistError as e:
        print(f"ERROR: {e}", file=sys.stderr)
        return 2
    if args.cmd == "check":
        problems = check(fl)
        for p in problems:
            print(f"ERROR: {p}")
        print(f"{len(fl['files'])} files, {len(fl['incdirs'])} include dirs, "
              f"{len(fl['defines'])} defines, {len(problems)} problems")
        return 1 if problems else 0
    Path(args.output).parent.mkdir(parents=True, exist_ok=True)
    Path(args.output).write_text(to_tcl(fl) if args.cmd == "tcl" else to_flat(fl), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
