"""Pack data read from the user's ROMs into 8K pages for the Next engine (milestone 2).

Page map (8K page numbers):
  40-41  HEIGHT   height block table (window 0xC000) + height blocks (rom1 0x258E..)
  42-43  COLOURS  32 slices x 512 bytes: low nibble road colour bits, high nibble ground index
  44-45  RUNS     256 road ROM lines x 64 bytes: lo, hi, n, values, run starts
  46+3k  STAGE k  info page, then two pages of road path (big-endian, as in the ROM)
"""
import struct
import romdata

PAGE = 0x2000
DATA_FMT = 19                         # NEXTRUN.DAT format; the engine refuses other versions
DATA_FIRST, DATA_LAST = 40, 97
CAR_PAGE0, CAR_INFO_PAGE = 91, 94
HEIGHT_PAGE, COLOUR_PAGE, RUNS_PAGE, STAGE_PAGE0 = 40, 42, 44, 46
HM_LO, HM_HI = 0x258E, 0x4530
HM_WIN = 0xC000
HM_BLOCKS = 0x200                     # blocks start 0x200 into the window
NUM_HEIGHT = 218

# stage info page offsets
I_PAL, I_GND, I_SKY, I_WIDTH, I_NWH, I_WH, I_CURV = 0x10, 0x30, 0x50, 0xD0, 0xD2, 0x100, 0x400
CURV_LEN = 0x79C + 320


def q9(c):
    return tuple(min(7, round(v * 7 / 255)) for v in c)


def nreg9(c):
    r, g, b = q9(c)
    return bytes([(r << 5) | (g << 2) | (b >> 1), b & 1])


def height_pages(rom1):
    win = bytearray(2 * PAGE)
    for k in range(NUM_HEIGHT):
        a = rom1.r32(romdata.ROAD_HEIGHT_LOOKUP + k * 4)
        w = HM_WIN + HM_BLOCKS + (a - HM_LO) if HM_LO <= a < HM_HI else 0
        struct.pack_into("<H", win, k * 2, w)
    win[HM_BLOCKS:HM_BLOCKS + (HM_HI - HM_LO)] = rom1.b[HM_LO:HM_HI]
    return [bytes(win[:PAGE]), bytes(win[PAGE:])]


def colour_pages(rom1):
    out = bytearray(2 * PAGE)
    for f in range(32):
        for s in range(512):
            v = rom1.r16(0x109EE + (f << 10) + s * 2, signed=False)
            out[f * 512 + s] = (v & 0x0F) | (((v >> 8) & 0x0F) << 4)
    return [bytes(out[:PAGE]), bytes(out[PAGE:])]


def runs_pages(roadrom):
    """Per road ROM line, 64 bytes: lo (word), hi (word), n (byte), values[n] at +5,
    run starts x[n] (words) at +20. Columns outside lo..hi are exterior (value 3)."""
    out = bytearray(2 * PAGE)
    for r, row in enumerate(roadrom):
        inside = [x for x in range(512) if row[x] != 3]
        base = r * 64
        if not inside:
            struct.pack_into("<HHB", out, base, 0, 0, 0)
            continue
        lo, hi = inside[0], inside[-1] + 1
        runs = [(lo, row[lo])]
        for x in range(lo + 1, hi):
            if row[x] != row[x - 1]:
                runs.append((x, row[x]))
        assert len(runs) <= 14, f"road line {r}: {len(runs)} runs"
        struct.pack_into("<HHB", out, base, lo, hi, len(runs))
        for k, (x, v) in enumerate(runs):
            out[base + 5 + k] = v
            struct.pack_into("<H", out, base + 20 + k * 2, x)
    return [bytes(out[:PAGE]), bytes(out[PAGE:])]


