# TLB working set = 16 pages (thrashes an 8-entry FIFO TLB). 32 passes.
    li   x8, 0x1010
    li   x2, 0x10100
    li   x9, 32
    li   x6, 0
    li   x4, 0
outer:
    li   x1, 0
page:
    lw   x5, 0(x1)
    add  x1, x1, x8
    add  x4, x4, x5
    bne  x1, x2, page
    addi x6, x6, 1
    bne  x6, x9, outer
    sw   x4, 0(x0)
    ebreak