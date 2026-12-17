#!/usr/bin/env python3
"""Next-Run's Mega Drive graphics, as the Next makes them at start-up from OUTRUN.MD (the
reference for src/mdcv.asm; nothing from the ROM is kept in the repo).

  python3 next_md.py "OutRun (USA, Europe).md" outrun.zip   -> prints a summary

md_pages(md_rom, arcade_props) returns
  idx   - the traffic index page (the game's page MD_IDX_PG): picture p (= the arcade's
          traffic kind) size i at p * 96 + i * 8: first pattern (LE), tiles across, tiles
          down, width, rows; the map (kind * 8 + uphill * 4 + angle -> kind) at 1800h, the
          arcade's props at 1A00h with the palette byte set to 88h + 2 * kind (a number no arcade sprite uses) and
          the size code (+6) from ZOOM_CODES, "TR" at
          1FFEh, palettes (Next 9-bit, 2 bytes a colour) at 1C00h + kind * 32, the Ferrari's
          at 1C00h + 6 * 32
  tpat  - traffic patterns (4-bit 16x16, 128 bytes each), every distinct size of each car
  fpat  - the Ferrari: poses 0-9 (2 straight, 1 and 0 / 3 and 4 steering each way, + 5
          uphill), 15 patterns each (80 x 48); the game never mirrors them
"""
import struct
import sys

DIR = 0x11020
CARS = (0x5005, 0x5003, 0x5001, 0x5004, 0x5002, 0x5000)   # arcade kinds: lorry, pickup, Beetle, BMW, Corvette, Porsche
CAR_PALS = tuple(0x5100 + (c & 0xF) for c in CARS)
FERRARI, FERRARI_PAL = 0xFFE0, 0xFFEF
POSES = tuple(range(10))                                   # 2 straight, 0-1 / 3-4 steering, + 5 uphill
ZOOM_CODES = (4, 0, 0, 0, 0, 8)                            # the game's size codes, set so the Mega Drive
                                                           # cars come out about the arcade's size
T_SIZES = (256, 203, 161, 128, 102, 81, 64, 51, 40, 32, 25, 20)
STRIDE, BMP_H = 96, 80                                     # the render buffer


def directory(rom):
    a, res = DIR, {}
    while True:
        i, p, x = struct.unpack(">HIH", rom[a:a + 8])
        if i == 0:
            return res
        res[i] = (p, x)
        a += 8


def lists(rom, p):
    """The 16 (or n) normal piece-list addresses of the set's first frame."""
    w = lambda a: struct.unpack(">H", rom[a:a + 2])[0]
    fs = p + w(p + 8)
    n = w(fs + 2) + 1
    return [fs + w(fs + 8 + 2 * i) for i in range(n)]


def render(rom, a):
    """List a -> (w, h, bitmap rows STRIDE x BMP_H, pixel values 0-15)."""
    w = lambda q: struct.unpack(">H", rom[q:q + 2])[0]
    sw = lambda q: struct.unpack(">h", rom[q:q + 2])[0]
    lw, lh = w(a), w(a + 2)
    td = a + w(a + 6)
    bmp = [[0] * STRIDE for _ in range(BMP_H)]
    q = a + 8
    while True:
        y, sz, fl, t, x = sw(q), rom[q + 2], rom[q + 3], w(q + 4), sw(q + 6)
        q += 8
        cw, ch = ((sz >> 2) & 3) + 1, (sz & 3) + 1
        hf, vf, ti = (t >> 11) & 1, (t >> 12) & 1, t & 0x7FF
        k = 0
        for cx in range(cw):
            for cy in range(ch):
                ta = td + (ti + k) * 32
                k += 1
                px = x + ((cw - 1 - cx) if hf else cx) * 8
                py = y + ((ch - 1 - cy) if vf else cy) * 8
                for r in range(8):
                    sr = 7 - r if vf else r
                    for c in range(8):
                        sc = 7 - c if hf else c
                        b = rom[ta + sr * 4 + (sc >> 1)]
                        v = (b >> 4) if sc % 2 == 0 else (b & 15)
                        X, Y = px + c, py + r
                        if v and 0 <= X < STRIDE and 0 <= Y < BMP_H:
                            bmp[Y][X] = v
        if fl == 0xFF:
            break
    return lw, lh, bmp


