# 2. Phase 2: Exceptions & Branch Prediction

## 2.1 Design Summary

**Branches.** `id_stage.sv` decodes opcode `1100011`: it sets `is_branch`, copies `funct3` into `branch_funct3`, and selects `imm_b`. The reserved encodings `funct3 = 010/011` are flagged illegal. `ex_stage.sv` compares the **forwarded** operands (`rs1_fwd`, `rs2_fwd`):

- `BLT`/`BGE` compare signed (`$signed`).
- `BLTU`/`BGEU` compare unsigned.
- The branch target is `PC + imm_b`.

Branches resolve in EX, so a branch that reads a register written by the instruction just before it gets the value through the Phase 1 forwarding paths. A branch that uses a loaded value directly gets the one-cycle load-use stall first.

**Precise exceptions.** All exceptions are taken in EX, through one redirect path shared with control flow:

| Cause | Detected in | Condition |
| :--- | :--- | :--- |
| Illegal instruction | ID (`ctrl.illegal`) | Unknown opcode / funct3 / funct7, or reserved branch funct3 |
| `ECALL` | ID (`ctrl.is_ecall`) | `instr == 32'h0000_0073` |
| Misaligned load/store | EX (`misaligned_ex`) | Halfword with `addr[0] = 1`; word with `addr[1:0] != 00` |

`exc_ex = idex_valid_q && !halt_ahead && (illegal || is_ecall || misaligned_ex)`. When it is asserted:

1. **Younger instructions are flushed.** IF/ID and ID/EX are cleared, the same flush used for a taken branch.
2. **The faulting instruction never takes effect.** EX/MEM receives a bubble, so it writes no register, performs no store and never retires.
3. **Older instructions complete.** Those already in MEM and WB finish normally. This is what makes the exception precise.
4. **The PC is redirected to `TRAP_VECTOR = 0x100`.** This matches `--trap-vector 0x100` passed to `golden_model.py`.

Two design points:

- **Why EX and not ID.** An `ECALL` or illegal word fetched in the shadow of a taken branch is flushed before it reaches EX, so it never traps.
- **The `halt_ahead` guard.** No trap is raised while an `EBREAK` is in MEM or WB. This stops empty memory fetched after `EBREAK` (`0x00000000`, an illegal opcode) from redirecting the PC at the end of a program.

**Branch predictor (`rtl/branch_predictor.sv`).** Direct-mapped, 64 entries, indexed by `PC[7:2]`. Each entry holds:

- a BTB part: valid bit, 24-bit tag (`PC[31:8]`) and 32-bit target;
- a BHT part: 2-bit saturating counter.

| Counter | Meaning | Taken → | Not taken → |
| :---: | :--- | :---: | :---: |
| `00` | Strongly not-taken | `01` | `00` |
| `01` | Weakly not-taken (reset value) | `10` | `00` |
| `10` | Weakly taken | `11` | `01` |
| `11` | Strongly taken | `11` | `10` |

How the predictor is used:

- **Prediction in IF.** If the BTB hits (valid and tag match) and `counter[1] = 1`, the predictor says taken and `if_stage.sv` fetches `pred_target` next. Otherwise it fetches `PC + 4`.
- **Update from EX.** Updates come only from conditional branches. On a hit the counter saturates up or down and the target is refreshed when taken. On a miss an entry is allocated only if the branch is taken, with the counter set to `10`.
- **Misprediction recovery.** The prediction (`pred_taken`, `pred_target`) travels with the instruction through IF/ID and ID/EX. In EX:

```
correct_next_pc   = jump_taken_ex     ? jump_target_ex     : PC + 4
predicted_next_pc = idex_pred_taken_q ? idex_pred_target_q : PC + 4
mispredict_ex     = idex_valid_q && (correct_next_pc != predicted_next_pc)
```

  A mismatch flushes IF/ID and ID/EX (a 2-cycle penalty) and redirects to `correct_next_pc`. This one check covers a wrong direction, a wrong target, and `JAL`/`JALR`, which are never predicted and therefore always redirect from EX.

**Measurement.** `tb_core.sv` counts and prints a `STATS` line at `EBREAK`:

| Counter | What it counts |
| :--- | :--- |
| `cycles` | Total cycles |
| `instret` | Every valid instruction reaching WB, including branches, stores and `EBREAK` |
| `branches` | Conditional branches resolved in EX |
| `mispredicts` | Branches whose predicted next PC was wrong |

