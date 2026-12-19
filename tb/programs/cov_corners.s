# ============================================================
# cov_corners.s — directed corner cases so that `make cov` reaches 100%
# without depending on random programs (Phase 4)
#   * BLTU taken, BGEU not taken
#   * a branch frozen in EX behind a load that misses the cache
#   * misaligned LH -> trap (handler at 0x100)
# Run: python3 sw/run_test.py tb/programs/cov_corners.s --trap-vector 0x100
# Expect: x4 = 1, x5 = 3, x31 = 1 (handler ran once), nothing after the LH retires
# ============================================================
    addi x1, x0, 1
    addi x2, x0, 2
    bltu x1, x2, L1          # 1 < 2 unsigned: taken
    addi x9, x0, 99          # skipped
L1:
    bgeu x1, x2, L2          # 1 >= 2 unsigned: not taken
    addi x4, x0, 1
L2:
    lw   x3, 0(x0)           # cache miss: stalls MEM for many cycles
    beq  x1, x1, L3          # in EX, frozen behind the stalled load
    addi x9, x0, 98          # skipped
L3:
    addi x5, x0, 3
    lh   x6, 0(x1)           # address 1: misaligned halfword -> trap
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
    addi x31, x31, 1         # handler at 0x100
    ebreak
