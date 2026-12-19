#!/usr/bin/env python3
"""
fuzz.py — constrained-random RV32I program generator.

Every program is deterministic for a given seed, terminates, and is safe to
run on the golden model and on the RTL with the trap handler at 0x100:

  * ALU / shift / LUI / AUIPC ops on a small register pool (x1..x8) so that
    RAW hazards are common;
  * aligned loads/stores through fixed base registers (x20..x22, the last one
    on a different 4 KB page) so the cache, TLB and load-use paths are hit;
  * forward branches of all six kinds, short counted loops (predictor),
    JAL over code, JALR through AUIPC;
  * with probability TRAP_PROB a trailing trap: ECALL, an illegal word, or a
    misaligned load/store (the handler at 0x100 is `addi x31,x31,1; ebreak`).

Usage (stand-alone: print one program):
    python3 sw/fuzz.py --seed 7 > /tmp/p.s
The regression driver (sw/regress.py --fuzz N) imports `generate`.
"""
import argparse
import random

ALU_R = ["add", "sub", "and", "or", "xor", "sll", "srl", "sra", "slt", "sltu"]
ALU_I = ["addi", "andi", "ori", "xori", "slti", "sltiu"]
SHIFT_I = ["slli", "srli", "srai"]
LOADS = [("lb", 1), ("lbu", 1), ("lh", 2), ("lhu", 2), ("lw", 4)]
STORES = [("sb", 1), ("sh", 2), ("sw", 4)]
BRANCHES = ["beq", "bne", "blt", "bge", "bltu", "bgeu"]
POOL = list(range(1, 9))
BASES = [20, 21, 22]
TRAP_VECTOR_INSTRS = 64      # handler lives at 0x100 = instruction 64
TRAP_PROB = 0.3


def _count(lines):
    return sum(1 for ln in lines if not ln.endswith(":"))


def _one(rng):
    lab = [0]
    L = []

    def r():
        return rng.choice(POOL)

    def alu():
        k = rng.random()
        if k < .40:
            return f"{rng.choice(ALU_R)} x{r()}, x{r()}, x{r()}"
        if k < .70:
            return f"{rng.choice(ALU_I)} x{r()}, x{r()}, {rng.randint(-2048, 2047)}"
        if k < .80:
            return f"{rng.choice(SHIFT_I)} x{r()}, x{r()}, {rng.randint(0, 31)}"
        if k < .90:
            return f"lui x{r()}, {rng.randint(0, 0xfffff)}"
        return f"auipc x{r()}, {rng.randint(0, 0xff)}"

    def mem(misaligned=False):
        base = rng.choice(BASES)
        if rng.random() < .5:
            name, size = rng.choice(LOADS)
        else:
            name, size = rng.choice(STORES)
        off = rng.randrange(0, 0x80, size)
        if misaligned and size > 1:
            off += 1
        return f"{name} x{r()}, {off}(x{base})"

    def simple():
        k = rng.random()
        if k < .55:
            return alu()
        if k < .95:
            return mem()
        # x0 corner cases: write to x0 / read x0
        return (f"addi x0, x{r()}, {rng.randint(-5, 5)}" if rng.random() < .5
                else f"add x{r()}, x0, x{r()}")

    L += [f"addi x{i}, x0, {rng.randint(-100, 100)}" for i in POOL]
    L += ["lui x20, 0", "addi x20, x20, 0x200", "addi x21, x0, 0x240",
          "lui x22, 1", "addi x22, x22, 0x20"]
    target = rng.randint(20, 48) + len(L)
    while len(L) < target:
        k = rng.random()
        if k < .55:
            L.append(simple())
        elif k < .75:                                   # forward branch
            lab[0] += 1
            name = f"F{lab[0]}"
            L.append(f"{rng.choice(BRANCHES)} x{r()}, x{r()}, {name}")
            L += [simple() for _ in range(rng.randint(0, 4))]
            L.append(f"{name}:")
        elif k < .85:                                   # counted loop
            lab[0] += 1
            name = f"L{lab[0]}"
            L.append(f"addi x13, x0, {rng.randint(2, 6)}")
            L.append(f"{name}:")
            L += [simple() for _ in range(rng.randint(1, 4))]
            L.append("addi x13, x13, -1")
            L.append(f"bne x13, x0, {name}")
        elif k < .90:                                   # JAL over code
            lab[0] += 1
            name = f"J{lab[0]}"
            L.append(f"jal x{rng.choice([0, 9, 10])}, {name}")
            L += [simple() for _ in range(rng.randint(1, 3))]
            L.append(f"{name}:")
        elif k < .94:                                   # JALR to computed target
            L.append("auipc x11, 0")
            L.append(f"jalr x{rng.choice([0, 9])}, x11, 12")
            L.append("addi x12, x0, 77")
            L.append(simple())
        else:                                           # explicit load-use pair
            name, size = rng.choice(LOADS)
            rr = r()
            L.append(f"{name} x{rr}, {rng.randrange(0, 0x80, size)}(x{rng.choice(BASES)})")
            L.append(f"add x{r()}, x{rr}, x{rr}")
    if rng.random() < TRAP_PROB:
        kind = rng.choice(["ecall", ".word 0xffffffff", "misaligned"])
        L += [simple() for _ in range(rng.randint(0, 3))]
        L.append(mem(misaligned=True) if kind == "misaligned" else kind)
        L += [simple() for _ in range(3)]
    L.append("ebreak")
    return L


def generate(seed):
    """Return assembly text for `seed` (handler padded to 0x100)."""
    rng = random.Random(seed)
    L = _one(rng)
    while _count(L) > TRAP_VECTOR_INSTRS - 2:           # must stay below 0x100
        L = _one(rng)
    pad = TRAP_VECTOR_INSTRS - _count(L)
    body = L + ["nop"] * pad + ["addi x31, x31, 1", "ebreak"]
    return f"# fuzz seed {seed}\n" + "\n".join(body) + "\n"


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[1])
    ap.add_argument("--seed", type=int, default=1)
    print(generate(ap.parse_args().seed), end="")