The plusarg `+STATIC_PRED` disables the predictor, so the same build runs as static not-taken. The CPI denominator is `instret`, not the retirement-log line count, because branches and `EBREAK` do not appear in the log.


## 2.2 Verification Testbenches, Test Cases & CPI Comparison

Trap tests place the handler at `0x100` and are run with `python3 sw/run_test.py <test>.s --trap-vector 0x100`. All other tests use `make test PROGRAM=<test>.s`. Every program was also re-run with `+STATIC_PRED` and compared against `golden_model.py`.

| Test File (`.s`) | Target Scenario (Branch / Exception / Shadow) | Expected Behavior | Status (PASS/FAIL) |
| :--- | :--- | :--- | :---: |
| `tb/programs/sample_branch.s` | Loop branch (`BNE`) | `mem[4] == 15` | PASS |
| `tb/programs/branch_all.s` | All 6 branch types; signed vs unsigned (`-1` vs `1`); `BGE` equality; 4×8 nested loop | `x20 = 38` (only `BLTU`, `BGE`, `BNE` not taken); `mem[4] = 144` | PASS |
| `tb/programs/trap_ecall.s` | `ECALL` | Older `addi`/`sw` complete; nothing after `ECALL` retires; handler writes `x10 = 1` | PASS |
| `tb/programs/trap_illegal.s` | Illegal word `0xFFFFFFFF` | Same as above; younger `sw` does not happen | PASS |
| `tb/programs/trap_misaligned_load.s` | `LW` from address 2, followed by a dependent `ADD` (load-use stall and trap in the same cycle) | `x3`, `x4`, `x5` never written; trap wins over the stall | PASS |
| `tb/programs/trap_misaligned_store.s` | `SH` to address 1 | No memory write in the trace | PASS |
| `tb/programs/trap_wrong_path.s` | `ECALL` + illegal word in the shadow of a taken `BEQ` | No trap; handler never runs; `x7 = 42` | PASS |
| `tb/programs/jump_and_aligned.s` | `JAL` call / `JALR` return with odd target; aligned `LB`/`LBU`/`SB` at odd and `LH`/`LHU`/`SH` at 2-aligned addresses | No trap; `JALR` clears bit 0; `x13` never written; loaded values sign/zero-extended correctly | PASS |
| `tb/programs/bp_alias.s` | Two branches 256 B apart share predictor entry 5 (BTB tag check) | Never-taken branch does not use the other branch's prediction; `branches = 20`, `mispredicts = 7` | PASS |

### Simulation results (BHT+BTB build)

| Program | Retirements | Cycles to `EBREAK` | Result |
| :--- | :---: | :---: | :---: |
| `sample_branch.s` | 14 | 27 | PASS |
| `branch_all.s` | 87 | 156 | PASS |
| `bp_alias.s` | 27 | 77 | PASS |
| `jump_and_aligned.s` | 14 | 23 | PASS |
| `trap_ecall.s` | 5 | 12 | PASS |
| `trap_illegal.s` | 4 | 11 | PASS |
| `trap_misaligned_load.s` | 5 | 12 | PASS |
| `trap_misaligned_store.s` | 4 | 11 | PASS |
| `trap_wrong_path.s` | 4 | 11 | PASS |
| `phase0_basic.s` (regression) | 14 | 27 | PASS |
| `sample_hazards.s` (regression) | 7 | 12 | PASS |
| `phase1_hazards.s` (regression) | 40 | 58 | PASS |

**Static (Always Not-Taken) vs. Dynamic (2-Bit Predictor) Comparison:**

| Benchmark | Predictor Type | Total Cycles | Retired Instrs | CPI | Misprediction Rate (%) |
| :--- | :--- | :---: | :---: | :---: | :---: |
| `sample_branch.s` | Static Not-Taken | 31 | 20 | 1.550 | 80.0 (4/5) |
| `sample_branch.s` | Dynamic 2-Bit + BTB | 27 | 20 | 1.350 | 40.0 (2/5) |
| `branch_all.s` | Static Not-Taken | 204 | 131 | 1.557 | 81.4 (35/43) |
| `branch_all.s` | Dynamic 2-Bit + BTB | 156 | 131 | 1.191 | 25.6 (11/43) |
| `bp_alias.s` | Static Not-Taken | 85 | 52 | 1.635 | 55.0 (11/20) |
| `bp_alias.s` | Dynamic 2-Bit + BTB | 77 | 52 | 1.481 | 35.0 (7/20) |

