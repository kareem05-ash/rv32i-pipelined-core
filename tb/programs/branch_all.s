# ============================================================
# branch_all.s — Phase 2: all 6 RV32I branch types + loops
#
# Part 1 checks every condition, incl. signed vs unsigned:
#   x1 = -1 (0xFFFFFFFF), x2 = 1
#   Each "addi x20" runs ONLY if its branch is NOT taken.
#   Expected x20 = 2 + 4 + 32 = 38 (0x26)
# Part 2 is a nested loop (4 x 8) used to compare static vs
#   BHT+BTB CPI and misprediction rate. Expected x9 = 4*36 = 144.
# Run: make test PROGRAM=tb/programs/branch_all.s
# ============================================================
    addi x1, x0, -1        # x1 = 0xFFFFFFFF (-1 signed, max unsigned)
    addi x2, x0, 1         # x2 = 1
    addi x20, x0, 0        # bitmask of NOT-taken branches
    addi x9, x0, 0         # loop accumulator

    blt  x1, x2, t1        # signed  -1 < 1          -> TAKEN
    addi x20, x20, 1       #   (skipped)
t1: bltu x1, x2, t2        # unsigned 0xFFFFFFFF < 1 -> NOT taken
    addi x20, x20, 2       #   (runs)
t2: bge  x1, x2, t3        # signed  -1 >= 1         -> NOT taken
    addi x20, x20, 4       #   (runs)
t3: bgeu x1, x2, t4        # unsigned 0xFFFFFFFF >= 1 -> TAKEN
    addi x20, x20, 8       #   (skipped)
t4: beq  x2, x2, t5        # 1 == 1                  -> TAKEN
    addi x20, x20, 16      #   (skipped)
t5: bne  x2, x2, t6        # 1 != 1                  -> NOT taken
    addi x20, x20, 32      #   (runs)
t6: bge  x2, x2, t7        # 1 >= 1 (equal boundary) -> TAKEN
    addi x20, x20, 64      #   (skipped)
t7:
    # ---------------- Part 2: nested loop ----------------
    addi x5, x0, 0         # i = 0
    addi x6, x0, 4         # outer limit
outer:
    addi x7, x0, 0         # j = 0
    addi x8, x0, 8         # inner limit
inner:
    addi x7, x7, 1         # j++
    add  x9, x9, x7        # sum += j
    blt  x7, x8, inner     # backward branch: taken 7 of 8 times
    addi x5, x5, 1         # i++
    bne  x5, x6, outer     # backward branch: taken 3 of 4 times
    sw   x20, 0(x0)        # mem[0] = 38
    sw   x9, 4(x0)         # mem[4] = 144
    ebreak
