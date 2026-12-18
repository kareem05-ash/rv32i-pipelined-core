# 3. Phase 3: Memory Hierarchy (Caches & TLB)

## 3.1 Design Summary

The data side of the core now goes through a TLB, a data cache and a slow backing memory:

```
EX/MEM address (virtual) -> TLB (miss -> page walker) -> cache -> mem_backend (4 cycles/word)
```

The instruction fetch path (`imem`) is unchanged and still ideal. Only data accesses use the hierarchy.

**Cache (`rtl/cache.sv`).**

| Item | Choice |
| :--- | :--- |
| Organization | Direct-mapped, 16 sets x 16-byte lines (256 B), physically indexed |
| Address split | tag = `addr[31:8]`, index = `addr[7:4]`, word offset = `addr[3:2]` |
| Load hit | Combinational, no stall; sub-word extraction (`LB/LBU/LH/LHU/LW`) is done inside the cache |
| Load miss | FSM `IDLE -> REFILL -> IDLE`: fetches the 4 words of the line from backing memory, then the same request hits. A miss stalls for 1 + 4 x 4 = **17 cycles** |
| Write policy | **Write-through, no-write-allocate**: every store goes to backing memory (3 stall cycles); a store hit also updates the cached copy; a store miss does not allocate |
| Counters | `hit_count`, `miss_count`: each completed access is counted once (the retry of a load after its refill is not counted again) |

Write-through was chosen because backing memory always holds the architectural state, so the retirement trace stays identical to `golden_model.py`.

**TLB (`rtl/tlb.sv`).**

| Item | Choice |
| :--- | :--- |
| Entries / page size | 8 entries, fully associative, 4 KB pages (`PAGE_BITS = 12`) |
| Replacement | FIFO (a pointer advances on every refill) |
| Lookup | Combinational; a hit costs no extra cycle |
| Counters | Hit counted once when the access completes, miss counted once when first detected |

**Page-table walk (`rtl/ptw.sv`).** A hardware walker with a single-level page table of 16 entries, indexed by `VPN[3:0]` and preloaded at time 0. The mapping is deliberately **non-identity**: `PPN = (5 x VPN + 3) mod 16`. It is a bijection, so every virtual page maps to a distinct physical page and the golden model's flat memory still gives the same trace, while a wrong translation would make a store/load pair disagree and fail the diff. A walk takes 4 cycles, so a TLB miss costs 1 + 4 = **5 cycles**.

**Backing memory (`rtl/mem_backend.sv`).** `dmem` (now 64 KB) behind a fixed latency of 4 cycles per word. A request is held until `resp_ready`.

**Pipeline integration (`rtl/mem_stage.sv`, `rtl/core_top.sv`).**

- `mem_stage` outputs `mem_stall` while a load/store in MEM has not completed (TLB miss, cache refill, or slow store).
- While `mem_stall = 1`, the PC, IF/ID, ID/EX and EX/MEM registers are frozen.
- EX-stage events (`mispredict_ex`, `exc_ex`, `branch_ex`) are gated with `!mem_stall`, so a frozen instruction fires its redirect, trap or predictor update exactly once, in the cycle it really advances.
- MEM/WB is **held**, not bubbled. A bubble would erase the instruction in WB, which is still needed for forwarding to a consumer waiting in EX. A flag `memwb_repeat_q` marks "already retired", and `tb_core.sv` retires on `memwb_retire = memwb_valid_q && !memwb_repeat_q`, so nothing is counted twice.
- A plusarg `+NO_CACHE` bypasses the TLB and cache and goes straight to the slow memory (`hier_en = 0`). It is the "no memory hierarchy" baseline for the CPI comparison.

**Measurement (`tb/tb_core.sv`).** A `MEMSTATS` line is printed at `EBREAK` with `mem_stall_cycles`, `cpi_no_mem_stall` (CPI with ideal memory, equal to the Phase 2 CPI), and the cache and TLB hit/miss counts and rates. `sw/bench.py` runs every locality program in both modes and checks each trace against the golden model.

**Scope and limitations.**

- Data side only: there is no instruction cache or instruction TLB.
- Only `ASSOC = 1` is implemented; the `ASSOC` parameter exists but the cache aborts elaboration for other values.
- The page table is held in its own table memory, so a walk does not go through the data cache. Page-table entries carry no permission or valid bits, and there are no page faults.
- Virtual pages above 15 alias onto the 16 page-table entries (the table is indexed by `VPN[3:0]`).
- Stores always stall 3 cycles (write-through, no write buffer).


## 3.2 Verification Testbenches, Test Cases & Hit-Rate Measurements

### Unit tests

