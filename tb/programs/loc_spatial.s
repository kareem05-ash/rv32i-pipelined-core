# Spatial locality: one sequential pass over 512 words (2 KB, one page).
    li   x1, 0x2000
    li   x2, 512
    li   x3, 0
    li   x4, 0
sweep:
    lw   x5, 0(x1)
    addi x1, x1, 4
    addi x3, x3, 1
    add  x4, x4, x5
    bne  x3, x2, sweep
    sw   x4, 0(x0)
    ebreak