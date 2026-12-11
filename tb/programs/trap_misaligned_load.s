# ============================================================
# trap_misaligned_load.s — misaligned LW + dependent use (stall and trap together)
# Expect: x3/x4/x5 never written; trap overrides the load-use stall.
# Run: make build && python3 sw/run_test.py tb/programs/trap_misaligned_load.s --trap-vector 0x100
# Handler must sit at 0x100 (64 instructions from the start).
# ============================================================
    addi x1, x0, 7
    addi x2, x0, 3
    sw   x1, 0(x0)
    lw   x3, 2(x0)         # addr 2 not 4-aligned -> TRAP in EX
    add  x4, x3, x1        # load-use dependent: stall AND trap same cycle
    addi x5, x0, 99        # must be flushed
# ---- padding: 58 nops so that 'handler' lands at 0x100 ----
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
