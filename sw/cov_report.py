#!/usr/bin/env python3
"""
cov_report.py — merge Verilator functional-coverage files and report holes.

Reads every *.dat in the given directory (written by the coverage build via
tb/sim_main.cpp), sums the hit counts of each `cover property` bin declared in
rtl/core_checker.sv, and prints a per-category summary plus the list of bins
that were never hit. Also counts the assertions declared in core_checker.sv.

Usage:
    python3 sw/cov_report.py cov [--fail-under 100] [--md docs/phase4/coverage_results.md]
Exit status is 1 if coverage is below --fail-under (default 0 = never fails).
"""
import argparse
import glob
import os
import re
import sys

# Bins that cannot be hit by any legal program. Each needs a reason; they are
# listed in the report and excluded from the coverage percentage.
WAIVERS = {
    "cv_haz_fwd_link_value_exmem":
        "a JAL/JALR always flushes the instruction behind it, so no consumer is in EX while the "
        "link value is in EX/MEM (the WB_PC4 branch of exmem_fwd_data is dead logic)",
    "cv_haz_fwd_link_value_memwb":
        "the first instruction at a jump target reaches EX 3 cycles after the jump, when the jump "
        "has already left MEM/WB; its link value arrives through the regfile bypass instead",
}

CATEGORIES = [("cv_haz_", "Hazards (forwarding, load-use)"),
              ("cv_br_", "Branches & predictor"),
              ("cv_exc_", "Exceptions"),
              ("cv_mem_", "Cache / TLB / memory stalls")]


def parse_dat(path):
    """Yield (bin_name, count) for user-coverage points of one .dat file."""
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if not line.startswith("C '"):
                continue
            key, _, count = line[3:].rpartition("' ")
            fields = {}
            for item in key.split("\x01"):
                if "\x02" in item:
                    k, v = item.split("\x02", 1)
                    fields[k] = v
            if not fields.get("page", "").startswith("v_user"):
                continue
            yield fields.get("o", "?"), int(count)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[1])
    ap.add_argument("cov_dir")
    ap.add_argument("--fail-under", type=float, default=0.0)
    ap.add_argument("--md", default=None, help="also write a markdown table here")
    ap.add_argument("--checker", default="rtl/core_checker.sv")
    args = ap.parse_args()

    files = sorted(glob.glob(os.path.join(args.cov_dir, "*.dat")))
    if not files:
        sys.exit(f"no .dat files in {args.cov_dir}")
    hits = {}
    for p in files:
        for name, cnt in parse_dat(p):
            hits[name] = hits.get(name, 0) + cnt

    n_assert = 0
    if os.path.exists(args.checker):
        n_assert = len(re.findall(r"^\s*`ASSERT_P\(", open(args.checker, encoding="utf-8").read(), re.M))

    waived = {n: why for n, why in WAIVERS.items() if hits.get(n, 0) == 0}
    for n in waived:
        hits.pop(n, None)          # excluded from the percentage
    rows, total_hit, total = [], 0, 0
    holes = []
    for prefix, title in CATEGORIES:
        bins = sorted(n for n in hits if n.startswith(prefix))
        got = [n for n in bins if hits[n] > 0]
        total += len(bins)
        total_hit += len(got)
        holes += [n for n in bins if hits[n] == 0]
        rows.append((title, len(got), len(bins)))
    other = [n for n in hits if not n.startswith(tuple(p for p, _ in CATEGORIES))]
    for n in other:
        total += 1
        total_hit += hits[n] > 0
        if hits[n] == 0:
            holes.append(n)

    pct = 100.0 * total_hit / total if total else 0.0
    print(f"functional coverage from {len(files)} runs, {n_assert} assertions in {args.checker}")
    print(f"{'category':<36}{'hit':>5}{'bins':>6}{'%':>8}")
    for title, g, b in rows:
        print(f"{title:<36}{g:>5}{b:>6}{(100.0 * g / b if b else 0):>8.1f}")
    print(f"{'TOTAL':<36}{total_hit:>5}{total:>6}{pct:>8.1f}")
    if holes:
        print("\nuncovered bins:")
        for h in holes:
            print(f"  {h}")
    else:
        print("\nno uncovered bins")
    if waived:
        print("\nwaived (structurally unreachable):")
        for n, why in waived.items():
            print(f"  {n}: {why}")

    if args.md:
        os.makedirs(os.path.dirname(args.md) or ".", exist_ok=True)
        with open(args.md, "w", encoding="utf-8") as f:
            f.write("| Category | Bins hit | Bins | Coverage |\n| :--- | ---: | ---: | ---: |\n")
            for title, g, b in rows:
                f.write(f"| {title} | {g} | {b} | {100.0 * g / b if b else 0:.1f}% |\n")
            f.write(f"| **Total** | **{total_hit}** | **{total}** | **{pct:.1f}%** |\n\n")
            if waived:
                f.write("Waived bins (excluded from the percentage):\n\n")
                for n, why in waived.items():
                    f.write(f"* `{n}`: {why}\n")
                f.write("\n")
            f.write("| Bin | Hits |\n| :--- | ---: |\n")
            for n in sorted(hits):
                f.write(f"| `{n}` | {hits[n]} |\n")
    sys.exit(1 if pct < args.fail_under else 0)


if __name__ == "__main__":
    main()
