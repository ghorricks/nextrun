"""Render the ported arcade road at 320x224 from the user's ROMs (PC check)."""
import sys
from PIL import Image
import romdata
from arcade_road import ArcadeRoad

PRIO0 = [0x80, 0x81, 0x81, 0x87, 0, 0, 0, 0x00]


def render(rd, lvl, roadrom):
    rp = lvl["road_pal"]
    gnd = lvl["ground"]
    sky = lvl["sky"]
    im = Image.new("RGB", (320, 224))
    px = im.load()
    for y in range(224):
        sel = rd.lines.get(y)
        if sel is None:
            c = sky[min(63, y * 64 // 224)]
            for x in range(320):
                px[x, y] = c
            continue
        cb = rd.colour_bits(sel)
        line = roadrom[(sel >> 1) & 0xFF]
        h0 = (0x5C - rd.road0_h[sel]) & 0xFFF
        h1 = (0x5C - rd.road1_h[sel]) & 0xFFF
        bg = gnd[(cb >> 8) & 0xF]
        c0 = {0: rp["road"][cb & 1], 1: rp["stripe"][(cb >> 1) & 1], 2: rp["side"][(cb >> 2) & 1], 3: bg, 7: rp["centre"][(cb >> 3) & 1]}
        c1 = {0: rp["road"][(cb >> 4) & 1], 1: rp["stripe"][(cb >> 5) & 1], 2: rp["side"][(cb >> 6) & 1], 3: bg, 7: rp["centre"][(cb >> 7) & 1]}
        for x in range(320):
            p0 = line[h0] if h0 < 0x200 else 3
            p1 = line[h1] if h1 < 0x200 else 3
            px[x, y] = c1[p1] if (PRIO0[p0] >> p1) & 1 else c0[p0]
            h0 = (h0 + 1) & 0xFFF
            h1 = (h1 + 1) & 0xFFF
    return im


if __name__ == "__main__":
    rom = sys.argv[1]
    st = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    r0, r1 = romdata.load(rom)
    roadrom = romdata.load_road_rom(rom)
    lvl = romdata.read_stage(r0, r1, st)
    rd = ArcadeRoad(r0, r1, lvl)
    rd.speed = 250
    shots = []
    for t in range(1, 2400):
        rd.tick()
        if t % 120 == 0 and len(shots) < 12:
            shots.append((rd.road_pos >> 16, render(rd, lvl, roadrom)))
    sheet = Image.new("RGB", (320 * 4, 224 * 3))
    for k, (p, im) in enumerate(shots):
        sheet.paste(im, ((k % 4) * 320, (k // 4) * 224))
    sheet.save(f"../build/arcade_stage{st + 1:02d}.png")
    print([p for p, _ in shots])
