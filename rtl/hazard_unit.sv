// ============================================================
// hazard_unit.sv — PHASE 1 STUB
// ------------------------------------------------------------
// As shipped, this module outputs no forwarding and no stalls,
// so back-to-back RAW hazards and load-use hazards compute
// wrong results.
//
// Phase 1 TODO:
//   1. FORWARDING (fwd_a_sel, fwd_b_sel):
//      Compare idex_rs1_addr / idex_rs2_addr against:
//        - exmem_rd_addr (when exmem_reg_write && exmem_rd_addr != 0) -> 2'b01
//        - memwb_rd_addr (when memwb_reg_write && memwb_rd_addr != 0) -> 2'b10
//      EX/MEM (2'b01) MUST take priority over MEM/WB (2'b10).
//
//   2. LOAD-USE STALL (stall_if, stall_id, bubble_ex):
//      When idex_mem_read && (idex_rd_addr != 0) &&
//           (idex_rd_addr == id_rs1_addr || idex_rd_addr == id_rs2_addr):
//      Assert stall_if = 1, stall_id = 1, bubble_ex = 1 for 1 cycle.
// ============================================================
module hazard_unit import rv32i_pkg::*; (
    input  logic [4:0] id_rs1_addr,
    input  logic [4:0] id_rs2_addr,

    input  logic [4:0] idex_rs1_addr,
    input  logic [4:0] idex_rs2_addr,
    input  logic [4:0] idex_rd_addr,
    input  logic       idex_mem_read,

    input  logic [4:0] exmem_rd_addr,
    input  logic       exmem_reg_write,

    input  logic [4:0] memwb_rd_addr,
    input  logic       memwb_reg_write,

    output logic [1:0] fwd_a_sel,
    output logic [1:0] fwd_b_sel,
    output logic       stall_if,
    output logic       stall_id,
    output logic       bubble_ex
);

  logic exmem_rd_addr_valid, memwb_rd_addr_valid, stall_needed;

  // Flags to Protect Address x0
  assign exmem_rd_addr_valid = exmem_reg_write && (exmem_rd_addr != 'b0);
  assign memwb_rd_addr_valid = memwb_reg_write && (memwb_rd_addr != 'b0);

  // Flag For Stalls
  assign stall_needed = idex_mem_read && (idex_rd_addr != 0) &&
                        (idex_rd_addr == id_rs1_addr || idex_rd_addr == id_rs2_addr);


  /* verilator lint_off UNUSEDSIGNAL */
  // ---------------- STUB: replace below in Phase 1 ----------------
  
  // === Forwarding Logic === 
  always_comb begin
    fwd_a_sel = 2'b00;
    fwd_b_sel = 2'b00;

    // MUX A selection
    if (exmem_rd_addr_valid && (idex_rs1_addr == exmem_rd_addr)) begin
      fwd_a_sel = 2'b01;  
    end 
    else if (memwb_rd_addr_valid && (idex_rs1_addr == memwb_rd_addr)) begin
      fwd_a_sel = 2'b10;
    end

    // MUX B selection
    if (exmem_rd_addr_valid && (idex_rs2_addr == exmem_rd_addr)) begin
      fwd_b_sel = 2'b01;  
    end 
    else if (memwb_rd_addr_valid && (idex_rs2_addr == memwb_rd_addr)) begin
      fwd_b_sel = 2'b10;
    end

  end


  // === Stalling Logic ===
  always_comb begin  
    stall_if  = 1'b0;
    stall_id  = 1'b0;
    bubble_ex = 1'b0;

    if (stall_needed) begin
      stall_if  = 1'b1;
      stall_id  = 1'b1;
      bubble_ex = 1'b1;      
    end

  end

  // ---------------- end stub ----------------
  /* verilator lint_on UNUSEDSIGNAL */

endmodule : hazard_unit
