# ============================================================
# trap_ecall.s — ECALL -> precise trap
# Expect: x1,x2,mem[0] retire; nothing after ecall; then handler.
# Run: make build && python3 sw/run_test.py tb/programs/trap_ecall.s --trap-vector 0x100
# Handler must sit at 0x100 (64 instructions from the start).
# ============================================================
    addi x1, x0, 7         # older: must retire
    addi x2, x0, 3         # older: must retire
    sw   x1, 0(x0)         # older store: must happen
    ecall                  # TRAP: must not retire
    addi x5, x0, 99        # younger: must be flushed
    sw   x5, 4(x0)         # younger store: must NOT happen
    addi x6, x0, 55        # younger: must be flushed
# ---- padding: 57 nops so that 'handler' lands at 0x100 ----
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