def curvature(curves):
    """Signed bend strength per road position from the stage's curve table (position,
    curve, type: 1 straight, 2 right, 3 left). Smaller curve values are sharper bends.
    Integer only, so the Next's own converter gets the same bytes."""
    out = []
    k, cur = 0, 0
    for pos in range(CURV_LEN):
        while k < len(curves) and curves[k][0] <= pos:
            _, c, t = curves[k]
            cur = 0 if t == 1 or c <= 0 else min(127, 2070 // c) * (1 if t == 2 else -1)
            k += 1
        out.append(cur)
    return out


def stage_pages(rom0, rom1, i):
    lvl = romdata.derive(romdata.read_stage(rom0, rom1, i))
    info = bytearray(PAGE)
    info[0:4] = b"NRS2"
    pal = bytearray()
    rp = lvl["road_pal"]
    for name in ("road", "stripe", "side", "centre"):
        for c in rp[name]:
            pal += nreg9(c)
    info[I_PAL:I_PAL + 16] = pal
    info[I_PAL + 16:I_PAL + 32] = pal            # road 1 uses the same colours here
    for k, c in enumerate(lvl["ground"]):
        info[I_GND + k * 2:I_GND + k * 2 + 2] = nreg9(c)
    for k, c in enumerate(lvl["sky"]):
        info[I_SKY + k * 2:I_SKY + k * 2 + 2] = nreg9(c)
    w0 = 0x1C2 if i == 0 else 0
    struct.pack_into("<H", info, I_WIDTH, w0)
    wh = lvl["width_height"]
    info[I_NWH] = len(wh)
    for k, (p, f, v, c) in enumerate(wh):
        struct.pack_into("<hhhh", info, I_WH + k * 8, p, f, v, c)
    curv = curvature(lvl["curves"])
    info[I_CURV:I_CURV + CURV_LEN] = bytes(v & 0xFF for v in curv)
    path = bytearray(2 * PAGE)
    pb = lvl["path_bytes"]
    path[:len(pb)] = pb
    return [bytes(info), bytes(path[:PAGE]), bytes(path[PAGE:])], lvl


SPLIT_PAGE0 = 95                 # split section: info + 2 path pages (loaded on demand)


def split_pages(rom0, rom1):
    lvl = romdata.read_split(rom0, rom1)
    info = bytearray(PAGE)
    info[0:4] = b"NRSP"
    wh = lvl["width_height"]
    info[I_NWH] = len(wh)
    for k, (p, f, v, c) in enumerate(wh):
        struct.pack_into("<hhhh", info, I_WH + k * 8, p, f, v, c)
    curv = curvature(lvl["curves"])
    info[I_CURV:I_CURV + CURV_LEN] = bytes(v & 0xFF for v in curv)
    path = bytearray(2 * PAGE)
    pb = lvl["path_bytes"]
    path[:len(pb)] = pb
    return [bytes(info), bytes(path[:PAGE]), bytes(path[PAGE:])], lvl


SND_FIRST_PAGE = None            # set by horizon_pages: the first page outside the count
HZ_DIR_PAGE = 98                 # horizon directory; stage blocks follow (loaded on demand)


def horizon_pages(rom_path, rom0):
    """Directory page then each stage's horizon block. Directory: "NRHZ", then per stage
    (file page index of the block, 0 = page 40; page count) at 16 + 2 * stage."""
    import horizon
    blocks, (flags, pal, glyphs, pixels) = horizon.all_blocks(rom_path, rom0)
    d = bytearray(PAGE)
    d[0:4] = b"NRHZ"
    d[0x80:0xC0] = flags          # the arcade's font: which of ASCII 32..95 it has,
    d[0xC0:0xC0 + len(pal)] = pal  # its two text palettes,
    d[0x100:0x300] = glyphs       # 1-bit glyphs
    d[0x1000:0x2000] = pixels     # and glyph pixels 0-7
    out, idx = [], HZ_DIR_PAGE + 1 - DATA_FIRST
    for i, b in enumerate(blocks):
        d[16 + 2 * i], d[17 + 2 * i] = idx, len(b) // PAGE
        for k in range(0, len(b), PAGE):
            out.append(b[k:k + PAGE])
        idx += len(b) // PAGE
    # the sound ROMs (for the Pi): after the blocks, outside the header's page count
    # (not loaded at start); directory 60h: their file page index and page count
    # CPU 0's E000h-1FFFFh (stage, scenery and sprite tables) for the roadside scenery;
    # directory 62h: their file page index and count
    global SND_FIRST_PAGE
    SND_FIRST_PAGE = DATA_FIRST + idx
    # 2000h-3FFFh (the start line sprites, 2B70h), then E000h-3DFFFh (patterns reach 3D7A4h)
    scn = bytes(rom0.b[0x2000:0x4000]) + bytes(rom0.b[0xE000:0x3E000])
    d[0x62], d[0x63] = idx, len(scn) // PAGE
    for k in range(0, len(scn), PAGE):
        out.append(scn[k:k + PAGE])
    idx += len(scn) // PAGE
    snd = b"".join(romdata.load_sound_roms(rom_path))
    d[0x60], d[0x61] = idx, len(snd) // PAGE
    for k in range(0, len(snd), PAGE):
        out.append(snd[k:k + PAGE])
    idx += len(snd) // PAGE
    # the arcade's HUD (directory 64h: file page index, count): text-layer tiles 0-511
    # as their 3 bit planes (1000h each), its 8 text palettes (3000h, NextReg 44h
    # pairs), the mini map's tile table (3080h, CPU 0 8C04h) and the HUD label
    # blocks (3100h, CPU 0 BC3Eh); drawn by the game (hud.asm)
    hud = hud_pages(rom_path, rom0)
    d[0x64], d[0x65] = idx, len(hud) // PAGE
    for k in range(0, len(hud), PAGE):
        out.append(hud[k:k + PAGE])
    return [bytes(d)] + out


HUD_PAL_ADDR, HUD_MAP_ADDR, HUD_TXT_ADDR, HUD_BON_ADDR = 0x16ED8, 0x8C04, 0xBC3E, 0x9C0C


def hud_pages(rom_path, rom0):
    import horizon
    planes = horizon.load_tiles(rom_path)
    h = bytearray(2 * PAGE)
    for p in range(3):
        h[p * 0x1000:(p + 1) * 0x1000] = planes[p][0:0x1000]
    for i in range(64):
        h[0x3000 + 2 * i:0x3002 + 2 * i] = nreg9(romdata.sega_colour(rom0.r16(HUD_PAL_ADDR + 2 * i, False)))
    h[0x3080:0x3100] = rom0.b[HUD_MAP_ADDR:HUD_MAP_ADDR + 0x80]
    h[0x3100:0x31C0] = rom0.b[HUD_TXT_ADDR:HUD_TXT_ADDR + 0xC0]
    h[0x31C0:0x3240] = rom0.b[HUD_BON_ADDR:HUD_BON_ADDR + 0x80]   # the bonus texts (CPU 0 9C0Ch)
    return bytes(h)


def write_dat(pages, path):
    """NEXTRUN.DAT: 16-byte header ("NRDAT", format, first page, count) then the 8K pages."""
    n = max(pages) - DATA_FIRST + 1
    hdr = bytearray(16)
    hdr[0:5] = b"NRDAT"
    hdr[5], hdr[6], hdr[7] = DATA_FMT, DATA_FIRST, (SND_FIRST_PAGE or DATA_FIRST + n) - DATA_FIRST
    with open(path, "wb") as f:
        f.write(hdr)
        for pg in range(DATA_FIRST, DATA_FIRST + n):
            f.write(pages.get(pg, bytes(PAGE)))


def all_pages(rom_path):
    rom0, rom1 = romdata.load(rom_path)
    pages = {}
    for k, p in enumerate(height_pages(rom1)):
        pages[HEIGHT_PAGE + k] = p
    for k, p in enumerate(colour_pages(rom1)):
        pages[COLOUR_PAGE + k] = p
    for k, p in enumerate(runs_pages(romdata.load_road_rom(rom_path))):
        pages[RUNS_PAGE + k] = p
    import sprites
    pats, info, _ = sprites.car_pages(rom_path, rom0)
    for k, pg in enumerate(pats):
        pages[CAR_PAGE0 + k] = pg
    pages[CAR_INFO_PAGE] = info
    levels = []
    for i in range(15):
        ps, lvl = stage_pages(rom0, rom1, i)
        for k, p in enumerate(ps):
            pages[STAGE_PAGE0 + i * 3 + k] = p
        levels.append(lvl)
    sp, _ = split_pages(rom0, rom1)
    for k, pg in enumerate(sp):
        pages[SPLIT_PAGE0 + k] = pg
    for k, pg in enumerate(horizon_pages(rom_path, rom0)):
        pages[HZ_DIR_PAGE + k] = pg
    return pages, levels, rom0, rom1
