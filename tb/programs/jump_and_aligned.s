# ============================================================
# jump_and_aligned.s — Phase 2 regression for paths the other
# tests do not touch:
#  (a) JAL / JALR still redirect correctly (call + return,
#      JALR target with bit 0 set must be cleared to even)
#  (b) ALIGNED sub-word accesses must NOT trap:
#      LB/LBU/SB at odd addresses, LH/LHU/SH at 2-aligned
# Run with --trap-vector 0x100 so a false trap is visible:
#   python3 sw/run_test.py tb/programs/jump_and_aligned.s --trap-vector 0x100
# A false trap would jump to 0x100 (empty memory) and the
# trace would differ from the golden model.
# NOTE: sw/golden_model.py crashes (OverflowError) on SB/SH when the
# register value does not fit in the store width, so stored values
# here are kept within 8/16 bits.
# ============================================================
    addi x1, x0, 0x55
    li   x2, 0xFFFE        # x2 = 0x0000FFFE (fits in 16 bits, see note)
    jal  x10, func         # call: x10 = return address (0x10)
    addi x3, x0, 3         # runs after return
    sb   x1, 1(x0)         # byte store at odd address: OK
    sh   x2, 2(x0)         # half store at 2-aligned: OK
    lb   x4, 1(x0)         # 0x55
    lbu  x5, 3(x0)         # 0xFF
    lh   x6, 2(x0)         # 0xFFFFFFFE (sign-extended)
    lhu  x7, 2(x0)         # 0x0000FFFE
    lw   x8, 0(x0)         # 0xFFFE5500 (bytes: 00 55 FE FF)
    ebreak
func:
    addi x11, x0, 11       # inside function
    addi x12, x10, 1       # x12 = ret addr + 1 (odd on purpose)
    jalr x0, 0(x12)        # target (x12+0) & ~1 = ret addr
    addi x13, x0, 99       # must be skipped by JALR
