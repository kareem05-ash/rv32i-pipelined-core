# Phase 4 (Bonus) — AI Usage Log

**AI tool used:** Claude (Anthropic), chat interface with a Linux sandbox (Verilator 5.020, Python 3).

> Draft written from the actual session. The team should edit the prompt summary to match what each member asked and add their own verification notes before submitting.

## 1. Prompts and outputs

| Step | Prompt summary | AI output summary |
| :--- | :--- | :--- |
| 1. Review | Uploaded the repository zip; asked for a review of the finished Phases 0-3, fixes for any problems, then Phase 4 (bonus), an updated zip for a new branch, and commit messages. | Built the design in Verilator, ran every program in 4 configurations against `golden_model.py`, wrote a random differential fuzzer (about 3,500 programs), and read all RTL, scripts and reports. Found a golden-model crash on `sb`/`sh`, 8 broken report image links, no `--trap-vector` pass-through in `make test`, dead `WB_PC4` forwarding logic and a redundant `halt_ahead` guard. |
| 2. Phase 4 | Implement Verilator-compatible assertions (at least 4 invariants) and functional coverage. | Wrote `rtl/core_checker.sv` (45 assertions, 90 cover bins), probes in `core_top.sv`, `tb/sim_main.cpp` (custom main that writes the coverage file), `sw/regress.py`, `sw/fuzz.py`, `sw/cov_report.py`, Makefile targets, testbench watchdog, and 5 directed programs. |

## 2. Verification and corrections

* **Assertions do not fire on the correct design:** 892 regression runs (23 directed + 200 random programs x 4 configurations) with all assertions on, 0 failures.
* **Assertions do fire on broken designs:** 10 bugs were injected one at a time; each was caught by a named assertion. With assertions compiled out, the golden diff missed 4 of them (see `phase4_report.md`).
* **Two mutants were first missed** by the existing test suite (BTB without tag compare; trap after `EBREAK`). Rather than weaken the assertions, two directed programs were added.
* **Coverage holes drove tests:** the first coverage run hit 94.4%. The missing 2-bit-counter transitions led to `bp_counter_fsm.s`, whose expected `branches = 18, mispredicts = 7` was derived by hand before running and matched.
* **A wrong assumption was corrected by measurement:** the link-value forwarding bins looked like a missing-test hole; a targeted program showed they are structurally unreachable, so they are waived with a written reason instead of padded with a fake test.
* **Tool limitation worked around:** Verilator 5.020's generated `--binary` main does not write `coverage.dat`; a small custom C++ main was added for the coverage build only.
* **Not verified:** only Verilator 5.020 was used; waveform screenshots for Phase 4 were not captured in the sandbox.
