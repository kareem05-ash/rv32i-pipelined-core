// ============================================================
// tb_core.sv — Verilator 5+ self-checking testbench harness.
//
// Loads a .hex program into instruction memory, dumps waveforms
// to dump.vcd, writes retirement traces to retire_log.txt, and
// halts cleanly when EBREAK retires (or after MAX_CYCLES).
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

  core_top dut (
      .clk        (clk),
      .rst_n      (rst_n),
      .static_pred(static_pred)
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

  // ---------------- Phase 2 performance counters ----------------
  //   instret     : every valid instruction reaching WB (incl. branches,
  //                 stores and the final EBREAK) -> denominator of CPI
  //   branches    : conditional branches resolved in EX
  //   mispredicts : branches whose predicted next PC was wrong
  int instret, branches, mispredicts;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      instret     <= 0;
      branches    <= 0;
      mispredicts <= 0;
    end else begin
      if (dut.memwb_valid_q) instret <= instret + 1;
      if (dut.branch_ex) begin
        branches <= branches + 1;
        if (dut.mispredict_ex) mispredicts <= mispredicts + 1;
      end
    end
  end

  logic [31:0] retire_pc;
  assign retire_pc = dut.memwb_pc4_q - 32'd4;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      // Held in reset: no trace logging
    end else if (dut.memwb_valid_q) begin
      if (dut.memwb_ctrl_q.is_ebreak) begin
        $fclose(trace_fd);
        $display("tb_core: EBREAK retired at PC=0x%08h after %0d cycles (%s)",
                 retire_pc, cycle_count, program_hex);
        $display("tb_core: STATS predictor=%0s cycles=%0d instret=%0d CPI=%0.3f branches=%0d mispredicts=%0d mispredict_rate=%0.1f%%",
                 static_pred ? "static" : "BHT+BTB", cycle_count, instret + 1,
                 real'(cycle_count) / real'(instret + 1), branches, mispredicts,
                 (branches == 0) ? 0.0 : 100.0 * real'(mispredicts) / real'(branches));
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

