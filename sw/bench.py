#!/usr/bin/env python3
"""bench.py — run locality programs with and without TLB+cache, print a table."""
import re
import subprocess
import sys

SIM = "obj_dir/Vtb_core"
MAXC = 100000
PROGRAMS = ["loc_spatial", "loc_temporal", "loc_conflict",
            "loc_tlb_fit", "loc_tlb_thrash", "mem_func"]


def run(cmd):
    return subprocess.run(cmd, capture_output=True, text=True, check=True).stdout


def kv(text):
    return {k: float(v) for k, v in re.findall(r"(\w+)=([\d.]+)", text)}


def line(out, tag):
    for ln in out.splitlines():
        if tag in ln:
            return ln
    return None


rows = []
for name in PROGRAMS:
    src, hexf = f"tb/programs/{name}.s", f"tb/programs/{name}.hex"
    run([sys.executable, "sw/asm.py", src, "-o", hexf])
    run([sys.executable, "sw/golden_model.py", hexf,
         "--max-instrs", str(MAXC), "--out", "golden_log.txt"])
    gold = open("golden_log.txt").read()
    for mode, extra in (("cache+tlb", []), ("no cache", ["+NO_CACHE"])):
        out = run([SIM, f"+PROGRAM={hexf}", f"+MAX_CYCLES={MAXC}"] + extra)
        s, m = line(out, "STATS predictor"), line(out, "MEMSTATS")
        if s is None or m is None:
            rows.append(f"| {name} | {mode} | did not reach EBREAK | | | | | | |")
            continue
        s, m = kv(s), kv(m)
        ok = "PASS" if open("retire_log.txt").read() == gold else "FAIL"
        rows.append(
            f"| {name} | {mode} | {int(s['cycles'])} | {int(s['instret'])} | "
            f"{s['CPI']:.3f} | {m['cpi_no_mem_stall']:.3f} | "
            f"{int(m['mem_stall_cycles'])} | {m['dcache_hit_rate']:.1f} | "
            f"{m['tlb_hit_rate']:.1f} | {ok} |")

print("| Program | Mode | Cycles | Instrs | CPI | CPI (ideal mem) | Mem-stall cycles "
      "| D$ hit % | TLB hit % | Trace vs golden |")
print("| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |")
print("\n".join(rows))