| Testbench | Scenario | Expected | Status |
| :--- | :--- | :--- | :---: |
| `tb/tb_cache.sv` T1 | Spatial: 4 words of one line; first miss stalls 13 cycles at test latency 3 (1 + 4 x 3), then 0 | +3 hits, +1 miss | PASS |
| `tb_cache.sv` T2 | Sequential walk over 3 more lines | +9 hits, +3 misses | PASS |
| `tb_cache.sv` T3 | Temporal: everything resident | +16 hits, +0 misses | PASS |
| `tb_cache.sv` T4 | Conflict: `0x100` and `0x000` share a set | +0 hits, +2 misses | PASS |
| `tb_cache.sv` T5 | `LB/LBU/LH/LHU` sign/zero extension | +6 hits, data match | PASS |
| `tb_cache.sv` T6 | Store hits (word and byte), store stalls 2 cycles at test latency 3 | +4 hits, data match | PASS |
| `tb_cache.sv` T7 | No-write-allocate: store miss must not evict `0x40` | +1 hit, +2 misses | PASS |
| `tb_cache.sv` final | Backing memory equals the shadow model after all stores | 0 mismatches | PASS |
| `tb/tb_tlb.sv` T1 | Cold miss; non-identity translation; stalls 1 + 4 = 5 cycles | +0 hits, +1 miss | PASS |
| `tb_tlb.sv` T2 | Same page again | +1 hit, 0 stall | PASS |
| `tb_tlb.sv` T3 | Fill 7 more pages, then reuse all 8 | +8 hits, +7 misses | PASS |
| `tb_tlb.sv` T4 | FIFO eviction order (VPN 8 evicts 0, then 0 evicts 1) | +1 hit, +3 misses | PASS |

Totals: `tb_cache` 39 hits / 9 misses; `tb_tlb` 10 hits / 11 misses / 11 walks.

### Regression (Phases 0-2 with the stall logic)

All 12 earlier programs still match `golden_model.py`: `phase0_basic`, `sample_hazards`, `phase1_hazards`, `sample_branch`, `branch_all`, `bp_alias`, `jump_and_aligned`, `trap_ecall`, `trap_illegal`, `trap_misaligned_load`, `trap_misaligned_store`, `trap_wrong_path`. All print PASS.

### Locality benchmarks (hit rates and CPI)

Backing memory 4 cycles/word, page walk 4 cycles. "No cache" is `+NO_CACHE` (no TLB, no cache). Every trace matches the golden model. Source: `docs/phase3/results.md`.

| Program | Access pattern | Mode | Cycles | CPI | D$ hit % | TLB hit % |
| :--- | :--- | :--- | ---: | ---: | ---: | ---: |
| `loc_spatial.s` | Spatial: one sequential pass over 512 words | cache + TLB | 4763 | 1.855 | 74.9 | 99.6 |
| | | no cache | 4113 | 1.602 | - | - |
| `loc_temporal.s` | Temporal: 16-word working set read 64 times | cache + TLB | 5664 | 1.040 | 99.5 | 99.8 |
| | | no cache | 8658 | 1.590 | - | - |
| `loc_conflict.s` | Conflict: two addresses 256 B apart, same set | cache + TLB | 10012 | 7.773 | 0.0 | 99.6 |
| | | no cache | 2834 | 2.200 | - | - |
| `loc_tlb_fit.s` | TLB working set 8 pages (fits) | cache + TLB | 1381 | 1.223 | 96.9 | 96.9 |
| | | no cache | 1973 | 1.748 | - | - |
| `loc_tlb_thrash.s` | TLB working set 16 pages (thrashes) | cache + TLB | 5066 | 2.353 | 96.9 | 0.0 |
| | | no cache | 3765 | 1.749 | - | - |
| `mem_func.s` | Functional test (see below) | cache + TLB | 688 | 4.617 | 7.5 | 17.5 |
| | | no cache | 280 | 1.879 | - | - |

The CPI with ideal memory is between 1.003 and 1.074 for all programs, so the whole gap between that and the CPI above comes from the memory hierarchy.

**Hand check.** Every stall count follows from three costs: a load that misses the cache stalls 17 cycles, a store stalls 3, and a TLB miss adds 5. Check: `stall = 17 x load misses + 3 x stores + 5 x TLB misses`, and `cycles = ideal-memory cycles + stall`.

| Program | Load line misses | Stores | TLB misses | Predicted stall | Measured `mem_stall_cycles` |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `loc_spatial` | 128 (512 words / 4) | 1 | 2 | 2176 + 3 + 10 = 2189 | 2189 |
| `loc_temporal` | 4 (64 B / 16) | 1 | 2 | 68 + 3 + 10 = 81 | 81 |
| `loc_conflict` | 512 | 1 | 2 | 8704 + 3 + 10 = 8717 | 8717 |
| `loc_tlb_fit` | 8 | 1 | 8 | 136 + 3 + 40 = 179 | 179 |
| `loc_tlb_thrash` | 16 | 1 | 513 | 272 + 3 + 2565 = 2840 | 2840 |

