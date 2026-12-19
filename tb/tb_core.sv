// ============================================================
// tb_core.sv — Verilator 5+ self-checking testbench harness.
//
// Loads a .hex program into instruction memory, dumps waveforms
// to dump.vcd, writes retirement traces to retire_log.txt, and
// halts cleanly when EBREAK retires (or after MAX_CYCLES).
//
// Plusargs: +PROGRAM=<hex> +MAX_CYCLES=<n> +STATIC_PRED +NO_CACHE
//
// Log format (matches sw/golden_model.py):
//   <pc_hex> R <rd_dec> <wdata_hex>          (reg writes, rd != 0)
//   <pc_hex> M <addr_hex> <data_hex> <size>  (stores)
// ============================================================
`timescale 1ns/1ps

module tb_core;

  logic clk   = 1'b0;
  logic rst_n = 1'b0;
  logic static_pred = 1'b0;   // Phase 2: +STATIC_PRED selects static not-taken
  logic hier_en     = 1'b1;   // Phase 3: +NO_CACHE bypasses TLB + cache

  core_top dut (
      .clk        (clk),
      .rst_n      (rst_n),
      .static_pred(static_pred),
      .hier_en    (hier_en)
  );

  always #5 clk <= ~clk;

  integer trace_fd;
  string  program_hex;
  int     max_cycles;
  int     cycle_count = 0;

  initial begin
    if (!$value$plusargs("PROGRAM=%s", program_hex))
      program_hex = "tb/programs/sample_hazards.hex";
    if (!$value$plusargs("MAX_CYCLES=%d", max_cycles))
      max_cycles = 1000;
    if ($test$plusargs("STATIC_PRED"))
      static_pred = 1'b1;
    if ($test$plusargs("NO_CACHE"))
      hier_en = 1'b0;

    $dumpfile("dump.vcd");
    $dumpvars(0, tb_core);

    $readmemh(program_hex, dut.if_stage_inst.imem_inst.mem);

    trace_fd = $fopen("retire_log.txt", "w");
    if (trace_fd == 0) begin
      $fatal(1, "ERROR: could not open retire_log.txt for writing");
    end

    rst_n = 1'b0;
    repeat (2) @(posedge clk);
    rst_n = 1'b1;

    while (cycle_count < max_cycles) begin
      @(posedge clk);
      cycle_count++;
    end

    $fclose(trace_fd);
    $display("tb_core: reached MAX_CYCLES (%0d) on %s", max_cycles, program_hex);
    $finish;
  end

  // ---------------- performance counters ----------------
  //   instret         : every instruction retiring once at WB
  //   branches        : conditional branches resolved in EX
  //   mispredicts     : branches whose predicted next PC was wrong
  //   mem_stall_cycles: cycles the pipeline was frozen by the memory system
  int instret, branches, mispredicts, mem_stall_cycles;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      instret          <= 0;
      branches         <= 0;
      mispredicts      <= 0;
      mem_stall_cycles <= 0;
    end else begin
      if (dut.memwb_retire) instret <= instret + 1;
      if (dut.mem_stall)    mem_stall_cycles <= mem_stall_cycles + 1;
      if (dut.branch_ex) begin
        branches <= branches + 1;
        if (dut.mispredict_ex) mispredicts <= mispredicts + 1;
      end
    end
  end

  function automatic real pct(input int unsigned a, input int unsigned b);
    return (a + b == 0) ? 0.0 : 100.0 * real'(a) / real'(a + b);
  endfunction

  logic [31:0] retire_pc;
  assign retire_pc = dut.memwb_pc4_q - 32'd4;

  // ---------------- Phase 4: testbench-level checks ----------------
  // (The per-cycle pipeline invariants live in rtl/core_checker.sv.)
  //
  // Liveness: with the slowest legal memory access (TLB walk + cache refill,
  // about 25 cycles) something must retire at least every PROGRESS_LIMIT
  // cycles, otherwise the pipeline is deadlocked or live-locked.
  localparam int PROGRESS_LIMIT = 200;
  int idle_cycles;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      idle_cycles <= 0;
    end else if (dut.memwb_retire) begin
      idle_cycles <= 0;
    end else begin
      idle_cycles <= idle_cycles + 1;
      assert (idle_cycles < PROGRESS_LIMIT)
        else $error("tb_core: no instruction retired for %0d cycles (deadlock / livelock)", PROGRESS_LIMIT);
    end
  end

  // Retirement sanity: retired PCs are word aligned and inside instruction memory;
  // at most one instruction retires per cycle, so cycles >= retired instructions.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      // in reset: nothing retires
    end else if (dut.memwb_retire) begin
      assert (retire_pc[1:0] == 2'b00)
        else $error("tb_core: retired a misaligned PC 0x%08h", retire_pc);
      assert (retire_pc < 32'd16384)
        else $error("tb_core: retired PC 0x%08h outside instruction memory", retire_pc);
      assert (cycle_count + 1 >= instret)
        else $error("tb_core: more retirements (%0d) than cycles (%0d)", instret, cycle_count);
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      // Held in reset: no trace logging
    end else if (dut.memwb_retire) begin
      if (dut.memwb_ctrl_q.is_ebreak) begin
        $fclose(trace_fd);
        $display("tb_core: EBREAK retired at PC=0x%08h after %0d cycles (%s)",
                 retire_pc, cycle_count, program_hex);
        $display("tb_core: STATS predictor=%0s cycles=%0d instret=%0d CPI=%0.3f branches=%0d mispredicts=%0d mispredict_rate=%0.1f%%",
                 static_pred ? "static" : "BHT+BTB", cycle_count, instret + 1,
                 real'(cycle_count) / real'(instret + 1), branches, mispredicts,
                 (branches == 0) ? 0.0 : 100.0 * real'(mispredicts) / real'(branches));
        $display("tb_core: MEMSTATS hier=%0d mem_stall_cycles=%0d cpi_no_mem_stall=%0.3f dcache_hits=%0d dcache_misses=%0d dcache_hit_rate=%0.1f%% tlb_hits=%0d tlb_misses=%0d tlb_hit_rate=%0.1f%%",
                 hier_en ? 1 : 0, mem_stall_cycles,
                 real'(cycle_count - mem_stall_cycles) / real'(instret + 1),
                 dut.mem_stage_inst.u_cache.hit_count, dut.mem_stage_inst.u_cache.miss_count,
                 pct(dut.mem_stage_inst.u_cache.hit_count, dut.mem_stage_inst.u_cache.miss_count),
                 dut.mem_stage_inst.u_tlb.hit_count, dut.mem_stage_inst.u_tlb.miss_count,
                 pct(dut.mem_stage_inst.u_tlb.hit_count, dut.mem_stage_inst.u_tlb.miss_count));
        $finish;
      end else if (dut.memwb_ctrl_q.reg_write && (dut.memwb_rd_addr_q != 5'd0)) begin
        $fdisplay(trace_fd, "%08h R %0d %08h",
                  retire_pc, dut.memwb_rd_addr_q, dut.memwb_wb_data_q);
      end else if (dut.memwb_ctrl_q.mem_write) begin
        $fdisplay(trace_fd, "%08h M %08h %08h %0d",
                  retire_pc, dut.memwb_store_addr_q, dut.memwb_store_data_q,
                  dut.memwb_ctrl_q.mem_size);
      end
    end
  end

endmodule : tb_core
