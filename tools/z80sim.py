"""Minimal Z80 + Z80N subset interpreter for testing Next-Run's engine on a PC.

Covers the instructions the engine uses (plus the common ones around them),
Next MMU slots, NextRegs, Layer 2 / sprite / copper ports and IM2 interrupts.
Not cycle-accurate: an interrupt is raised every IRQ_EVERY instructions.
"""

IRQ_EVERY = 60000


class Next:
    def __init__(self):
        self.ram = bytearray(2 * 1024 * 1024)
        self.slots = [0xFF, 0xFF, 10, 11, 4, 5, 0, 1]     # 8K pages; 0xFF = ROM
        self.rom = bytearray(0x4000)
        self.nr = [0] * 256
        self.nr[0x01] = 0x33                              # core 3.03 (zxnDDMA present)
        self.nr_sel = 0
        self.dma = {"pend": None, "need": 0, "buf": [], "flags": 0, "rows": 1, "rowlen": 1,
                    "strb": 1, "fill": 0, "ext_b": 0, "b": 0, "dir_ab": True,
                    "stra": 1, "ext_a": 0, "a": 0, "trans": 0}
        self.dma_bytes = 0                               # bytes moved (for timing estimates)
        self.dma_t = 0                                   # estimated T: fill 3 a byte, copy 6
        self.l2_pal = [0] * 256
        self.spr_pal = [0] * 256
        self.pal_idx = 0
        self.pal_first = True
        self.copper = bytearray(2048)
        self.cop_idx = 0
        self.spr_pat = bytearray(16384)
        self.spr_attr = bytearray(128 * 5)
        self.spr_pat_idx = 0
        self.spr_attr_idx = 0
        self.keys = {}          # row-port high byte -> bits pressed mask
        self.vfs = {}           # virtual SD card: name -> bytes
        self.uart = None        # the Pi's serial line: an object with tx(byte) and rx (list)
        self.handles = {}
        self.commands = []
        self.dot = lambda cmd: False     # dot command handler (False = failed / offline)
        self.kempston = 0
        self.port123b = 0

    # --- memory
    def rd(self, a):
        s = self.slots[a >> 13]
        if s == 0xFF:
            return self.rom[a & 0x3FFF]
        return self.ram[s * 0x2000 + (a & 0x1FFF)]

    def wr(self, a, v):
        s = self.slots[a >> 13]
        if s == 0xFF:
            return
        self.ram[s * 0x2000 + (a & 0x1FFF)] = v & 0xFF

    # --- nextregs
    # --- zxnDMA / zxnDDMA: only what Next-Run uses (2D fill, physical port B address)
    DMA_FOLLOW = {0xDF: 1, 0xE3: 2, 0xE7: 2, 0xEB: 2, 0xEF: 2, 0xF3: 1, 0xF7: 1, 0xD7: 1,
                  0xDB: 1, 0xAD: 2, 0x1D: 2, 0x54: 1, 0x50: 1}

    def dma_write(self, v):
        d = self.dma
        if d["pend"] is not None:
            d["buf"].append(v)
            if len(d["buf"]) < d["need"]:
                return
            c, b = d["pend"], d["buf"]
            d["pend"] = None
            w = b[0] | (b[1] << 8) if len(b) > 1 else b[0]
            if c == 0xDF:
                if w & 0x10:
                    raise NotImplementedError("DMA X,Y mode")
                d["flags"] = w
            elif c == 0xE3: d["rowlen"] = w
            elif c == 0xE7: d["rows"] = w
            elif c == 0xEF: d["strb"] = w
            elif c == 0xEB: d["stra"] = w
            elif c == 0xD7: d["ext_a"] = w
            elif c == 0x1D: d["a"], d["dir_ab"] = w, True
            elif c == 0xF7: d["fill"] = w
            elif c == 0xF3: d["trans"] = w
            elif c == 0xDB: d["ext_b"] = w
            elif c == 0xAD: d["b"] = w
            return
        if v in self.DMA_FOLLOW:
            d["pend"], d["need"], d["buf"] = v, self.DMA_FOLLOW[v], []
        elif v == 0xC3:
            d.update(flags=0, rows=1, rowlen=1, strb=1, fill=0, ext_b=0, stra=1, ext_a=0, trans=0)
        elif v == 0x05:
            d["dir_ab"] = True
        elif v in (0x83, 0xCF, 0x14, 0x10, 0x82):
            pass
        elif v == 0x87:
            f = d["flags"]
            if f not in (0x0B, 0x03, 0x07):
                raise NotImplementedError(f"DMA flags {f:02X}")
            start = (d["ext_b"] << 16) | d["b"]
            src = (d["ext_a"] << 16) | d["a"]
            for r in range(max(1, d["rows"])):
                a = start + r * d["strb"]
                sa = src + r * d["stra"]
                for k in range(max(1, d["rowlen"])):
                    p = a + k - 0x40000
                    if not (9 * 0x4000 <= p < 19 * 0x4000 or 107 * 0x2000 <= p < 118 * 0x2000):
                        # Layer 2 banks 9-18 and the horizon rings (pages 107-117) only
                        raise RuntimeError(f"DMA write outside Layer 2: {a + k:06X}")
                    if f == 0x0B:
                        self.ram[p] = d["fill"]
                        self.dma_t += 3
                    else:
                        v = self.ram[sa + k - 0x40000]
                        if not (f & 0x04 and v == d["trans"]):
                            self.ram[p] = v
                        self.dma_t += 6
                    self.dma_bytes += 1
        else:
            raise NotImplementedError(f"DMA byte {v:02X}")

    def nextreg(self, r, v):
        self.nr[r] = v
        if 0x50 <= r <= 0x57:
            self.slots[r - 0x50] = v
        elif r == 0x40:
            self.pal_idx, self.pal_first = v, True
        elif r == 0x41:
            self._pal_write(v << 1 | (1 if v & 3 else 0))
        elif r == 0x44:
            if self.pal_first:
                self.pal_hi, self.pal_first = v, False
            else:
                self._pal_write(self.pal_hi << 1 | (v & 1))
                self.pal_first = True
        elif r == 0x02 and v & 1:
            self.reset_requested = True
        elif r == 0x60:
            self.copper[self.cop_idx & 0x7FF] = v
            self.cop_idx += 1
        elif r == 0x61:
            self.cop_idx = (self.cop_idx & 0x700) | v
        elif r == 0x62:
            self.cop_idx = ((v & 7) << 8) | (self.cop_idx & 0xFF)

    def _pal_write(self, v9):
        sel = (self.nr[0x43] >> 4) & 7
        (self.l2_pal if sel == 1 else self.spr_pal if sel == 2 else [0] * 256)[self.pal_idx & 0xFF] = v9
        if not self.nr[0x43] & 0x80:
            self.pal_idx = (self.pal_idx + 1) & 0xFF

    # --- ports
    def out(self, port, v):
        if port == 0x243B:
            self.nr_sel = v
        elif port == 0x253B:
            self.nextreg(self.nr_sel, v)
        elif port == 0x123B:
            self.port123b = v
        elif port & 0xFF == 0x6B:
            self.dma_write(v)
        elif port == 0x133B:
            if self.uart:
                self.uart.tx(v)
        elif port == 0x303B:
            self.spr_pat_idx = (v & 0x3F) * 256
            self.spr_attr_idx = (v & 0x7F) * 5
        elif port & 0xFF == 0x5B:
            self.spr_pat[self.spr_pat_idx & 0x3FFF] = v
            self.spr_pat_idx += 1
        elif port & 0xFF == 0x57:
            self.spr_attr[self.spr_attr_idx % 640] = v
            self.spr_attr_idx += 1
            # 4-byte sprites skip the 5th byte
            if self.spr_attr_idx % 5 == 4 and not (v & 0x40):
                self.spr_attr_idx += 1

    def inp(self, port):
        if port & 0xFF == 0xFE:
            hi, r = port >> 8, 0x1F
            for row, mask in self.keys.items():
                if not hi & (~row & 0xFF):
                    r &= ~mask
            return r | 0xE0
        if port & 0xFF == 0x1F:
            return self.kempston
        if port == 0x253B:
            if self.nr_sel in (0x1E, 0x1F):     # video line: one more each read of 1Fh
                if self.nr_sel == 0x1F:
                    self.fake_line = (getattr(self, "fake_line", 0) + 1) % 312
                    return self.fake_line & 0xFF
                return (getattr(self, "fake_line", 0) + 1) % 312 >> 8
            return self.nr[self.nr_sel] & 0xFF
        if port == 0x133B:                  # UART status: bit 0 a byte waiting
            return 1 if self.uart and self.uart.rx else 0
        if port == 0x143B:
            return self.uart.rx.pop(0) if self.uart and self.uart.rx else 0
        return 0xFF


