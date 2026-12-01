# ============================================================
# phase0_basic.s — PHASE 0: Baseline Hazard-Free Smoke Test
# ============================================================

    # 1. Immediate & Upper Immediate Setup
    addi x1, x0, 10        # x1 = 10
    addi x2, x0, 25        # x2 = 25
    lui  x3, 0x12345       # x3 = 0x12345000
    nop                    # 3-instruction gap after x1, x2

    # 2. R-Type & I-Type ALU Operations
    add  x4, x1, x2        # x4 = 10 + 25 = 35
    sub  x5, x2, x1        # x5 = 25 - 10 = 15
    and  x6, x1, x2        # x6 = 10 & 25 = 8
    or   x7, x1, x2        # x7 = 10 | 25 = 27
    xor  x8, x1, x2        # x8 = 10 ^ 25 = 19
    slli x9, x1, 2         # x9 = 10 << 2 = 40

    # 3. Data Memory Store (sw) — x4 and x3 are already in RegFile
    sw   x4, 0(x0)         # mem[0] = 35
    sw   x3, 4(x0)         # mem[4] = 0x12345000
    nop
    nop

    # 4. Data Memory Load (lw)
    lw   x10, 0(x0)        # x10 = 35
    lw   x11, 4(x0)        # x11 = 0x12345000
    nop
    nop
    nop                    # 3-instruction gap before reading x10

    # 5. Dependent ALU Op after Load
    add  x12, x10, x5      # x12 = 35 + 15 = 50
    nop
    nop
    nop

    # 6. Clean Halt
    ebreak
