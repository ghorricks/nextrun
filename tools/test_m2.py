"""Milestone 2 check: run NEXTRUN.NEX in z80sim and compare, every frame, the Z80
road pipeline and renderer with the Python reference (arcade_road + next_render)."""
import struct
import os
import sys
from PIL import Image
import z80sim
import pack
import next_render
from arcade_road import ArcadeRoad, s16

ROM, NEX, SYM = sys.argv[1], sys.argv[2], sys.argv[3]
FRAMES = int(sys.argv[4]) if len(sys.argv) > 4 else 6
pages, levels, r0, r1 = pack.all_pages(ROM)
import horizon
HZ_BLOCKS = []
_d = pages[pack.HZ_DIR_PAGE]
for _i in range(15):
    _p, _n = _d[16 + 2 * _i], _d[17 + 2 * _i]
    HZ_BLOCKS.append(b"".join(pages[40 + _p + _k] for _k in range(_n)))
WIN = pages[40] + pages[41]
COLS = pages[42] + pages[43]
RUNS = pages[44] + pages[45]

syms = {}
for line in open(SYM):
    p = line.split()
    if len(p) == 3 and p[1] == "EQU":
        syms[p[0]] = int(p[2].rstrip("H"), 16)

m = z80sim.Next()
cpu = z80sim.Z80(m)
z80sim.load_nex(m, cpu, NEX)
m.vfs["NEXTRUN.DAT"] = open(os.path.join(os.path.dirname(NEX), "..", "build", "NEXTRUN.DAT"), "rb").read()


def rd8(n): return m.ram[0x2000 * 10 + (syms[n] - 0x4000)] if 0x4000 <= syms[n] < 0x8000 else m.rd(syms[n])
def v8(n): return m.rd(syms[n])
def v16(n): return m.rd(syms[n]) | m.rd(syms[n] + 1) << 8
def s(n): return s16(v16(n))
def v32(n): return v16(n) | (m.rd(syms[n] + 2) | m.rd(syms[n] + 3) << 8) << 16
def sv32(n):
    v = v32(n)
    return v - (1 << 32) if v & 0x80000000 else v
def words(addr, n, signed=True):
    out = []
    for i in range(n):
        w = m.rd(addr + 2 * i) | m.rd(addr + 2 * i + 1) << 8
        out.append(s16(w) if signed else w)
    return out


def snapshot_to_py():
    st = v8("stage")
    rd = ArcadeRoad(WIN, COLS, levels[st])
    rd.road_pos = v32("road_pos")
    rd.road_pos_old = v16("road_pos_old")
    rd.pos_fine = v16("pos_fine")
    rd.pos_fine_old = v16("pos_fine_old")
    rd.speed = v16("speed")
    rd.car_x = s("car_x")
    rd.road_width = v32("road_width")
    rd.first = bool(v8("x_first"))
    rd.horizon_set = v8("horizon_set")
    rd.horizon_base = s("horizon_base")
    for n in ("height_ctrl", "height_ctrl2", "step_adjust", "do_height_inc", "up_mult", "down_mult"):
        setattr(rd, n, v8(n))
    for n in ("height_lookup", "height_lookup_wrk", "height_index", "height_inc", "height_step",
              "height_start", "height_end", "height_addr"):
        setattr(rd, n, v16(n))
    rd.height_delay = s("height_delay")
    rd.horizon_mod = s("horizon_mod")
    e = v8("elevation")
    rd.elevation = -1 if e == 0xFF else e
    rd.road_x = words(syms["ROAD_X"], 512)
    return rd


