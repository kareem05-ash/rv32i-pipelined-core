# ============================================================
# trap_misaligned_store.s — misaligned SH/SW must not write memory
# Expect: no M lines at all in the log.
# Run: make build && python3 sw/run_test.py tb/programs/trap_misaligned_store.s --trap-vector 0x100
# Handler must sit at 0x100 (64 instructions from the start).
# ============================================================
    addi x1, x0, 7
    addi x2, x0, 3
    sh   x1, 1(x0)         # halfword at odd address -> TRAP, no write
    sw   x1, 8(x0)         # must NOT happen
# ---- padding: 60 nops so that 'handler' lands at 0x100 ----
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
# ---------------- trap handler @ 0x100 ----------------
handler:
    addi x10, x0, 1        # x10 = 1 -> "handler ran" marker
    add  x11, x1, x2       # handler reads regs written BEFORE the trap
    ebreak
