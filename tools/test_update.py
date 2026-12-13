"""Start-up checks in z80sim: missing data, offline play, and an online update."""
import re
import sys
import z80sim

NEX, SYM, DAT = sys.argv[1:4]
syms = {}
for line in open(SYM):
    p = line.split()
    if len(p) == 3 and p[1] == "EQU":
        syms[p[0]] = int(p[2].rstrip("H"), 16)
dat = open(DAT, "rb").read()
nex = open(NEX, "rb").read()


def machine(files, dot=None):
    m = z80sim.Next()
    cpu = z80sim.Z80(m)
    z80sim.load_nex(m, cpu, NEX)
    m.vfs.update(files)
    if dot:
        m.dot = dot
    return m, cpu


def run(cpu, m, n, stop=None):
    for _ in range(n):
        cpu.step()
        cpu.count += 1
        if cpu.count % z80sim.IRQ_EVERY == 0:
            cpu.irq()
        if stop and stop():
            return True
    return False


def band_text(m, bank=9):
    """Which columns of the bottom band have white pixels (a crude 'is there text')."""
    return sum(1 for x in range(320) for y in range(244, 251) if m.ram[bank * 0x4000 + x * 256 + y] == 0xFF)


# 1. no NEXTRUN.DAT: stops with a message
m, cpu = machine({"NEXTRUN.NEX": nex})
run(cpu, m, 3_000_000)
print("1 missing data: stopped at ld_halt" if syms["ld_halt"] <= cpu.pc < syms["ld_halt"] + 2 else f"1 FAIL pc={cpu.pc:04X}",
      f"| message pixels {band_text(m)} | commands {m.commands}")

# 2. offline: loads the data and reaches the game loop
m, cpu = machine({"NEXTRUN.NEX": nex, "NEXTRUN.DAT": dat})
reached = run(cpu, m, 60_000_000, stop=lambda: cpu.pc == syms["main_loop"])   # (includes looking for a Pi)
page = lambda p: m.ram[p * 0x2000:(p + 1) * 0x2000]
filepg = lambda k: dat[16 + k * 0x2000:16 + (k + 1) * 0x2000]
same = (all(page(40 + k) == filepg(k) for k in range(6)) and all(page(91 + k) == filepg(51 + k) for k in range(3))
        and all(page(46 + k) == filepg(6 + k) for k in range(3)))   # stage 1 loaded on demand into 46-48
parts = [all(page(40 + k) == filepg(k) for k in range(6)), all(page(91 + k) == filepg(51 + k) for k in range(3)),
         all(page(46 + k) == filepg(6 + k) for k in range(3))]
print(f"2 offline: reached game {reached}, data pages loaded correctly {same} {parts}")
reached = run(cpu, m, 3_000_000, stop=lambda: m.nr[0x12] == 14)
print(f"   first frame flipped to screen B: {reached}")

# 3. server has a newer build: prompt, Y, download, verify, swap, reset
newer = bytearray(nex)
ver = f"999999.99,releases/NextRun_999999.99.nex,{len(newer)},00000000\n"


def server(cmd):
    m3.files_seen = cmd
    mt = re.search(r"-u (\S+) -f (\S+)", cmd)
    url, out = mt.group(1), mt.group(2).upper()
    if url == "/?version":
        m3.vfs[out] = ver.encode()
    elif url.startswith("/?download=releases/NextRun_999999.99.nex&part="):
        p = int(url.rsplit("=", 1)[1])           # parts of 60928 bytes, as the worker cuts them
        part = bytes(newer[p * 60928:(p + 1) * 60928])
        if not part:
            return False
        m3.vfs[out] = part
    else:
        return False
    return True


m3, cpu = machine({"NEXTRUN.NEX": b"old engine", "NEXTRUN.DAT": dat}, dot=server)
run(cpu, m3, 6_000_000, stop=lambda: len(m3.commands) >= 1 and cpu.pc == syms["cu_key"])
print("3 newer build: waiting at the Y/N prompt" if cpu.pc == syms["cu_key"] else f"3 FAIL pc={cpu.pc:04X}")
m3.keys[0xDF] = 0x10                      # press Y
run(cpu, m3, 12_000_000, stop=lambda: getattr(m3, "reset_requested", False) or cpu.pc == syms["du_k1"])
m3.keys.clear()                          # let go of Y ...
run(cpu, m3, 300_000)
m3.keys[0x7F] = 1                        # ... then press any key
run(cpu, m3, 2_000_000, stop=lambda: getattr(m3, "reset_requested", False))
print(f"   commands: {m3.commands}")
print(f"   NEXTRUN.NEX replaced by the download: {m3.vfs.get('NEXTRUN.NEX') == bytes(newer)}, "
      f"old kept as NEXTRUN.OLD: {m3.vfs.get('NEXTRUN.OLD') == b'old engine'}, soft reset: {getattr(m3, 'reset_requested', False)}")