"Retired Instrs" is `instret`, which counts every executed instruction including branches and `EBREAK`. It is therefore larger than the retirement-log count in the previous table.

**Hand check.** Every value above was derived from the program text before comparing with the simulation:

- **Cycles:** `Cycles = Instr + 3 (pipeline fill) + 2 × (Mispredicts + Jumps)`. For example, `branch_all` dynamic gives 131 + 3 + 2 × 11 = 156, and `bp_alias` dynamic gives 52 + 3 + 2 × (7 + 4 `JAL`) = 77.
- **`branch_all` dynamic mispredicts (11):**
  - Part 1: 4 taken branches, all cold BTB misses.
  - Inner `BLT`: 1 cold miss + 4 loop exits.
  - Outer `BNE`: 1 cold miss + 1 exit.
- **Why 2 bits matter:** after an inner-loop exit the counter only falls from `11` to `10`, so the first iteration of the next pass is still predicted correctly. A 1-bit predictor would give 14 mispredicts.
- **Independent cross-check:** `instret` (131) − branches (43) − `EBREAK` (1) = 87, which equals the golden model's own retirement count.

**Mutation testing.** To check that the tests detect real bugs, each of the following was injected into the RTL, the suite was run, and the original RTL was restored:

| # | Injected bug | Detected by |
| :---: | :--- | :--- |
| 1 | `BLT` compares unsigned | `branch_all` FAIL |
| 2 | `BGE` uses `>` | `branch_all` FAIL (equality case) |
| 3 | `BLTU` compares signed | `branch_all` FAIL |
| 4 | `JALR` does not clear bit 0 | `jump_and_aligned` FAIL |
| 5 | Halfword at address 2 traps | `jump_and_aligned` FAIL |
| 6 | Byte at odd address traps | `jump_and_aligned` FAIL |
| 7 | Predictor never updates | `STATS`: 35 mispredicts instead of 11 |
| 8 | 1-bit counter | `STATS`: 14 instead of 11 |
| 9 | BTB without tag compare | `bp_alias` `STATS`: 11 instead of 7 |
| 10 | Exception does not flush younger instructions | All 4 trapping tests FAIL |

Bugs 7–9 never cause a functional FAIL. A wrong prediction only costs cycles, because EX always corrects it. The predictor is therefore verified by comparing `STATS` against the hand-derived values. Tests 4–6 and 9 were added only after the first version of the suite missed these bugs.

### Waveforms (`dump.vcd`)

The clock period is 10 ns.

**Figure 1: Taken branch under static not-taken (`sample_branch.s`)**

![Static branch flush](images/static_branch/wave_static_branch_flush.png)

- 75-85 ns: the `BNE` at `0x14` is in EX with `jump_taken_ex = 1` and `jump_target_ex = 0x0C`. The wrong-path `SW` (`0x18`) and `EBREAK` (`0x1C`) are in ID and IF.
- 85 ns: `if_pc = 0x0C`, and `ifid_valid_q` and `idex_valid_q` drop.
- `idex_valid_q` stays low for 2 cycles: the 2-cycle penalty. The fetched `EBREAK` is flushed and does not halt the simulation.

**Figure 2: `ECALL` trap (`trap_ecall.s`)**

![ECALL trap](images/exceptions/wave_trap_ecall.png)

- 55-65 ns: `idex_pc_q = 0x0C` (`ECALL`), `exc_ex = 1`, `redirect_target_ex = 0x100`.
- 65 ns: `if_pc = 0x100`, and `ifid_valid_q`, `idex_valid_q` and `exmem_valid_q` drop.
- `wb_rd_addr` shows x1 and x2 (older), then x10 and x11 (handler). The younger x5 and x6 are never written.

**Figure 3: Misaligned load with a simultaneous load-use stall (`trap_misaligned_load.s`)**

![Misaligned load trap](images/exceptions/wave_trap_misaligned_load.png)

- 55-65 ns: `idex_pc_q = 0x0C` (`LW`), `ex_alu_result = 0x2`, `misaligned_ex = 1`.
- In the same cycle `stall_id = 1`, because the next `ADD` uses the loaded register.
- The trap has priority: `if_pc` goes to `0x100` instead of being held.

