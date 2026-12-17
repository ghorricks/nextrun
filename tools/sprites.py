"""Extract the player car and passengers from the user's own OutRun sprite ROMs
(decoding as in CannonBall's hwsprites.cpp; table addresses from oaddresses.hpp)
and convert them to ZX Spectrum Next 4-bit sprite patterns.

Nothing here contains graphics: everything is read from the ROM set the user supplies.
"""
import struct
import romdata

SPRITE_ROMS = [  # 4-way interleaved, 1MB
    ("mpr-10371.9", 0x000000, 0x7CC86208), ("mpr-10373.10", 0x000001, 0xB0D26AC9),
    ("mpr-10375.11", 0x000002, 0x59B60BD7), ("mpr-10377.12", 0x000003, 0x17A1B04A),
    ("mpr-10372.13", 0x080000, 0xB557078C), ("mpr-10374.14", 0x080001, 0x8051E517),
    ("mpr-10376.15", 0x080002, 0xF3B8F318), ("mpr-10378.16", 0x080003, 0xA1062984),
]
SPRITE_FERRARI_FRAMES = 0x9ECC      # 9 x (frame addr long, passenger index word, x offset word)
SPRITE_PASS_FRAMES = 0xA6EC         # male, female, male (hair 2), female (hair 2)
PASS1_OFFSET, PASS2_OFFSET = 0xA6FC, 0xA75C
PAL_SPRITES_ROM = 0x14ED8           # 32 bytes per palette
PAL_CAR = 2                         # red; +1 wheel frame, +2 brake lights
PAL_PASS1, PAL_PASS2 = 0x2D, 0x2E


def load_sprite_rom(path):
    import zlib
    files = romdata._open_files(path)
    by_crc = {zlib.crc32(v): v for v in files.values()}
    rom = bytearray(0x100000)
    for name, off, crc in SPRITE_ROMS:
        data = files.get(name) or by_crc.get(crc)
        if data is None or zlib.crc32(data) != crc:
            raise SystemExit(f"sprite ROM {name} missing or wrong checksum")
        rom[off:off + 4 * len(data):4] = data
    # 32-bit words as CannonBall builds them: byte 3 of each group is the most significant
    return [rom[i + 3] << 24 | rom[i + 2] << 16 | rom[i + 1] << 8 | rom[i] for i in range(0, len(rom), 4)]


def decode_frame(rom0, words, frame_addr):
    """Full-size frame at frame_addr: header +3 height, +5 pitch (words), +7 bank, +8 offset.
    Returns (width, height, rows of 4-bit values); rows has height + 1 lines, as drawn."""
    height = rom0.r8(frame_addr + 3)
    pitch = rom0.r8(frame_addr + 5)
    bank = rom0.r8(frame_addr + 7)
    offset = rom0.r16(frame_addr + 8, signed=False)
    base = bank * 0x10000 + offset
    rows = []
    width = 0
    for r in range(height + 1):        # the hardware draws one row more than the stored height
        a = base + r * pitch
        row = []
        while True:
            w = words[a & 0x3FFFF]
            a += 1
            row += [(w >> s) & 15 for s in range(28, -4, -4)]
            if (w & 0xF0) == 0xF0 or len(row) >= 512:
                break
        rows.append(row)
        width = max(width, len(row))
    rows = [r + [15] * (width - len(r)) for r in rows]
    return width, height, rows


def palette(rom0, pal):
    out = []
    for k in range(16):
        w = rom0.r16(PAL_SPRITES_ROM + pal * 32 + k * 2, signed=False)
        out.append(romdata.sega_colour(w))
    return out


def to_patterns(width, height, rows):
    """4-bit Next patterns (16x16, 128 bytes), tiles row by row. Arcade values 0, 15 (and
    the 10 shadow) become transparent 0."""
    height = len(rows)
    tw, th = (width + 15) // 16, (height + 15) // 16
    pats = []
    for ty in range(th):
        for tx in range(tw):
            p = bytearray()
            for y in range(16):
                for x in range(0, 16, 2):
                    def px(xx, yy):
                        if yy >= height or xx >= width:
                            return 0
                        v = rows[yy][xx]
                        return 0 if v in (0, 15) else v   # 10 is only a shadow on shadow sprites
                    X, Y = tx * 16 + x, ty * 16 + y
                    p.append(px(X, Y) << 4 | px(X + 1, Y))
            pats.append(bytes(p))
    return tw, th, pats


