# ============================================================
# bp_alias.s — Phase 2: BTB tag check (aliasing) test
# Branch A (0x14) and branch B (0x114) are 256 bytes apart, so
# they map to the SAME predictor entry (PC[7:2] = 5).
# A is a hot loop branch (mostly taken); B is NEVER taken.
# With a correct tag compare, B misses in the BTB and is
# predicted not-taken -> 0 mispredicts for B.
# Without the tag, B would steal A's "taken" prediction.
# Correctness is checked by the golden model; the predictor
# is checked by the STATS line:
#   expected BHT+BTB: branches=20 mispredicts=7
#   (A: 1 cold + 4 loop exits, B: 0, C: 1 cold + 1 exit)
# Run: make test PROGRAM=tb/programs/bp_alias.s
# ============================================================
    addi x5, x0, 0         # 0x00 i = 0
    addi x6, x0, 4         # 0x04 outer limit
outer:
    addi x1, x0, 0         # 0x08 j = 0
    addi x2, x0, 3         # 0x0C inner limit
inner:
    addi x1, x1, 1         # 0x10 j++
    blt  x1, x2, inner     # 0x14 branch A (index 5)
    jal  x0, far           # 0x18 jump to the aliasing region
# ---- 62 nops so that 'far' lands at 0x114 ----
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
    nop
    nop
far:
    beq  x1, x0, done      # 0x114 branch B (index 5, same as A) - never taken
    addi x5, x5, 1         # 0x118 i++
    blt  x5, x6, outer     # 0x11C branch C (outer loop)
done:
    sw   x5, 0(x0)         # mem[0] = 4
    ebreak
