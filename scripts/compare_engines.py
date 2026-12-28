"""Compile the five local Luau benchmarks and compare both TovekPro engines."""
import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "benchmarks" / "luau"
EXE = ".exe" if sys.platform == "win32" else ""


def run(*args):
    proc = subprocess.run(args, capture_output=True, timeout=90)
    if proc.returncode:
        raise RuntimeError(f"{args}: {proc.stderr.decode(errors='replace')[:1500]}")
    return proc.stdout


def measures(source):
    # These structural counts are review aids, not a readability grade.
    text = source.decode("utf-8")
    return {
        "lines": len(text.splitlines()),
        "generic": len(set(re.findall(r"\b(?:v|p|arg|var|upvalue)\d+\b", text))),
        "methods": len(re.findall(r"\bfunction\s+\w+:\w+\(", text)),
        "long_lines": sum(len(line.expandtabs(4)) > 110 for line in text.splitlines()),
    }


def compare(args):
    compiler = args.tools / ("luau-compile" + EXE)
    runtime = args.tools / ("luau" + EXE)
    lifter = args.bin / ("luau-lifter" + EXE)
    timer = args.bin / "examples" / ("compare_engines" + EXE)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    results = {}
    sources = sorted(SCRIPTS.glob("*.luau"))
    if len(sources) != 5:
        raise RuntimeError("Expected the five benchmark files")
    for source in sources:
        name = source.stem
        expected = run(runtime, source)
        code = run(compiler, "--binary", f"-O{args.opt}", "-g0", source)
        bytecode = out / (name + ".luac")
        bytecode.write_bytes(code)
        info = results[name] = {"original": measures(source.read_bytes())}
        for engine, prefix in [("classic", []), ("v3", ["v3"])]:
            target = out / engine / source.name
            target.parent.mkdir(exist_ok=True)
            record = info[engine] = {"equivalent_output": False}
            try:
                run(lifter, *prefix, bytecode, "--script-name", name, "--pro", "-o", target)
                record.update(measures(target.read_bytes()))
                run(compiler, "--binary", f"-O{args.opt}", "-g0", target)
                record["equivalent_output"] = run(runtime, target) == expected
            except (RuntimeError, subprocess.TimeoutExpired) as error:
                record["error"] = str(error)
            print(name, engine, record, flush=True)
    if args.rounds:
        rows = run(timer, str(args.rounds), *(out / (s.stem + ".luac") for s in sources))
        for row in rows.decode().splitlines():
            name, engine, median, p95 = row.split()
            results[name][engine].update(median_ms=int(median) / 1e6, p95_ms=int(p95) / 1e6)
    report = {"opt": args.opt, "debug": 0, "rounds": args.rounds, "scripts": results}
    (out / "results.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    return int(not all(case[e]["equivalent_output"] for case in results.values() for e in ("classic", "v3")))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tools", type=Path, required=True, help="Directory containing luau and luau-compile")
    parser.add_argument("--bin", type=Path, default=ROOT / "target" / "release")
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--opt", type=int, choices=[0, 1, 2], default=1)
    parser.add_argument("--rounds", type=int, default=51, help="Zero runs only functional checks")
    arguments = parser.parse_args()
    if arguments.rounds < 0:
        parser.error("--rounds must be non-negative")
    sys.exit(compare(arguments))
