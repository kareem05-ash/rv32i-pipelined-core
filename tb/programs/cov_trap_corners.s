# ============================================================
# cov_trap_corners.s — misaligned SW trapping right behind a load that is
# still in MEM (Phase 4 coverage: cv_exc_misaligned_store_word,
# cv_exc_older_load_in_mem). The trap is deferred while the load's cache
# miss freezes the pipeline, then fires exactly once.
# Run: python3 sw/run_test.py tb/programs/cov_trap_corners.s --trap-vector 0x100
# Expect: x1 = 5, x3 = 0, x31 = 1; the SW never writes memory
# ============================================================
    addi x1, x0, 5
    lw   x3, 0(x0)           # cache miss, long stall in MEM
    sw   x1, 2(x0)           # misaligned word store in EX behind it -> trap
    addi x7, x0, 55          # younger, must be flushed
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    addi x31, x31, 1         # handler at 0x100
    ebreak
