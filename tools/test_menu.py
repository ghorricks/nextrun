"""BREAK menu: opens on CAPS SHIFT + SPACE, pauses, changes a setting, writes NEXTRUN.CFG,
resumes. Usage: test_menu.py NEX SYM DAT"""
import sys, z80sim
NEX, SYM, DAT = sys.argv[1:4]
syms = {l.split()[0]: int(l.split()[2].rstrip("H"), 16) for l in open(SYM) if len(l.split()) == 3 and l.split()[1] == "EQU"}
m = z80sim.Next(); cpu = z80sim.Z80(m); z80sim.load_nex(m, cpu, NEX)
m.vfs.update({"NEXTRUN.DAT": open(DAT, "rb").read()})


def run(until, limit=30_000_000):
    for _ in range(limit):
        cpu.step(); cpu.count += 1
        if cpu.count % z80sim.IRQ_EVERY == 0:
            cpu.irq()
        if until():
            return True
    return False


v8 = lambda n: m.rd(syms[n])
assert run(lambda: cpu.pc == syms["main_loop"]), "no game"
print("fps_on", v8("fps_on"), "lock_n", v8("lock_n"), "hz_user", v8("hz_user"))
ticks_before = [0]
# BREAK
m.keys[0xFE] = 1; m.keys[0x7F] = 1
assert run(lambda: cpu.pc == syms["menu_main"]), "menu did not open"
print("menu opened")
# the game must not tick while the menu is up
ticks = [0]
def in_menu_key():
    if cpu.pc == syms["physics"]:
        ticks[0] += 1
    return cpu.pc == syms["mk_w"]
m.keys.clear()
assert run(in_menu_key), "menu not waiting for a key"
seq = [(0xFD, 1), (0xDF, 1), (0xFD, 1), (0xDF, 1), (0xBF, 1)]   # down, P (FPS off), down, P (lock 2), ENTER on lock = forward again (3)
for row, bit in seq:
    m.keys[row] = bit
    assert run(lambda: cpu.pc == syms["mn_release"] or (cpu.pc == syms["physics"] and ticks.__setitem__(0, ticks[0] + 1))), "key not taken"
    m.keys.clear()
    assert run(in_menu_key, 5_000_000), "menu stuck"
print("after keys: fps_on", v8("fps_on"), "lock_n", v8("lock_n"), "ticks while paused", ticks[0])
m.keys[0xFE] = 1; m.keys[0x7F] = 1
assert run(lambda: cpu.pc == syms["mn_release"]), "BREAK not taken"
m.keys.clear()
assert run(lambda: cpu.pc == syms["main_loop"]), "did not resume"
cfg = m.vfs.get("NEXTRUN.CFG")
print("NEXTRUN.CFG:", None if cfg is None else (len(cfg), bytes(cfg[:9])))
assert run(lambda: cpu.pc == syms["physics"]), "no ticks after resume"
print("resumed and ticking; fps_on", v8("fps_on"), "lock_n", v8("lock_n"))
