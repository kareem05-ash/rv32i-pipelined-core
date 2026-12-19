// ============================================================
// mem_stage.sv — Data memory stage with TLB + cache (Phase 3).
//
//   hier_en = 1 : VA -> TLB (miss -> ptw) -> cache -> mem_backend
//   hier_en = 0 : direct to mem_backend (no translation, no cache);
//                 used as the "no memory hierarchy" CPI baseline.
//
// mem_stall = 1 while a load/store in this stage has not completed.
// core_top freezes the pipeline during that time.
// ============================================================
module mem_stage import rv32i_pkg::*; #(
    parameter int MEM_LATENCY = 4,   // backing memory, cycles per word
    parameter int PTW_LATENCY = 4    // page-table walk
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        hier_en,
    input  logic        valid,
    input  ctrl_t       ctrl,
    input  logic [31:0] alu_result,   // Virtual byte address
    input  logic [31:0] store_data,
    output logic [31:0] mem_rdata,
    output logic        mem_stall
);

  logic mem_access;
  assign mem_access = valid && (ctrl.mem_read || ctrl.mem_write);

  // ---------------- TLB + page walker ----------------
  logic        tlb_lookup, tlb_hit, walk_req, access_done, refill_en;
  logic [31:0] paddr;
  logic [19:0] refill_vpn, refill_ppn;
  logic [31:0] tlb_hits, tlb_misses, ptw_walks;

  assign tlb_lookup = mem_access && hier_en;
  assign walk_req   = tlb_lookup && !tlb_hit;

  tlb #(.ENTRIES(8), .PAGE_BITS(12)) u_tlb (
      .clk         (clk),
      .rst_n       (rst_n),
      .lookup_valid(tlb_lookup),
      .vaddr       (alu_result),
      .access_done (access_done),
      .tlb_hit     (tlb_hit),
      .paddr       (paddr),
      .refill_en   (refill_en),
      .refill_vpn  (refill_vpn),
      .refill_ppn  (refill_ppn),
      .hit_count   (tlb_hits),
      .miss_count  (tlb_misses)
  );

  ptw #(.LATENCY(PTW_LATENCY), .PAGE_BITS(12)) u_ptw (
      .clk       (clk),
      .rst_n     (rst_n),
      .walk_req  (walk_req),
      .walk_vpn  (alu_result[31:12]),
      .refill_en (refill_en),
      .refill_vpn(refill_vpn),
      .refill_ppn(refill_ppn),
      .walk_count(ptw_walks)
  );

  // ---------------- data cache (physically indexed) ----------------
  logic        c_req_valid, c_ready;
  logic [31:0] c_rdata;
  logic        c_m_valid, c_m_we;
  logic [31:0] c_m_addr, c_m_wdata;
  logic [1:0]  c_m_size;
  logic [31:0] dc_hits, dc_misses;

  logic        b_valid, b_we, b_uns, b_ready;
  logic [31:0] b_addr, b_wdata, b_rdata;
  logic [1:0]  b_size;

  // The cache only sees a request once the translation is available.
  assign c_req_valid = tlb_lookup && tlb_hit;

  cache #(.NUM_SETS(16), .BLOCK_SIZE(16), .ASSOC(1)) u_cache (
      .clk           (clk),
      .rst_n         (rst_n),
      .req_valid     (c_req_valid),
      .req_we        (ctrl.mem_write),
      .req_addr      (paddr),
      .req_wdata     (store_data),
      .req_size      (ctrl.mem_size),
      .req_unsigned  (ctrl.mem_unsigned),
      .resp_rdata    (c_rdata),
      .resp_ready    (c_ready),
      .mem_req_valid (c_m_valid),
      .mem_req_we    (c_m_we),
      .mem_req_addr  (c_m_addr),
      .mem_req_wdata (c_m_wdata),
      .mem_req_size  (c_m_size),
      .mem_resp_rdata(b_rdata),
      .mem_resp_ready(b_ready),
      .hit_count     (dc_hits),
      .miss_count    (dc_misses)
  );

  // ---------------- backing memory (shared by both modes) ----------------
  always_comb begin
    if (hier_en) begin
      b_valid = c_m_valid;
      b_we    = c_m_we;
      b_addr  = c_m_addr;
      b_wdata = c_m_wdata;
      b_size  = c_m_size;
      b_uns   = 1'b0;
    end else begin
      b_valid = mem_access;
      b_we    = ctrl.mem_write;
      b_addr  = alu_result;
      b_wdata = store_data;
      b_size  = ctrl.mem_size;
      b_uns   = ctrl.mem_unsigned;
    end
  end

  mem_backend #(.LATENCY(MEM_LATENCY), .BYTES(65536)) u_backend (
      .clk         (clk),
      .rst_n       (rst_n),
      .req_valid   (b_valid),
      .req_we      (b_we),
      .req_addr    (b_addr),
      .req_wdata   (b_wdata),
      .req_size    (b_size),
      .req_unsigned(b_uns),
      .resp_rdata  (b_rdata),
      .resp_ready  (b_ready)
  );

  // ---------------- outputs ----------------
  assign mem_rdata   = hier_en ? c_rdata : b_rdata;
  assign mem_stall   = hier_en ? (mem_access && !(tlb_hit && c_ready))
                               : (mem_access && !b_ready);
  assign access_done = tlb_lookup && !mem_stall;

endmodule : mem_stage
