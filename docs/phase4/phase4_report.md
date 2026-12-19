# 4. Bonus: Assertions & Coverage

## 4.1 Design Summary

All Phase 4 checking lives in `rtl/core_checker.sv`. It is instantiated at the end of `core_top.sv` inside `` `ifndef SYNTHESIS `` and only observes signals (`core_checker u_checker (.*);`), so the datapath is unchanged. Probes into the branch predictor, TLB and cache are plain hierarchical reads in `core_top.sv` (`ev_*` signals); `bp`, `cache` and `tlb` sources are untouched. A build with `-DSYNTHESIS` (checker excluded) compiles and passes the same regression.

**Assertions** (Verilator `--assert`, concurrent `assert property`, all disabled during reset). A failure prints `core_checker: <name> violated` and aborts with a non-zero exit code, so `make test`, `make regress` and `sw/run_test.py` fail loudly. 45 assertions in 8 groups:

| Group | Invariant | Assertions |
| :--- | :--- | :---: |
| A1 No double retirement | `memwb_repeat_q` equals last cycle's `mem_stall`; a held MEM/WB entry is bit-identical; nothing retires while marked repeat; retired PCs are aligned; `EBREAK` writes nothing | 5 |
| A2 No forwarding from squashed slots | a forward select only points at a valid, register-writing, non-`x0` slot that matches the consumer; EX/MEM wins over MEM/WB; `2'b11` never used; a redirect clears IF/ID and ID/EX; a trap clears EX/MEM; `x0` reads zero | 10 |
| A3 Exceptions precise and bounded | PC is the trap vector exactly 1 cycle after `exc_ex`; redirect target is used; no back-to-back traps; trap flushes IF/ID, ID/EX, EX/MEM; no redirect during a freeze; trap has a known cause; no trap after `EBREAK` | 9 |
| A4 Freeze integrity | while `mem_stall`, PC, IF/ID, ID/EX and EX/MEM hold; only a memory op stalls; a stall lasts at most 40 cycles (`MAX_MEM_STALL`) | 6 |
| A5 Load-use stall | `stall_if = stall_id = bubble_ex`; a load is in EX; one cycle only; a bubble follows | 4 |
| A6 Branch predictor | a prediction only travels with a conditional branch; only resolved branches update; mispredict only from a valid, unfrozen instruction | 4 |
| A7 Cache / TLB | TLB match vector is at most one-hot; refill and walk imply a stall; cache events are mutually exclusive; no events with `+NO_CACHE` | 5 |
| A8 Retirement bookkeeping | register write enable implies a valid register-writing MEM/WB entry with the matching address | 2 |

The 40-cycle stall bound matches the current latencies (TLB walk 5 + line refill 17 + retry). It must be raised if `MEM_LATENCY` or `PTW_LATENCY` grow.

`tb/tb_core.sv` adds testbench-level checks: a **liveness watchdog** (an instruction must retire at least every 200 cycles) and retirement sanity (aligned PC inside instruction memory, no more retirements than cycles).

**Functional coverage** (`--coverage-user`): 90 `cover property` bins, 88 reachable and 2 waived.

| Category | Bins | Examples |
| :--- | :---: | :--- |
| Hazards | 21 | EX/MEM and MEM/WB forwarding on rs1 and rs2, all mixed combinations, priority conflict, `x0` not forwarded, load-use on rs1/rs2, forwarding into store data / branch / JALR / load address, forwarding while frozen, regfile bypass |
| Branches & predictor | 32 | 6 branch kinds x taken/not-taken, backward/forward, predicted and mispredicted in both directions, JAL/JALR redirect, BTB hit/allocate/miss, **all 8 transitions of the 2-bit counter** |
| Exceptions | 14 | `ECALL`, illegal, misaligned load/store (half and word), trap together with a load-use stall, older store/load in MEM, exception squashed in a branch shadow, exception deferred by a freeze, trap suppressed after `EBREAK` |
| Cache / TLB | 21 | TLB hit / miss+walk / refill / eviction, cache load hit/miss/refill/store hit/store miss/conflict eviction, byte/half/word loads and stores, stalls with `+NO_CACHE`, long stalls, back-to-back memory ops |

**Waived bins** (`cv_haz_fwd_link_value_exmem`, `_memwb`): forwarding a JAL/JALR link value is structurally unreachable. A jump always redirects from EX and flushes what is behind it, so the first instruction at the target reaches EX three cycles later, after the jump has left MEM/WB; the link value arrives through the regfile bypass. A targeted program that consumes the link register at every distance confirmed 0 hits. The consequence for review: the `WB_PC4` branch of `exmem_fwd_data` in `core_top.sv` is dead logic.