def compare(rd):
    bad = []
    ry = words(syms["ROAD_Y"], 512)
    pr = rd.road_y[rd.road_p1:rd.road_p1 + 512]
    if ry != pr:
        k = next(i for i in range(512) if ry[i] != pr[i])
        bad.append(f"road_y differs from index {k}: z80 {ry[k]} py {pr[k]}")
    rx = words(syms["ROAD_X"], 512)
    if rx != rd.road_x:
        k = next(i for i in range(512) if rx[i] != rd.road_x[i])
        bad.append(f"road_x differs at {k}: z80 {rx[k]} py {rd.road_x[k]}")
    ls = words(syms["LINE_SEL"], 224, signed=False)
    pl = [rd.lines.get(y, 0xFFFF) for y in range(224)]
    if ls != pl:
        k = next(i for i in range(224) if ls[i] != pl[i])
        bad.append(f"line table differs at line {k}: z80 {ls[k]} py {pl[k]}")
    for n in ("height_ctrl", "height_ctrl2"):
        if v8(n) != getattr(rd, n):
            bad.append(f"{n}: z80 {v8(n)} py {getattr(rd, n)}")
    for n in ("height_step", "height_start", "height_end", "height_index", "height_addr", "height_lookup"):
        if v16(n) != getattr(rd, n) & 0xFFFF:
            bad.append(f"{n}: z80 {v16(n)} py {getattr(rd, n)}")
    return bad


def layer2(bank):
    img = bytearray(320 * 256)
    base = bank * 0x4000
    for x in range(320):
        col = m.ram[base + x * 256: base + x * 256 + 256]
        for y in range(256):
            img[y * 320 + x] = col[y]
    return img


import os
IL = os.environ.get("IL") == "1"   # interlaced: hold each position for 2 frames, check the 2nd
if not IL:
    m.keys[0xFB] = 1             # hold accelerate
