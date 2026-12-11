"""Arcade ticks per second at 50Hz and 60Hz video (should be 30 either way)."""
import sys, z80sim
NEX, SYM, DAT = sys.argv[1:4]
syms = {l.split()[0]: int(l.split()[2].rstrip("H"), 16) for l in open(SYM) if len(l.split()) == 3 and l.split()[1] == "EQU"}
for hz, nr5 in ((50, 0), (60, 4)):
    m = z80sim.Next(); cpu = z80sim.Z80(m); z80sim.load_nex(m, cpu, NEX)
    m.nr[5] = nr5
    m.vfs.update({"NEXTRUN.DAT": open(DAT, "rb").read()})
    m.keys[0xFB] = 1                         # Q: accelerate
    while cpu.pc != syms["main_loop"]:
        cpu.step(); cpu.count += 1
        if cpu.count % z80sim.IRQ_EVERY == 0: cpu.irq()
    ticks, irqs = 0, 0
    while irqs < hz * 4:                     # 4 seconds of vblanks
        if cpu.pc == syms["physics"]: ticks += 1
        cpu.step(); cpu.count += 1
        if cpu.count % z80sim.IRQ_EVERY == 0: cpu.irq(); irqs += 1
    print(f"{hz}Hz: {ticks} ticks in 4 s = {ticks / 4:.1f} per second")
