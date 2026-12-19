# Phase 2 - Exceptions & Branch Prediction: AI Usage Log

**AI Tool Used:** Claude (Anthropic). Prompts were written in Egyptian Arabic and are summarised in English below.

## 1. Summary of Prompts & AI Outputs

| Step | User Prompt Summary | AI Output Summary |
| :--- | :--- | :--- |
| **1. Planning** | Shared the RTL, testbench, golden model and README; asked what Phase 2 requires and which files are needed. | Split Phase 2 into 4 steps: branches, exceptions, BHT + BTB, measurement. Noted that `core_top` already flushes IF/ID and ID/EX on `jump_taken_ex`, so static not-taken only needs decode and a comparator. |
| **2. Branches** | Implement branches with static not-taken. | Generated the branch decode in `id_stage.sv` and the signed/unsigned comparator in `ex_stage.sv`. Explained why the comparator must use forwarded operands. |
| **3. Trap vector** | Not sure editing the Makefile is allowed; look through all project files for the intended way to set the handler address. | Found the existing `--trap-vector` option in `run_test.py` and the `0x100` example in `golden_model.py`. Proposed `TRAP_VECTOR = 0x100` as an RTL constant with no infrastructure edits. |
| **4. Exceptions** | Implement precise exceptions and confirm the design is correct. | Generated the exception logic in `core_top.sv` (trap taken in EX, EX/MEM bubble, shared redirect) and 5 directed trap tests. Checked them in its own Verilator sandbox, including showing that the tests FAIL on the old RTL. |
| **5. Predictor & counters** | Implement the 2-bit BHT + BTB and the CPI measurement. | Generated `branch_predictor.sv` and the predictor input to `if_stage.sv`. Added misprediction recovery in `core_top.sv`, `STATS` counters with a `+STATIC_PRED` switch in `tb_core.sv`, and `branch_all.s`. Predicted the expected cycle counts before running. |
| **6. Checking the numbers** | Are these numbers trustworthy, and were they computed from the tests? | Derived every count by hand from the program text and cross-checked `instret` against the golden model's retirement count. |
| **7. Checking the tests** | Are the tests correct, and do they measure what is required? | Ran mutation testing with 10 injected bugs. Three were not detected, so `jump_and_aligned.s` and `bp_alias.s` were added. |
| **8. Documentation** | Shared the report template and the Phase 1 section; asked for the Phase 2 section and this log. | Drafted both Markdown files. |


## 2. Team Verification & Corrections

* **Golden model results:** all Phase 2 programs passed against `golden_model.py` on my machine, both with the predictor and with `+STATIC_PRED`. The Phase 0/1 regressions (`phase0_basic.s`, `sample_hazards.s`, `phase1_hazards.s`) still pass.
* **Hand-checked measurements:** every cycle count and misprediction count in the CPI table matched a value derived on paper before running, using `Cycles = Instr + 3 + 2 × (Mispredicts + Jumps)`. The AI's predicted value for `sample_branch.s` with the predictor (27 cycles, 2 mispredicts) was confirmed on the real build.
* **Waveform inspection:** branch flush, the 4 exception cases, and the predictor (cold miss, correct prediction with no flush, loop-exit miss) were checked in GTKWave against the expected cycle-by-cycle behaviour (Figures 1-8).
* **Correction 1, integration error:** the branch decode was first pasted inside the nested R-type `case ({funct7, funct3})` instead of the outer `case (opcode)`. Real branches would still have been flagged illegal. This was caught by reviewing the edited file before running, and the block was moved.
* **Correction 2, rejected proposal:** the AI first proposed editing the Makefile, `run_test.py` and the testbench to pass the trap vector to the RTL. This was rejected in favour of the existing `--trap-vector` option.
* **Correction 3, bug in AI-generated RTL:** empty memory fetched after `EBREAK` decodes as an illegal instruction and reached EX before `EBREAK` retired, so the PC jumped to `0x100` at the end of every program. The retirement logs still matched, so no test failed; it was found while reviewing waveforms. It was fixed with the `halt_ahead` guard, and all programs were re-run in both predictor modes.
* **Correction 4, gaps in AI-generated tests:** mutation testing showed that the first test set did not exercise `JAL`/`JALR`, aligned sub-word accesses, or predictor aliasing. `jump_and_aligned.s` and `bp_alias.s` were added. Each now catches its injected bug.
* **Limitation of AI checking:** the AI's sandbox used stand-in versions of `regfile`, `imem`, `dmem` and `wb_stage`, which were not shared. Its cycle counts matched mine before any change, but every reported result was re-run on the real repository.
* **Issues found in course tools:** the course tools themselves were not modified.
  * `asm.py` does not shift a hex `lui` immediate: `lui x3, 0x12345` gives `0x00012000`. This makes the comment in `phase0_basic.s` incorrect.
  * `golden_model.py` crashes on `SB`/`SH` when the register value is wider than the store. Test values were kept within 8/16 bits.
