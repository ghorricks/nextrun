"""Road split: drive off the end of stage 1 on road 0 (car_x > 0, right-hand route)
or road 1 (left-hand route) and log the split sequence until the next stage."""
import sys, z80sim
NEX, SYM, DAT, SIDE = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]   # SIDE: left / right
syms = {l.split()[0]: int(l.split()[2].rstrip("H"), 16) for l in open(SYM) if len(l.split()) == 3 and l.split()[1] == "EQU"}
m = z80sim.Next(); cpu = z80sim.Z80(m); z80sim.load_nex(m, cpu, NEX)
m.vfs["NEXTRUN.DAT"] = open(DAT, "rb").read()
def run(n):
    for _ in range(n):
        cpu.step(); cpu.count += 1
        if cpu.count % z80sim.IRQ_EVERY == 0: cpu.irq()
def w(n, k=2): return sum(m.rd(syms[n] + i) << (8 * i) for i in range(k))
def s16(v): return v - 0x10000 if v & 0x8000 else v
def wr16(n, v):
    m.wr(syms[n], v & 0xFF); m.wr(syms[n] + 1, (v >> 8) & 0xFF)
while cpu.pc != syms["main_loop"]: run(1)
m.keys[0xFB] = 1                                   # accelerate
run(4_000_000)
m.wr(syms["road_pos"] + 2, 0x80); m.wr(syms["road_pos"] + 3, 0x07)    # near the end of stage 1
last = None; ticks = 0; log = []
while ticks < 2500:
    if cpu.pc == syms["move"]:
        ticks += 1
        wd = s16(w("road_width") >> 0 if False else (m.rd(syms["road_width"] + 2) | m.rd(syms["road_width"] + 3) << 8))
        # hold the car on the wanted road: road 0 is at car_x = +width, road 1 at -width
        rc = m.rd(syms["road_ctrl"])
        if rc in (0, 1) and not (__import__("os").environ.get("NOFORCE") and m.rd(syms["split_state"]) >= 2):
            wr16("car_x", wd if SIDE == "right" else -wd)
        st = (m.rd(syms["split_state"]), rc, m.rd(syms["stage"]), m.rd(syms["stage_off"]))
        if st != last:
            pos = m.rd(syms["road_pos"] + 2) | m.rd(syms["road_pos"] + 3) << 8
            log.append(f"tick {ticks}: split state {st[0]}, road mode {st[1]}, stage {st[2] + 1} (offset {st[3]:02X}), pos {pos:X}, width {wd:X}, car_x {s16(w('car_x'))}")
            last = st
        tr = (m.rd(syms["tr_t"]), m.rd(syms["hz_pan"]), m.rd(syms["hz_act"]))
        if tr[1] and tr[1] != getattr(sys, "_pk", 0) and (tr[1] == 1 or tr[1] // 32 != getattr(sys, "_pk", 0) // 32):
            log.append(f"tick {ticks}: pan step {tr[1]} at pos {m.rd(syms['road_pos'] + 2) | m.rd(syms['road_pos'] + 3) << 8:X}")
        if tr[1] != getattr(sys, "_pk", 0) and tr[1] == 0 and getattr(sys, "_pk", 0):
            log.append(f"tick {ticks}: pan done at pos {m.rd(syms['road_pos'] + 2) | m.rd(syms['road_pos'] + 3) << 8:X}")
        sys._pk = tr[1]
        if tr[0] == 48 and not getattr(sys, "_mid", None):
            sys._mid = list(m.l2_pal)
        if (tr[0] in (1, 64, 96) or tr[1] in (1, 64, 128)) and tr != getattr(sys, "_tr", None):
            log.append(f"tick {ticks}: colour tick {tr[0]}, pan {tr[1]}, block shown {tr[2]}, front rows {m.rd(syms['hz_fg'])} back rows {m.rd(syms['hz_bg'])}")
            sys._tr = tr
        if st[0] == 0 and st[2] != 0:
            if m.rd(syms["tr_t"]) == 0 and m.rd(syms["hz_pan"]) == 0:
                break
    run(1)
print("\n".join(log))
if "tr_t" in syms:
    print("end: colour tick", m.rd(syms["tr_t"]), "pan", m.rd(syms["hz_pan"]), "block", m.rd(syms["hz_act"]), "horizon on", m.rd(syms["hz_on"]), "stage", m.rd(syms["stage"]) + 1)

# after the change: the horizon drawn from the second block matches the reference
import horizon, struct
DATB = open(DAT, "rb").read()
def dat_page(i): return DATB[16 + i * 0x2000:16 + (i + 1) * 0x2000]
d = dat_page(98 - 40)
st = m.rd(syms["stage"])
p, n = d[16 + 2 * st], d[17 + 2 * st]
block = b"".join(dat_page(p + k) for k in range(n))
while cpu.pc != syms["request_flip"]:
    run(1)
bank = m.rd(syms["back_bank"])
L2 = lambda x, y: m.ram[bank * 0x4000 + x * 256 + y]
sc = horizon.Scroll()
sc.h_scr = sum(m.rd(syms["hz_hscr"] + i) << (8 * i) for i in range(4))
sc.hb = s16(m.rd(syms["hz_hb"]) | m.rd(syms["hz_hb"] + 1) << 8)
ls = syms["LINE_SEL"]
road_top = next((y for y in range(224) if (m.rd(ls + 2 * y) & m.rd(ls + 2 * y + 1)) != 0xFF), 224)
act = m.rd(syms["hz_act"])
base = m.rd(syms["hz_ar"] + 8 * act + 7)
cols = [[None] * 256 for _ in range(320)]
horizon.render(cols, block, sc, road_top)
bad = tot = 0
for x in range(320):
    for y in range(16, 16 + road_top):
        e = L2(x, y)
        if cols[x][y] is not None:
            tot += 1
            if e != cols[x][y] - 128 + base: bad += 1
        elif e >= 128: bad += 1
print(f"horizon after the change: block {act}, colour base {base}, {tot} horizon pixels, {bad} wrong")

# colours: the new stage's at the end, and every channel between old and new halfway
pg = dat_page(st * 3 + 6)
def nxt(e):
    if e == 0: return 0
    if 1 <= e <= 16: o = 0x10 + 2 * (e - 1)
    elif 32 <= e <= 47: o = 0x30 + 2 * (e - 32)
    else: o = 0x50 + 2 * (e - 64)
    return pg[o] << 1 | pg[o + 1] & 1
ents = list(range(0, 17)) + list(range(32, 48)) + list(range(64, 128))
wrong = [e for e in ents if m.l2_pal[e] != nxt(e)]
print("colours after the change:", len(ents) - len(wrong), "of", len(ents), "right", wrong[:8])
mid = getattr(sys, "_mid", None)
if mid:
    def ch(v): return (v >> 6, (v >> 3) & 7, v & 7)
    out = [e for e in ents if any(not (min(a, c) <= b <= max(a, c)) for a, b, c in zip(ch(nxt(e)), ch(mid[e]), ch(nxt(e))))]
    blk = [e for e in ents if mid[e] == 0 and nxt(e) != 0]
    print("halfway: entries black but not black in the new stage:", blk[:8])
