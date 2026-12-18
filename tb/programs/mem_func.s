# Functional: distinct data in 16 pages (translation), then sub-word access.
    li   x8, 0x1000
    li   x2, 0x10000
    li   x1, 0
    li   x3, 0x111
    li   x4, 0x111
fill:
    sw   x4, 0x20(x1)
    add  x1, x1, x8
    add  x4, x4, x3
    bne  x1, x2, fill
    li   x1, 0
    li   x6, 0
read:
    lw   x5, 0x20(x1)
    add  x1, x1, x8
    add  x6, x6, x5
    bne  x1, x2, read
    sw   x6, 0(x0)
    li   x9, 0x80
    sb   x9, 0x41(x0)
    lb   x10, 0x41(x0)
    lbu  x11, 0x41(x0)
    li   x12, 0x8001
    sh   x12, 0x62(x0)
    lh   x13, 0x62(x0)
    lhu  x14, 0x62(x0)
    lw   x15, 0x60(x0)
    ebreak