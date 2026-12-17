#!/usr/bin/env python3
"""Decode $81-type streamed sprite sets (traffic cars, player car...).
Frame: 8-byte header + 16 normal + 16 mirrored offsets (from frame start).
List: w.w h.w ntiles-1.w ?.w, then pieces {y.w size.b flag.b tile.w x.w}, flag $FF = last.
Tiles: after all lists, stored once per distinct size step, smallest first, frame by frame."""
import sys, struct, os, json
import numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
ROM = open(sys.argv[1], 'rb').read(); OUT = sys.argv[2]; os.makedirs(OUT, exist_ok=True)
def W(a): return struct.unpack('>H', ROM[a:a + 2])[0]
def SW(a): return struct.unpack('>h', ROM[a:a + 2])[0]

def directory():
    a, res = 0x11020, {}
    while True:
        i, p, x = struct.unpack('>HIH', ROM[a:a + 8])
        if i == 0: return res
        res[i] = (p, x); a += 8

def pal_from(p):
    out = []
    for k in range(16):
        c = W(p + 2 * k)
        out.append((((c >> 1) & 7) * 36, ((c >> 5) & 7) * 36, ((c >> 9) & 7) * 36))
    return np.array(out, np.uint8)

def tile(a):
    b = np.frombuffer(ROM[a:a + 32], np.uint8)
    t = np.empty((8, 8), np.uint8); t[:, 0::2] = (b >> 4).reshape(8, 4); t[:, 1::2] = (b & 15).reshape(8, 4)
    return t

def parse(a):
    w, h, nt = W(a), W(a + 2), W(a + 4) + 1
    tdata = a + W(a + 6)
    pcs, q = [], a + 8
    while True:
        y, sz, fl, t, x = SW(q), ROM[q + 2], ROM[q + 3], W(q + 4), SW(q + 6)
        pcs.append(dict(x=x, y=y, size=sz, tile=t)); q += 8
        if fl == 0xFF or len(pcs) > 40: break
    return w, h, nt, pcs, q, tdata

def render(tbase, pcs):
    ext = []
    for pc in pcs:
        cw, ch = ((pc['size'] >> 2) & 3) + 1, (pc['size'] & 3) + 1
        ext.append((pc['x'], pc['y'], pc['x'] + cw * 8, pc['y'] + ch * 8, cw, ch))
    x0 = min(e[0] for e in ext); y0 = min(e[1] for e in ext)
    if max(e[3] for e in ext) - y0 > 400 or max(e[2] for e in ext) - x0 > 400: raise ValueError('too big')
    img = np.zeros((max(e[3] for e in ext) - y0, max(e[2] for e in ext) - x0), np.uint8)
    for pc, e in zip(pcs, ext):
        cw, ch = e[4], e[5]; t = pc['tile']; ti = t & 0x7FF
        blk = np.zeros((ch * 8, cw * 8), np.uint8); k = 0
        for cx in range(cw):
            for cy in range(ch):
                blk[cy * 8:cy * 8 + 8, cx * 8:cx * 8 + 8] = tile(tbase + (ti + k) * 32); k += 1
        if (t >> 11) & 1: blk = blk[:, ::-1]
        if (t >> 12) & 1: blk = blk[::-1, :]
        reg = img[e[1] - y0:e[1] - y0 + ch * 8, e[0] - x0:e[0] - x0 + cw * 8]
        reg[blk != 0] = blk[blk != 0]
    return img

def decode(rid, p, size):
    nf = W(p + 6) + 1
    frames, hi = [], 0
    for f in range(nf):
        fs = p + W(p + 8 + 2 * f)
        n = W(fs + 2) + 1
        norm = [W(fs + 8 + 2 * i) for i in range(n)]
        imgs = []
        for o in sorted(set(norm), key=norm.index):
            w, h, nt, pcs, q, td = parse(fs + o)
            imgs.append(render(td, pcs)); hi = max(hi, td + nt * 32)
        frames.append(imgs)
    return frames, hi - p, size

def sheet(rows, pal):
    pad = 4
    H = sum(max(i.shape[0] for i in r) + pad for r in rows)
    Wd = max(sum(i.shape[1] + pad for i in r) for r in rows)
    can = np.full((H, Wd), 255, np.uint16); yo = 0
    for r in rows:
        hh = max(i.shape[0] for i in r); xo = 0
        for i in r:
            can[yo + hh - i.shape[0]:yo + hh, xo:xo + i.shape[1]] = i; xo += i.shape[1] + pad
        yo += hh + pad
    rgb = np.zeros(can.shape + (3,), np.uint8); rgb[:] = (40, 40, 60)
    m = (can > 0) & (can < 16); rgb[m] = pal[can[m]]; rgb[can == 255] = (255, 0, 255)
    return Image.fromarray(rgb)

res = directory()
grey = np.array([[i * 17] * 3 for i in range(16)], np.uint8)
palmap = {0x5000: 0x5100, 0x5001: 0x5101, 0x5002: 0x5102, 0x5003: 0x5103, 0x5004: 0x5104, 0x5005: 0x5105}
info = {}
for rid in sorted(res):
    p, size = res[rid]
    if ROM[p] != 0x81: continue
    try:
        frames, used, size = decode(rid, p, size)
        if abs(used - size) > 64: raise ValueError(f'size mismatch {used} vs {size}')
    except Exception as e:
        print(f"{rid:04X} failed: {e}"); continue
    pr = palmap.get(rid)
    if pr is None and (rid & 0xFFF0) == 0x5010: pr = 0x5100 + (rid & 0xF)
    if pr is None:
        pr = {0xFF: 0xFFEF, 0x90: 0x9100}.get(rid >> 8)
    pal = pal_from(res[pr][0]) if pr in res else grey
    rows = [f for f in frames if f]
    if not rows: continue
    im = sheet(rows, pal); im = im.resize((im.width * 2, im.height * 2), Image.NEAREST)
    im.save(f"{OUT}/s81_{rid:04X}.png")
    info[f"{rid:04X}"] = dict(rom=f"{p:06X}", frames=len(frames), steps=[len(f) for f in frames],
                              largest=[list(f[-1].shape[::-1]) for f in frames if f], bytes_used=used, size=size)
    print(rid.__format__('04X'), info[f"{rid:04X}"])
json.dump(info, open(f"{OUT}/s81.json", 'w'), indent=1)
