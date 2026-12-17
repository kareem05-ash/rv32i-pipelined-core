# ============================================================
# trap_illegal.s — illegal instruction -> precise trap
# Expect: x1,x2 retire; illegal word and younger ones never retire.
# Run: make build && python3 sw/run_test.py tb/programs/trap_illegal.s --trap-vector 0x100
# Handler must sit at 0x100 (64 instructions from the start).
# ============================================================
    addi x1, x0, 7
    addi x2, x0, 3
    .word 0xFFFFFFFF       # illegal opcode 1111111 -> TRAP
    addi x5, x0, 99        # must be flushed
    sw   x5, 4(x0)         # must NOT happen
# ---- padding: 59 nops so that 'handler' lands at 0x100 ----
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
# ---------------- trap handler @ 0x100 ----------------
handler:
    addi x10, x0, 1        # x10 = 1 -> "handler ran" marker
    add  x11, x1, x2       # handler reads regs written BEFORE the trap
    ebreak
