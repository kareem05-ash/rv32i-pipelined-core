# Phase 3 - Memory Hierarchy: AI Usage Log

**AI Tool Used:** Claude (Anthropic). The AI could not run Verilator or the repository in this phase; all RTL and tests were run on the team's machine and the output was pasted back.

## 1. Summary of Prompts & AI Outputs

| Step | User Prompt Summary | AI Output Summary |
| :--- | :--- | :--- |
| **1. Repo setup** | Shared the project structure and files from Phases 0-1 and asked to clone and plan Phase 3. | Gave clone and branch commands. Noticed that the pasted files had no Phase 2 code and asked for `git branch -a` / `git log`. Those showed PR #3 had been merged into the `ph/1` branch instead of `main`; the AI gave the merge commands and fixed the missing git identity. |
| **2. Plan** | Asked for the Phase 3 design. | Proposed: direct-mapped write-through no-write-allocate cache, 8-entry FIFO TLB, hardware single-level page walker with a non-identity preloaded page table, backing-memory latency wrapper, stall in `core_top`. |
| **3. Cache** | Started on `cache.sv`. | Generated `cache.sv` (FSM refill, hit/miss counters, sub-word handling), `mem_backend.sv` and a self-checking `tb_cache.sv` with a shadow memory model, and the `test_cache` Makefile target. |
| **4. Integration** | Asked for whatever achieves the Phase 3 requirement after sharing the real Phase 2 `core_top.sv`, `mem_stage.sv`, `if_stage.sv`, `ex_stage.sv`, `tb_core.sv`. | Generated `tlb.sv`, `ptw.sv`, the new `mem_stage.sv`, the stall logic in `core_top.sv`, `tb_tlb.sv`, `MEMSTATS` and `+NO_CACHE` in `tb_core.sv`, six locality/functional programs and `sw/bench.py`. Predicted hit rates in advance. |
| **5. Reading the numbers** | Pasted the benchmark table. | Explained why the cache loses on streaming and conflict patterns, and derived the closed-form stall-cycle count used in the report's hand check. |
| **6. Documentation** | Shared the Phase 2 report and AI log; asked for the Phase 3 equivalents. | Drafted `ph3_report.md` and this file. |

## 2. Team Verification & Corrections

* **Unit tests:** `make test_cache` and `make test_tlb` both print PASS with the exact expected counts, including the backing-memory-vs-shadow comparison at the end of `tb_cache`.
* **Regression:** after the stall logic was added, all 12 Phase 0-2 programs (including every trap and branch test) still match `golden_model.py`.
* **Benchmarks:** all 12 benchmark runs (6 programs, with and without the hierarchy) match the golden trace, so translation and data are correct through the TLB and cache.
* **Hand-checked measurements:** every `mem_stall_cycles` value matches `17 x load-line misses + 3 x stores + 5 x TLB misses` (e.g. `loc_spatial`: 2176 + 3 + 10 = 2189), and the `no cache` values match `3 x accesses`. The AI's pre-run predictions for hit rates (about 75% spatial, about 99% temporal, 0% conflict, about 97% TLB-fit, 0% TLB-thrash) matched the simulator. The AI did not predict in advance that `loc_spatial` would be slower with the cache than without; that result appeared in the benchmark and the explanation (17-cycle fill vs 4 x 3 = 12 uncached for a 4-word line) was derived afterwards.
* **Waveform inspection:** `Waveforms were captured in GTKWave and checked against the expected stall counts: 13 cycles (cache miss), 5 cycles (TLB miss), 22 cycles (combined freeze: 5 TLB + 17 cache refill).`
* **Correction 1, repository state:** the files first shared contained only Phases 0-1. Phase 2 was on a branch that had not been merged into `main` (PR #3 was merged into the `ph/1` branch). Found by asking for the git log; fixed by merging locally before starting Phase 3.
* **Correction 2, bug in an AI-generated test:** `tb_cache.sv` test T7 expected a hit on line `0x40`, but that line had never been loaded, so the test failed with 3 misses instead of 2. The cache was correct; the test was fixed by adding a setup load and updating the expected totals (39 hits, 9 misses).
* **Correction 3, build lint:** the AI-generated files were pasted without a final newline, which made `-Wall` abort the main build with `EOFNEWLINE`. Fixed by appending a newline to each file.
* **Design decision, hold instead of bubble:** during `mem_stall` the AI chose to hold MEM/WB (with a `memwb_repeat_q` flag so nothing retires twice) rather than insert a bubble, because a bubble would remove the instruction in WB that a stalled consumer in EX still needs for forwarding. This was validated by the 12 regression programs and the benchmarks, not by a dedicated test; `TODO`: mention here if you add a directed test for "load, then consumer, with a cache miss in between".
* **Limitations accepted:** data side only (no instruction cache or TLB), direct-mapped only (`ASSOC = 2` not implemented), page table in a separate memory without permission bits or faults. `mem_func.s` is a correctness test, so its low hit rates are not used as performance evidence.
* **Course tools:** `sw/golden_model.py` was changed by one line (data memory 16 KB -> 64 KB) to match the larger backing memory; no other course tool was modified.