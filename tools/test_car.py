"""Car sprite checks in z80sim (structure only): patterns and palettes loaded from
NEXTRUN.DAT, sprite count and placement, mirroring when steering left, brake palette."""
import sys
import z80sim

NEX, SYM, DAT = sys.argv[1:4]
syms = {}
for line in open(SYM):
    p = line.split()
    if len(p) == 3 and p[1] == "EQU":
        syms[p[0]] = int(p[2].rstrip("H"), 16)
dat = open(DAT, "rb").read()
m = z80sim.Next()
cpu = z80sim.Z80(m)
z80sim.load_nex(m, cpu, NEX)
m.vfs["NEXTRUN.DAT"] = dat


def page(n):
    k = n - 40
    return dat[16 + k * 0x2000:16 + (k + 1) * 0x2000]


def run(n):
    for _ in range(n):
        cpu.step()
        cpu.count += 1
        if cpu.count % z80sim.IRQ_EVERY == 0:
            cpu.irq()


def sprites():
    out = []
    for s in range(40):
        a = m.spr_attr[s * 5:s * 5 + 5]
        if a[3] & 0x80:
            out.append(dict(x=a[0] | (a[2] & 1) << 8, y=a[1], pal=a[2] >> 4, mirror=bool(a[2] & 8),
                            pat=((a[3] & 0x3F) << 1) | (a[4] >> 6 & 1)))
    return out


m.keys[0xFB] = 1                     # accelerate
run(8_000_000)
info = page(94)
npat = info[0x2F0]
pats = page(91) + page(92) + page(93)
incl = m.rd(syms["car_incl"])
def src(p, n): return pats[p * 128:(p + n) * 128]
p0 = info[0x150]                                   # first passenger pattern in the file
want = b"".join(src(info[0x100 + (t * 3 + incl) * 8], 18) for t in range(3)) + src(p0, npat - p0)
print("patterns loaded match NEXTRUN.DAT:", bytes(m.spr_pat[:len(want)]) == want, f"(slope {incl}, {npat} in the file)")
pal_ok = all(m.spr_pal[k] == (info[k * 2] << 1 | (info[k * 2 + 1] & 1)) for k in range(96))
print("sprite palettes match:", pal_ok)
sp = sprites()
print("visible sprites:", len(sp), "car tiles:", sum(1 for s in sp if s["pal"] < 4), "passenger tiles:", sum(1 for s in sp if s["pal"] >= 4))
car = [s for s in sp if s["pal"] < 4]
print("car box x %d-%d, y %d-%d (screen 320x256, arcade bottom line 221 = row 237)" %
      (min(s["x"] for s in car), max(s["x"] for s in car) + 16, min(s["y"] for s in car), max(s["y"] for s in car) + 16))
print("speed", m.rd(syms["speed"]) | m.rd(syms["speed"] + 1) << 8)
m.keys[0xDF] = 2                     # hold O: steer left
run(1_500_000)
sp = sprites()
car = [s for s in sp if s["pal"] < 4]
print("steering left: mirrored", all(s["mirror"] for s in car), "first pattern", min(s["pat"] for s in car), "(level frames start at 0/18/36)")
m.keys.pop(0xDF)
m.keys[0xFD] = 1                     # brake
run(600_000)
sp = sprites()
print("braking: car palettes", sorted({s["pal"] for s in sp if s["pal"] < 4}), "(2-3 = brake lights on)")
