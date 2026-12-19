#!/usr/bin/env python3
"""Portable differential accuracy check for the Luau decompiler.

For each ``*.luau`` fixture: run the original with the official Luau runner,
compile it to bytecode at -O0/-O1/-O2, decompile with the lifter, run the
decompiled source, and compare normalized stdout/stderr/exit code. This is
the cross-platform counterpart of ``_harness/check.sh`` (which needs bash);
a fixture may opt into one expected failure via a ``<fixture>.expect``
sidecar containing compile/orig_runtime/decompile/decompiled_runtime/mismatch.

Tool discovery: --compiler/--luau/--lifter, else LUAU_COMPILE_EXE/LUAU_EXE/
LIFTER_EXE, else <repo>/luau-tools/, else target/**/luau-lifter(.exe).

Usage:
    accuracy_check.py [--fixtures DIR] [--opt-levels 0,1,2] [--keep DIR]
                      [--report FILE] [fixture ...]
"""
import argparse
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
EXPECTED_TOKENS = {"compile", "orig_runtime", "decompile", "decompiled_runtime", "mismatch"}
_FILE_RE = re.compile(r"\S*\.luau(?::\d+(?::\d+)?)?")


def normalize(text):
    return _FILE_RE.sub("FILE", text)


def find_tool(explicit, env_name, candidates):
    if explicit:
        return pathlib.Path(explicit).resolve()
    if os.environ.get(env_name):
        return pathlib.Path(os.environ[env_name]).resolve()
    for candidate in candidates:
        if candidate.is_file():
            return candidate.resolve()
    return None


def discover_tools(args):
    exe = ".exe" if sys.platform.startswith("win") else ""
    tools = {
        "compiler": find_tool(args.compiler, "LUAU_COMPILE_EXE",
                              [ROOT / "luau-tools" / f"luau-compile{exe}"]),
        "luau": find_tool(args.luau, "LUAU_EXE", [ROOT / "luau-tools" / f"luau{exe}"]),
        "lifter": find_tool(args.lifter, "LIFTER_EXE", [
            ROOT / "target" / "release" / f"luau-lifter{exe}",
            ROOT / "target" / "debug" / f"luau-lifter{exe}",
            ROOT / "target" / "x86_64-pc-windows-msvc" / "release" / f"luau-lifter{exe}",
        ]),
    }
    missing = [name for name, path in tools.items() if path is None]
    if missing:
        print(f"HARNESS_ERROR: tools not found: {', '.join(missing)} "
              "(pass --compiler/--luau/--lifter or set LUAU_COMPILE_EXE/LUAU_EXE/LIFTER_EXE)",
              file=sys.stderr)
        raise SystemExit(2)
    return tools


def run(argv, timeout=30):
    return subprocess.run([str(a) for a in argv], capture_output=True,
                          text=True, encoding="utf-8", errors="replace", timeout=timeout)


def expected_failure(source):
    sidecar = source.with_suffix(".expect")
    if sidecar.is_file():
        token = sidecar.read_text(encoding="utf-8").strip()
        return token if token in EXPECTED_TOKENS else None
    return None


