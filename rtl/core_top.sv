// ============================================================
// core_top.sv — 5-stage in-order RV32I pipeline top level.
//
// Retirement is observed by tb/tb_core.sv via hierarchical
// references into the MEM/WB registers (memwb_*_q). Do not
// rename those signals without updating tb/tb_core.sv.
//
// Phase 3: a data-memory access that takes more than one cycle
// (TLB walk / cache refill / slow backing memory) raises
// mem_stall, which freezes IF, ID, EX and MEM.
// ============================================================
module core_top import rv32i_pkg::*; (
    input logic clk,
    input logic rst_n,
    input logic static_pred,  // Phase 2: 1 = static not-taken, 0 = BHT+BTB
    input logic hier_en       // Phase 3: 1 = TLB + cache, 0 = direct to memory
);

  // Phase 2: trap handler address. Must match --trap-vector passed
  // to sw/golden_model.py (via sw/run_test.py --trap-vector 0x100).
  localparam logic [31:0] TRAP_VECTOR = 32'h0000_0100;

  // ================= IF =================
  logic [31:0] if_pc, if_instr;
  logic        stall_if, stall_id, bubble_ex;
  logic        jump_taken_ex;
  logic [31:0] jump_target_ex;
  logic        mem_stall;         // Phase 3: MEM access not finished

  // Phase 2: one redirect path for both control flow and traps.
  //   redirect_ex        = taken branch/jump  OR  exception in EX
  //   redirect_target_ex = TRAP_VECTOR on exception, else jump target
  logic        exc_ex, misaligned_ex;
  logic        redirect_ex;
  logic [31:0] redirect_target_ex;

  // Phase 2: branch prediction
  logic        bp_pred_taken, if_pred_taken;
  logic [31:0] bp_pred_target;
  logic        mispredict_ex;     // control-flow redirect needed from EX
  logic        branch_ex;         // a valid conditional branch is in EX
  logic [31:0] correct_next_pc_ex, predicted_next_pc_ex;

  // Static mode simply ignores the predictor (always not-taken)
  assign if_pred_taken = bp_pred_taken && !static_pred;

  branch_predictor #(.ENTRIES(64)) bp_inst (
      .clk          (clk),
      .rst_n        (rst_n),
      .fetch_pc     (if_pc),
      .pred_taken   (bp_pred_taken),
      .pred_target  (bp_pred_target),
      .update_en    (branch_ex),
      .update_pc    (idex_pc_q),
      .update_taken (jump_taken_ex),
      .update_target(jump_target_ex)
  );

  if_stage if_stage_inst (
      .clk           (clk),
      .rst_n         (rst_n),
      .stall         (stall_if || mem_stall),
      .pc_sel_jump   (redirect_ex),
      .pc_jump_target(redirect_target_ex),
      .pred_taken    (if_pred_taken),
      .pred_target   (bp_pred_target),
      .pc_out        (if_pc),
      .instr_out     (if_instr)
  );

  // ============== IF/ID register ==============
  logic        ifid_valid_q;
  logic [31:0] ifid_pc_q, ifid_instr_q;
  logic        ifid_pred_taken_q;
  logic [31:0] ifid_pred_target_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ifid_valid_q <= 1'b0;
      ifid_pc_q    <= 32'd0;
      ifid_instr_q <= 32'h0000_0013; // NOP
      ifid_pred_taken_q  <= 1'b0;
      ifid_pred_target_q <= 32'd0;
    end else if (redirect_ex) begin
      ifid_valid_q <= 1'b0;
      ifid_pc_q    <= 32'd0;
      ifid_instr_q <= 32'h0000_0013;
      ifid_pred_taken_q  <= 1'b0;
      ifid_pred_target_q <= 32'd0;
    end else if (!stall_id && !mem_stall) begin   // Phase 3: freeze on mem_stall
      ifid_valid_q <= 1'b1;
      ifid_pc_q    <= if_pc;
      ifid_instr_q <= if_instr;
      ifid_pred_taken_q  <= if_pred_taken;
      ifid_pred_target_q <= bp_pred_target;
    end
  end

  // ================= ID =================
  logic [4:0]  id_rs1_addr, id_rs2_addr, id_rd_addr;
  logic [31:0] id_rs1_data, id_rs2_data, id_imm;
  ctrl_t       id_ctrl;

  logic [4:0]  wb_rd_addr;
  logic [31:0] wb_rd_data;
  logic        wb_rd_we;

  id_stage id_stage_inst (
      .clk       (clk),
      .instr     (ifid_instr_q),
      .wb_rd_addr(wb_rd_addr),
      .wb_rd_data(wb_rd_data),
      .wb_rd_we  (wb_rd_we),
      .rs1_addr  (id_rs1_addr),
      .rs2_addr  (id_rs2_addr),
      .rd_addr   (id_rd_addr),
      .rs1_data  (id_rs1_data),
      .rs2_data  (id_rs2_data),
      .imm       (id_imm),
      .ctrl      (id_ctrl)
  );

  // ============== ID/EX register ==============
  logic        idex_valid_q;
  logic [31:0] idex_pc_q, idex_rs1_q, idex_rs2_q, idex_imm_q;
  logic [4:0]  idex_rs1_addr_q, idex_rs2_addr_q, idex_rd_addr_q;
  ctrl_t       idex_ctrl_q;
  logic        idex_pred_taken_q;
  logic [31:0] idex_pred_target_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      idex_valid_q    <= 1'b0;
      idex_ctrl_q     <= '0;
      idex_pc_q       <= 32'd0;
      idex_rs1_q      <= 32'd0;
      idex_rs2_q      <= 32'd0;
      idex_imm_q      <= 32'd0;
      idex_rs1_addr_q <= 5'd0;
      idex_rs2_addr_q <= 5'd0;
      idex_rd_addr_q  <= 5'd0;
      idex_pred_taken_q  <= 1'b0;
      idex_pred_target_q <= 32'd0;
    end else if (mem_stall) begin
      // Phase 3: hold (EX instruction waits for the MEM stage)
    end else if (redirect_ex || bubble_ex) begin
      idex_valid_q    <= 1'b0;
      idex_ctrl_q     <= '0;
      idex_pc_q       <= 32'd0;
      idex_rs1_q      <= 32'd0;
      idex_rs2_q      <= 32'd0;
      idex_imm_q      <= 32'd0;
      idex_rs1_addr_q <= 5'd0;
      idex_rs2_addr_q <= 5'd0;
      idex_rd_addr_q  <= 5'd0;
      idex_pred_taken_q  <= 1'b0;
      idex_pred_target_q <= 32'd0;
    end else begin
      idex_valid_q    <= ifid_valid_q;
      idex_ctrl_q     <= ifid_valid_q ? id_ctrl : '0;
      idex_pc_q       <= ifid_pc_q;
      idex_rs1_q      <= id_rs1_data;
      idex_rs2_q      <= id_rs2_data;
      idex_imm_q      <= id_imm;
      idex_rs1_addr_q <= id_rs1_addr;
      idex_rs2_addr_q <= id_rs2_addr;
      idex_rd_addr_q  <= id_rd_addr;
      idex_pred_taken_q  <= ifid_pred_taken_q;
      idex_pred_target_q <= ifid_pred_target_q;
    end
  end

  // ================= EX =================
  logic [31:0] ex_alu_result, ex_store_data;
  logic [1:0]  fwd_a_sel, fwd_b_sel;
  logic [31:0] exmem_alu_result_q, exmem_pc4_q, exmem_fwd_data, memwb_wb_data_q;
  ctrl_t       exmem_ctrl_q;

  // Forward PC+4 for JAL/JALR, otherwise ALU result
  assign exmem_fwd_data = (exmem_ctrl_q.wb_sel == WB_PC4) ? exmem_pc4_q : exmem_alu_result_q;

  ex_stage ex_stage_inst (
      .ctrl          (idex_ctrl_q),
      .pc            (idex_pc_q),
      .rs1_data      (idex_rs1_q),
      .rs2_data      (idex_rs2_q),
      .imm           (idex_imm_q),
      .fwd_a_sel     (fwd_a_sel),
      .fwd_b_sel     (fwd_b_sel),
      .fwd_exmem_data(exmem_fwd_data),
      .fwd_memwb_data(memwb_wb_data_q),
      .alu_result    (ex_alu_result),
      .store_data    (ex_store_data),
      .jump_target   (jump_target_ex),
      .jump_taken    (jump_taken_ex)
  );

  // ============== Phase 2: precise exceptions (taken in EX) ==============
  // illegal / ECALL were flagged in ID; misaligned load/store is detected
  // here from the effective address (ALU result) and the access size.
  always_comb begin
    misaligned_ex = 1'b0;
    if (idex_ctrl_q.mem_read || idex_ctrl_q.mem_write) begin
      unique case (idex_ctrl_q.mem_size)
        2'b01:   misaligned_ex = ex_alu_result[0];           // half: 2-byte aligned
        2'b10:   misaligned_ex = (ex_alu_result[1:0] != 2'b00); // word: 4-byte aligned
        default: misaligned_ex = 1'b0;                       // byte: always aligned
      endcase
    end
  end

  // An EBREAK that is already in MEM or WB ends the program, so anything
  // younger (e.g. empty memory fetched after it) must not raise a trap.
  logic halt_ahead;
  assign halt_ahead = (exmem_valid_q && exmem_ctrl_q.is_ebreak) ||
                      (memwb_valid_q && memwb_ctrl_q.is_ebreak);

  // Phase 3: all EX-stage events are suppressed while the pipeline is
  // frozen, so a waiting instruction fires its redirect exactly once,
  // in the cycle it really advances.
  assign exc_ex = idex_valid_q && !mem_stall && !halt_ahead &&
                  (idex_ctrl_q.illegal || idex_ctrl_q.is_ecall || misaligned_ex);

  // ============== Phase 2: misprediction check in EX ==============
  // Compare where the front end WENT (prediction carried down the pipe)
  // with where the program MUST go. Any mismatch = flush + redirect.
  //   - branches: wrong direction or wrong target
  //   - JAL/JALR: never predicted, so always redirect (same as before)
  assign correct_next_pc_ex   = jump_taken_ex     ? jump_target_ex     : idex_pc_q + 32'd4;
  assign predicted_next_pc_ex = idex_pred_taken_q ? idex_pred_target_q : idex_pc_q + 32'd4;
  assign mispredict_ex = idex_valid_q && !mem_stall &&
                         (correct_next_pc_ex != predicted_next_pc_ex);
  assign branch_ex     = idex_valid_q && !mem_stall && idex_ctrl_q.is_branch;

  assign redirect_ex        = mispredict_ex || exc_ex;
  assign redirect_target_ex = exc_ex ? TRAP_VECTOR : correct_next_pc_ex;

  // ============== EX/MEM register ==============
  logic        exmem_valid_q;
  logic [31:0] exmem_store_data_q;
  logic [4:0]  exmem_rd_addr_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      exmem_valid_q      <= 1'b0;
      exmem_ctrl_q       <= '0;
      exmem_alu_result_q <= 32'd0;
      exmem_store_data_q <= 32'd0;
      exmem_pc4_q        <= 32'd0;
      exmem_rd_addr_q    <= 5'd0;
    end else if (mem_stall) begin
      // Phase 3: hold (the access in MEM is still in flight)
    end else if (exc_ex) begin
      // Faulting instruction becomes a bubble: no reg write, no store,
      // never retires. Older instructions in MEM/WB finish normally.
      exmem_valid_q      <= 1'b0;
      exmem_ctrl_q       <= '0;
      exmem_alu_result_q <= 32'd0;
      exmem_store_data_q <= 32'd0;
      exmem_pc4_q        <= 32'd0;
      exmem_rd_addr_q    <= 5'd0;
    end else begin
      exmem_valid_q      <= idex_valid_q;
      exmem_ctrl_q       <= idex_ctrl_q;
      exmem_alu_result_q <= ex_alu_result;
      exmem_store_data_q <= ex_store_data;
      exmem_pc4_q        <= idex_pc_q + 32'd4;
      exmem_rd_addr_q    <= idex_rd_addr_q;
    end
  end

  // ================= MEM =================
  logic [31:0] mem_rdata;

  mem_stage mem_stage_inst (
      .clk       (clk),
      .rst_n     (rst_n),
      .hier_en   (hier_en),
      .valid     (exmem_valid_q),
      .ctrl      (exmem_ctrl_q),
      .alu_result(exmem_alu_result_q),
      .store_data(exmem_store_data_q),
      .mem_rdata (mem_rdata),
      .mem_stall (mem_stall)
  );

  // ============== MEM/WB register ==============
  logic        memwb_valid_q;
  ctrl_t       memwb_ctrl_q;
  logic [31:0] memwb_alu_result_q, memwb_mem_rdata_q, memwb_pc4_q;
  logic [31:0] memwb_store_addr_q, memwb_store_data_q;
  logic [4:0]  memwb_rd_addr_q;

  // Phase 3: while MEM is stalled this register is HELD (not bubbled) so the
  // instruction in WB can still be forwarded to a consumer waiting in EX.
  // memwb_repeat_q marks "already retired once" so it is not retired twice.
  logic        memwb_repeat_q;
  logic        memwb_retire;
  assign memwb_retire = memwb_valid_q && !memwb_repeat_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      memwb_valid_q       <= 1'b0;
      memwb_ctrl_q        <= '0;
      memwb_alu_result_q  <= 32'd0;
      memwb_mem_rdata_q   <= 32'd0;
      memwb_pc4_q         <= 32'd0;
      memwb_rd_addr_q     <= 5'd0;
      memwb_store_addr_q  <= 32'd0;
      memwb_store_data_q  <= 32'd0;
      memwb_repeat_q      <= 1'b0;
    end else if (mem_stall) begin
      memwb_repeat_q      <= 1'b1;
    end else begin
      memwb_valid_q       <= exmem_valid_q;
      memwb_ctrl_q        <= exmem_ctrl_q;
      memwb_alu_result_q  <= exmem_alu_result_q;
      memwb_mem_rdata_q   <= mem_rdata;
      memwb_pc4_q         <= exmem_pc4_q;
      memwb_rd_addr_q     <= exmem_rd_addr_q;
      memwb_store_addr_q  <= exmem_alu_result_q;
      memwb_store_data_q  <= exmem_store_data_q;
      memwb_repeat_q      <= 1'b0;
    end
  end

  // ================= WB =================
  wb_stage wb_stage_inst (
      .ctrl      (memwb_ctrl_q),
      .alu_result(memwb_alu_result_q),
      .mem_rdata (memwb_mem_rdata_q),
      .pc_plus4  (memwb_pc4_q),
      .wb_data   (memwb_wb_data_q)
  );

  assign wb_rd_addr = memwb_rd_addr_q;
  assign wb_rd_data = memwb_wb_data_q;
  assign wb_rd_we   = memwb_valid_q && memwb_ctrl_q.reg_write;  // re-writing the same value is harmless

  // ================= Hazard Unit =================
  hazard_unit hazard_unit_inst (
      .id_rs1_addr    (id_rs1_addr),
      .id_rs2_addr    (id_rs2_addr),
      .idex_rs1_addr  (idex_rs1_addr_q),
      .idex_rs2_addr  (idex_rs2_addr_q),
      .idex_rd_addr   (idex_rd_addr_q),
      .idex_mem_read  (idex_valid_q && idex_ctrl_q.mem_read),
      .exmem_rd_addr  (exmem_rd_addr_q),
      .exmem_reg_write(exmem_valid_q && exmem_ctrl_q.reg_write),
      .memwb_rd_addr  (memwb_rd_addr_q),
      .memwb_reg_write(memwb_valid_q && memwb_ctrl_q.reg_write),
      .fwd_a_sel      (fwd_a_sel),
      .fwd_b_sel      (fwd_b_sel),
      .stall_if       (stall_if),
      .stall_id       (stall_id),
      .bubble_ex      (bubble_ex)
  );

  // ============================================================
  // Phase 4 (bonus): simulation-only assertions + functional coverage.
  // The probes below read internal state of the predictor, cache and TLB
  // through hierarchical references; nothing here drives the core.
  // ============================================================