P = [bin(i).count("1") % 2 == 0 for i in range(256)]


class Z80:
    def __init__(self, m):
        self.m = m
        self.a = self.f = self.b = self.c = self.d = self.e = self.h = self.l = 0
        self.a_ = self.f_ = 0
        self.ix = self.iy = self.sp = self.pc = 0
        self.i = 0
        self.iff = False
        self.im = 0
        self.count = 0
        self.halted = False

    # register pairs
    def hl(self): return self.h << 8 | self.l
    def de(self): return self.d << 8 | self.e
    def bc(self): return self.b << 8 | self.c
    def set_hl(self, v): self.h, self.l = (v >> 8) & 0xFF, v & 0xFF
    def set_de(self, v): self.d, self.e = (v >> 8) & 0xFF, v & 0xFF
    def set_bc(self, v): self.b, self.c = (v >> 8) & 0xFF, v & 0xFF

    def fetch(self):
        v = self.m.rd(self.pc)
        self.pc = (self.pc + 1) & 0xFFFF
        return v

    def fetch16(self):
        lo = self.fetch()
        return lo | self.fetch() << 8

    def rd16(self, a): return self.m.rd(a) | self.m.rd((a + 1) & 0xFFFF) << 8

    def wr16(self, a, v):
        self.m.wr(a, v & 0xFF)
        self.m.wr((a + 1) & 0xFFFF, v >> 8)

    def push(self, v):
        self.sp = (self.sp - 2) & 0xFFFF
        self.wr16(self.sp, v)

    def pop(self):
        v = self.rd16(self.sp)
        self.sp = (self.sp + 2) & 0xFFFF
        return v

    # flags: S Z - H - PV N C  (bits 7 6 4 2 1 0)
    def szp(self, v):
        return (v & 0x80) | (0x40 if v == 0 else 0) | (4 if P[v] else 0)

    def add8(self, v, carry=0):
        a = self.a
        r = a + v + carry
        f = (r & 0x80) | (0x40 if r & 0xFF == 0 else 0) | (0x10 if (a & 0xF) + (v & 0xF) + carry > 0xF else 0)
        if (~(a ^ v) & (a ^ r)) & 0x80:
            f |= 4
        if r > 0xFF:
            f |= 1
        self.a, self.f = r & 0xFF, f

    def sub8(self, v, carry=0, store=True):
        a = self.a
        r = a - v - carry
        f = 2 | (r & 0x80) | (0x40 if r & 0xFF == 0 else 0) | (0x10 if (a & 0xF) - (v & 0xF) - carry < 0 else 0)
        if ((a ^ v) & (a ^ r)) & 0x80:
            f |= 4
        if r < 0:
            f |= 1
        self.f = f
        if store:
            self.a = r & 0xFF

    def logic(self, r, h=0):
        self.a = r & 0xFF
        self.f = self.szp(self.a) | h

    def inc8(self, v):
        r = (v + 1) & 0xFF
        self.f = (self.f & 1) | (r & 0x80) | (0x40 if r == 0 else 0) | (0x10 if v & 0xF == 0xF else 0) | (4 if v == 0x7F else 0)
        return r

    def dec8(self, v):
        r = (v - 1) & 0xFF
        self.f = (self.f & 1) | 2 | (r & 0x80) | (0x40 if r == 0 else 0) | (0x10 if v & 0xF == 0 else 0) | (4 if v == 0x80 else 0)
        return r

    def cond(self, y):
        f = self.f
        return [not f & 0x40, f & 0x40, not f & 1, f & 1, not f & 4, f & 4, not f & 0x80, f & 0x80][y]

    # 8-bit register access by index (6 = (HL) or (IX+d))
    def r8(self, i, ixd=None):
        if i == 6:
            return self.m.rd(ixd if ixd is not None else self.hl())
        return [self.b, self.c, self.d, self.e, self.h, self.l, None, self.a][i]

    def w8(self, i, v, ixd=None):
        v &= 0xFF
        if i == 0: self.b = v
        elif i == 1: self.c = v
        elif i == 2: self.d = v
        elif i == 3: self.e = v
        elif i == 4: self.h = v
        elif i == 5: self.l = v
        elif i == 6: self.m.wr(ixd if ixd is not None else self.hl(), v)
        else: self.a = v

    def rp(self, p):
        return [self.bc, self.de, self.hl, lambda: self.sp][p]()

    def set_rp(self, p, v):
        v &= 0xFFFF
        if p == 0: self.set_bc(v)
        elif p == 1: self.set_de(v)
        elif p == 2: self.set_hl(v)
        else: self.sp = v

    def irq(self):
        if not self.iff:
            return
        self.iff = False
        self.halted = False
        self.push(self.pc)
        if self.im == 2:
            self.pc = self.rd16((self.i << 8) | 0xFF)
        else:
            self.pc = 0x38

    def run(self, n):
        for _ in range(n):
            self.step()
            self.count += 1
            if self.count % IRQ_EVERY == 0:
                self.irq()

    def alu(self, op, v):
        if op == 0: self.add8(v)
        elif op == 1: self.add8(v, self.f & 1)
        elif op == 2: self.sub8(v)
        elif op == 3: self.sub8(v, self.f & 1)
        elif op == 4: self.logic(self.a & v, 0x10)
        elif op == 5: self.logic(self.a ^ v)
        elif op == 6: self.logic(self.a | v)
        else: self.sub8(v, 0, False)

    def esx(self):
        """esxDOS / NextZXOS calls through RST 8 (ROM paged in): a small virtual SD card."""
        m = self.m
        ret = self.pop()
        func = m.rd(ret)
        self.pc = (ret + 1) & 0xFFFF
        vfs = m.vfs

        def cstr(a):
            s = bytearray()
            while m.rd(a) not in (0, 13):
                s.append(m.rd(a))
                a += 1
            return s.decode()
        ok = True
        if func == 0x9A:                                  # F_OPEN
            name = cstr(self.ix).upper()
            if self.b & 1 and name in vfs:
                h = max(m.handles, default=0) + 1
                m.handles[h] = [name, 0]
                self.a = h
            elif self.b & 0x0C:                           # 0Ch create/truncate, 04h create new, 08h open always
                if (self.b & 0x0C) == 0x0C or name not in vfs:
                    vfs[name] = bytearray()
                h = max(m.handles, default=0) + 1
                m.handles[h] = [name, 0]
                self.a = h
            else:
                ok = False
        elif func == 0x9D:                                # F_READ
            hd = m.handles.get(self.a)
            if not hd:
                ok = False
            else:
                data = vfs[hd[0]]
                n = min(self.bc(), len(data) - hd[1])
                for i in range(n):
                    m.wr(self.ix + i, data[hd[1] + i])
                hd[1] += n
                self.set_bc(n)
        elif func == 0x9E:                                # F_WRITE
            hd = m.handles.get(self.a)
            if not hd:
                ok = False
            else:
                data = vfs[hd[0]]
                if not isinstance(data, bytearray):
                    data = vfs[hd[0]] = bytearray(data)
                n = self.bc()
                chunk = bytes(m.rd(self.ix + i) for i in range(n))
                data[hd[1]:hd[1] + n] = chunk
                hd[1] += n
        elif func == 0x9F:                                # F_SEEK (BCDE, IXL = 0 absolute)
            hd = m.handles.get(self.a)
            if not hd or (self.ix & 0xFF) != 0:          # IXL = mode (0 = from the start)
                ok = False
            else:
                hd[1] = (self.bc() << 16) | self.de()
        elif func == 0x9B:                                # F_CLOSE
            m.handles.pop(self.a, None)
        elif func == 0xAD:                                # F_UNLINK
            ok = vfs.pop(cstr(self.ix).upper(), None) is not None
        elif func == 0xB0:                                # F_RENAME
            a, b = cstr(self.ix).upper(), cstr(self.de()).upper()
            if a in vfs and b not in vfs:
                vfs[b] = vfs.pop(a)
            else:
                ok = False
        elif func == 0x8F:                                # M_EXECCMD
            cmd = cstr(self.ix)
            m.commands.append(cmd)
            ok = m.dot(cmd)
        else:
            raise NotImplementedError(f"esxDOS call {func:02X}")
        self.f = (self.f & ~1) | (0 if ok else 1)

    def step(self):
        if self.halted:
            return
        if self.pc == 0x0008 and self.m.slots[0] == 0xFF:
            return self.esx()
        op = self.fetch()
        x, y, z = op >> 6, (op >> 3) & 7, op & 7
        if op == 0xDD or op == 0xFD:
            return self.index_op(op)
        if op == 0xCB:
            return self.cb_op(None)
        if op == 0xED:
            return self.ed_op()
        if x == 1:
            if op == 0x76:
                self.halted = True
                return
            self.w8(y, self.r8(z))
            return
        if x == 2:
            self.alu(y, self.r8(z))
            return
        if x == 0:
            if z == 0:
                if y == 0: return
                if y == 1:
                    self.a, self.a_ = self.a_, self.a
                    self.f, self.f_ = self.f_, self.f
                    return
                d = self.fetch()
                d = d - 256 if d > 127 else d
                if y == 2:
                    self.b = (self.b - 1) & 0xFF
                    if self.b:
                        self.pc = (self.pc + d) & 0xFFFF
                    return
                if y == 3 or self.cond(y - 4):
                    self.pc = (self.pc + d) & 0xFFFF
                return
            if z == 1:
                p = y >> 1
                if y & 1 == 0:
                    self.set_rp(p, self.fetch16())
                else:
                    a, b = self.hl(), self.rp(p)
                    r = a + b
                    self.f = (self.f & 0xC4) | (0x10 if (a & 0xFFF) + (b & 0xFFF) > 0xFFF else 0) | (1 if r > 0xFFFF else 0)
                    self.set_hl(r)
                return
            if z == 2:
                if y == 0: self.m.wr(self.bc(), self.a)
                elif y == 1: self.a = self.m.rd(self.bc())
                elif y == 2: self.m.wr(self.de(), self.a)
                elif y == 3: self.a = self.m.rd(self.de())
                elif y == 4: self.wr16(self.fetch16(), self.hl())
                elif y == 5: self.set_hl(self.rd16(self.fetch16()))
                elif y == 6: self.m.wr(self.fetch16(), self.a)
                else: self.a = self.m.rd(self.fetch16())
                return
            if z == 3:
                p = y >> 1
                self.set_rp(p, self.rp(p) + (1 if y & 1 == 0 else -1))
                return
            if z == 4:
                self.w8(y, self.inc8(self.r8(y)))
                return
            if z == 5:
                self.w8(y, self.dec8(self.r8(y)))
                return
            if z == 6:
                self.w8(y, self.fetch())
                return
            # z == 7: rotates / misc
            a = self.a
            if y == 0:
                c = a >> 7
                self.a = ((a << 1) | c) & 0xFF
                self.f = (self.f & 0xC4) | c
            elif y == 1:
                c = a & 1
                self.a = (a >> 1) | (c << 7)
                self.f = (self.f & 0xC4) | c
            elif y == 2:
                c = a >> 7
                self.a = ((a << 1) | (self.f & 1)) & 0xFF
                self.f = (self.f & 0xC4) | c
            elif y == 3:
                c = a & 1
                self.a = (a >> 1) | ((self.f & 1) << 7)
                self.f = (self.f & 0xC4) | c
            elif y == 5:
                self.a = (~a) & 0xFF
                self.f |= 0x12
            elif y == 6:
                self.f = (self.f & 0xC4) | 1
            elif y == 7:
                self.f = (self.f & 0xC4) | (0 if self.f & 1 else 1)
            elif y == 4:                   # DAA
                a, f = self.a, self.f
                n, c, h = f & 0x02, f & 0x01, f & 0x10
                corr, nc = 0, 0
                if h or (a & 0x0F) > 9: corr |= 0x06
                if c or a > 0x99: corr |= 0x60; nc = 1
                r = (a - corr) & 0xFF if n else (a + corr) & 0xFF
                nh = ((a & 0x0F) < 6 if h else 0) if n else ((a & 0x0F) > 9)
                f = (0x80 if r & 0x80 else 0) | (0x40 if r == 0 else 0) | (0x10 if nh else 0) | n | nc
                if bin(r).count("1") % 2 == 0: f |= 0x04
                self.a, self.f = r, f
            else:
                raise NotImplementedError(f"op 00 {y} 7")
            return
        # x == 3
        if z == 0:
            if self.cond(y):
                self.pc = self.pop()
            return
        if z == 1:
            if y & 1 == 0:
                v = self.pop()
                p = y >> 1
                if p == 3:
                    self.a, self.f = v >> 8, v & 0xFF
                else:
                    self.set_rp(p, v)
                return
            if y == 1: self.pc = self.pop(); return
            if y == 3:
                alt = getattr(self, "alt", (0, 0, 0, 0, 0, 0))
                self.alt = (self.b, self.c, self.d, self.e, self.h, self.l)
                self.b, self.c, self.d, self.e, self.h, self.l = alt
                return
            if y == 5: self.pc = self.hl(); return
            self.sp = self.hl()
            return
        if z == 2:
            a = self.fetch16()
            if self.cond(y):
                self.pc = a
            return
        if z == 3:
            if y == 0: self.pc = self.fetch16(); return
            if y == 2: self.m.out((self.a << 8) | self.fetch(), self.a); return
            if y == 3: self.a = self.m.inp((self.a << 8) | self.fetch()); return
            if y == 4:
                v = self.rd16(self.sp)
                self.wr16(self.sp, self.hl())
                self.set_hl(v)
                return
            if y == 5:
                h, l = self.h, self.l
                self.h, self.l = self.d, self.e
                self.d, self.e = h, l
                return
            if y == 6: self.iff = False; return
            if y == 7: self.iff = True; return
        if z == 4:
            a = self.fetch16()
            if self.cond(y):
                self.push(self.pc)
                self.pc = a
            return
        if z == 5:
            if y & 1 == 0:
                p = y >> 1
                self.push((self.a << 8 | self.f) if p == 3 else self.rp(p))
                return
            if y == 1:
                a = self.fetch16()
                self.push(self.pc)
                self.pc = a
                return
        if z == 6:
            self.alu(y, self.fetch())
            return
        if z == 7:
            self.push(self.pc)
            self.pc = y * 8
            return
        raise NotImplementedError(f"op {op:02X} at {self.pc - 1:04X}")

    def cb_op(self, ixd):
        if ixd is not None:
            addr = ixd
            op = self.fetch()
        else:
            op = self.fetch()
            addr = None
        x, y, z = op >> 6, (op >> 3) & 7, op & 7
        v = self.m.rd(addr) if addr is not None else self.r8(z)
        if x == 1:
            self.f = (self.f & 1) | 0x10 | (0 if v & (1 << y) else 0x44) | (0x80 if y == 7 and v & 0x80 else 0)
            return
        if x == 2:
            r = v & ~(1 << y)
        elif x == 3:
            r = v | (1 << y)
        else:
            c = self.f & 1
            if y == 0: nc, r = v >> 7, (v << 1 | v >> 7)
            elif y == 1: nc, r = v & 1, (v >> 1 | (v & 1) << 7)
            elif y == 2: nc, r = v >> 7, (v << 1 | c)
            elif y == 3: nc, r = v & 1, (v >> 1 | c << 7)
            elif y == 4: nc, r = v >> 7, v << 1
            elif y == 5: nc, r = v & 1, (v >> 1 | (v & 0x80))
            elif y == 7: nc, r = v & 1, v >> 1
            else: nc, r = v >> 7, (v << 1 | 1)
            r &= 0xFF
            self.f = self.szp(r) | nc
        if addr is not None:
            self.m.wr(addr, r)
        else:
            self.w8(z, r)

    def ed_op(self):
        op = self.fetch()
        if op == 0x91:
            r, v = self.fetch(), self.fetch()
            self.m.nextreg(r, v)
            return
        if op == 0x92:
            self.m.nextreg(self.fetch(), self.a)
            return
        if op == 0x90:                      # OUTINB: out (c), (hl); hl + 1
            self.m.out(self.bc(), self.m.rd(self.hl()))
            self.set_hl((self.hl() + 1) & 0xFFFF)
            return
        if op == 0x30:
            self.set_de(self.d * self.e)
            return
        x, y, z = op >> 6, (op >> 3) & 7, op & 7
        if x == 1:
            if z == 0:
                v = self.m.inp(self.bc())
                if y != 6:
                    self.w8(y, v)
                self.f = (self.f & 1) | self.szp(v)
                return
            if z == 1:
                self.m.out(self.bc(), 0 if y == 6 else self.r8(y))
                return
            if z == 2:
                hl, v, c = self.hl(), self.rp(y >> 1), self.f & 1
                if y & 1 == 0:    # SBC
                    r = hl - v - c
                    f = 2 | (0x10 if (hl & 0xFFF) - (v & 0xFFF) - c < 0 else 0) | (1 if r < 0 else 0)
                    if ((hl ^ v) & (hl ^ r)) & 0x8000:
                        f |= 4
                else:             # ADC
                    r = hl + v + c
                    f = (0x10 if (hl & 0xFFF) + (v & 0xFFF) + c > 0xFFF else 0) | (1 if r > 0xFFFF else 0)
                    if (~(hl ^ v) & (hl ^ r)) & 0x8000:
                        f |= 4
                r &= 0xFFFF
                f |= (0x80 if r & 0x8000 else 0) | (0x40 if r == 0 else 0)
                self.f = f
                self.set_hl(r)
                return
            if z == 3:
                a = self.fetch16()
                if y & 1 == 0:
                    self.wr16(a, self.rp(y >> 1))
                else:
                    self.set_rp(y >> 1, self.rd16(a))
                return
            if z == 4:
                v = self.a
                self.a = 0
                self.sub8(v)
                return
            if z == 5:
                self.pc = self.pop()
                self.iff = True
                return
            if z == 6:
                self.im = [0, 0, 1, 2, 0, 0, 1, 2][y]
                return
            if z == 7:
                if y == 0: self.i = self.a
                if y in (2, 3):            # LD A,I / LD A,R: P/V = IFF2
                    self.a = getattr(self, "i", 0) & 0xFF if y == 2 else (self.count & 0x7F)
                    f = self.f & 0x01
                    if self.a & 0x80: f |= 0x80
                    if self.a == 0: f |= 0x40
                    if self.iff: f |= 0x04
                    self.f = f
                return
        if op == 0xA0:            # LDI
            self.m.wr(self.de(), self.m.rd(self.hl()))
            self.set_hl((self.hl() + 1) & 0xFFFF)
            self.set_de((self.de() + 1) & 0xFFFF)
            self.set_bc((self.bc() - 1) & 0xFFFF)
            self.f = (self.f & 0xC1) | (0x04 if self.bc() else 0)
            return
        if op == 0xB0:            # LDIR
            while True:
                self.m.wr(self.de(), self.m.rd(self.hl()))
                self.set_hl(self.hl() + 1)
                self.set_de(self.de() + 1)
                self.set_bc(self.bc() - 1)
                if self.bc() == 0:
                    break
            self.f &= 0xC1
            return
        if op == 0xB3:            # OTIR
            while True:
                v = self.m.rd(self.hl())
                self.b = (self.b - 1) & 0xFF
                self.m.out(self.bc(), v)
                self.set_hl(self.hl() + 1)
                if self.b == 0:
                    break
            self.f = (self.f & 0x01) | 0x42
            return
        raise NotImplementedError(f"ED {op:02X} at {self.pc - 2:04X}")

    def index_op(self, prefix):
        op = self.fetch()
        reg = "ix" if prefix == 0xDD else "iy"
        get = lambda: getattr(self, reg)
        put = lambda v: setattr(self, reg, v & 0xFFFF)

        def disp():
            d = self.fetch()
            return (get() + (d - 256 if d > 127 else d)) & 0xFFFF

        if op == 0x21: put(self.fetch16()); return
        if op == 0x2A: put(self.rd16(self.fetch16())); return
        if op == 0x22: self.wr16(self.fetch16(), get()); return
        if op == 0x23: put(get() + 1); return
        if op == 0x2B: put(get() - 1); return
        if op == 0xE5: self.push(get()); return
        if op == 0xE1: put(self.pop()); return
        if op == 0xE9: self.pc = get(); return
        if op == 0x09 or op == 0x19 or op == 0x29 or op == 0x39:
            a = get()
            b = {0x09: self.bc(), 0x19: self.de(), 0x29: a, 0x39: self.sp}[op]
            r = a + b
            self.f = (self.f & 0xC4) | (1 if r > 0xFFFF else 0)
            put(r)
            return
        if op == 0x36:
            a = disp()
            self.m.wr(a, self.fetch())
            return
        if op == 0xCB:
            a = disp()
            return self.cb_op(a)
        x, y, z = op >> 6, (op >> 3) & 7, op & 7
        if x == 1 and z == 6 and y != 6:
            self.w8(y, self.m.rd(disp()))
            return
        if x == 1 and y == 6 and z != 6:
            a = disp()
            self.m.wr(a, self.r8(z))
            return
        if x == 2 and z == 6:
            self.alu(y, self.m.rd(disp()))
            return
        if op == 0x34:
            a = disp(); self.m.wr(a, self.inc8(self.m.rd(a))); return
        if op == 0x35:
            a = disp(); self.m.wr(a, self.dec8(self.m.rd(a))); return
        # undocumented: the op on IXH / IXL (or IYH / IYL) in place of H / L
        if op not in (0xEB, 0xD9) and op not in (0xCB, 0xED, 0xDD, 0xFD):
            h, l = self.h, self.l
            v = get()
            self.h, self.l = v >> 8, v & 0xFF
            self.pc = (self.pc - 1) & 0xFFFF
            self.step()
            put(self.h << 8 | self.l)
            self.h, self.l = h, l
            return
        raise NotImplementedError(f"{prefix:02X} {op:02X} at {self.pc - 2:04X}")


def load_nex(m, cpu, path):
    data = open(path, "rb").read()
    hdr = data[:512]
    order = [5, 2, 0, 1, 3, 4] + list(range(6, 112))
    off = 512
    for b in order:
        if hdr[18 + b]:
            m.ram[b * 0x4000:(b + 1) * 0x4000] = data[off:off + 0x4000]
            off += 0x4000
    cpu.sp = hdr[12] | hdr[13] << 8
    cpu.pc = hdr[14] | hdr[15] << 8
    eb = hdr[139]
    m.slots[6], m.slots[7] = eb * 2, eb * 2 + 1
