"""On-Next converter in z80sim: OUTRUN.ZIP only -> NEXTRUN.DAT built by the engine,
compared byte for byte with the PC converter's file."""
import sys, time
import z80sim

NEX, SYM, DAT, ZIP = sys.argv[1:5]
syms = {}
for line in open(SYM):
    p = line.split()
    if len(p) == 3 and p[1] == "EQU":
        syms[p[0]] = int(p[2].rstrip("H"), 16)
m = z80sim.Next()
cpu = z80sim.Z80(m)
z80sim.load_nex(m, cpu, NEX)
m.vfs.update({"NEXTRUN.NEX": open(NEX, "rb").read(), "OUTRUN.ZIP": open(ZIP, "rb").read()})
t0 = time.time()
n = 0
while cpu.pc != syms["main_loop"] and n < 2_000_000_000:
    cpu.step()
    cpu.count += 1
    n += 1
    if cpu.count % z80sim.IRQ_EVERY == 0:
        cpu.irq()
    if syms["ld_halt"] <= cpu.pc < syms["ld_halt"] + 2:
        a = m.rd(syms["msg_ptr"]) | m.rd(syms["msg_ptr"] + 1) << 8
        t = bytearray()
        while m.rd(a): t.append(m.rd(a)); a += 1
        print("halted:", t.decode(), "| inf_err", m.rd(syms["inf_err"]), "found", hex(m.rd(syms["zp_found"])), "pass", m.rd(syms["zp_pass"])); break
    if n % 20_000_000 == 0:
        print(f"{n // 1_000_000}M steps, {time.time() - t0:.0f}s, pc={cpu.pc:04X}", flush=True)
print(f"steps {n}, T-states ~{cpu.count}")
got = bytes(m.vfs.get("NEXTRUN.DAT", b""))
ref = open(DAT, "rb").read()
print("sizes", len(got), len(ref))
if got == ref:
    print("NEXTRUN.DAT identical")
else:
    bad = [k for k in range(54) if got[16 + k * 8192:16 + (k + 1) * 8192] != ref[16 + k * 8192:16 + (k + 1) * 8192]]
    print("header ok", got[:16] == ref[:16], "| differing pages", [40 + k for k in bad])
    if bad:
        k = bad[0]; g = got[16 + k * 8192:16 + (k + 1) * 8192]; r = ref[16 + k * 8192:16 + (k + 1) * 8192]
        d = [i for i in range(min(len(g), len(r))) if g[i] != r[i]]
        print("first page", 40 + k, "diffs", len(d), "at", [hex(i) for i in d[:12]])
        print(" got", g[d[0]:d[0] + 16].hex() if d else "", "\n ref", r[d[0]:d[0] + 16].hex() if d else "")
open("/tmp/next_dat.bin", "wb").write(got)
# the roadside scenery graphics (NEXTRUN.SPR), next to the reference DAT
import os
sref = open(os.path.join(os.path.dirname(DAT), "NEXTRUN.SPR"), "rb").read()
sgot = bytes(m.vfs.get("NEXTRUN.SPR", b""))
print("NEXTRUN.SPR sizes", len(sgot), len(sref), "identical" if sgot == sref else "DIFFERENT")
if sgot and sgot != sref:
    d = [i for i in range(min(len(sgot), len(sref))) if sgot[i] != sref[i]]
    print(" first diffs at", [hex(i) for i in d[:8]], "count", len(d))
    print(" got", sgot[d[0]:d[0] + 16].hex(), "\n ref", sref[d[0]:d[0] + 16].hex())
    open("/tmp/next_spr.bin", "wb").write(sgot)
