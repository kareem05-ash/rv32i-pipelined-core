# Temporal locality: 16-word working set read 64 times.
    li   x2, 64
    li   x6, 0
    li   x7, 16
    li   x4, 0
outer:
    li   x1, 0x2000
    li   x3, 0
inner:
    lw   x5, 0(x1)
    addi x1, x1, 4
    addi x3, x3, 1
    add  x4, x4, x5
    bne  x3, x7, inner
    addi x6, x6, 1
    bne  x6, x2, outer
    sw   x4, 0(x0)
    ebreak