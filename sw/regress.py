#!/usr/bin/env python3
"""
regress.py — full regression: every program in tb/programs (plus optional
random programs) in all four configurations, each checked against the golden
model. Assertions in rtl/core_checker.sv abort the simulation on violation,
which this script reports as a FAIL.

Configurations:  BHT+BTB / static predictor  x  TLB+cache / no hierarchy

Usage:
    python3 sw/regress.py [--sim obj_dir/Vtb_core] [--fuzz N] [--fuzz-start S]
                          [--cov-dir cov] [--only name,name] [--max-cycles N]

With --cov-dir the simulator must be the coverage build (`make cov` does
this): each run writes <cov-dir>/<test>__<config>.dat via +COV_FILE.
"""
import argparse
import glob
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fuzz  # noqa: E402

TRAP_VECTOR = "0x100"
CONFIGS = [("bht_cache", []), ("static_cache", ["+STATIC_PRED"]),
           ("bht_nocache", ["+NO_CACHE"]), ("static_nocache", ["+STATIC_PRED", "+NO_CACHE"])]


def sh(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def run_one(sim, hexf, golden_text, plusargs, max_cycles, cov_file=None):
    """Returns (ok, message)."""
    cmd = [sim, f"+PROGRAM={hexf}", f"+MAX_CYCLES={max_cycles}"] + plusargs
    if cov_file:
        cmd.append(f"+COV_FILE={cov_file}")
    p = sh(cmd)
    out = p.stdout + p.stderr
    if p.returncode != 0 or "Assertion failed" in out or "core_checker:" in out or "%Error" in out:
        first = next((ln for ln in out.splitlines() if "core_checker" in ln or "%Error" in ln), out[-200:])
        return False, f"simulator error: {first.strip()}"
    if "EBREAK retired" not in out:
        return False, "did not reach EBREAK"
    with open("retire_log.txt", encoding="utf-8") as f:
        rtl = f.read()
    if rtl != golden_text:
        return False, "retirement trace differs from golden model"
    return True, ""


def golden(hexf, out_path):
    r = sh([sys.executable, "sw/golden_model.py", hexf, "--max-instrs", "100000",
            "--out", out_path, "--trap-vector", TRAP_VECTOR])
    if r.returncode != 0:
        raise RuntimeError(f"golden model failed on {hexf}: {r.stderr.strip()[-300:]}")
    with open(out_path, encoding="utf-8") as f:
        return f.read()


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--sim", default="obj_dir/Vtb_core")
    ap.add_argument("--max-cycles", type=int, default=100000)
    ap.add_argument("--fuzz", type=int, default=0, help="number of random programs")
    ap.add_argument("--fuzz-start", type=int, default=1)
    ap.add_argument("--cov-dir", default=None)
    ap.add_argument("--only", default=None, help="comma-separated program names")
    args = ap.parse_args()

    if not os.path.exists(args.sim):
        sys.exit(f"ERROR: {args.sim} not found (run `make build` or `make cov_build`)")
    if args.cov_dir:
        os.makedirs(args.cov_dir, exist_ok=True)

    tests = []   # (name, hex path)
    only = set(args.only.split(",")) if args.only else None
    for s in sorted(glob.glob("tb/programs/*.s")):
        name = os.path.basename(s)[:-2]
        if only and name not in only:
            continue
        hexf = s[:-2] + ".hex"
        r = sh([sys.executable, "sw/asm.py", s, "-o", hexf])
        if r.returncode != 0:
            sys.exit(f"assembler failed on {s}:\n{r.stderr}")
        tests.append((name, hexf))

    tmp = tempfile.mkdtemp(prefix="rv32i_fuzz_")
    for seed in range(args.fuzz_start, args.fuzz_start + args.fuzz):
        s = os.path.join(tmp, f"fuzz_{seed}.s")
        with open(s, "w", encoding="utf-8") as f:
            f.write(fuzz.generate(seed))
        hexf = s[:-2] + ".hex"
        r = sh([sys.executable, "sw/asm.py", s, "-o", hexf])
        if r.returncode != 0:
            sys.exit(f"assembler failed on fuzz seed {seed}:\n{r.stderr}")
        tests.append((f"fuzz_{seed}", hexf))

    fails, total = [], 0
    for name, hexf in tests:
        gtext = golden(hexf, "golden_log.txt")
        status = []
        for cfg, plus in CONFIGS:
            total += 1
            cov = os.path.join(args.cov_dir, f"{name}__{cfg}.dat") if args.cov_dir else None
            ok, msg = run_one(args.sim, hexf, gtext, plus, args.max_cycles, cov)
            status.append("ok" if ok else "FAIL")
            if not ok:
                fails.append((name, cfg, msg))
        if not name.startswith("fuzz_") or "FAIL" in status:
            print(f"  {name:<28} " + "  ".join(f"{c}:{s}" for (c, _), s in zip(CONFIGS, status)))

    n_fuzz = args.fuzz
    print(f"\nregress: {len(tests) - n_fuzz} directed programs + {n_fuzz} random programs "
          f"x {len(CONFIGS)} configs = {total} runs, {len(fails)} failures")
    for name, cfg, msg in fails:
        print(f"  FAIL {name} [{cfg}]: {msg}")
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
