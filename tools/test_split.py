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
        tr = (m.rd(syms["tr_t"]), m.rd(syms["hz_voff"])) if "tr_t" in syms else (0, 0)
        if tr[0] in (1, 32, 33, 64) and tr != getattr(sys, "_tr", None):
            log.append(f"tick {ticks}: change tick {tr[0]}, horizon down {tr[1]}, horizon on {m.rd(syms['hz_on'])}")
            sys._tr = tr
        if st[0] == 0 and st[2] != 0:
            if "tr_t" not in syms or (m.rd(syms["tr_t"]) == 0 and getattr(sys, "_tr", (0,))[0] != 0):
                break
    run(1)
print("\n".join(log))
if "tr_t" in syms:
    print("end: change tick", m.rd(syms["tr_t"]), "horizon down", m.rd(syms["hz_voff"]), "horizon on", m.rd(syms["hz_on"]))
