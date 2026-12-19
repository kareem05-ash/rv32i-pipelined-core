# ============================================================
# bp_alias_nonbranch.s — BTB tag check for NON-branch instructions
# (Phase 4: targeted test for assertion a6_pred_only_on_branch)
#
# The loop branch at 0x14 is taken 3 times, so its BTB entry (index 5)
# is valid and strongly taken. After the loop, a JAL jumps to 0x114,
# which maps to the SAME index but has a different tag. The word fetched
# there is a plain ADDI, so a correct BTB must NOT predict it taken.
# A BTB without the tag compare still passes the golden diff (EX repairs
# the wrong prediction) but is caught by the assertion.
# Expect: x2 = 4, x3 = 7, x4 = 8
# ============================================================
    addi x1, x0, 4          # 0x00
    addi x2, x0, 0          # 0x04
    nop                     # 0x08   (loop body starts at 0x0C)
loop:
    addi x2, x2, 1          # 0x0C
    nop                     # 0x10
    bne  x2, x1, loop       # 0x14   index 5, taken 3x then falls through
    jal  x0, far            # 0x18   -> 0x114
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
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
    addi x3, x0, 7          # 0x114  same BTB index as the branch at 0x14
    addi x4, x3, 1          # 0x118
    ebreak                  # 0x11C
