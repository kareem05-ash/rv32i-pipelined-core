# ============================================================
# ebreak_shadow.s — nothing younger than EBREAK may trap
# (Phase 4: targeted test for assertion a3_no_trap_after_ebreak and the
#  halt_ahead guard in core_top.sv)
#
# An illegal word and an ECALL sit right behind the EBREAK. They are
# fetched and reach EX while the EBREAK is still in MEM/WB, but the
# simulation ends when the EBREAK retires, so they must not raise a trap.
# Expect: x1 = 5, x2 = 6, mem[0] = 5, then halt.
# ============================================================
    addi x1, x0, 5
    addi x2, x0, 6
    sw   x1, 0(x0)
    ebreak
    .word 0xffffffff        # illegal, in the shadow of EBREAK
    ecall                   # ecall,  in the shadow of EBREAK
    addi x5, x0, 99
