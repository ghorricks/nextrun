"""Reference for the Next's full-screen (320x256 Layer 2) road renderer.

Produces the palette-index image the Z80 engine should leave in Layer 2, from the
state of an ArcadeRoad after pipeline(). Arcade line y appears on screen row y+16.

Palette indices: 0 black, 1-8 road 0 colours, 9-16 road 1 colours,
32-47 ground, 64-127 sky.
"""
import struct
from PIL import Image
from arcade_road import s16

TOP = 16
WHO = [0] * 64          # 1 = road 1 shows over road 0 (OutRun road priority, both roads, road 0 first)
PRIO0 = [0x80, 0x81, 0x81, 0x87, 0, 0, 0, 0x00]
for p0 in range(8):
    for p1 in range(8):
        WHO[p0 * 8 + p1] = (PRIO0[p0] >> p1) & 1
CLASS = {0: 0, 1: 1, 2: 2, 7: 3}
SKYIDX = [y * 64 // 224 for y in range(224)]


def runs_for(runs_pages, r):
    """Full run list (x, value) covering 0..512 for road ROM line r, from the packed format."""
    base = r * 64
    lo, hi, cnt = struct.unpack_from("<HHB", runs_pages, base)
    if cnt == 0:
        return [(0, 3), (512, 3)] + [(512, 3)] * 14
    out = [(0, 3)] if lo > 0 else []
    for k in range(cnt):
        out.append((struct.unpack_from("<H", runs_pages, base + 20 + k * 2)[0], runs_pages[base + 5 + k]))
    if hi < 512:
        out.append((hi, 3))
    out.append((512, 3))
    return out + [(512, 3)] * (16 - len(out))


def hscroll(rd, sel, road):
    w = s16(rd.road_width >> 16)
    co = rd.car_x + (-w if road == 0 else w)
    rx = rd.road_x[sel]
    hp = 0 if rx == 0x3210 else (co * sel) >> 9
    return s16(hp + (rx >> 6))


def line_spans(rd, sel, runs_page):
    """[(x0, x1, palette index)] for one road line, x in 0..320."""
    cb = rd.colour_byte(sel)
    bits, bg = cb & 15, cb >> 4

    def col(road, v):
        if v == 3:
            return 32 + bg
        c = CLASS[v]
        return (1 if road == 0 else 9) + 2 * c + ((bits >> c) & 1)

    runs = runs_for(runs_page, sel >> 1)
    state = []
    for road in (0, 1):
        hs = s16(0x5C - hscroll(rd, sel, road))
        # walk to the run containing x = 0
        k, p = 0, 3
        nxt = runs[0][0] - hs
        while nxt <= 0:
            p = runs[k][1]
            k += 1
            nxt = runs[k][0] - hs if k < 16 else 0x7FFF
            if k >= 16 or runs[k - 1][0] >= 512:
                nxt = 0x7FFF if runs[k - 1][0] >= 512 else nxt
                if runs[k - 1][0] >= 512:
                    break
        state.append([k, p, nxt, hs])
    spans = []
    x = 0
    while x < 320:
        nx = min(state[0][2], state[1][2], 320)
        p0, p1 = state[0][1], state[1][1]
        c = col(1, p1) if WHO[p0 * 8 + p1] else col(0, p0)
        if nx > x:
            spans.append((x, nx, c))
        x = nx
        for st in state:
            if st[2] == nx and nx < 320:
                k = st[0]
                st[1] = runs[k][1]
                if runs[k][0] >= 512:
                    st[2] = 0x7FFF
                else:
                    st[0] = k + 1
                    st[2] = runs[k + 1][0] - st[3]
    return spans


def render_indices(rd, runs_page):
    img = bytearray(320 * 256)
    for y in range(224):
        sel = rd.lines.get(y)
        row = y + TOP
        if sel is None:
            v = 64 + getattr(rd, "sky", {}).get(y, 0x3F)
            for x in range(320):
                img[row * 320 + x] = v
            continue
        for x0, x1, c in line_spans(rd, sel, runs_page):
            for x in range(x0, x1):
                img[row * 320 + x] = c
    return img


def palette_from_info(info):
    pal = [(0, 0, 0)] * 256

    def c9(off):
        b0, b1 = info[off], info[off + 1]
        r, g, b = b0 >> 5, (b0 >> 2) & 7, ((b0 & 3) << 1) | (b1 & 1)
        return tuple(round(v * 255 / 7) for v in (r, g, b))
    for k in range(16):
        pal[1 + k] = c9(0x10 + k * 2)
    for k in range(16):
        pal[32 + k] = c9(0x30 + k * 2)
    for k in range(64):
        pal[64 + k] = c9(0x50 + k * 2)
    return pal


def to_image(img, pal):
    im = Image.new("RGB", (320, 256))
    im.putdata([pal[v] for v in img])
    return im