def check_fixture(source, tools, opt_levels, work):
    """Return (verdict, detail); tries every opt level like check.sh."""
    expected = expected_failure(source)
    try:
        orig = run([tools["luau"], source])
    except subprocess.TimeoutExpired:
        return "FAIL", "orig_runtime: timeout"
    if orig.returncode != 0:
        if expected in ("orig_runtime", "compile"):
            return "EXPECTED_FAIL", "orig runtime failure"
        return "FAIL", f"ORIGERR {normalize(orig.stdout + orig.stderr).splitlines()[:1]}"
    orig_out = normalize(orig.stdout + orig.stderr)
    for opt in opt_levels:
        bc = work / f"{source.stem}.O{opt}.bc"
        dec = work / f"{source.stem}.O{opt}.dec.luau"
        compiled = subprocess.run(
            [str(tools["compiler"]), "--binary", f"-O{opt}", str(source)],
            capture_output=True, timeout=60)
        if compiled.returncode != 0 or not compiled.stdout:
            if expected == "compile":
                return "EXPECTED_FAIL", f"O{opt}: compile failure"
            return "FAIL", f"O{opt}: COMPILE_FAIL {compiled.stderr.decode(errors='replace')[:200]}"
        bc.write_bytes(compiled.stdout)
        try:
            decompiled = run([tools["lifter"], bc], timeout=60)
        except subprocess.TimeoutExpired:
            return "FAIL", f"O{opt}: decompile timeout"
        if decompiled.returncode != 0:
            if expected == "decompile":
                return "EXPECTED_FAIL", f"O{opt}: decompile failure"
            first = (decompiled.stderr or decompiled.stdout).splitlines()[:1]
            return "FAIL", f"O{opt}: DECOMP_FAIL {first}"
        dec.write_text(decompiled.stdout, encoding="utf-8")
        try:
            dec_run = run([tools["luau"], dec])
        except subprocess.TimeoutExpired:
            return "FAIL", f"O{opt}: decompiled runtime timeout"
        dec_out = normalize(dec_run.stdout + dec_run.stderr)
        if dec_run.returncode != 0:
            if expected == "decompiled_runtime":
                return "EXPECTED_FAIL", f"O{opt}: decompiled runtime failure"
            return "FAIL", f"O{opt}: RUNDEC_FAIL {dec_out.splitlines()[:1]}"
        if dec_out != orig_out:
            if expected == "mismatch":
                return "EXPECTED_FAIL", f"O{opt}: expected mismatch"
            return "FAIL", (f"O{opt}: MISMATCH orig[{orig_out!r}] != dec[{dec_out!r}] "
                            f"dec={dec}")
    return "PASS", ""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler")
    parser.add_argument("--luau")
    parser.add_argument("--lifter")
    parser.add_argument("--fixtures", dest="fixtures_dir", type=pathlib.Path,
                        default=ROOT / "_harness" / "_bugs")
    parser.add_argument("--opt-levels", default="0,1,2")
    parser.add_argument("--keep", type=pathlib.Path)
    parser.add_argument("--report", type=pathlib.Path)
    parser.add_argument("names", nargs="*")
    args = parser.parse_args()

    tools = discover_tools(args)
    opt_levels = [int(o) for o in args.opt_levels.split(",") if o.strip() != ""]
    if args.names:
        sources = []
        for name in args.names:
            path = pathlib.Path(name)
            sources.append(path if path.suffix == ".luau" else args.fixtures_dir / f"{name}.luau")
    else:
        sources = sorted(p for p in args.fixtures_dir.glob("*.luau") if ".dec." not in p.name)
    if not sources:
        print(f"HARNESS_ERROR: no .luau fixtures in {args.fixtures_dir}", file=sys.stderr)
        return 2

    owns_work = args.keep is None
    work = args.keep or pathlib.Path(tempfile.mkdtemp(prefix="tovek_accuracy_"))
    work.mkdir(parents=True, exist_ok=True)
    results, all_pass = [], True
    try:
        for source in sources:
            verdict, detail = check_fixture(source, tools, opt_levels, work)
            ok = verdict in ("PASS", "EXPECTED_FAIL")
            all_pass = all_pass and ok
            print(f"{'PASS' if ok else 'FAIL'}    {source.stem}" + (f" : {detail}" if detail else ""))
            results.append({"fixture": source.name, "verdict": verdict, "detail": detail})
    finally:
        if args.report:
            passed = sum(r["verdict"] == "PASS" for r in results)
            report = {"fixtures": len(results), "passed": passed,
                      "expected_failures": sum(r["verdict"] == "EXPECTED_FAIL" for r in results),
                      "failed": [r["fixture"] for r in results if r["verdict"] == "FAIL"],
                      "opt_levels": opt_levels, "tools": {k: str(v) for k, v in tools.items()},
                      "results": results}
            args.report.write_text(json.dumps(report, indent=1), encoding="utf-8")
        if owns_work:
            shutil.rmtree(work, ignore_errors=True)
    print(f"=== {'ALL PASS' if all_pass else 'SOME FAIL'} "
          f"({sum(r['verdict']=='PASS' for r in results)}/{len(results)} fixtures, "
          f"opts {','.join(map(str, opt_levels))}) ===")
    return 0 if all_pass else 1


if __name__ == "__main__":
    raise SystemExit(main())
