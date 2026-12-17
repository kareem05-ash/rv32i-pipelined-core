# ============================================================
# phase1_hazards.s - Phase 1 directed hazard tests
# No branches, no lui. Expected values are in the comments.
# Expected load-use stalls in the whole program: 6
# ============================================================

# ---------- Test 1: EX/MEM forwarding ----------
    addi x1, x0, 5          # x1 = 5
    add  x2, x1, x1         # x2 = 10   rs1 and rs2 from EX/MEM
    add  x3, x2, x1         # x3 = 15   rs1 from EX/MEM, rs2 from MEM/WB
    sub  x4, x3, x1         # x4 = 10   rs1 from EX/MEM
    add  x5, x1, x4         # x5 = 15   rs2 from EX/MEM

# ---------- Test 2: MEM/WB forwarding and regfile bypass ----------
    addi x6, x0, 7          # x6 = 7
    nop
    add  x7, x6, x6         # x7 = 14   rs1 and rs2 from MEM/WB
    addi x8, x0, 1          # x8 = 1
    nop
    sub  x9, x7, x8         # x9 = 13   x8 from MEM/WB, x7 from regfile bypass

# ---------- Test 3: EX/MEM has priority over MEM/WB ----------
    addi x10, x0, 1         # x10 = 1
    addi x10, x10, 1        # x10 = 2
    addi x10, x10, 1        # x10 = 3
    add  x11, x10, x10      # x11 = 6

# ---------- Test 4: x0 is never forwarded and never stalls ----------
    sw   x1, 0(x0)          # mem[0] = 5
    addi x0, x0, 5          # write to x0 is ignored
    add  x12, x0, x0        # x12 = 0
    lw   x0, 0(x0)          # load into x0 is ignored
    add  x13, x0, x0        # x13 = 0   no stall

# ---------- Test 5: load-use hazards ----------
    addi x14, x0, 40        # x14 = 40
    sw   x14, 16(x0)        # mem[16] = 40

    lw   x15, 16(x0)        # x15 = 40
    addi x16, x15, 1        # x16 = 41  stall 1: rs1

    lw   x15, 16(x0)        # x15 = 40
    add  x17, x0, x15       # x17 = 40  stall 2: rs2

    lw   x18, 16(x0)        # x18 = 40
    sw   x18, 20(x0)        # mem[20] = 40  stall 3: store data
    lw   x19, 20(x0)        # x19 = 40

    addi x27, x0, 16        # x27 = 16
    sw   x27, 28(x0)        # mem[28] = 16
    lw   x28, 28(x0)        # x28 = 16
    lw   x29, 0(x28)        # x29 = 40  stall 4: load address
    addi x30, x29, 2        # x30 = 42  stall 5: back-to-back stalls

# ---------- Test 6: JALR with a forwarded base register ----------
    # 6a: base comes from forwarding
    auipc x20, 0            # x20 = address of this instruction
    addi  x20, x20, 16      # x20 = address of target_a
    jalr  x21, 0(x20)       # x21 = return address
    addi  x22, x0, 99       # must be flushed
target_a:
    add   x22, x21, x0      # x22 = x21

    # 6b: base comes from a load
    auipc x23, 0            # x23 = address of this instruction
    addi  x23, x23, 24      # x23 = address of target_b
    sw    x23, 32(x0)       # mem[32] = target_b
    lw    x24, 32(x0)       # x24 = target_b
    jalr  x25, 0(x24)       # stall 6, then jump
    addi  x26, x0, 99       # must be flushed
target_b:
    addi  x31, x0, 1        # x31 = 1   reached the end

    ebreak