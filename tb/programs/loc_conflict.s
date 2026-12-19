# Conflict misses: 0x2000 and 0x2100 map to the same direct-mapped set.
    li   x1, 0x2000
    li   x2, 0x2100
    li   x3, 0
    li   x7, 256
conf:
    lw   x5, 0(x1)
    lw   x6, 0(x2)
    addi x3, x3, 1
    add  x4, x5, x6
    bne  x3, x7, conf
    sw   x4, 0(x0)
    ebreak