# Phase 1 - Pipeline Hazards: AI Usage Log

**AI Tool Used:** Claude (Anthropic). 

## 1. Summary of Prompts & AI Outputs

| Step | User Prompt Summary | AI Output Summary |
| :--- | :--- | :--- |
| **1. Planning** | Review the project files and give tasks for Phase 1. | Identified `hazard_unit.sv` as the core RTL change, proposed tasks and tests. |
| **2. Concepts** | Is the hazard logic combinational or sequential? When exactly does forwarding happen? | Explained combinational detection, EX/MEM and MEM/WB conditions, priority, and the one-cycle load-use stall. |
| **3. Test design** | Write at least 5 directed hazard tests in a single `.s` file. | Generated `phase1_hazards.s` with 6 sections and hand-calculated expected values. The AI did not run it. |
| **4. Documentation** | Shared the report template and `hazard_unit.sv`; asked for the AI usage file and report section. | Drafted both Markdown files. |


## 2. Team Verification & Corrections

* **AI code reading:** The shared `hazard_unit.sv` was compared by reading with the conditions in its header (forwarding priority, `x0` protection, load-use stall). No logic errors were found.
* **Golden model results:** All three programs passed against `golden_model.py`: `phase0_basic.s` (14 retirements, 27 cycles), `sample_hazards.s` (7, 12), `phase1_hazards.s` (40, 58).
* **Waveform inspection:** The team captured hazard unit signals from all three programs. Forwarding selects and one-cycle stalls matched the expected behaviour in the waveforms.
