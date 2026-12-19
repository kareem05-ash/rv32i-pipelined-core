`timescale 1ns/1ps

module tb_cache;

  localparam int LATENCY = 3;
  localparam int WORDS   = 4;   // BLOCK_SIZE / 4

  logic clk   = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk <= ~clk;

  // CPU side
  logic        req_valid = 1'b0, req_we = 1'b0, req_unsigned = 1'b0;
  logic [31:0] req_addr = 32'd0, req_wdata = 32'd0;
  logic [1:0]  req_size = 2'b10;
  logic [31:0] resp_rdata;
  logic        resp_ready;

  // Backing side
  logic        m_valid, m_we, m_ready;
  logic [31:0] m_addr, m_wdata, m_rdata;
  logic [1:0]  m_size;

  logic [31:0] hit_count, miss_count;

  cache #(.NUM_SETS(16), .BLOCK_SIZE(16), .ASSOC(1)) dut (
      .clk(clk), .rst_n(rst_n),
      .req_valid(req_valid), .req_we(req_we), .req_addr(req_addr),
      .req_wdata(req_wdata), .req_size(req_size), .req_unsigned(req_unsigned),
      .resp_rdata(resp_rdata), .resp_ready(resp_ready),
      .mem_req_valid(m_valid), .mem_req_we(m_we), .mem_req_addr(m_addr),
      .mem_req_wdata(m_wdata), .mem_req_size(m_size),
      .mem_resp_rdata(m_rdata), .mem_resp_ready(m_ready),
      .hit_count(hit_count), .miss_count(miss_count)
  );

  mem_backend #(.LATENCY(LATENCY)) u_mem (
      .clk(clk), .rst_n(rst_n),
      .req_valid(m_valid), .req_we(m_we), .req_addr(m_addr),
      .req_wdata(m_wdata), .req_size(m_size), .req_unsigned(1'b0),
      .resp_rdata(m_rdata), .resp_ready(m_ready)
  );

  // ---------------- reference model ----------------
  logic [31:0] shadow [0:4095];
  int errors = 0;

  function automatic logic [31:0] pat(input logic [31:0] a);
    return 32'h80F0_0000 | {16'd0, a[15:0]};
  endfunction

  function automatic logic [31:0] exp_load(input logic [31:0] word, input logic [31:0] a,
                                           input logic [1:0] size, input logic uns);
    logic [31:0] sh;
    sh = word >> (8 * a[1:0]);
    case (size)
      2'b00:   return uns ? {24'd0, sh[7:0]}  : {{24{sh[7]}},  sh[7:0]};
      2'b01:   return uns ? {16'd0, sh[15:0]} : {{16{sh[15]}}, sh[15:0]};
      default: return word;
    endcase
  endfunction

  // ---------------- bus tasks ----------------
  // Drive on negedge, sample 1 ns later, complete at the next posedge.
  task automatic access(input logic we, input logic [31:0] a, input logic [31:0] d,
                        input logic [1:0] size, input logic uns,
                        output logic [31:0] rdata, output int stall_cycles);
    @(negedge clk);
    req_valid = 1'b1; req_we = we; req_addr = a; req_wdata = d;
    req_size = size;  req_unsigned = uns;
    stall_cycles = 0;
    #1;
    while (!resp_ready) begin
      stall_cycles++;
      @(negedge clk);
      #1;
    end
    rdata = resp_rdata;
    @(posedge clk);
    #1;
    req_valid = 1'b0; req_we = 1'b0;
  endtask

  task automatic do_load(input logic [31:0] a, input logic [1:0] size,
                         input logic uns, output int st);
    logic [31:0] got, exp;
    access(1'b0, a, 32'd0, size, uns, got, st);
    exp = exp_load(shadow[a[13:2]], a, size, uns);
    if (got !== exp) begin
      errors++;
      $display("FAIL load  addr=%08h size=%0d uns=%0d got=%08h exp=%08h", a, size, uns, got, exp);
    end
  endtask

  task automatic do_store(input logic [31:0] a, input logic [31:0] d,
                          input logic [1:0] size, output int st);
    logic [31:0] dummy, base, m;
    int sh;
    access(1'b1, a, d, size, 1'b0, dummy, st);
    sh = 8 * int'(a[1:0]);
    case (size)
      2'b00:   base = 32'h0000_00FF;
      2'b01:   base = 32'h0000_FFFF;
      default: base = 32'hFFFF_FFFF;
    endcase
    m = base << sh;
    shadow[a[13:2]] = (shadow[a[13:2]] & ~m) | ((d << sh) & m);
  endtask

  task automatic expect_int(input string name, input int got, input int exp);
    if (got !== exp) begin
      errors++;
      $display("FAIL [%s] got %0d, expected %0d", name, got, exp);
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

  // ---------------- test sequence ----------------
  int st;

  initial begin
    $dumpfile("dump_cache.vcd");
    $dumpvars(0, tb_cache);

    #1;
    for (int i = 0; i < 4096; i++) begin
      shadow[i] = pat(32'(i * 4));
      u_mem.u_dmem.mem[4*i + 0] = shadow[i][7:0];
      u_mem.u_dmem.mem[4*i + 1] = shadow[i][15:8];
      u_mem.u_dmem.mem[4*i + 2] = shadow[i][23:16];
      u_mem.u_dmem.mem[4*i + 3] = shadow[i][31:24];
    end

    repeat (2) @(posedge clk);
    #1 rst_n = 1'b1;

    // T1: spatial locality inside one line
    do_load(32'h00, 2'b10, 1'b0, st);
    expect_int("T1 first-miss stall cycles", st, 1 + WORDS * LATENCY);
    for (int a = 4; a < 16; a += 4) begin
      do_load(32'(a), 2'b10, 1'b0, st);
      expect_int("T1 hit stall cycles", st, 0);
    end
    check_counts("T1 one line", 3, 1);

    // T2: sequential walk over three more lines
    for (int a = 16; a < 64; a += 4) do_load(32'(a), 2'b10, 1'b0, st);
    check_counts("T2 sequential", 9, 3);

    // T3: temporal locality, everything is resident
    for (int a = 0; a < 64; a += 4) do_load(32'(a), 2'b10, 1'b0, st);
    check_counts("T3 temporal", 16, 0);

    // T4: conflict, 0x100 maps to the same set as 0x00
    do_load(32'h100, 2'b10, 1'b0, st);
    do_load(32'h000, 2'b10, 1'b0, st);
    check_counts("T4 conflict", 0, 2);

    // T5: sub-word loads with sign / zero extension
    do_load(32'h03, 2'b00, 1'b0, st);  // lb
    do_load(32'h03, 2'b00, 1'b1, st);  // lbu
    do_load(32'h02, 2'b01, 1'b0, st);  // lh
    do_load(32'h02, 2'b01, 1'b1, st);  // lhu
    do_load(32'h00, 2'b00, 1'b0, st);  // lb
    do_load(32'h08, 2'b10, 1'b0, st);  // lw
    check_counts("T5 sub-word", 6, 0);

    // T6: store hits (write-through + cache update)
    do_store(32'h04, 32'hDEADBEEF, 2'b10, st);
    expect_int("T6 store stall cycles", st, LATENCY - 1);
    do_load (32'h04, 2'b10, 1'b0, st);
    do_store(32'h05, 32'h0000_0011, 2'b00, st);
    do_load (32'h04, 2'b10, 1'b0, st);
    check_counts("T6 store hits", 4, 0);

    // T7: store miss does not allocate (0x340 -> set 4, tag 3)
    do_load(32'h040, 2'b10, 1'b0, st);    // bring line 0x40 into set 4
    check_counts("T7 setup", 0, 1);
    do_store(32'h340, 32'h7777_7777, 2'b10, st);  // store miss, must NOT evict 0x40
    do_load (32'h040, 2'b10, 1'b0, st);   // must still hit
    do_load (32'h340, 2'b10, 1'b0, st);   // miss, refilled from backing memory
    check_counts("T7 no-write-allocate", 1, 2);

    // Final: backing memory must equal the shadow model (write-through)
    for (int i = 0; i < 4096; i++) begin
      logic [31:0] w;
      w = {u_mem.u_dmem.mem[4*i+3], u_mem.u_dmem.mem[4*i+2],
           u_mem.u_dmem.mem[4*i+1], u_mem.u_dmem.mem[4*i+0]};
      if (w !== shadow[i]) begin
        errors++;
        $display("FAIL backing mem word %0d: %08h vs shadow %08h", i, w, shadow[i]);
      end
    end

    $display("tb_cache: total hits=%0d misses=%0d", hit_count, miss_count);
    if (errors == 0) begin
      $display("tb_cache: PASS");
      $finish;
    end else begin
      $fatal(1, "tb_cache: FAIL (%0d errors)", errors);
    end
  end

  initial begin
    #200000;
    $fatal(1, "tb_cache: TIMEOUT");
  end

endmodule : tb_cache
