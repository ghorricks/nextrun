#!/usr/bin/env python3
"""Decode OutRun (Mega Drive) sprite-set resources ($80 type) and render them.

Resource directory at ROM $11020: 8-byte entries  id.w, ptr.l, size.w  (id 0 ends)
Sprite set header:  type.b, ?.b, tileoff.w, ntiles.w, nframes-1.w, frameoff.w * nframes
Frame:  8-byte header, then two 16-entry word tables (normal, h-mirrored) of
        offsets (from frame start) to piece lists, index 0 = smallest, 15 = largest.
Piece list: w.w, h.w, npieces-1.w, then entries packed as
        [pad.w] { y.w, size.b, attr.b(hi tile bits), tile.w(low) , x.w } ...
        i.e. word stream: 0, y0, sz0, t0, x0/(next) ...  (see parse_list)
Tiles: 32-byte 4bpp, column-major inside each hardware sprite piece.
"""
import sys, struct, json, os
import numpy as np
from PIL import Image

ROM = open(sys.argv[1], 'rb').read()
OUT = sys.argv[2]
os.makedirs(OUT, exist_ok=True)

def W(a): return struct.unpack('>H', ROM[a:a + 2])[0]
def SW(a): return struct.unpack('>h', ROM[a:a + 2])[0]

def directory():
    a, res = 0x11020, {}
    while True:
        i, p, x = struct.unpack('>HIH', ROM[a:a + 8])
        if i == 0: return res
        res[i] = (p, x); a += 8

def palette(rid, res):
    if rid in res and res[rid][1] == 0x20:
        p = res[rid][0]
        cols = []
        for k in range(16):
            c = W(p + 2 * k)
            r, g, b = (c >> 1) & 7, (c >> 5) & 7, (c >> 9) & 7
            cols.append((r * 36, g * 36, b * 36))
        return np.array(cols, np.uint8), True
    return np.array([[i * 17] * 3 for i in range(16)], np.uint8), False

def tile(tbase, idx):
    b = np.frombuffer(ROM[tbase + idx * 32: tbase + idx * 32 + 32], np.uint8)
    if len(b) < 32: return np.zeros((8, 8), np.uint8)
    t = np.empty((8, 8), np.uint8)
    t[:, 0::2] = (b >> 4).reshape(8, 4)
    t[:, 1::2] = (b & 15).reshape(8, 4)
    return t

def parse_list(a):
    w, h, n = W(a), W(a + 2), W(a + 4)
    if w > 512 or h > 512 or n > 80: raise ValueError(f"bad list at {a:06X}: {w}x{h} n={n}")
    pieces = []
    p = a + 8  # skip pad word
    for k in range(n + 1):
        y = SW(p); sz = ROM[p + 2]; attr = ROM[p + 3]; t = W(p + 4); x = SW(p + 6)
        pieces.append(dict(x=x, y=y, size=sz, tile=t))
        p += 8
    return w, h, pieces

def render(tbase, w, h, pieces):
    if not pieces: return np.zeros((8, 8), np.uint8)
    ext = []
    for pc in pieces:
        cw, ch = ((pc['size'] >> 2) & 3) + 1, (pc['size'] & 3) + 1
        ext.append((pc['x'], pc['y'], pc['x'] + cw * 8, pc['y'] + ch * 8))
    x0 = min(e[0] for e in ext); y0 = min(e[1] for e in ext)
    x1 = max(e[2] for e in ext); y1 = max(e[3] for e in ext)
    if x1 - x0 > 512 or y1 - y0 > 512: return np.zeros((8, 8), np.uint8)
    img = np.zeros((y1 - y0, x1 - x0), np.uint8)
    for pc in pieces:
        cw, ch = ((pc['size'] >> 2) & 3) + 1, (pc['size'] & 3) + 1
        t = pc['tile']; hf = (t >> 11) & 1; vf = (t >> 12) & 1; ti = t & 0x7FF
        blk = np.zeros((ch * 8, cw * 8), np.uint8)
        k = 0
        for cx in range(cw):
            for cy in range(ch):
                blk[cy * 8:cy * 8 + 8, cx * 8:cx * 8 + 8] = tile(tbase, ti + k); k += 1
        if hf: blk = blk[:, ::-1]
        if vf: blk = blk[::-1, :]
        x, y = pc['x'] - x0, pc['y'] - y0
        reg = img[y:y + ch * 8, x:x + cw * 8]
        reg[blk != 0] = blk[blk != 0]
    return img

def main():
    res = directory()
    summary = {}
    for rid in sorted(res):
        p, size = res[rid]
        if ROM[p] not in (0x80,): continue
        toff, nt, nf = W(p + 2), W(p + 4), W(p + 6) + 1
        tbase = p + toff
        pal, haspal = palette(0x4100 | (rid & 0xFF), res) if rid >> 8 == 0x40 else palette(rid + 0x100, res)
        frames = []
        strips = []
        for f in range(nf):
            fs = p + W(p + 8 + 2 * f)
            offs = [W(fs + 8 + 2 * i) for i in range(16)]
            sizes = []
            row = []
            seen = set()
            for i in range(16):
                if offs[i] in seen: continue
                seen.add(offs[i])
                try: w, h, pcs = parse_list(fs + offs[i])
                except ValueError as e:
                    print(f"{rid:04X} frame {f}: {e}"); continue
                sizes.append((i, w, h, len(pcs)))
                row.append(render(tbase, w, h, pcs))
            frames.append(sizes)
            strips.append(row)
        # contact sheet: one row per frame, sizes left->right small..large
        pad = 4
        rows = []
        for row in strips:
            if not row: continue
            hgt = max(r.shape[0] for r in row)
            wid = sum(r.shape[1] + pad for r in row)
            canvas = np.full((hgt, wid), 255, np.uint16)
            xo = 0
            for r in row:
                canvas[hgt - r.shape[0]:, xo:xo + r.shape[1]] = r
                xo += r.shape[1] + pad
            rows.append(canvas)
        Wt = max(r.shape[1] for r in rows)
        Ht = sum(r.shape[0] + pad for r in rows)
        sheet = np.full((Ht, Wt), 255, np.uint16)
        yo = 0
        for r in rows:
            sheet[yo:yo + r.shape[0], :r.shape[1]] = r; yo += r.shape[0] + pad
        rgb = np.zeros(sheet.shape + (3,), np.uint8)
        rgb[:] = (40, 40, 60)          # transparent colour 0
        m = (sheet > 0) & (sheet < 16)
        rgb[m] = pal[sheet[m]]
        rgb[sheet == 255] = (255, 0, 255)  # separators
        Image.fromarray(rgb).resize((rgb.shape[1] * 2, rgb.shape[0] * 2), Image.NEAREST).save(f"{OUT}/spr_{rid:04X}.png")
        summary[f"{rid:04X}"] = dict(rom=f"{p:06X}", tiles=nt, frames=nf, palette=haspal,
                                     largest=[f[-1][1:3] for f in frames if f], steps=[len(f) for f in frames])
    json.dump(summary, open(f"{OUT}/sprites.json", 'w'), indent=1)
    for k, v in summary.items(): print(k, v)

main()
