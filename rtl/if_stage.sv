// ============================================================
// if_stage.sv — Program counter + instruction fetch.
// Phase 2: next PC comes from the branch predictor unless EX
// redirects (mispredict / jump / trap), which has top priority.
// ============================================================
module if_stage (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        stall,          // Hold PC (from hazard_unit)
    input  logic        pc_sel_jump,    // 1 = redirect PC (from EX)
    input  logic [31:0] pc_jump_target,
    input  logic        pred_taken,     // Phase 2: predictor says taken
    input  logic [31:0] pred_target,    // Phase 2: predicted target
    output logic [31:0] pc_out,
    output logic [31:0] instr_out
);

  logic [31:0] pc_q, pc_d;
  logic [31:0] instr;

  imem #(.DEPTH(4096)) imem_inst (
      .addr (pc_q),
      .rdata(instr)
  );

  always_comb begin
    if (pc_sel_jump)     pc_d = pc_jump_target;   // EX correction wins
    else if (pred_taken) pc_d = pred_target;      // predicted taken
    else                 pc_d = pc_q + 32'd4;     // sequential
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)           pc_q <= 32'd0;
    else if (pc_sel_jump) pc_q <= pc_jump_target; // Redirect overrides stall
    else if (!stall)      pc_q <= pc_d;
  end

  assign pc_out    = pc_q;
  assign instr_out = instr;

endmodule : if_stage
