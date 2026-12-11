"""Estimate Next frame rate: run the engine in z80sim, count approximate T-states
per frame (between flips) and split them by routine."""
import bisect
import collections
import sys
import z80sim

# approximate T-states for unprefixed opcodes (standard Z80 timings, not-taken branches)
T = [4, 10, 7, 6, 4, 4, 7, 4, 4, 11, 7, 6, 4, 4, 7, 4, 8, 10, 7, 6, 4, 4, 7, 4, 12, 11, 7, 6, 4, 4, 7, 4,
     7, 10, 16, 6, 4, 4, 7, 4, 7, 11, 16, 6, 4, 4, 7, 4, 7, 10, 13, 6, 11, 11, 10, 4, 7, 11, 13, 6, 4, 4, 7, 4]
T += [4] * 64
for i in range(64, 128):
    T[i] = 7 if (i & 7) == 6 or (i >> 3) & 7 == 6 else 4
T[0x76] = 4
T += [4] * 64
for i in range(128, 192):
    T[i] = 7 if i & 7 == 6 else 4
T += [5, 10, 10, 10, 10, 11, 7, 11] * 8
for i in (0xC9,): T[i] = 10
for i in (0xCD,): T[i] = 17
for i in (0xC5, 0xD5, 0xE5, 0xF5): T[i] = 11
for i in (0xD3, 0xDB): T[i] = 11
T[0xE3] = 19; T[0xEB] = 4; T[0xD9] = 4; T[0xE9] = 4; T[0xF9] = 6; T[0xF3] = 4; T[0xFB] = 4


def cost(m, pc):
    op = m.rd(pc)
    if op == 0xCB:
        return 8 if m.rd(pc + 1) & 7 != 6 else 15
    if op in (0xDD, 0xFD):
        return 19
    if op == 0xED:
        o2 = m.rd(pc + 1)
        if o2 == 0xB0: return 21
        if o2 in (0x91,): return 20
        if o2 in (0x92,): return 17
        if o2 == 0x30: return 8
        return 15
    return T[op]


import os
DMA_T = int(os.environ.get("DMA_T", "3"))       # fill mode: 3 T a byte at the default timing
m = z80sim.Next()
cpu = z80sim.Z80(m)
z80sim.load_nex(m, cpu, sys.argv[1])
m.vfs['NEXTRUN.DAT'] = open(sys.argv[4] if len(sys.argv) > 4 else '../build/NEXTRUN.DAT', 'rb').read()
syms = {}
for line in open(sys.argv[2]):
    p = line.split()
    if len(p) == 3 and p[1] == "EQU":
        syms[int(p[2].rstrip("H"), 16)] = p[0]
labs = sorted(a for a in syms if 0x8000 <= a < 0xBF00 or 0x4600 <= a < 0x5B00)
name = {v: k for k, v in syms.items()}
m.keys[0xFB] = 1
FLIP = name["request_flip"]
WAIT = name["rf_wait"]
frames, t_frame, t_wait = [], 0, 0
per = collections.Counter()
started = False
while len(frames) < int(sys.argv[3]):
    pc = cpu.pc
    c = cost(m, pc)
    if pc == FLIP:
        if started:
            frames.append(t_frame)
        elif os.environ.get("WIDTH"):                 # jump into the 6-lane stretch first
            sym = {v: k for k, v in name.items()}
            addr = {k: v for v, k in sym.items()} if False else {k: a for a, k in sym.items()}
            wd, ps = int(os.environ["WIDTH"]), int(os.environ.get("POS", "620"))
            for k, v in (("road_width", wd << 16), ("road_pos", ps << 16)):
                for i in range(4): m.wr(addr[k] + i, (v >> (8 * i)) & 0xFF)
            for i in range(2): m.wr(addr["car_x"] + i, ((-wd) >> (8 * i)) & 0xFF)
            for _ in range(3_000_000):                  # let it settle a few frames
                cpu.step(); cpu.count += 1
                if cpu.count % z80sim.IRQ_EVERY == 0: cpu.irq()
        started = True
        t_frame = 0
    if started and not (WAIT <= pc < WAIT + 8):
        t_frame += c
        i = bisect.bisect_right(labs, pc) - 1
        per[syms[labs[i]]] += c
    db = m.dma_t
    cpu.step()
    if m.dma_t != db and started:
        t = m.dma_t - db
        t_frame += t
        per["(blitter)"] += t
    cpu.count += 1
    if cpu.count % z80sim.IRQ_EVERY == 0:
        cpu.irq()
avg = sum(frames) / len(frames)
print(f"average {avg / 1000:.0f}K T-states per frame -> {28_000_000 / avg:.1f} fps at 28MHz")
tot = sum(per.values())
groups = collections.Counter()
for k, v in per.items():
    groups[k] += v
for k, v in groups.most_common(45):
    print(f"{100 * v / tot:5.1f}% {k}")
