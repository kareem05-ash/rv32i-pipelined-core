# ============================================================
# bp_counter_fsm.s — walks one branch through every transition of the
# 2-bit saturating counter (Phase 4: closes the cv_br_cnt_* coverage bins)
#
# The branch under test ("bne x7, x0, join", PC 0x10) runs 9 times; its
# outcome on iteration i is bit i of x5 = 0b1_1000_0111 = 391, i.e.
#     i : 0  1  2  3  4  5  6  7  8
#     T/NT: T  T  T  NT NT NT NT T  T
# Counter before each resolve (BTB entry is allocated by iteration 0):
#     i1: 10 -T-> 11   i2: 11 -T-> 11   i3: 11 -NT-> 10   i4: 10 -NT-> 01
#     i5: 01 -NT-> 00  i6: 00 -NT-> 00  i7: 00 -T-> 01    i8: 01 -T-> 10
# = all 8 transitions. Hand-derived expectation (BHT+BTB):
#   branch under test : mispredicts at i0 (cold), i3, i4, i7, i8 = 5
#   loop branch       : mispredicts at i0 (cold) and at the exit  = 2
#   => branches = 18, mispredicts = 7
# ============================================================
    addi x5, x0, 391        # 0x00  outcome pattern
    addi x6, x0, 9          # 0x04  iteration count
loop:
    andi x7, x5, 1          # 0x08  this iteration's outcome bit
    srli x5, x5, 1          # 0x0C
    bne  x7, x0, join       # 0x10  <-- branch under test
    nop                     # 0x14  (only executed when not taken)
join:
    addi x6, x6, -1         # 0x18
    bne  x6, x0, loop       # 0x1C  loop branch (taken 8x, then exits)
    ebreak                  # 0x20