**Figure 4: Misaligned store (`trap_misaligned_store.s`)**

![Misaligned store trap](images/exceptions/wave_trap_misaligned_store.png)

- 45-55 ns: `idex_pc_q = 0x08` (`SH`), `ex_alu_result = 0x1`, `misaligned_ex = 1`.
- `exmem_valid_q` then drops, so the store never reaches MEM and memory is not written.

**Figure 5: Exception in a branch shadow (`trap_wrong_path.s`)**

![Wrong-path exception](images/exceptions/wave_trap_wrong_path.png)

- 45-55 ns: the taken `BEQ` (`idex_pc_q = 0x08`) redirects to `0x14` while the `ECALL` (ID) and illegal word (IF) are flushed.
- `exc_ex` stays 0 for the whole run, and the handler never executes.
- `wb_rd_addr = 12` at two points belongs to `BEQ`/`SW`, whose rd field is immediate bits. `wb_rd_we = 0` there, so it is not a write.

**Figure 6: Cold BTB miss (`sample_branch.s`, BHT+BTB)**

![Cold mispredict](images/bht_btb/wave_bp_cold_mispredict.png)

- 75-85 ns: first `BNE`, `branch_ex = 1`, `idex_pred_taken_q = 0`, `jump_taken_ex = 1`, so `mispredict_ex = 1`.
- Flush and redirect to `0x0C`. The entry is then allocated as weakly taken.

**Figure 7: Correct prediction with no penalty (`sample_branch.s`, BHT+BTB)**

![Correct prediction](images/bht_btb/wave_bp_correct_prediction.png)

- 105-115 ns: `if_pc = 0x14`, `if_pred_taken = 1`, `bp_pred_target = 0x0C`, and the next fetch is `0x0C` directly from IF.
- 125-135 ns: the `BNE` is in EX with `idex_pred_taken_q = 1` and `jump_taken_ex = 1`, so `mispredict_ex = 0`. The valid bits stay high: no flush and no penalty.

**Figure 8: Loop-exit misprediction (`sample_branch.s`, BHT+BTB)**

![Exit mispredict](images/bht_btb/wave_bp_exit_mispredict.png)

- 215-225 ns: last iteration, predicted taken (`idex_pred_taken_q = 1`) but not taken (`jump_taken_ex = 0`), so `mispredict_ex = 1`.
- `redirect_target_ex = 0x18`, then `if_pc` continues `0x18 → 0x1C`.
- In total there are 2 mispredicts, matching `STATS`.


## 2.3 Explicit AI Usage (Phase 2)

* **Tool(s) Used:** Claude (Anthropic). Full log: `docs/phase2/AI_USAGE_phase2.md`.
* **Prompts / Questions Asked:** what Phase 2 requires and which files to change; how to pass the trap vector without editing the Makefile; whether the CPI numbers are trustworthy; whether the tests actually measure what is required.
* **AI Output Summary:**
  - RTL for branch decode/compare, precise exceptions and the BHT + BTB.
  - `STATS` counters and the `+STATIC_PRED` switch.
  - All Phase 2 test programs and GTKWave signal lists.
* **Verification & Corrections:** Which AI-proposed scenarios were reachable, and how they were checked:

| Scenario | Reachable? | How it was verified |
| :--- | :--- | :--- |
| Exception in a branch shadow | Yes | `trap_wrong_path.s` plus Figure 5 |
| Load-use stall and trap in the same cycle | Yes | `trap_misaligned_load.s` plus Figure 3 |
| Exception after `EBREAK` | Yes; not anticipated in the first design | Found during waveform review; fixed with `halt_ahead`; all tests re-run in both modes |
| Two branches aliasing in the predictor | Yes, only with branches 256 B apart | `bp_alias.s` was written to force it |
| Branch and exception on the same instruction | No | Branches cannot raise any of the required exceptions; misaligned jump targets are not part of the Phase 2 requirements and were not implemented |

  Corrections and rejections:
  - The branch decode was first pasted into the wrong `case` and was fixed in review.
  - The AI's first trap-vector proposal changed the Makefile and was rejected.
  - Mutation testing exposed gaps in the AI's first test set, which led to `jump_and_aligned.s` and `bp_alias.s`.