`ifndef SYNTHESIS
  // ---- branch predictor probes ----
  logic        ev_bp_fetch_hit, ev_bp_upd_hit;
  logic [1:0]  ev_bp_upd_cnt;
  assign ev_bp_fetch_hit = bp_inst.f_hit;
  assign ev_bp_upd_hit   = bp_inst.u_hit;
  assign ev_bp_upd_cnt   = bp_inst.cnt_q[bp_inst.u_idx];

  // ---- TLB probes ----
  logic        ev_tlb_hit, ev_tlb_walk, ev_tlb_refill, ev_tlb_full;
  logic [7:0]  ev_tlb_match;
  assign ev_tlb_hit    = mem_stage_inst.tlb_hit;
  assign ev_tlb_walk   = mem_stage_inst.walk_req;
  assign ev_tlb_refill = mem_stage_inst.refill_en;
  assign ev_tlb_full   = &mem_stage_inst.u_tlb.valid_q;
  assign ev_tlb_match  = mem_stage_inst.u_tlb.match;

  // ---- data-cache probes (S_REFILL == 1'b1) ----
  logic ev_c_refill, ev_c_req, ev_c_ld_hit, ev_c_ld_miss, ev_c_st_hit, ev_c_st_miss, ev_c_evict;
  assign ev_c_refill  = 1'(mem_stage_inst.u_cache.state_q);
  assign ev_c_req     = mem_stage_inst.c_req_valid && !ev_c_refill;
  assign ev_c_ld_hit  = ev_c_req && !exmem_ctrl_q.mem_write &&  mem_stage_inst.u_cache.hit;
  assign ev_c_ld_miss = ev_c_req && !exmem_ctrl_q.mem_write && !mem_stage_inst.u_cache.hit;
  assign ev_c_st_hit  = ev_c_req &&  exmem_ctrl_q.mem_write && mem_stage_inst.u_cache.mem_resp_ready &&
                        mem_stage_inst.u_cache.hit;
  assign ev_c_st_miss = ev_c_req &&  exmem_ctrl_q.mem_write && mem_stage_inst.u_cache.mem_resp_ready &&
                        !mem_stage_inst.u_cache.hit;
  assign ev_c_evict   = ev_c_ld_miss && mem_stage_inst.u_cache.valid_q[mem_stage_inst.u_cache.idx];

  core_checker #(.TRAP_VECTOR(TRAP_VECTOR)) u_checker (.*);
`endif

endmodule : core_top
