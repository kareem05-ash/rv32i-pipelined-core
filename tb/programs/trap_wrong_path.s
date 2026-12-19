# ============================================================
# trap_wrong_path.s — exceptions on the wrong path of a taken branch must NOT trap
# Expect: x7=42 and mem[12]=42; x10 (handler marker) never written.
# Run: make build && python3 sw/run_test.py tb/programs/trap_wrong_path.s --trap-vector 0x100
# Handler must sit at 0x100 (64 instructions from the start).
# ============================================================
    addi x1, x0, 7
    addi x2, x0, 3
    beq  x0, x0, skip      # always taken (static not-taken mispredicts)
    ecall                  # wrong path: flushed, NO trap
    .word 0xFFFFFFFF       # wrong path: flushed, NO trap
skip:
    addi x7, x0, 42        # correct path continues
    sw   x7, 12(x0)
    ebreak                 # program ends here; handler never runs
# ---- padding: 56 nops so that 'handler' lands at 0x100 ----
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
# ---------------- trap handler @ 0x100 ----------------
handler:
    addi x10, x0, 1        # x10 = 1 -> "handler ran" marker
    add  x11, x1, x2       # handler reads regs written BEFORE the trap
    ebreak
