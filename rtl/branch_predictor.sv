// ============================================================
// branch_predictor.sv — Phase 2: 2-bit saturating BHT + BTB
// ------------------------------------------------------------
// ENTRIES entries, direct-mapped, indexed by PC[7:2] (64 entries).
// Each entry: valid, tag (PC[31:8]), target, 2-bit counter.
//
// Counter: 00 strong NT, 01 weak NT, 10 weak T, 11 strong T.
// Predict TAKEN  <=> BTB hit (valid && tag match) && counter[1].
//
// Update (from EX, conditional branches only):
//   hit : counter saturates up/down; target refreshed when taken.
//   miss: allocate ONLY if taken (valid, tag, target, counter=10).
// ============================================================
module branch_predictor #(
    parameter int ENTRIES = 64
) (
    input  logic        clk,
    input  logic        rst_n,

    // Fetch-stage prediction query
    input  logic [31:0] fetch_pc,
    output logic        pred_taken,
    output logic [31:0] pred_target,

    // Execute-stage resolution update
    input  logic        update_en,
    input  logic [31:0] update_pc,
    input  logic        update_taken,
    input  logic [31:0] update_target
);

  localparam int IDX_W = $clog2(ENTRIES);   // 6 bits for 64 entries
  localparam int TAG_W = 32 - IDX_W - 2;    // PC[31:8]

  logic              valid_q  [ENTRIES];
  logic [TAG_W-1:0]  tag_q    [ENTRIES];
  logic [31:0]       target_q [ENTRIES];
  logic [1:0]        cnt_q    [ENTRIES];

  // ---------------- Prediction (combinational, IF stage) ----------------
  logic [IDX_W-1:0] f_idx;
  logic [TAG_W-1:0] f_tag;
  logic             f_hit;

  assign f_idx = fetch_pc[IDX_W+1:2];
  assign f_tag = fetch_pc[31:IDX_W+2];
  assign f_hit = valid_q[f_idx] && (tag_q[f_idx] == f_tag);

  assign pred_taken  = f_hit && cnt_q[f_idx][1];
  assign pred_target = pred_taken ? target_q[f_idx] : fetch_pc + 32'd4;

  // ---------------- Update (sequential, from EX) ----------------
  logic [IDX_W-1:0] u_idx;
  logic [TAG_W-1:0] u_tag;
  logic             u_hit;

  assign u_idx = update_pc[IDX_W+1:2];
  assign u_tag = update_pc[31:IDX_W+2];
  assign u_hit = valid_q[u_idx] && (tag_q[u_idx] == u_tag);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 0; i < ENTRIES; i++) begin
        valid_q[i]  <= 1'b0;
        tag_q[i]    <= '0;
        target_q[i] <= 32'd0;
        cnt_q[i]    <= 2'b01;          // weakly not-taken
      end
    end else if (update_en) begin
      if (u_hit) begin
        if (update_taken) begin
          if (cnt_q[u_idx] != 2'b11) cnt_q[u_idx] <= cnt_q[u_idx] + 2'b01;
          target_q[u_idx] <= update_target;
        end else begin
          if (cnt_q[u_idx] != 2'b00) cnt_q[u_idx] <= cnt_q[u_idx] - 2'b01;
        end
      end else if (update_taken) begin  // allocate on first taken
        valid_q[u_idx]  <= 1'b1;
        tag_q[u_idx]    <= u_tag;
        target_q[u_idx] <= update_target;
        cnt_q[u_idx]    <= 2'b10;       // weakly taken
      end
    end
  end

endmodule : branch_predictor
