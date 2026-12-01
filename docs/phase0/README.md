# Phase 0 — Baseline Datapath Verification & AI Usage Log

**AI Tool Used:** Google Gemini

## 1. Summary of Prompts & AI Outputs

| Step | User Prompt Summary | AI Output Summary |
| :--- | :--- | :--- |
| **1. Test Design** | Requested assistance in structuring a hazard-free RV32I assembly smoke test (`tb/programs/phase0_basic.s`) covering immediate setup, R-type/I-type ALU ops, memory loads/stores, and `ebreak` without triggering data hazards. | Generated a 24-instruction assembly program exercising `addi`, `lui`, `add`, `sub`, `and`, `or`, `xor`, `slli`, `sw`, and `lw`, spaced with `nop` instructions to maintain a 3-instruction gap between producers and consumers. |
| **2. Git Workflow & Authentication** | Asked how to push the local branch (`ph/0/datapath-check`) to the shared team repository after encountering GitHub password authentication errors in WSL, and how to properly structure the Pull Request. | Provided step-by-step instructions to generate a GitHub Personal Access Token (PAT), configure `git config --global credential.helper store`, push the branch cleanly, and populate the Pull Request description and reviewer fields. |
| **3. Remote Parity & Commit Verification** | Requested terminal commands to verify that the remote commit on `origin/ph/0/datapath-check` matched the local tested file and followed all Phase 0 guidelines. | Provided verification commands (`git fetch`, `git diff --stat`, `git status -sb`, and `git show origin/ph/0/datapath-check`) to inspect exact line-by-line diffs on the remote server and confirm repository cleanliness. |

## 2. Team Verification & Corrections
* **Functional & Golden Model Verification:** The assembled program (`phase0_basic.hex`) was executed on the unmodified starter RTL datapath using Verilator and compared against the reference simulator (`sw/golden_model.py`). The simulation achieved `PASS` with exact retirement parity (14 retired instructions, halting cleanly at `EBREAK` at `PC=0x0000005c` after 27 cycles).
* **Waveform Inspection:** Opened `dump.vcd` in GTKWave and manually traced register writebacks (`x1` through `x12`) and memory transactions (`mem[0] = 35`, `mem[4] = 0x12345000`) across the IF, ID, EX, MEM, and WB stages to confirm zero read-after-write (RAW) hazard corruptions.
* **Workflow & Security Corrections:**
  * Initial interactive PAT pasting in the WSL terminal failed due to clipboard formatting issues; corrected by embedding the PAT directly in the `git push` remote URL and updating the remote origin safely.
  * Confirmed via `git status -sb` that generated build artifacts (`tb/programs/phase0_basic.hex`) remained untracked and excluded from the final commit (`679acf5`), keeping the repository clean prior to merging into `main`.