## 4.2 How to run

    make test PROGRAM=tb/programs/phase1_hazards.s   # assertions are always on
    make regress FUZZ=200       # every program x 4 configs + random programs, vs golden model
    make cov FUZZ=200           # coverage build, same regression, merged report
    python3 sw/cov_report.py cov --md docs/phase4/coverage_results.md

Configurations: BHT+BTB or static predictor, each with or without TLB+cache. `sw/fuzz.py` generates deterministic constrained-random programs (hazard-heavy ALU/load/store mixes, all branch kinds, loops, JAL/JALR, random traps).

## 4.3 Verification Testbenches & Results

| Test | Purpose | Result |
| :--- | :--- | :---: |
| `make regress FUZZ=200` | 23 directed + 200 random programs x 4 configs = 892 runs against `golden_model.py` with all assertions on | 0 failures |
| `make cov FUZZ=200` | same runs on the coverage build | 88/88 reachable bins (100%); the 23 directed programs alone also reach 100% |
| `make test_cache`, `make test_tlb` | unit tests, unchanged | PASS |
| `-DSYNTHESIS` build | core compiles and passes without the checker | PASS |

Five directed programs were added to close gaps found by coverage and mutation testing:

| Test | Target | Hand-derived expectation |
| :--- | :--- | :--- |
| `bp_counter_fsm.s` | one branch driven through all 8 counter transitions with outcome pattern T,T,T,N,N,N,N,T,T | branches = 18, mispredicts = 7 (5 from the branch under test, 2 from the loop branch); simulation matches |
| `bp_alias_nonbranch.s` | a plain `ADDI` whose BTB index aliases a strongly-taken branch | no prediction may attach to it |
| `ebreak_shadow.s` | illegal word and `ECALL` right behind `EBREAK` | no trap, 3 retirements |
| `cov_corners.s` | `BLTU` taken, `BGEU` not taken, a branch frozen behind a missing load, misaligned `LH` | handler runs once, 6 retirements |
| `cov_trap_corners.s` | misaligned `SW` trapping while an older load is still in MEM | trap deferred by the freeze, then fires once; 3 retirements |

### Mutation testing of the checkers

Ten bugs were injected one at a time into a scratch copy, then run against the directed programs and random programs. "Golden diff only" is the same mutant with assertions compiled out.

| # | Injected bug | Assertion that fires | Golden diff only |
| :---: | :--- | :--- | :---: |
| 1 | `x0` forwarded (drops `rd != 0` guard) | `a2_fwd_b_exmem` | detected |
| 2 | MEM/WB beats EX/MEM on rs1 | `a2_fwd_a_memwb` | detected |
| 3 | faulting instruction not squashed in EX/MEM | `a3_trap_flushes_all` | detected |
| 4 | MEM/WB hold not marked as repeat | `a1_repeat_follows_stall` | detected |
| 5 | trap redirects to vector + 4 | `a3_trap_vector_next` | detected |
| 6 | load-use stall without a load in EX | `a5_stall_needs_load_in_ex` | **missed** (only costs cycles) |
| 7 | BTB without tag compare | `a6_pred_only_on_branch` | **missed** (EX repairs the prediction) |
| 8 | IF/ID not frozen by `mem_stall` | `a4_freeze_ifid` | detected |
| 9 | backing memory too slow (stall bound exceeded) | `a4_stall_bounded` | **missed** (still correct, just slow) |
| 10 | trap raised after `EBREAK` (guard removed) | `a3_no_trap_after_ebreak` | **missed** (sim ends before the handler matters) |

All 10 are caught by a named assertion; 4 would have been invisible to the trace comparison alone. Mutants 7 and 10 were first missed by the old test suite, which is why `bp_alias_nonbranch.s` and `ebreak_shadow.s` exist. A separate deadlocking hazard unit (stall always on, checker excluded) is caught by the testbench watchdog after 200 cycles.

Full bin hit counts: `docs/phase4/coverage_results.md`.

## 4.4 Other findings from the review

* `sw/golden_model.py` crashed on `sb`/`sh` of a value wider than the store (`OverflowError`). Fixed, and addresses now wrap to the 64 KB memory like the RTL.
* The `halt_ahead` guard is redundant while `imem` is NOP-filled (the Phase 2 text about fetching `0x00000000` after `EBREAK` does not match the code); it is now covered by `ebreak_shadow.s`.
* `make test` could not run trap programs; `make test PROGRAM=... TRAP_VECTOR=0x100` now passes the vector through.
* Eight broken image links in `docs/phase2/report_phase2.md` now point at the real screenshots.

Limitations: coverage is bin-based (`cover property`), not covergroup crosses; assertions were developed and tested on Verilator 5.020 only.
