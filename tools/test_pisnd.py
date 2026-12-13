"""Pi sound in z80sim with a stand-in NextPi: first run installs (upload checked byte
for byte), a later run finds it on the card; then racing sends engine data and music."""
import sys
import z80sim
from fakepi import FakePi

NEX, SYM, DAT, ARM = sys.argv[1:5]
syms = {l.split()[0]: int(l.split()[2].rstrip("H"), 16) for l in open(SYM)
        if len(l.split()) == 3 and l.split()[1] == "EQU"}
dat = open(DAT, "rb").read()
dirpg = dat[16 + 58 * 8192: 16 + 59 * 8192]        # the directory page (file page 58)
sidx = dirpg[0x60]                                  # the sound ROMs' first file page
snd = dat[16 + sidx * 8192: 16 + (sidx + 28) * 8192]
arm = open(ARM, "rb").read()


def boot(pi):
    m = z80sim.Next(); cpu = z80sim.Z80(m); z80sim.load_nex(m, cpu, NEX)
    m.vfs["NEXTRUN.DAT"] = dat
    m.uart = pi
    n = 0
    while cpu.pc != syms["main_loop"]:
        cpu.step(); cpu.count += 1; n += 1
        if cpu.count % z80sim.IRQ_EVERY == 0: cpu.irq()
        if n > 60_000_000:
            print("did not reach the game"); break
    return m, cpu, n

pi = FakePi(arm, snd, persistent=True)
m, cpu, n = boot(pi)
print("first run: %.1fM instructions to the game, pi_on %d, uploaded nrsound %s snd.bin %s, on the card %s" % (
    n / 1e6, m.rd(syms["pi_on"]), "/ram/nr/nrsound" in pi.files, pi.files.get("/ram/nr/snd.bin") == snd,
    "/opt/nextrun/v1" in pi.files))
print("  shell lines:", [l[:40] for l in pi.log])

pi2 = FakePi(arm, snd, installed="/opt/nextrun")
m, cpu, n = boot(pi2)
print("second run: %.1fM instructions, pi_on %d, shell lines %s" % (n / 1e6, m.rd(syms["pi_on"]), [l[:40] for l in pi2.log]))

# race: accelerate, ask for tune 1 (as the menu would), check what nrsound gets
m.wr(syms["ay_req"], 1); m.keys[0xFB] = 1
v = 0
while v < 150:
    cpu.step(); cpu.count += 1
    if cpu.count % z80sim.IRQ_EVERY == 0: cpu.irq(); v += 1
eng = [c for c in pi2.cmds if c[0] == 2]
mus = [c for c in pi2.cmds if c[0] == 1]
print("racing 3s: %d engine packets, pitch first %d last %d (speed %d, gear %d), sound commands %s" % (
    len(eng), eng[0][1] * 256 + eng[0][2], eng[-1][1] * 256 + eng[-1][2], m.rd(syms["speed"]), m.rd(syms["gear"]),
    [hex(c[1]) for c in mus]))
