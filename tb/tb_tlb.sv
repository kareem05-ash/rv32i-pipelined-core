`timescale 1ns/1ps

module tb_tlb;

  localparam int LAT = 4;

  logic clk   = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk <= ~clk;

  logic        lookup_valid = 1'b0, access_done = 1'b0;
  logic [31:0] vaddr = 32'd0;
  logic        tlb_hit, walk_req, refill_en;
  logic [31:0] paddr, hit_count, miss_count, walk_count;
  logic [19:0] refill_vpn, refill_ppn;

  assign walk_req = lookup_valid && !tlb_hit;

  tlb #(.ENTRIES(8), .PAGE_BITS(12)) dut (
      .clk(clk), .rst_n(rst_n),
      .lookup_valid(lookup_valid), .vaddr(vaddr), .access_done(access_done),
      .tlb_hit(tlb_hit), .paddr(paddr),
      .refill_en(refill_en), .refill_vpn(refill_vpn), .refill_ppn(refill_ppn),
      .hit_count(hit_count), .miss_count(miss_count)
  );

  ptw #(.LATENCY(LAT), .PAGE_BITS(12)) u_ptw (
      .clk(clk), .rst_n(rst_n),
      .walk_req(walk_req), .walk_vpn(vaddr[31:12]),
      .refill_en(refill_en), .refill_vpn(refill_vpn), .refill_ppn(refill_ppn),
      .walk_count(walk_count)
  );

  int errors = 0;

  function automatic int ppn_of(input int vpn);
    return (5 * vpn + 3) % 16;
  endfunction

  // Drive on negedge, sample 1 ns later, complete at the next posedge.
  task automatic probe(input string name, input int vpn, input logic [11:0] off,
                       input int exp_stall);
    int stalls;
    logic [31:0] pa, exp_pa;
    @(negedge clk);
    lookup_valid = 1'b1;
    vaddr        = {20'(vpn), off};
    stalls       = 0;
    #1;
    while (!tlb_hit) begin
      stalls++;
      @(negedge clk);
      #1;
    end
    pa          = paddr;
    access_done = 1'b1;
    @(posedge clk);
    #1;
    lookup_valid = 1'b0;
    access_done  = 1'b0;
    exp_pa = {20'(ppn_of(vpn)), off};
    if (pa !== exp_pa) begin
      errors++;
      $display("FAIL [%s] vpn=%0d paddr=%08h expected %08h", name, vpn, pa, exp_pa);
    end
    if (stalls != exp_stall) begin
      errors++;
      $display("FAIL [%s] vpn=%0d stall cycles %0d expected %0d", name, vpn, stalls, exp_stall);
    end
  endtask

  int h_snap = 0, m_snap = 0;
  task automatic check_counts(input string name, input int dh, input int dm);
    int gh, gm;
    gh = int'(hit_count)  - h_snap;
    gm = int'(miss_count) - m_snap;
    if (gh != dh || gm != dm) begin
      errors++;
      $display("FAIL [%s] hits +%0d (exp %0d), misses +%0d (exp %0d)", name, gh, dh, gm, dm);
    end else begin
      $display("ok   [%s] hits +%0d, misses +%0d", name, gh, gm);
    end
    h_snap = int'(hit_count);
    m_snap = int'(miss_count);
  endtask

  initial begin
    $dumpfile("dump_tlb.vcd");
    $dumpvars(0, tb_tlb);

    repeat (2) @(posedge clk);
    #1 rst_n = 1'b1;

    // T1: cold miss, walk + refill, non-identity translation
    probe("T1 cold miss", 0, 12'h123, 1 + LAT);
    check_counts("T1 cold miss", 0, 1);

    // T2: same page again (spatial locality inside the page)
    probe("T2 same page", 0, 12'hFFC, 0);
    check_counts("T2 same page", 1, 0);

    // T3: fill the remaining 7 entries, then everything hits
    for (int v = 1; v < 8; v++) probe("T3a fill", v, 12'h010, 1 + LAT);
    check_counts("T3a fill 7 pages", 0, 7);
    for (int v = 0; v < 8; v++) probe("T3b reuse", v, 12'h020, 0);
    check_counts("T3b reuse 8 pages", 8, 0);

    // T4: FIFO eviction order: VPN8 evicts VPN0, VPN0 evicts VPN1, VPN1 evicts VPN2
    probe("T4 vpn8", 8, 12'h000, 1 + LAT);
    probe("T4 vpn0 (evicted)", 0, 12'h000, 1 + LAT);
    probe("T4 vpn1 (evicted)", 1, 12'h000, 1 + LAT);
    probe("T4 vpn3 (resident)", 3, 12'h000, 0);
    check_counts("T4 FIFO eviction", 1, 3);

    $display("tb_tlb: total hits=%0d misses=%0d walks=%0d", hit_count, miss_count, walk_count);
    if (errors == 0) begin
      $display("tb_tlb: PASS");
      $finish;
    end else begin
      $fatal(1, "tb_tlb: FAIL (%0d errors)", errors);
    end
  end

  initial begin
    #100000;
    $fatal(1, "tb_tlb: TIMEOUT");
  end

endmodule : tb_tlb
