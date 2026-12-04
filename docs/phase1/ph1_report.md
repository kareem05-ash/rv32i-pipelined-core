# 1. Phase 1: Pipeline Hazards, Forwarding & Load-Use Stalling

## 1.1 Design Summary

All hazard handling is in `rtl/hazard_unit.sv`, which is purely combinational. The PC and pipeline registers act on its outputs at the next clock edge.

**Forwarding priority.** `fwd_a_sel` (rs1) and `fwd_b_sel` (rs2) are selected independently:

| Select | Source | Condition |
| :--- | :--- | :--- |
| `2'b01` | EX/MEM | `exmem_reg_write`, `exmem_rd_addr != 0`, and `exmem_rd_addr` matches the EX source register |
| `2'b10` | MEM/WB | EX/MEM does not match, `memwb_reg_write`, `memwb_rd_addr != 0`, and `memwb_rd_addr` matches |
| `2'b00` | ID/EX | Neither matches |

EX/MEM has priority because it holds the newer value when both stages write the same register. A dependency three instructions apart is handled by the write-first bypass in `regfile.sv`.

**`x0` handling.** A destination of `x0` never enables forwarding and never causes a load-use stall.

**Load-use stall/bubble.** When the instruction in EX is a load, its `rd` is not `x0`, and `rd` matches `id_rs1_addr` or `id_rs2_addr`, the unit asserts `stall_if`, `stall_id` and `bubble_ex`. This holds the PC and IF/ID and inserts a bubble into ID/EX for one cycle. The loaded value is then forwarded from MEM/WB.


## 1.2 Verification Testbenches & Test Cases

| Test File (`.s`) | Target Hazard / Scenario | Expected Result | Status (PASS/FAIL) |
| :--- | :--- | :--- | :--- |
| `tb/programs/sample_hazards.s` | Baseline RAW + load-use | Matches `golden_model.py`; `x3=15`, `x4=15`, `x5=30`, `x6=25`; 1 stall | PASS |
| `tb/programs/phase1_hazards.s` (Test 1) | EX/MEM forwarding on rs1 and rs2 | `x2=10`, `x3=15`, `x4=10`, `x5=15` | PASS |
| `tb/programs/phase1_hazards.s` (Test 2) | MEM/WB forwarding and regfile bypass | `x7=14`, `x9=13` | PASS |
| `tb/programs/phase1_hazards.s` (Test 3) | EX/MEM priority over MEM/WB | `x10=3`, `x11=6` | PASS |
| `tb/programs/phase1_hazards.s` (Test 4) | `x0` protection | `x12=0`, `x13=0`; no stall | PASS |
| `tb/programs/phase1_hazards.s` (Test 5) | Load-use on rs1, rs2, store data, load address, back-to-back | `x16=41`, `x17=40`, `x19=40`, `x29=40`, `x30=42`; 5 stalls | PASS |
| `tb/programs/phase1_hazards.s` (Test 6) | JALR base from forwarding and from a load | `x22=x21`, `x31=1`; `x26` never written; 1 stall | PASS |


### Simulation results (`make test`)

| Program | Retirements | Cycles to `EBREAK` | Result |
| :--- | :--- | :--- | :--- |
| `phase0_basic.s` | 14 | 27 | PASS |
| `sample_hazards.s` | 7 | 12 | PASS |
| `phase1_hazards.s` | 40 | 58 | PASS |

### Waveforms (`dump.vcd`)

Register addresses are in hex. The clock period is 10 ns.

**Figure 1: EX/MEM forwarding (`phase0_basic.s`)**

![EX/MEM forwarding](images/wave_phase0_basic.png)

At 45-55 ns, `idex_rs1_addr = exmem_rd_addr = x2`, so `fwd_a_sel = 01`. No stall signals are asserted in the window shown.

**Figure 2: MEM/WB forwarding and load-use stall (`sample_hazards.s`)**

![Forwarding and load-use stall](images/wave_sample_hazards.png)

- 45-55 ns: `fwd_a_sel = 10` (x1 from MEM/WB) and `fwd_b_sel = 01` (x2 from EX/MEM).
- 65-75 ns: a load to x4 is in EX and ID reads x4, so `stall_if`, `stall_id` and `bubble_ex` are asserted for one cycle.
- 85-95 ns: both selects are `10`, forwarding the loaded x4 from MEM/WB.

**Figure 3: Load-use stalls on rs1 and rs2 (`phase1_hazards.s`)**

![Load-use stalls](images/wave_phase1_hazards.png)

- 245-255 ns: one-cycle stall on rs1 (x15), then `fwd_a_sel = 10` at 265-275 ns.
- 275-285 ns: one-cycle stall on rs2 (x15), then `fwd_b_sel = 10` at 295-305 ns.
- `fwd_b_sel = 01` at 275-285 ns belongs to a load, whose rs2 field is part of the immediate (16). The match with x16 does not affect the result, because the load uses the immediate.