STAGES = [int(v) for v in sys.argv[5].split(",")] if len(sys.argv) > 5 else [0]
JUMPS = [int(v) for v in os.environ["JUMPS"].split(",")] if os.environ.get("JUMPS") else [0, 300, 620, 950, 1300, 1650]
MERGE_HITS = [0]
jumped = False
MX = syms.get("mx_runs", -1)
MCOUNT = {syms[k]: [k, 0] for k in ("rl_merge", "rl_mergex", "rl_simple", "rl_fast") if k in syms}
plan = [(st, j) for st in STAGES for j in JUMPS for _ in range(2 if IL else 1)]
plan_i = 0
PC_PIPE, PC_RENDER, PC_FLIP = syms["pipeline"], syms["render"], syms["request_flip"]
frames_checked = 0
rd = None
problems = 0
budget = 0
FRAMES = len(plan)
while frames_checked < FRAMES and budget < 400_000_000:
    if cpu.pc == MX: MERGE_HITS[0] += 1
    if cpu.pc in MCOUNT: MCOUNT[cpu.pc][1] += 1
    cpu.step()
    cpu.count += 1
    budget += 1
    if cpu.count % z80sim.IRQ_EVERY == 0:
        cpu.irq()
    if cpu.pc == PC_PIPE:
        if plan_i < len(plan) and frames_checked == plan_i:
            st, j = plan[plan_i]
            plan_i += 1
            if v8("stage") != st:
                m.wr(syms["stage"], st)
                # rerun stage set-up by jumping through start_stage on the next update
                cpu.push(cpu.pc)
                cpu.pc = syms["start_stage"]
                continue
            jumped = True
            if os.environ.get("WIDTH"):                      # e.g. 212: the 6-lane stretch
                wd = int(os.environ["WIDTH"])
                m.wr(syms["road_width"] + 2, wd & 0xFF); m.wr(syms["road_width"] + 3, wd >> 8)
                m.wr(syms["car_x"], (-wd) & 0xFF); m.wr(syms["car_x"] + 1, ((-wd) >> 8) & 0xFF)
            m.wr(syms["road_pos"] + 2, j & 0xFF)
            m.wr(syms["road_pos"] + 3, j >> 8)
            if os.environ.get("HSCR"):                       # force the horizon scroll
                hv = int(os.environ["HSCR"].split(",")[plan_i - 1]) & 0xFFFF
                m.wr(syms["hz_target"], 0xC9)               # keep the target
                for a, v in ((syms["hz_tgt"], hv), (syms["hz_hscr"] + 2, hv), (syms["hz_hscr"], 0)):
                    m.wr(a, v & 0xFF); m.wr(a + 1, v >> 8)
            m.wr(syms["speed"], 0 if IL else 250)
            m.wr(syms["speed"] + 1, 0)
        m.wr(syms["x_first"], 1)       # the engine works the curve out every 2nd frame:
        m.wr(syms["fps_on"], 0)        # (frame rate text in the sky: off for the comparison)
        rd = snapshot_to_py()          # compare its drawing with a fresh curve each time
        rd.pipeline()
        if jumped:
            # the engine computes road heights on game ticks: after a jump, give it the
            # reference's heights for this position (heights are checked tick by tick
            # against CannonBall separately)
            RY = syms["ROAD_Y"]
            for jj in range(512):
                v = rd.road_y[rd.road_p1 + jj] & 0xFFFF
                m.wr(RY + 2 * jj, v & 0xFF); m.wr(RY + 2 * jj + 1, v >> 8)
            jumped = False
    elif cpu.pc == PC_RENDER and rd is not None:
        bad = compare(rd)
        pos = v32("road_pos") >> 16
        print(f"frame {frames_checked}: stage {v8('stage') + 1} pos {pos} speed {v16('speed')} "
              f"pipeline {'OK' if not bad else 'MISMATCH'}")
        for b in bad[:6]:
            print("   ", b)
        problems += bool(bad)
    elif cpu.pc == PC_FLIP and rd is not None:
        back = v8("back_bank")
        z = layer2(back)
        print("   overlap lines drawn by the blitter so far:", MERGE_HITS[0], {v[0]: v[1] for v in MCOUNT.values()})
        rd.pos_fine = (rd.pos_fine & ~31) | (v8("sp_ph") & 31)   # stripes: the engine's sped-up phase
        ref = next_render.render_indices(rd, RUNS)
        if v8("hz_on"):
            sc = horizon.Scroll()
            sc.h_scr = v32("hz_hscr")
            sc.hb = s("hz_hb")
            road_top = next((y for y in range(224) if rd.lines.get(y) is not None), 224)
            cols = [[0] * 256 for _ in range(320)]
            for x in range(320):
                for y in range(256):
                    cols[x][y] = ref[y * 320 + x]
            horizon.render(cols, HZ_BLOCKS[v8("stage")], sc, road_top)
            ref = bytearray(cols[x][y] for y in range(256) for x in range(320))
            print(f"   horizon: scroll front {sc.fg_hs()} back {sc.bg_hs()} bottom {sc.bottom()} road {road_top}")
        # road 1's palette entries 9-16 hold the same colours as road 0's 1-8
        same = lambda c: c - 8 if 9 <= c <= 16 else c
        diff = [i for i in range(320 * 256) if same(z[i]) != same(ref[i]) and 16 <= i // 320 < 240]
        # sky lines are only redrawn when needed, so compare road lines only
        road_rows = {y + 16 for y in range(224) if rd.lines.get(y) is not None}
        rdiff = [i for i in diff if i // 320 in road_rows]
        if os.environ.get("PLAIN") and rdiff:
            # markings off where both roads show: allow the row's surface colour over markings
            from collections import Counter
            surf = {}
            for y in {i // 320 for i in rdiff}:
                surf[y] = Counter(same(ref[y * 320 + x]) for x in range(320)).most_common(2)
            kept = [i for i in rdiff if same(z[i]) not in [c for c, _ in surf[i // 320]]]
            print(f"   plain road: {len(rdiff)} pixels differ, {len(kept)} not a main colour of the row")
            rdiff = kept
        if IL and frames_checked % 2 == 0:
            rdiff = []                       # first frame of a pair: half the lines are older
        sky_rows = {y + 16 for y in range(224) if rd.lines.get(y) is None}
        sdiff = [i for i in diff if i // 320 in sky_rows]
        print(f"   render: {len(rdiff)} road pixels differ, {len(sdiff)} sky pixels differ")
        if sdiff:
            i = sdiff[0]
            print(f"   first sky diff at x={i % 320} y={i // 320}: z80 {z[i]} py {ref[i]}")
            problems += 1
        if rdiff:
            i = rdiff[0]
            print(f"   first at x={i % 320} y={i // 320}: z80 {z[i]} py {ref[i]}")
            problems += 1
        pal = next_render.palette_from_info(pages[46 + v8('stage') * 3])
        next_render.to_image(z, pal).save(f"../build/m2_frame{frames_checked}.png")
        frames_checked += 1
        rd = None
print(f"{cpu.count} instructions, {frames_checked} frames, {problems} with problems")