For `loc_tlb_thrash`: 512 loads and the final store all miss the TLB (513 x 5 = 2565), 16 line fills cost 16 x 17 = 272, and the store costs 3, giving 2840. The `no cache` mode also matches: `loc_spatial` makes 513 accesses x 3 = 1539 stall cycles, `loc_temporal` 1025 x 3 = 3075, `loc_conflict` 513 x 3 = 1539.

**Analysis.**

- **Temporal locality is where the cache wins.** `loc_temporal` drops from CPI 1.590 to 1.040 (cycles 8658 to 5664, 1.53x faster), because the 64-byte working set stays resident after four line fills.
- **Streaming loses.** In `loc_spatial` each line is used for 4 words, so the cache costs 17 stall cycles per line while uncached memory costs 4 x 3 = 12. Even though the hit rate is 74.9%, CPI is worse (1.855 vs 1.602). A hit rate alone does not decide the benefit; the miss penalty matters.
- **Conflict misses are the worst case.** `loc_conflict` alternates two lines in the same set of a direct-mapped cache, so the hit rate is 0% and every load pays the full 17-cycle refill: CPI 7.773 vs 2.200 uncached. A 2-way cache would remove this pattern (not implemented).
- **TLB capacity.** `loc_tlb_fit` (8 pages) hits 96.9% in the TLB. `loc_tlb_thrash` (16 pages, cyclic) gets 0% with an 8-entry FIFO TLB: every access pays the 5-cycle walk, although the cache still hits 96.9%. CPI rises from 1.223 to 2.353 for the same loop structure.
- **`mem_func.s` is a correctness test, not a locality benchmark.** It stores a distinct value into each of 16 pages, reads them back, and tests sub-word accesses, so it touches each page and line about once. Its low hit rates (7.5% cache, 17.5% TLB) should not be read as a performance result. It passes the golden diff, so translation and data are correct.

### Waveforms

The clock period is 10 ns. Waveforms were captured in GTKWave from `dump_cache.vcd`, `dump_tlb.vcd` and `dump.vcd`.

The views can be regenerated with the scripts in `docs/phase3/wave/`:

    make test_cache && gtkwave dump_cache.vcd -S docs/phase3/wave/cache.tcl
    make test_tlb   && gtkwave dump_tlb.vcd   -S docs/phase3/wave/tlb.tcl
    make test PROGRAM=tb/programs/loc_temporal.s MAX_CYCLES=50000 && gtkwave dump.vcd -S docs/phase3/wave/freeze.tcl

**Figure 1: Cache miss stall, line fill, then hit (`tb_cache`, `dump_cache.vcd`)**

![Cache miss, fill and hit](images/cache/wave_cache_miss_fill_hit.png)

- `req_valid` rises at about 20 ns and `resp_ready` stays low until about 150 ns: a 13-cycle miss stall (test latency 3, so 1 + 4 x 3).
- `state_q` is `S_REFILL` for the whole fill, `m_addr` steps `0x0, 0x4, 0x8, 0xC`, and `m_ready` pulses once per word.
- `miss_count` goes to 1 at the start of the miss. After the last word `state_q` returns to `S_IDLE`, `resp_ready` goes high, and the next loads (`0x04`, `0x08`, `0x0C`) hit with no stall, taking `hit_count` to 1, 2, 3.

**Figure 2: TLB miss, walk and hit (`tb_tlb`, `dump_tlb.vcd`)**

![TLB miss and hit](images/tlb/wave_tlb_miss_hit.png)

- `vaddr = 0x123` is looked up at 20 ns. `tlb_hit` stays low for 5 cycles (1 detect + 4 walk), `refill_en` pulses once at the end of the walk, and `miss_count` goes to 1.
- After the refill, `paddr = 0x00003123`: virtual page 0 maps to physical page 3, so the translation is non-identity. While `tlb_hit = 0`, `paddr` is not meaningful.
- The next access, `0xFFC` in the same page, hits immediately (`paddr = 0x00003FFC`) and `hit_count` goes to 1.
- The next page (VPN 1) misses again and refills with `refill_ppn = 0x00008`, which equals (5 x 1 + 3) mod 16.

**Figure 3: Pipeline freeze during a miss (`loc_temporal.s`, `dump.vcd`)**

![Pipeline freeze](images/pipeline/wave_mem_stall_freeze.png)

- `mem_stall = 1` for 22 consecutive cycles: 5 cycles of TLB miss and page walk (`tlb_hit = 0`), then 17 cycles of cache refill (`tlb_hit = 1`). `if_pc`, `idex_pc_q` and `exmem_alu_result_q` hold their values throughout.
- `memwb_valid_q` stays high. `memwb_retire` is high only in the first stall cycle (the one real retirement); `memwb_repeat_q` then goes high and `memwb_retire` stays low for the remaining 21 cycles, so nothing retires twice.
- When the refill completes, `mem_stall` drops, `memwb_repeat_q` clears, and the pipeline resumes. Later loads in the same 64-byte working set hit without stalling.