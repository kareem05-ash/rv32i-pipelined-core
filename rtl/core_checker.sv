// ============================================================
// core_checker.sv — Phase 4 (Bonus): pipeline assertions and
// functional coverage. Simulation only: it is instantiated in
// core_top.sv inside `ifndef SYNTHESIS and never drives the core.
//
// Assertions (Verilator --assert)  : A1..A8 below, ~40 properties.
//   A failure prints "%Error: ... Assertion failed ..." and aborts
//   the simulation with a non-zero exit code, so sw/run_test.py,
//   sw/regress.py and `make test` all fail loudly.
//
// Coverage (Verilator --coverage-user): every `COV(...)` line is a
//   cover property. Counts are written to a coverage .dat file by
//   tb/sim_main.cpp and reported by sw/cov_report.py (`make cov`).
//   Bin names start with cv_haz_ / cv_br_ / cv_exc_ / cv_mem_ so the
//   report can group them.
//
// The module is wired with `.*`: every port name below is the name
// of a signal in core_top.sv, so do not rename them independently.
// ============================================================
// rst_n is used asynchronously by the core and as a property reset (`disable iff`) here.
/* verilator lint_off SYNCASYNCNET */
module core_checker import rv32i_pkg::*; #(
    parameter logic [31:0] TRAP_VECTOR   = 32'h0000_0100,
    parameter int          MAX_MEM_STALL = 40   // > TLB walk (5) + line refill (17) + retry, with margin
) (
    input logic        clk,
    input logic        rst_n,
    input logic        hier_en,

    // ---- IF / ID ----
    input logic [31:0] if_pc,
    input logic        ifid_valid_q,
    input logic [31:0] ifid_pc_q,
    input ctrl_t       id_ctrl,
    input logic [4:0]  id_rs1_addr,
    input logic [4:0]  id_rs2_addr,
    input logic [31:0] id_rs1_data,
    input logic [31:0] id_rs2_data,

    // ---- ID/EX and EX ----
    input logic        idex_valid_q,
    input logic [31:0] idex_pc_q,
    input logic [31:0] idex_imm_q,
    input ctrl_t       idex_ctrl_q,
    input logic [4:0]  idex_rs1_addr_q,
    input logic [4:0]  idex_rs2_addr_q,
    input logic [4:0]  idex_rd_addr_q,
    input logic        idex_pred_taken_q,
    input logic        misaligned_ex,
    input logic        halt_ahead,
    input logic        exc_ex,
    input logic        redirect_ex,
    input logic [31:0] redirect_target_ex,
    input logic        mispredict_ex,
    input logic        branch_ex,
    input logic        jump_taken_ex,

    // ---- hazard unit ----
    input logic [1:0]  fwd_a_sel,
    input logic [1:0]  fwd_b_sel,
    input logic        stall_if,
    input logic        stall_id,
    input logic        bubble_ex,

    // ---- EX/MEM, MEM, MEM/WB ----
    input logic        exmem_valid_q,
    input ctrl_t       exmem_ctrl_q,
    input logic [4:0]  exmem_rd_addr_q,
    input logic [31:0] exmem_alu_result_q,
    input logic        mem_stall,
    input logic        memwb_valid_q,
    input ctrl_t       memwb_ctrl_q,
    input logic [4:0]  memwb_rd_addr_q,
    input logic [31:0] memwb_pc4_q,
    input logic        memwb_repeat_q,
    input logic        memwb_retire,
    input logic        wb_rd_we,
    input logic [4:0]  wb_rd_addr,

    // ---- branch predictor events (hierarchical probes in core_top) ----
    input logic        ev_bp_fetch_hit,   // BTB hit for the PC being fetched
    input logic        ev_bp_upd_hit,     // BTB hit for the branch being resolved
    input logic [1:0]  ev_bp_upd_cnt,     // that entry's 2-bit counter before the update

    // ---- cache / TLB events (hierarchical probes in core_top) ----
    input logic        ev_tlb_hit,
    input logic        ev_tlb_walk,       // TLB miss: page walk requested
    input logic        ev_tlb_refill,
    input logic        ev_tlb_full,       // all entries valid (refill evicts)
    input logic [7:0]  ev_tlb_match,      // per-entry match vector
    input logic        ev_c_refill,       // cache FSM in S_REFILL
    input logic        ev_c_ld_hit,
    input logic        ev_c_ld_miss,
    input logic        ev_c_st_hit,
    input logic        ev_c_st_miss,
    input logic        ev_c_evict         // load miss replaces a valid line
);

  // ---------------- small helper state ----------------
  logic mem_op_mem;   // a load/store is in MEM
  assign mem_op_mem = exmem_valid_q && (exmem_ctrl_q.mem_read || exmem_ctrl_q.mem_write);

  int unsigned stall_len_q;   // consecutive mem_stall cycles
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)         stall_len_q <= 0;
    else if (mem_stall) stall_len_q <= stall_len_q + 1;
    else                stall_len_q <= 0;
  end

  // Every property is disabled during reset.
  `define ASSERT_P(name, prop) \
    name: assert property (@(posedge clk) disable iff (!rst_n) prop) \
          else $error("core_checker: %s violated", `"name`");

  // ============================================================
  // A1  No double retirement
  //   While MEM is frozen, MEM/WB is held (not refilled) and marked
  //   "already retired". The mark must follow the freeze exactly, and
  //   a held entry must be bit-identical, so nothing retires twice
  //   and nothing is lost.
  // ============================================================
  `ASSERT_P(a1_repeat_follows_stall,  memwb_repeat_q == $past(mem_stall))
  `ASSERT_P(a1_no_retire_when_repeat, memwb_repeat_q |-> !memwb_retire)
  `ASSERT_P(a1_held_entry_stable,
            memwb_repeat_q |-> (memwb_pc4_q == $past(memwb_pc4_q)) &&
                               (memwb_ctrl_q == $past(memwb_ctrl_q)) &&
                               (memwb_rd_addr_q == $past(memwb_rd_addr_q)))
  `ASSERT_P(a1_retire_pc_aligned,     memwb_retire |-> (memwb_pc4_q[1:0] == 2'b00))
  `ASSERT_P(a1_ebreak_retires_clean,  (memwb_retire && memwb_ctrl_q.is_ebreak) |-> !memwb_ctrl_q.reg_write &&
                                                                                 !memwb_ctrl_q.mem_write)

  // ============================================================
  // A2  No forwarding from squashed / bubble slots
  //   A forward select may only point at a slot that is valid, writes
  //   a register, writes a register other than x0 and matches the
  //   consumer's source. EX/MEM wins over MEM/WB, and 2'b11 is never
  //   produced.
  // ============================================================
  logic exmem_wr, memwb_wr;
  assign exmem_wr = exmem_valid_q && exmem_ctrl_q.reg_write && (exmem_rd_addr_q != 5'd0);
  assign memwb_wr = memwb_valid_q && memwb_ctrl_q.reg_write && (memwb_rd_addr_q != 5'd0);

  `ASSERT_P(a2_fwd_a_legal,   fwd_a_sel != 2'b11)
  `ASSERT_P(a2_fwd_b_legal,   fwd_b_sel != 2'b11)
  `ASSERT_P(a2_fwd_a_exmem,   (fwd_a_sel == 2'b01) |-> exmem_wr && (exmem_rd_addr_q == idex_rs1_addr_q))
  `ASSERT_P(a2_fwd_b_exmem,   (fwd_b_sel == 2'b01) |-> exmem_wr && (exmem_rd_addr_q == idex_rs2_addr_q))
  `ASSERT_P(a2_fwd_a_memwb,   (fwd_a_sel == 2'b10) |-> memwb_wr && (memwb_rd_addr_q == idex_rs1_addr_q) &&
                                                      !(exmem_wr && (exmem_rd_addr_q == idex_rs1_addr_q)))
  `ASSERT_P(a2_fwd_b_memwb,   (fwd_b_sel == 2'b10) |-> memwb_wr && (memwb_rd_addr_q == idex_rs2_addr_q) &&
                                                      !(exmem_wr && (exmem_rd_addr_q == idex_rs2_addr_q)))
  // A flushed instruction must leave no valid slot behind to forward from.
  `ASSERT_P(a2_squash_clears_front,  redirect_ex |=> !ifid_valid_q && !idex_valid_q)
  `ASSERT_P(a2_exc_clears_exmem,     exc_ex |=> !exmem_valid_q && !exmem_ctrl_q.reg_write &&
                                                !exmem_ctrl_q.mem_write)
  // x0 reads as zero in ID (no stale value can be forwarded on).
  `ASSERT_P(a2_x0_rs1_zero,   (id_rs1_addr == 5'd0) |-> (id_rs1_data == 32'd0))
  `ASSERT_P(a2_x0_rs2_zero,   (id_rs2_addr == 5'd0) |-> (id_rs2_data == 32'd0))

  // ============================================================
  // A3  Exceptions: precise and bounded redirect
  //   A trap redirects to the vector exactly one cycle later, never
  //   fires in two consecutive cycles, never overlaps a freeze, and
  //   never lets the faulting instruction (or anything younger)
  //   survive in IF/ID, ID/EX or EX/MEM.
  // ============================================================
  `ASSERT_P(a3_trap_vector_next,     exc_ex |=> (if_pc == TRAP_VECTOR))
  `ASSERT_P(a3_redirect_target_used, redirect_ex |=> (if_pc == $past(redirect_target_ex)))
  `ASSERT_P(a3_no_back_to_back_trap, exc_ex |=> !exc_ex)
  `ASSERT_P(a3_trap_flushes_all,     exc_ex |=> !ifid_valid_q && !idex_valid_q && !exmem_valid_q)
  `ASSERT_P(a3_no_redirect_in_freeze, !(redirect_ex && mem_stall))
  `ASSERT_P(a3_exc_implies_redirect, exc_ex |-> redirect_ex)
  `ASSERT_P(a3_exc_only_from_valid,  exc_ex |-> idex_valid_q && !mem_stall)
  `ASSERT_P(a3_trap_cause_known,     exc_ex |-> idex_ctrl_q.illegal || idex_ctrl_q.is_ecall || misaligned_ex)
  // The EBREAK guard: nothing younger than a halting EBREAK may trap.
  `ASSERT_P(a3_no_trap_after_ebreak, halt_ahead |-> !exc_ex)

  // ============================================================
  // A4  Freeze integrity (Phase 3 mem_stall)
  //   While MEM is waiting, every front/middle stage holds its state;
  //   only memory operations may stall, and a stall is bounded.
  // ============================================================
  `ASSERT_P(a4_freeze_pc,     $past(mem_stall) |-> (if_pc == $past(if_pc)))
  `ASSERT_P(a4_freeze_ifid,   $past(mem_stall) |-> (ifid_pc_q == $past(ifid_pc_q)) &&
                                                  (ifid_valid_q == $past(ifid_valid_q)))
  `ASSERT_P(a4_freeze_idex,   $past(mem_stall) |-> (idex_pc_q == $past(idex_pc_q)) &&
                                                  (idex_ctrl_q == $past(idex_ctrl_q)) &&
                                                  (idex_valid_q == $past(idex_valid_q)))
  `ASSERT_P(a4_freeze_exmem,  $past(mem_stall) |-> (exmem_ctrl_q == $past(exmem_ctrl_q)) &&
                                                  (exmem_alu_result_q == $past(exmem_alu_result_q)) &&
                                                  (exmem_valid_q == $past(exmem_valid_q)))
  `ASSERT_P(a4_stall_needs_mem_op, mem_stall |-> mem_op_mem)
  `ASSERT_P(a4_stall_bounded,      stall_len_q <= MAX_MEM_STALL)

  // ============================================================
  // A5  Load-use stall
  // ============================================================
  `ASSERT_P(a5_stall_signals_equal, (stall_if == stall_id) && (stall_id == bubble_ex))
  `ASSERT_P(a5_stall_needs_load_in_ex, stall_if |-> idex_valid_q && idex_ctrl_q.mem_read &&
                                                    (idex_rd_addr_q != 5'd0))
  `ASSERT_P(a5_stall_one_cycle, (stall_if && !mem_stall) |=> !stall_if)
  `ASSERT_P(a5_bubble_inserted, (bubble_ex && !mem_stall && !redirect_ex) |=> !idex_valid_q)

  // ============================================================
  // A6  Branch predictor
  //   A prediction only ever travels with a conditional branch, and
  //   only resolved branches update the predictor.
  // ============================================================
  `ASSERT_P(a6_pred_only_on_branch, (idex_valid_q && idex_pred_taken_q) |-> idex_ctrl_q.is_branch)
  `ASSERT_P(a6_update_is_branch,    branch_ex |-> idex_valid_q && idex_ctrl_q.is_branch && !mem_stall)
  `ASSERT_P(a6_mispredict_valid,    mispredict_ex |-> idex_valid_q && !mem_stall)
  `ASSERT_P(a6_taken_implies_ctrl,  (jump_taken_ex && idex_valid_q) |-> idex_ctrl_q.is_branch || idex_ctrl_q.is_jump)

  // ============================================================
  // A7  Cache / TLB protocol
  // ============================================================
  `ASSERT_P(a7_tlb_match_onehot0,   $onehot0(ev_tlb_match))
  `ASSERT_P(a7_refill_means_stall,  ev_c_refill |-> mem_stall && exmem_ctrl_q.mem_read)
  `ASSERT_P(a7_walk_means_stall,    ev_tlb_walk |-> mem_stall)
  `ASSERT_P(a7_hit_events_exclusive, $onehot0({ev_c_ld_hit, ev_c_ld_miss, ev_c_st_hit, ev_c_st_miss}))
  `ASSERT_P(a7_cache_off_no_events,  !hier_en |-> !ev_tlb_hit && !ev_tlb_walk && !ev_c_refill &&
                                                  !ev_c_ld_hit && !ev_c_ld_miss && !ev_c_st_hit && !ev_c_st_miss)

  // ============================================================
  // A8  Retirement bookkeeping
  // ============================================================
  `ASSERT_P(a8_wb_we_needs_valid,   wb_rd_we |-> memwb_valid_q && memwb_ctrl_q.reg_write)
  `ASSERT_P(a8_wb_addr_matches,     wb_rd_we |-> (wb_rd_addr == memwb_rd_addr_q))

  // ============================================================
  // Functional coverage
  // ============================================================
  `define COV(name, expr) \
    name: cover property (@(posedge clk) disable iff (!rst_n) (expr));

  // ---------------- hazards ----------------
  `COV(cv_haz_fwd_a_exmem,        idex_valid_q && fwd_a_sel == 2'b01)
  `COV(cv_haz_fwd_a_memwb,        idex_valid_q && fwd_a_sel == 2'b10)
  `COV(cv_haz_fwd_b_exmem,        idex_valid_q && fwd_b_sel == 2'b01)
  `COV(cv_haz_fwd_b_memwb,        idex_valid_q && fwd_b_sel == 2'b10)
  `COV(cv_haz_fwd_both_exmem,     idex_valid_q && fwd_a_sel == 2'b01 && fwd_b_sel == 2'b01)
  `COV(cv_haz_fwd_a_exmem_b_memwb, idex_valid_q && fwd_a_sel == 2'b01 && fwd_b_sel == 2'b10)
  `COV(cv_haz_fwd_a_memwb_b_exmem, idex_valid_q && fwd_a_sel == 2'b10 && fwd_b_sel == 2'b01)
  `COV(cv_haz_priority_exmem_over_memwb_a,
       idex_valid_q && fwd_a_sel == 2'b01 && memwb_wr && memwb_rd_addr_q == idex_rs1_addr_q)
  `COV(cv_haz_priority_exmem_over_memwb_b,
       idex_valid_q && fwd_b_sel == 2'b01 && memwb_wr && memwb_rd_addr_q == idex_rs2_addr_q)
  `COV(cv_haz_x0_not_forwarded,
       idex_valid_q && idex_rs1_addr_q == 5'd0 && exmem_valid_q && exmem_ctrl_q.reg_write &&
       exmem_rd_addr_q == 5'd0 && fwd_a_sel == 2'b00)
  `COV(cv_haz_load_use_stall,     stall_if)
  `COV(cv_haz_load_use_rs1,       stall_if && idex_rd_addr_q == id_rs1_addr)
  `COV(cv_haz_load_use_rs2,       stall_if && idex_rd_addr_q == id_rs2_addr)
  `COV(cv_haz_load_use_during_mem_stall, stall_if && mem_stall)
  `COV(cv_haz_fwd_into_store_data, idex_valid_q && fwd_b_sel != 2'b00 && idex_ctrl_q.mem_write)
  `COV(cv_haz_fwd_into_branch,    idex_valid_q && idex_ctrl_q.is_branch && (fwd_a_sel != 2'b00 || fwd_b_sel != 2'b00))
  `COV(cv_haz_fwd_into_jalr,      idex_valid_q && idex_ctrl_q.is_jump && idex_ctrl_q.opa_sel == OP_A_RS1 && fwd_a_sel != 2'b00)
  `COV(cv_haz_fwd_into_load_addr, idex_valid_q && idex_ctrl_q.mem_read && fwd_a_sel != 2'b00)
  `COV(cv_haz_fwd_load_data,
       idex_valid_q && memwb_ctrl_q.wb_sel == WB_MEM && memwb_wr && (fwd_a_sel == 2'b10 || fwd_b_sel == 2'b10))
  // JAL/JALR link value forwarded to a consumer (EX/MEM or MEM/WB). Both are structurally
  // unreachable: a jump always redirects from EX and flushes everything behind it, so the first
  // instruction at the target reaches EX three cycles later, when the jump has already left
  // MEM/WB; its link value reaches that instruction through the regfile write-first bypass
  // instead (cv_haz_regfile_bypass). Both bins are kept and waived in sw/cov_report.py.
  `COV(cv_haz_fwd_link_value_memwb,
       idex_valid_q && memwb_ctrl_q.wb_sel == WB_PC4 && memwb_wr && (fwd_a_sel == 2'b10 || fwd_b_sel == 2'b10))
  `COV(cv_haz_fwd_link_value_exmem,
       idex_valid_q && exmem_ctrl_q.wb_sel == WB_PC4 && exmem_wr && (fwd_a_sel == 2'b01 || fwd_b_sel == 2'b01))
  `COV(cv_haz_fwd_while_frozen,   idex_valid_q && mem_stall && (fwd_a_sel != 2'b00 || fwd_b_sel != 2'b00))
  `COV(cv_haz_regfile_bypass,
       ifid_valid_q && wb_rd_we && wb_rd_addr != 5'd0 && (wb_rd_addr == id_rs1_addr || wb_rd_addr == id_rs2_addr))

  // ---------------- branches ----------------
  `COV(cv_br_beq_taken,       branch_ex && idex_ctrl_q.branch_funct3 == 3'b000 &&  jump_taken_ex)
  `COV(cv_br_beq_not_taken,   branch_ex && idex_ctrl_q.branch_funct3 == 3'b000 && !jump_taken_ex)
  `COV(cv_br_bne_taken,       branch_ex && idex_ctrl_q.branch_funct3 == 3'b001 &&  jump_taken_ex)
  `COV(cv_br_bne_not_taken,   branch_ex && idex_ctrl_q.branch_funct3 == 3'b001 && !jump_taken_ex)
  `COV(cv_br_blt_taken,       branch_ex && idex_ctrl_q.branch_funct3 == 3'b100 &&  jump_taken_ex)
  `COV(cv_br_blt_not_taken,   branch_ex && idex_ctrl_q.branch_funct3 == 3'b100 && !jump_taken_ex)
  `COV(cv_br_bge_taken,       branch_ex && idex_ctrl_q.branch_funct3 == 3'b101 &&  jump_taken_ex)
  `COV(cv_br_bge_not_taken,   branch_ex && idex_ctrl_q.branch_funct3 == 3'b101 && !jump_taken_ex)
  `COV(cv_br_bltu_taken,      branch_ex && idex_ctrl_q.branch_funct3 == 3'b110 &&  jump_taken_ex)
  `COV(cv_br_bltu_not_taken,  branch_ex && idex_ctrl_q.branch_funct3 == 3'b110 && !jump_taken_ex)
  `COV(cv_br_bgeu_taken,      branch_ex && idex_ctrl_q.branch_funct3 == 3'b111 &&  jump_taken_ex)
  `COV(cv_br_bgeu_not_taken,  branch_ex && idex_ctrl_q.branch_funct3 == 3'b111 && !jump_taken_ex)
  `COV(cv_br_backward_taken,  branch_ex && jump_taken_ex && idex_imm_q[31])
  `COV(cv_br_forward_taken,   branch_ex && jump_taken_ex && !idex_imm_q[31])
  `COV(cv_br_pred_taken_correct,   branch_ex && idex_pred_taken_q &&  jump_taken_ex)
  `COV(cv_br_pred_nt_correct,      branch_ex && !idex_pred_taken_q && !jump_taken_ex)
  `COV(cv_br_mispredict_nt_actual_t, branch_ex && !idex_pred_taken_q && jump_taken_ex && mispredict_ex)
  `COV(cv_br_mispredict_t_actual_nt, branch_ex &&  idex_pred_taken_q && !jump_taken_ex && mispredict_ex)
  `COV(cv_br_jal_redirect,    mispredict_ex && idex_ctrl_q.is_jump && idex_ctrl_q.opa_sel == OP_A_PC)
  `COV(cv_br_jalr_redirect,   mispredict_ex && idex_ctrl_q.is_jump && idex_ctrl_q.opa_sel == OP_A_RS1)
  `COV(cv_br_branch_frozen,   idex_valid_q && idex_ctrl_q.is_branch && mem_stall)
  `COV(cv_br_btb_fetch_hit,   ev_bp_fetch_hit)
  `COV(cv_br_btb_allocate,    branch_ex && !ev_bp_upd_hit && jump_taken_ex)
  `COV(cv_br_btb_miss_not_taken, branch_ex && !ev_bp_upd_hit && !jump_taken_ex)
  // 2-bit counter FSM: all 8 transitions
  `COV(cv_br_cnt_00_nt,       branch_ex && ev_bp_upd_hit && ev_bp_upd_cnt == 2'b00 && !jump_taken_ex)
  `COV(cv_br_cnt_00_t,        branch_ex && ev_bp_upd_hit && ev_bp_upd_cnt == 2'b00 &&  jump_taken_ex)
  `COV(cv_br_cnt_01_nt,       branch_ex && ev_bp_upd_hit && ev_bp_upd_cnt == 2'b01 && !jump_taken_ex)
  `COV(cv_br_cnt_01_t,        branch_ex && ev_bp_upd_hit && ev_bp_upd_cnt == 2'b01 &&  jump_taken_ex)
  `COV(cv_br_cnt_10_nt,       branch_ex && ev_bp_upd_hit && ev_bp_upd_cnt == 2'b10 && !jump_taken_ex)
  `COV(cv_br_cnt_10_t,        branch_ex && ev_bp_upd_hit && ev_bp_upd_cnt == 2'b10 &&  jump_taken_ex)
  `COV(cv_br_cnt_11_nt,       branch_ex && ev_bp_upd_hit && ev_bp_upd_cnt == 2'b11 && !jump_taken_ex)
  `COV(cv_br_cnt_11_t,        branch_ex && ev_bp_upd_hit && ev_bp_upd_cnt == 2'b11 &&  jump_taken_ex)

  // ---------------- exceptions ----------------
  `COV(cv_exc_ecall,          exc_ex && idex_ctrl_q.is_ecall)
  `COV(cv_exc_illegal,        exc_ex && idex_ctrl_q.illegal)
  `COV(cv_exc_misaligned_load_half,  exc_ex && misaligned_ex && idex_ctrl_q.mem_read  && idex_ctrl_q.mem_size == 2'b01)
  `COV(cv_exc_misaligned_load_word,  exc_ex && misaligned_ex && idex_ctrl_q.mem_read  && idex_ctrl_q.mem_size == 2'b10)
  `COV(cv_exc_misaligned_store_half, exc_ex && misaligned_ex && idex_ctrl_q.mem_write && idex_ctrl_q.mem_size == 2'b01)
  `COV(cv_exc_misaligned_store_word, exc_ex && misaligned_ex && idex_ctrl_q.mem_write && idex_ctrl_q.mem_size == 2'b10)
  `COV(cv_exc_with_load_use_stall,   exc_ex && stall_if)
  `COV(cv_exc_older_store_in_mem,    exc_ex && exmem_valid_q && exmem_ctrl_q.mem_write)
  `COV(cv_exc_older_load_in_mem,     exc_ex && exmem_valid_q && exmem_ctrl_q.mem_read)
  `COV(cv_exc_in_branch_shadow_squashed,
       redirect_ex && !exc_ex && ifid_valid_q && (id_ctrl.illegal || id_ctrl.is_ecall))
  `COV(cv_exc_deferred_by_freeze,
       idex_valid_q && mem_stall && !halt_ahead &&
       (idex_ctrl_q.illegal || idex_ctrl_q.is_ecall || misaligned_ex))
  `COV(cv_exc_handler_fetch,         if_pc == TRAP_VECTOR && $past(exc_ex))
  `COV(cv_exc_ebreak_retire,         memwb_retire && memwb_ctrl_q.is_ebreak)
  `COV(cv_exc_suppressed_after_ebreak,
       halt_ahead && idex_valid_q && (idex_ctrl_q.illegal || idex_ctrl_q.is_ecall))

  // ---------------- cache / TLB / memory ----------------
  `COV(cv_mem_tlb_hit,        ev_tlb_hit)
  `COV(cv_mem_tlb_miss_walk,  ev_tlb_walk)
  `COV(cv_mem_tlb_refill,     ev_tlb_refill)
  `COV(cv_mem_tlb_evict,      ev_tlb_refill && ev_tlb_full)
  `COV(cv_mem_cache_load_hit, ev_c_ld_hit)
  `COV(cv_mem_cache_load_miss, ev_c_ld_miss)
  `COV(cv_mem_cache_refill,   ev_c_refill)
  `COV(cv_mem_cache_store_hit,  ev_c_st_hit)
  `COV(cv_mem_cache_store_miss, ev_c_st_miss)
  `COV(cv_mem_cache_conflict_evict, ev_c_evict)
  `COV(cv_mem_tlb_miss_then_cache_miss, ev_c_ld_miss && $past(ev_tlb_refill, 1))
  `COV(cv_mem_load_byte,  mem_op_mem && !mem_stall && exmem_ctrl_q.mem_read  && exmem_ctrl_q.mem_size == 2'b00)
  `COV(cv_mem_load_half,  mem_op_mem && !mem_stall && exmem_ctrl_q.mem_read  && exmem_ctrl_q.mem_size == 2'b01)
  `COV(cv_mem_load_word,  mem_op_mem && !mem_stall && exmem_ctrl_q.mem_read  && exmem_ctrl_q.mem_size == 2'b10)
  `COV(cv_mem_store_byte, mem_op_mem && !mem_stall && exmem_ctrl_q.mem_write && exmem_ctrl_q.mem_size == 2'b00)
  `COV(cv_mem_store_half, mem_op_mem && !mem_stall && exmem_ctrl_q.mem_write && exmem_ctrl_q.mem_size == 2'b01)
  `COV(cv_mem_store_word, mem_op_mem && !mem_stall && exmem_ctrl_q.mem_write && exmem_ctrl_q.mem_size == 2'b10)
  `COV(cv_mem_stall_nocache,  !hier_en && mem_stall)
  `COV(cv_mem_stall_long,     stall_len_q >= 16)
  `COV(cv_mem_stall_with_older_retire, mem_stall && memwb_retire)
  `COV(cv_mem_back_to_back_ops, mem_op_mem && !mem_stall && $past(mem_op_mem && !mem_stall))

  `undef COV
  `undef ASSERT_P

endmodule : core_checker
/* verilator lint_on SYNCASYNCNET */
