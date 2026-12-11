"""Milestone 2 check, part 2: drive the Python reference continuously through each
stage, load states from every hill mode into the Z80, and compare the pipeline output."""
import copy
import os
import sys
import z80sim
import pack
from arcade_road import ArcadeRoad, s16

ROM, NEX, SYM = sys.argv[1:4]
STAGES = [int(v) for v in sys.argv[4].split(",")]
pages, levels, r0, r1 = pack.all_pages(ROM)
WIN, COLS = pages[40] + pages[41], pages[42] + pages[43]
syms = {}
for line in open(SYM):
    p = line.split()
    if len(p) == 3 and p[1] == "EQU":
        syms[p[0]] = int(p[2].rstrip("H"), 16)

# 1. collect interesting pre-pipeline states from continuous driving
cases = []
for st in STAGES:
    rd = ArcadeRoad(WIN, COLS, levels[st])
    rd.speed = 294
    seen = {}
    t = 0
    while (rd.road_pos >> 16) < 0x79C and t < 3000:
        rd.car_x = -(rd.road_width >> 16) + ((t * 7) % 300 - 150)
        rd.move()
        key = (rd.height_ctrl, rd.height_ctrl2)
        if seen.get(key, 0) < 3 and t % 7 == 0:
            seen[key] = seen.get(key, 0) + 1
            cases.append((st, key, copy.deepcopy(rd)))
        rd.pipeline()
        t += 1
print(f"{len(cases)} cases:", sorted({(c[0] + 1, c[1]) for c in cases}))

m = z80sim.Next()
cpu = z80sim.Z80(m)
z80sim.load_nex(m, cpu, NEX)
m.vfs["NEXTRUN.DAT"] = open(os.path.join(os.path.dirname(NEX), "..", "build", "NEXTRUN.DAT"), "rb").read()


def w8(n, v): m.wr(syms[n], v & 0xFF)
def w16(n, v):
    m.wr(syms[n], v & 0xFF)
    m.wr(syms[n] + 1, (v >> 8) & 0xFF)
def w32(n, v):
    w16(n, v & 0xFFFF)
    m.wr(syms[n] + 2, (v >> 16) & 0xFF)
    m.wr(syms[n] + 3, (v >> 24) & 0xFF)
def r16(a): return s16(m.rd(a) | m.rd(a + 1) << 8)


def load_state(rd):
    w32("road_pos", rd.road_pos)
    w16("road_pos_old", rd.road_pos_old)
    w16("pos_fine", rd.pos_fine)
    w16("pos_fine_old", rd.pos_fine_old)
    w16("speed", rd.speed)
    w16("car_x", rd.car_x)
    w32("road_width", rd.road_width)
    w8("x_first", 1 if rd.first else 0)
    w8("horizon_set", rd.horizon_set)
    w16("horizon_base", rd.horizon_base)
    for n in ("height_ctrl", "height_ctrl2", "step_adjust", "do_height_inc", "up_mult", "down_mult"):
        w8(n, getattr(rd, n))
    for n in ("height_lookup", "height_lookup_wrk", "height_index", "height_inc", "height_step",
              "height_start", "height_end", "height_addr", "height_delay", "horizon_mod"):
        w16(n, getattr(rd, n))
    w8("elevation", rd.elevation)
    for i in range(512):
        m.wr(syms["ROAD_X"] + 2 * i, rd.road_x[i] & 0xFF)
        m.wr(syms["ROAD_X"] + 2 * i + 1, (rd.road_x[i] >> 8) & 0xFF)


def run_until(pc):
    n = 0
    while cpu.pc != pc:
        cpu.step()
        cpu.count += 1
        n += 1
        if cpu.count % z80sim.IRQ_EVERY == 0:
            cpu.irq()
        if n > 30_000_000:
            raise RuntimeError("timeout")


fails = 0
for st, key, rd in cases:
    run_until(syms["pipeline"])
    if m.rd(syms["stage"]) != st:
        m.wr(syms["stage"], st)
        cpu.push(cpu.pc)
        cpu.pc = syms["start_stage"]
        run_until(syms["pipeline"])
    load_state(rd)
    ref = copy.deepcopy(rd)
    ref.pipeline()
    run_until(syms["render"])
    ry = [r16(syms["ROAD_Y"] + 2 * i) for i in range(512)]
    ok_y = ry == ref.road_y[ref.road_p1:ref.road_p1 + 512]
    rx = [r16(syms["ROAD_X"] + 2 * i) for i in range(512)]
    ok_x = rx == [s16(v) for v in ref.road_x]
    ls = [(m.rd(syms["LINE_SEL"] + 2 * y) | m.rd(syms["LINE_SEL"] + 2 * y + 1) << 8) for y in range(224)]
    ok_l = ls == [ref.lines.get(y, 0xFFFF) for y in range(224)]
    hv = all((m.rd(syms[n]) | m.rd(syms[n] + 1) << 8) == getattr(ref, n) & 0xFFFF
             for n in ("height_step", "height_start", "height_end", "height_index", "height_addr", "height_delay"))
    good = ok_y and ok_x and ok_l and hv
    fails += not good
    if not good:
        print(f"stage {st + 1} mode {key} pos {rd.road_pos >> 16}: road_y {ok_y} road_x {ok_x} lines {ok_l} vars {hv}")
print(f"{len(cases)} cases, {fails} mismatches")
