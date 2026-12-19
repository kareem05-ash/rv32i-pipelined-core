// ============================================================
// tlb.sv — Fully-associative TLB, FIFO replacement (Phase 3).
//
// Lookup is combinational. A miss is filled through refill_*
// (driven by ptw.sv). Counters: a hit is counted once, when the
// access completes (access_done). A miss is counted once, in the
// first cycle it is detected; the retry after the refill is not
// counted again.
// ENTRIES must be a power of two.
// ============================================================
module tlb #(
    parameter int ENTRIES   = 8,
    parameter int PAGE_BITS = 12  // 4 KB pages
) (
    input  logic                  clk,
    input  logic                  rst_n,

    // Translation lookup
    input  logic                  lookup_valid,
    input  logic [31:0]           vaddr,
    input  logic                  access_done,   // the access completes this cycle
    output logic                  tlb_hit,
    output logic [31:0]           paddr,

    // Refill interface (from the hardware page walker)
    input  logic                  refill_en,
    input  logic [31-PAGE_BITS:0] refill_vpn,
    input  logic [31-PAGE_BITS:0] refill_ppn,

    // Statistics
    output logic [31:0]           hit_count,
    output logic [31:0]           miss_count
);

  localparam int VPN_W = 32 - PAGE_BITS;
  localparam int PTR_W = $clog2(ENTRIES);

  logic [ENTRIES-1:0] valid_q;
  logic [VPN_W-1:0]   vpn_q [ENTRIES];
  logic [VPN_W-1:0]   ppn_q [ENTRIES];
  logic [PTR_W-1:0]   fifo_q;
  logic               refilled_q;      // next completing access is the retry of a miss
  logic               miss_pending_q;  // miss already counted, walk in progress

  logic [VPN_W-1:0] vpn;
  assign vpn = vaddr[31:PAGE_BITS];

  logic [ENTRIES-1:0] match;
  always_comb begin
    for (int i = 0; i < ENTRIES; i++) begin
      match[i] = valid_q[i] && (vpn_q[i] == vpn);
    end
  end

  logic [VPN_W-1:0] ppn_sel;
  always_comb begin
    ppn_sel = '0;
    for (int i = 0; i < ENTRIES; i++) begin
      if (match[i]) ppn_sel = ppn_sel | ppn_q[i];
    end
  end

  assign tlb_hit = lookup_valid && (|match);
  assign paddr   = {ppn_sel, vaddr[PAGE_BITS-1:0]};

  always_ff @(posedge clk) begin
    if (refill_en) begin
      vpn_q[fifo_q] <= refill_vpn;
      ppn_q[fifo_q] <= refill_ppn;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_q        <= '0;
      fifo_q         <= '0;
      refilled_q     <= 1'b0;
      miss_pending_q <= 1'b0;
      hit_count      <= 32'd0;
      miss_count     <= 32'd0;
    end else begin
      if (refill_en) begin
        valid_q[fifo_q] <= 1'b1;
        fifo_q          <= fifo_q + PTR_W'(1);
        refilled_q      <= 1'b1;
        miss_pending_q  <= 1'b0;
      end
      if (lookup_valid && !tlb_hit && !miss_pending_q) begin
        miss_count     <= miss_count + 32'd1;
        miss_pending_q <= 1'b1;
      end
      if (access_done) begin
        if (refilled_q) refilled_q <= 1'b0;
        else            hit_count  <= hit_count + 32'd1;
      end
    end
  end

endmodule : tlb
