// ============================================================
// ptw.sv — Hardware single-level page-table walker (Phase 3).
//
// The page table is a PT_ENTRIES-entry array indexed by VPN, held
// in its own table memory and preloaded at time 0:
//   PT_MODE 0 : identity mapping
//   PT_MODE 1 : PPN = (5*VPN + 3) mod PT_ENTRIES  (a bijection)
// A walk takes LATENCY cycles after the miss is detected; the TLB
// miss penalty is therefore 1 + LATENCY cycles.
// Virtual pages beyond PT_ENTRIES alias (index = VPN[3:0]).
// ============================================================
module ptw #(
    parameter int LATENCY    = 4,
    parameter int PAGE_BITS  = 12,
    parameter int PT_ENTRIES = 16,
    parameter int PT_MODE    = 1
) (
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic                  walk_req,
    input  logic [31-PAGE_BITS:0] walk_vpn,
    output logic                  refill_en,
    output logic [31-PAGE_BITS:0] refill_vpn,
    output logic [31-PAGE_BITS:0] refill_ppn,
    output logic [31:0]           walk_count
);

  localparam int VPN_W    = 32 - PAGE_BITS;
  localparam int PT_IDX_W = $clog2(PT_ENTRIES);

  logic [VPN_W-1:0] pt [PT_ENTRIES];

  initial begin
    for (int i = 0; i < PT_ENTRIES; i++) begin
      if (PT_MODE == 0) pt[i] = VPN_W'(i);
      else              pt[i] = VPN_W'((5 * i + 3) % PT_ENTRIES);
    end
  end

  logic             busy_q;
  logic [7:0]       cnt_q;
  logic [VPN_W-1:0] vpn_q;

  assign refill_en  = busy_q && (cnt_q == 8'(LATENCY - 1));
  assign refill_vpn = vpn_q;
  assign refill_ppn = pt[vpn_q[PT_IDX_W-1:0]];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy_q     <= 1'b0;
      cnt_q      <= 8'd0;
      vpn_q      <= '0;
      walk_count <= 32'd0;
    end else if (!busy_q) begin
      if (walk_req) begin
        busy_q     <= 1'b1;
        cnt_q      <= 8'd0;
        vpn_q      <= walk_vpn;
        walk_count <= walk_count + 32'd1;
      end
    end else if (refill_en) begin
      busy_q <= 1'b0;
    end else begin
      cnt_q <= cnt_q + 8'd1;
    end
  end

endmodule : ptw