def car_pages(rom_path, rom0):
    """Pattern pages (3 x 8K) and an info page for the car and passengers.
    Info: palettes 0x000, car frames 0x100 + k * 8 (k = level * 3 + slope),
    passengers 0x150 + k * 4, passenger offsets 0x180, pattern count 0x2F0."""
    words = load_sprite_rom(rom_path)
    patterns = []
    info = bytearray(0x2000)
    report = []
    # palettes: 0-3 car (wheel frame, brake), 4 male passenger, 5 female passenger
    pals = [palette(rom0, PAL_CAR + k) for k in range(4)] + [palette(rom0, PAL_PASS1), palette(rom0, PAL_PASS2)]
    for k, pal in enumerate(pals):
        for j, c in enumerate(pal):
            r, g, b = (min(7, round(v * 7 / 255)) for v in c)
            info[k * 32 + j * 2] = (r << 5) | (g << 2) | (b >> 1)
            info[k * 32 + j * 2 + 1] = b & 1
    # car: all 9 frames, entry k = steering level * 3 + slope (flat, up, steeper up)
    for k in range(9):
        e = SPRITE_FERRARI_FRAMES + k * 8
        fa = rom0.r32(e)
        pass_idx = rom0.r16(e + 4)
        x_off = rom0.r16(e + 6)
        w, h, rows = decode_frame(rom0, words, fa)
        tw, th, pats = to_patterns(w, h, rows)
        struct.pack_into("<BBBBhBB", info, 0x100 + k * 8, len(patterns), tw, th, h, x_off, pass_idx, w)
        patterns += pats
        report.append(("car", k, w, h, rows))
    # passengers: male/female, two hair frames each
    for k in range(4):
        fa = rom0.r32(SPRITE_PASS_FRAMES + k * 4)
        w, h, rows = decode_frame(rom0, words, fa)
        tw, th, pats = to_patterns(w, h, rows)
        struct.pack_into("<BBBB", info, 0x150 + k * 4, len(patterns), tw, th, h)
        patterns += pats
        report.append(("pass", k, w, h, rows))
    # passenger offsets (x, y words) for frames 0..95 bytes of each table
    for t, base in enumerate((PASS1_OFFSET, PASS2_OFFSET)):
        for k in range(24):
            x = rom0.r16(base + k * 4)
            y = rom0.r16(base + k * 4 + 2)
            struct.pack_into("<hh", info, 0x180 + t * 96 + k * 4, x, y)
    assert len(patterns) <= 192, f"{len(patterns)} sprite patterns"
    info[0x2F0] = len(patterns)       # after the passenger offsets (0x180-0x23F)
    pat = b"".join(patterns).ljust(0x6000, b"\0")
    return [pat[:0x2000], pat[0x2000:0x4000], pat[0x4000:]], bytes(info), report


# --- roadside scenery: NEXTRUN.SPR -------------------------------------------------
SPR_FMT = 4
SPR_OUT_PAGES = 35                  # pattern pages the converter has room for (64 patterns each)
R_SEGTAB, R_MASTER, R_TYPES = 0xE528, 0x1A43C, 0x11ED2


R_START = 0x2B70                                   # start line sprites: 16 bytes each
START_N = 0x44                                     # entries 0-67 (68: past the crowd)


def halves(rom0, fr):
    """Whether the type's second frame is about half its biggest (rows): palms and the like.
    Some types' frames are other pictures (the start line's people); for those the arcade
    shows the biggest frame up close, so frame 1 is that frame instead."""
    h0, h1 = rom0.r8(fr + 3), rom0.r8(fr + 13)
    return h0 <= 4 * h1 <= 3 * h0


