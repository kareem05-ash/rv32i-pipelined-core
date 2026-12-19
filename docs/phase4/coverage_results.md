| Category | Bins hit | Bins | Coverage |
| :--- | ---: | ---: | ---: |
| Hazards (forwarding, load-use) | 21 | 21 | 100.0% |
| Branches & predictor | 32 | 32 | 100.0% |
| Exceptions | 14 | 14 | 100.0% |
| Cache / TLB / memory stalls | 21 | 21 | 100.0% |
| **Total** | **88** | **88** | **100.0%** |

Waived bins (excluded from the percentage):

* `cv_haz_fwd_link_value_exmem`: a JAL/JALR always flushes the instruction behind it, so no consumer is in EX while the link value is in EX/MEM (the WB_PC4 branch of exmem_fwd_data is dead logic)
* `cv_haz_fwd_link_value_memwb`: the first instruction at a jump target reaches EX 3 cycles after the jump, when the jump has already left MEM/WB; its link value arrives through the regfile bypass instead

| Bin | Hits |
| :--- | ---: |
| `cv_br_backward_taken` | 14040 |
| `cv_br_beq_not_taken` | 336 |
| `cv_br_beq_taken` | 84 |
| `cv_br_bge_not_taken` | 132 |
| `cv_br_bge_taken` | 204 |
| `cv_br_bgeu_not_taken` | 196 |
| `cv_br_bgeu_taken` | 248 |
| `cv_br_blt_not_taken` | 292 |
| `cv_br_blt_taken` | 304 |
| `cv_br_bltu_not_taken` | 188 |
| `cv_br_bltu_taken` | 172 |
| `cv_br_bne_not_taken` | 1800 |
| `cv_br_bne_taken` | 14192 |
| `cv_br_branch_frozen` | 3234 |
| `cv_br_btb_allocate` | 2360 |
| `cv_br_btb_fetch_hit` | 41748 |
| `cv_br_btb_miss_not_taken` | 1192 |
| `cv_br_cnt_00_nt` | 4 |
| `cv_br_cnt_00_t` | 4 |
| `cv_br_cnt_01_nt` | 4 |
| `cv_br_cnt_01_t` | 4 |
| `cv_br_cnt_10_nt` | 216 |
| `cv_br_cnt_10_t` | 1528 |
| `cv_br_cnt_11_nt` | 1528 |
| `cv_br_cnt_11_t` | 11308 |
| `cv_br_forward_taken` | 1164 |
| `cv_br_jal_redirect` | 644 |
| `cv_br_jalr_redirect` | 436 |
| `cv_br_mispredict_nt_actual_t` | 8550 |
| `cv_br_mispredict_t_actual_nt` | 872 |
| `cv_br_pred_nt_correct` | 2072 |
| `cv_br_pred_taken_correct` | 6418 |
| `cv_exc_deferred_by_freeze` | 516 |
| `cv_exc_ebreak_retire` | 892 |
| `cv_exc_ecall` | 108 |
| `cv_exc_handler_fetch` | 240 |
| `cv_exc_illegal` | 88 |
| `cv_exc_in_branch_shadow_squashed` | 36 |
| `cv_exc_misaligned_load_half` | 12 |
| `cv_exc_misaligned_load_word` | 16 |
| `cv_exc_misaligned_store_half` | 8 |
| `cv_exc_misaligned_store_word` | 8 |
| `cv_exc_older_load_in_mem` | 40 |
| `cv_exc_older_store_in_mem` | 40 |
| `cv_exc_suppressed_after_ebreak` | 8 |
| `cv_exc_with_load_use_stall` | 8 |
| `cv_haz_fwd_a_exmem` | 8628 |
| `cv_haz_fwd_a_exmem_b_memwb` | 28 |
| `cv_haz_fwd_a_memwb` | 15860 |
| `cv_haz_fwd_a_memwb_b_exmem` | 24 |
| `cv_haz_fwd_b_exmem` | 7244 |
| `cv_haz_fwd_b_memwb` | 7282 |
| `cv_haz_fwd_both_exmem` | 60 |
| `cv_haz_fwd_into_branch` | 16572 |
| `cv_haz_fwd_into_jalr` | 436 |
| `cv_haz_fwd_into_load_addr` | 888 |
| `cv_haz_fwd_into_store_data` | 714 |
| `cv_haz_fwd_load_data` | 5942 |
| `cv_haz_fwd_while_frozen` | 4168 |
| `cv_haz_load_use_during_mem_stall` | 1726 |
| `cv_haz_load_use_rs1` | 2392 |
| `cv_haz_load_use_rs2` | 2350 |
| `cv_haz_load_use_stall` | 2834 |
| `cv_haz_priority_exmem_over_memwb_a` | 108 |
| `cv_haz_priority_exmem_over_memwb_b` | 48 |
| `cv_haz_regfile_bypass` | 31828 |
| `cv_haz_x0_not_forwarded` | 1044 |
| `cv_mem_back_to_back_ops` | 290 |
| `cv_mem_cache_conflict_evict` | 1442 |
| `cv_mem_cache_load_hit` | 8084 |
| `cv_mem_cache_load_miss` | 2814 |
| `cv_mem_cache_refill` | 45024 |
| `cv_mem_cache_store_hit` | 244 |
| `cv_mem_cache_store_miss` | 1994 |
| `cv_mem_load_byte` | 1992 |
| `cv_mem_load_half` | 1884 |
| `cv_mem_load_word` | 12292 |
| `cv_mem_stall_long` | 8228 |
| `cv_mem_stall_nocache` | 30966 |
| `cv_mem_stall_with_older_retire` | 11534 |
| `cv_mem_store_byte` | 1636 |
| `cv_mem_store_half` | 1104 |
| `cv_mem_store_word` | 1736 |
| `cv_mem_tlb_evict` | 1060 |
| `cv_mem_tlb_hit` | 64874 |
| `cv_mem_tlb_miss_then_cache_miss` | 520 |
| `cv_mem_tlb_miss_walk` | 9510 |
| `cv_mem_tlb_refill` | 1902 |