def patterns(w, h, bmp):
    tw, th = (w + 15) // 16, (h + 15) // 16
    out = []
    for ty in range(th):
        for tx in range(tw):
            p = bytearray()
            for y in range(16):
                for x in range(0, 16, 2):
                    X, Y = tx * 16 + x, ty * 16 + y
                    v0 = bmp[Y][X] if X < w and Y < h else 0
                    v1 = bmp[Y][X + 1] if X + 1 < w and Y < h else 0
                    p.append(v0 << 4 | v1)
            out.append(bytes(p))
    return tw, th, out


def next_colours(rom, p):
    out = bytearray()
    for k in range(16):
        c = struct.unpack(">H", rom[p + 2 * k:p + 2 * k + 2])[0]
        r, g, b = (c >> 1) & 7, (c >> 5) & 7, (c >> 9) & 7
        out += bytes((r << 5 | g << 2 | b >> 1, b & 1))
    return out


def md_pages(rom, arcade_idx):
    """arcade_idx: the arcade traffic index page (its map at 1800h, props at 1A00h)."""
    res = directory(rom)
    idx = bytearray(0x2000)
    for key in range(256):
        v = arcade_idx[0x1800 + key]
        idx[0x1800 + key] = 0xFF if v == 0xFF else key >> 3
    idx[0x1A00:0x1AA0] = arcade_idx[0x1A00:0x1AA0]
    for e in range(20):
        idx[0x1A00 + e * 8 + 4] = 0x88 + 2 * idx[0x1A00 + e * 8 + 7]
        idx[0x1A00 + e * 8 + 6] = ZOOM_CODES[idx[0x1A00 + e * 8 + 7]]
    idx[0x1FFE:0x2000] = b"TR"
    tpat = []
    for kind, car in enumerate(CARS):
        p, _ = res[car]
        seen, made = [], []                          # distinct lists: (h, first, tw, th, w)
        for a in lists(rom, p):
            if a in seen:
                continue
            seen.append(a)
            w, h, bmp = render(rom, a)
            if w == 0 or h == 0:
                continue
            tw, th, pp = patterns(w, h, bmp)
            made.append((h, len(tpat), tw, th, w))
            tpat += pp
        hmax = made[-1][0]
        for i, m in enumerate(T_SIZES):
            target = (hmax * m) >> 8
            best = None
            for e in made:                            # nearest rows (ties: the bigger)
                d = abs(e[0] - target)
                if best is None or d <= best[0]:
                    best = (d, e)
            h, first, tw, th, w = best[1]
            struct.pack_into("<HBBBB", idx, kind * 96 + i * 8, first, tw, th, w, h)
        idx[0x1C00 + kind * 32:0x1C00 + kind * 32 + 32] = next_colours(rom, res[CAR_PALS[kind]][0])
    idx[0x1C00 + 6 * 32:0x1C00 + 7 * 32] = next_colours(rom, res[FERRARI_PAL][0])
    fpat = []
    ls = lists(rom, res[FERRARI][0])
    for pose in POSES:
        w, h, bmp = render(rom, ls[pose])
        fpat += patterns(w, h, bmp)[2]
    return bytes(idx), tpat, fpat


if __name__ == "__main__":
    sys.path.insert(0, __import__("os").path.join(__import__("os").path.dirname(__file__), ".."))
    import romdata
    import sprites
    rom = open(sys.argv[1], "rb").read()
    r = romdata.load(sys.argv[2])
    rom0 = r[0] if isinstance(r, tuple) else r
    aidx, _ = sprites.traffic_section(rom0, sprites.load_sprite_rom(sys.argv[2]))
    idx, tpat, fpat = md_pages(rom, aidx)
    print(f"traffic patterns {len(tpat)}, Ferrari patterns {len(fpat)}")