def scenery_types(rom0):
    """Sprite types used by the 15 stages' scenery lists and the split section's (as the
    converter walks them)."""
    import romdata
    used = set()
    for i in range(16):                            # (16: the split section's, the checkpoint)
        if i < 15:
            st = rom0.r32(R_SEGTAB + (romdata.STAGE_MAPPING_USA[romdata.STAGE_ORDER[i]] << 2))
            a = rom0.r32(st + 32)
        else:
            a = rom0.r32(romdata.ROAD_SEG_TABLE_SPLIT + 8)
        prev, n = 0, 0
        while n < 300:
            pos = rom0.r16(a, signed=False)
            if pos == 0xFFFF or pos < prev:
                break
            prev = pos
            t = rom0.r32(R_MASTER + rom0.r8(a + 3) * 4)
            for k in range(rom0.r16(t + 2, signed=False) // 8 + 1):
                used.add(rom0.r8(t + 4 + k * 8 + 5))
            a += 4
            n += 1
    for i in range(START_N):                       # the start line (init_startline_sprites)
        used.add(rom0.r16(R_START + i * 16 + 4, signed=False) >> 2)
    return sorted(used)


R_TPROPS = 0x4CFA                                  # traffic properties: 20 entries of 8 bytes
R_TDATA = 0x5424                                   # traffic pictures: kind * 32 + angle * 4 (+16 uphill)
T_SIZES = (256, 203, 161, 128, 102, 81, 64, 51, 40, 32, 25, 20)   # x 1/256: 3 sizes a halving


T_MAXPAT = 23 * 64                                 # the game's room: pages 50-72 (index at 49)


def traffic_pictures(rom0):
    """The traffic pictures in order (frame table addresses) and the map: kind * 8 + uphill * 4
    + angle (1-3) -> picture number."""
    kinds = sorted(set(rom0.r8(R_TPROPS + i * 8 + 7) for i in range(0x14)))
    pics, tmap = [], {}
    for tt in kinds:
        for inc in (0, 1):
            for f in (1, 2, 3):
                a = rom0.r32(R_TDATA + (tt << 5) + (f << 2) + inc * 16)
                if a not in pics:
                    pics.append(a)
                tmap[tt * 8 + inc * 4 + f] = pics.index(a)
    return pics, tmap


def traffic_size(rom0, fr, m):
    """Size m (x 1/256 of the biggest frame's rows): the source frame k (the smallest at least
    that tall), the target rows and the sampling step (8.8)."""
    h0 = rom0.r8(fr + 3) + 1
    h = h0 if m == 256 else max(1, (h0 * m + 128) >> 8)
    k = 0
    for kk in range(4, -1, -1):
        if rom0.r8(fr + kk * 10 + 3) + 1 >= h:
            k = kk
            break
    hk = rom0.r8(fr + k * 10 + 3) + 1
    step = (hk << 8) // h
    return k, h, step


def traffic_scaled(rows, step):
    """Nearest-pixel sampling of rows (as decoded) at step (8.8): samples while in the frame."""
    hk, wk = len(rows), len(rows[0])
    out = []
    ay = step >> 1
    while (ay >> 8) < hk:
        src = rows[ay >> 8]
        line = []
        ax = step >> 1
        while (ax >> 8) < wk:
            line.append(src[ax >> 8])
            ax += step
        out.append(line)
        ay += step
    return len(out[0]), out


def traffic_section(rom0, words):
    """The traffic index page and patterns: picture p, size i at p * 96 + i * 8: first pattern
    (LE word), tiles across, tiles down, width, rows; the map (kind * 8 + uphill * 4 + angle)
    at 1800h. Sizes made half 0 first (as the converter), pictures and sizes in order."""
    pics, tmap = traffic_pictures(rom0)
    idx = bytearray(0x2000)
    for i in range(256):
        idx[0x1800 + i] = 0xFF
    for key, p in tmap.items():
        idx[0x1800 + key] = p
    for k in range(0x14 * 8):                      # the props (the game reads them here)
        idx[0x1A00 + k] = rom0.r8(R_TPROPS + k)
    idx[0x1FFE:0x2000] = b"TR"                     # (the game's check)
    pats = []
    for half in (0, 1):
        for p, fr in enumerate(pics):
            for i, m in enumerate(T_SIZES):
                k, h, step = traffic_size(rom0, fr, m)
                fa = fr + k * 10
                if (rom0.r8(fa + 7) >> 1) & 1 != half:
                    continue
                wk, hk1, rows = decode_frame(rom0, words, fa)
                w, out = traffic_scaled(rows, step)
                tw, th, pp = to_patterns(w, len(out), out)
                if len(pats) + len(pp) > T_MAXPAT:
                    continue
                struct.pack_into("<HBBBB", idx, p * 96 + i * 8, len(pats), tw, th, w, len(out))
                pats += pp
    return idx, pats


R_SMOKE = 0xACC6                                   # smoke / dust kinds: animation tables
SMOKE_KINDS = (0, 2, 5, 6, 7, 8, 9, 10)            # the kinds the stages use (OSmoke tables)
MAX_TILES = 32                                     # bigger scenery frames: left out (the game's
                                                   # pattern half is 32), making room for the smoke


def smoke_frames(rom0, idx):
    """The smoke frames (unique frame addresses, in order) and each kind's animation into
    the index: kind i at (0E0h + i) * 32 + f * 4: frame u | (flags & 3) << 6, z, palette,
    x / y offsets."""
    frames = []
    for i, kind in enumerate(SMOKE_KINDS):
        anim = rom0.r32(R_SMOKE + kind * 4)
        for f in range(8):
            e = anim + f * 8
            fa = rom0.r32(e)
            if fa not in frames:
                frames.append(fa)
            o = (0xE0 + i) * 32 + f * 4
            idx[o] = frames.index(fa) | (rom0.r8(e + 7) & 3) << 6
            idx[o + 1] = rom0.r8(e + 4)
            idx[o + 2] = rom0.r8(e + 5)
            idx[o + 3] = rom0.r8(e + 6)
    return frames


LOGO_FRAMES = (0x11162, 0x1128E, 0x112C0, 0x112F2, 0x1125C, 0x11194, 0x111C6, 0x111F8, 0x1122A)
LOGO_PAT0 = (216 - 104) * 64                       # pages 216-218 (the converter's SP_OUT + 112)
LOGO_N = 3 * 64


def spr_file(rom_path, rom0):
    """NEXTRUN.SPR: 16-byte header, an index page, then 4-bit patterns. Index: type t,
    frame k (1-4: the four smaller sizes) at t * 32 + (k - 1) * 8: first pattern (LE word),
    (+6, frame 1 only: the biggest frame's rows)
    tiles across, tiles down, width, height (rows drawn). Frames are decoded sprite ROM half
    0 first (the converter has room for one half at a time), types in order."""
    words = load_sprite_rom(rom_path)
    idx = bytearray(0x2000)
    pats = []
    lpats = []
    types = scenery_types(rom0)
    smoke = smoke_frames(rom0, idx)
    for half in (0, 1):
        for t in types:
            fr = rom0.r32(R_TYPES + t * 4)
            for k in range(1, 5):
                fa = fr + k * 10
                if k == 1 and not halves(rom0, fr):
                    fa = fr                                # frame 1: the biggest frame instead
                if (rom0.r8(fa + 7) >> 1) & 1 != half:
                    continue
                w, h, rows = decode_frame(rom0, words, fa)
                tw, th, p = to_patterns(w, h, rows)
                if len(p) > MAX_TILES or len(pats) + len(p) > SPR_OUT_PAGES * 64:
                    continue
                h0 = (rom0.r8(fr + 3) + 1) & 0xFF if k == 1 else 0   # frame 1: SIZE1 rows too
                struct.pack_into("<HBBBBB", idx, t * 32 + (k - 1) * 8, len(pats), tw, th, w, h + 1, h0)
                pats += p
        for u, fa in enumerate(smoke):                 # the smoke frames (type 0F0h + u, frame 1)
            if (rom0.r8(fa + 7) >> 1) & 1 != half:
                continue
            w, h, rows = decode_frame(rom0, words, fa)
            tw, th, p = to_patterns(w, h, rows)
            if len(pats) + len(p) > SPR_OUT_PAGES * 64:
                continue
            struct.pack_into("<HBBBBB", idx, (0xF0 + u) * 32, len(pats), tw, th, w, h + 1, (rom0.r8(fa + 3) + 1) & 0xFF)
            pats += p
        for u, fa in enumerate(LOGO_FRAMES):          # the title logo (type 0D0h + u, frame 1)
            if (rom0.r8(fa + 7) >> 1) & 1 != half:
                continue
            w, h, rows = decode_frame(rom0, words, fa)
            tw, th, p = to_patterns(w, h, rows)
            if len(lpats) + len(p) > LOGO_N:
                continue
            struct.pack_into("<HBBBBB", idx, (0xD0 + u) * 32, LOGO_PAT0 + len(lpats), tw, th, w, h + 1, (rom0.r8(fa + 3) + 1) & 0xFF)
            lpats += p
    npg = (len(pats) + 63) // 64
    lpg = (len(lpats) + 63) // 64
    tidx, tpats = traffic_section(rom0, words)
    tpg = (len(tpats) + 63) // 64
    hdr = bytearray(16)
    hdr[0:5] = b"NRSPR"
    hdr[5], hdr[6], hdr[7] = SPR_FMT, npg, tpg
    hdr[8] = lpg
    body = b"".join(pats).ljust(npg * 0x2000, b"\0")
    tbody = b"".join(tpats).ljust(tpg * 0x2000, b"\0")
    lbody = b"".join(lpats).ljust(lpg * 0x2000, b"\0")
    return bytes(hdr) + bytes(idx) + body + bytes(tidx) + tbody + lbody
