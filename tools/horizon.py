"""Horizon layers (the arcade's two scrolling tilemaps) for the Next engine.

Reads the stage tilemaps, tile graphics and palettes from the player's own ROMs and
packs one block per stage for NEXTRUN.DAT. The on-Next converter (src/horizon_cv.asm)
builds the same bytes. Nothing here is ever shipped: the data comes from the ROM set.

Block layout (one per stage, starting on an 8K page of the file):
  0   fh, bh            layer heights in tiles (front, back)
  2   ntiles (word)     tiles in the block
  4   ncol              colours used (palette entries 128..128+ncol-1)
  6   tiles_off (word)  offset of tile 1
  32  palette           128 x 2 bytes (NextReg 44h pairs, 9-bit)
  288 front map         256 columns x fh rows, column-major, words (0 = empty)
  ..  back map          192 columns x bh rows
  tiles_off             64 bytes each, column-major 8x8, 0 = transparent, else 128 + colour
"""
import struct
import zlib
import romdata
from pack import q9, nreg9

TILE_ROMS = [  # plane, offset, name, crc
    (0, 0x0000, "opr-10268.99", 0x95344B04), (0, 0x8000, "opr-10232.102", 0x776BA1EB),
    (1, 0x0000, "opr-10267.100", 0xA85BB823), (1, 0x8000, "opr-10231.103", 0x8908BCBF),
    (2, 0x0000, "opr-10266.101", 0x9F6F1A74), (2, 0x8000, "opr-10230.104", 0x686F5E50),
]
TILES_DEF_LOOKUP, TILES_TABLE = 0x17E84, 0x17EAC
TILE_PAL_SEL, TILE_PAL_DATA, TILEMAP_PALS = 0x16FD8, 0x17050, 0xDF9C
FG_COLS, BG_COLS = 256, 192
HDR, PAL_OFF, MAP_OFF = 32, 32, 288
PAGE = 0x2000
FG_PAGES = [(0, 1), (1, 2), (2, 3), (3, 0)]   # page select (TILES_PAGE_FG1 / BG1), by bits 9-10
BG_PAGES = [(0, 1), (1, 2), (2, 0)]
V_OFF = 10                            # tilemap v-scroll offset (the same for every stage)

# per-level palette patches (OTiles::init_tilemap_palette): (blocks-1, source offset, palette RAM offset)
PAL_PATCH = {
    0x1E: [(2, 0xC0, 0x780), (0, 0x100, 0x5F0)], 0x3B: [(0, 0x60, 0x5F0), (1, 0x20, 0x5A0)],
    0x25: [(0, 0x60, 0x5F0), (1, 0x20, 0x5A0)], 0x2F: [(3, 0xE0, 0x600)],
    0x35: [(3, 0x00, 0x3C0), (7, 0x10, 0x0C0)], 0x21: [(3, 0x120, 0x600), (1, 0x130, 0x6C0)],
    0x32: [(1, 0xF0, 0x2A0), (2, 0x40, 0x780)], 0x23: [(1, 0x80, 0x2A0)],
    0x38: [(1, 0x110, 0x6C0), (1, 0x30, 0x780)], 0x22: [(3, 0x50, 0x600), (7, 0x90, 0x0C0)],
    0x26: [(1, 0xD0, 0x2A0), (1, 0xB0, 0x720), (0, 0xB0, 0x7B0)],
}


def load_tiles(path):
    files = romdata._open_files(path)
    by_crc = {zlib.crc32(v): v for v in files.values()}
    planes = [bytearray(0x10000) for _ in range(3)]
    for p, off, name, crc in TILE_ROMS:
        d = files.get(name) or by_crc.get(crc)
        if d is None or zlib.crc32(d) != crc:
            raise SystemExit(f"tile ROM {name} missing or wrong")
        planes[p][off:off + 0x8000] = d
    return planes


def read_maps(rom0, addr, pages, h):
    """Decode a compressed name table set: pages x h rows x 64. Returns rows top to bottom
    of a (64*pages)-column panorama."""
    rows = [[0] * (64 * pages) for _ in range(h)]
    a = addr
    for pg in range(pages):
        for j in range(h):                 # first row read is the bottom one
            r = rows[h - 1 - j]
            x = 0
            while x < 64:
                d = rom0.r16(a, False)
                a += 2
                if d == 0:
                    v, n = rom0.r16(a, False), rom0.r16(a + 2, False)
                    a += 4
                    for _ in range(n + 1):
                        r[pg * 64 + x] = v
                        x += 1
                        if x >= 64:
                            break
                else:
                    r[pg * 64 + x] = d
                    x += 1
    return rows


def palette_ram(rom0, level):
    pal = {}
    for i in range(120):
        o = rom0.r8(TILE_PAL_SEL + i) << 4
        for k in range(8):
            pal[(8 + i) * 8 + k] = rom0.r16(TILE_PAL_DATA + o + k * 2, False)
    for n, s, d in PAL_PATCH.get(level, []):
        e = d // 2
        for blk in range(n + 1):
            for k in range(8):
                pal[e + blk * 8 + k] = rom0.r16(TILEMAP_PALS + s + k * 2, False)
    return pal


def stage_block(rom0, planes, i):
    sid = romdata.STAGE_ORDER[i]
    level = romdata.STAGE_MAPPING_USA[sid]
    a = TILES_TABLE + (rom0.r8(TILES_DEF_LOOKUP + sid) << 2) * 3
    fh, bh = rom0.r8(a), rom0.r8(a + 1)
    fmap = read_maps(rom0, rom0.r32(a + 2), 4, fh)
    bmap = read_maps(rom0, rom0.r32(a + 6), 3, bh)
    pal = palette_ram(rom0, level)
    tiles, tile_no, colours, col_no = [], {}, [], {}

    def tile(w):
        code, p = w & 0x1FFF, (w >> 6) & 0x7F
        if code == 0:
            return 0
        if (code, p) in tile_no:
            return tile_no[(code, p)]
        t = bytearray(64)
        for x in range(8):
            for y in range(8):
                i8 = code * 8 + y
                bit = 7 - x
                c = ((planes[0][i8] >> bit) & 1) | (((planes[1][i8] >> bit) & 1) << 1) | (((planes[2][i8] >> bit) & 1) << 2)
                if c:
                    rgb = q9(romdata.sega_colour(pal.get(p * 8 + c, 0)))
                    if rgb not in col_no:
                        col_no[rgb] = min(len(colours), 126)
                        colours.append(rgb)
                    t[x * 8 + y] = 128 + col_no[rgb]
        tiles.append(bytes(t))
        tile_no[(code, p)] = len(tiles)
        return len(tiles)

    out = bytearray(MAP_OFF)
    for cols, h, m in ((FG_COLS, fh, fmap), (BG_COLS, bh, bmap)):
        for t in range(cols):
            for r in range(h):
                out += struct.pack("<H", tile(m[r][t]))
    tiles_off = (len(out) + 63) & ~63
    out = out.ljust(tiles_off, b"\0")
    for t in tiles:
        out += t
    out[0], out[1] = fh, bh
    struct.pack_into("<HBxH", out, 2, len(tiles), min(len(colours), 127), tiles_off)
    for k, rgb in enumerate(colours[:127]):
        r, g, b = rgb
        out[PAL_OFF + 2 * k] = (r << 5) | (g << 2) | (b >> 1)
        out[PAL_OFF + 2 * k + 1] = b & 1
    n = (len(out) + PAGE - 1) // PAGE
    return bytes(out.ljust(n * PAGE, b"\0"))


def font_code(ch):
    """Text-layer tile of an ASCII character in the arcade's font (None: not in it)."""
    if "A" <= ch <= "Z" or "0" <= ch <= "9" or ch == "-":
        return ord(ch)
    if ch == ".":
        return 0x5B
    return None


HUD_PAL = 0x16ED8          # text layer palettes (8 colours each)
FONT_PALS = (2, 3)          # the arcade's grey (normal text) and pink (highlight)


def font_page(planes, rom0):
    """For the directory page: glyph flags (80h, ASCII 32..95), the two text palettes'
    colours 1-7 as NextReg 44h pairs (C0h), 1-bit glyphs (100h, 8 column bytes, bit 0 =
    top row) and the glyphs' pixels 0-7 (1000h, 64 bytes each, column-major)."""
    flags, glyphs, pixels = bytearray(64), bytearray(512), bytearray(4096)
    for k in range(64):
        code = font_code(chr(32 + k))
        if code is None:
            continue
        flags[k] = 1
        for x in range(8):
            col = 0
            for y in range(8):
                i = code * 8 + y
                v = sum(((planes[p][i] >> (7 - x)) & 1) << p for p in range(3))
                pixels[k * 64 + x * 8 + y] = v
                if v:
                    col |= 1 << y
            glyphs[k * 8 + x] = col
    pal = bytearray()
    for p in FONT_PALS:
        for c in range(1, 8):
            pal += bytes(nreg9(q9(romdata.sega_colour(rom0.r16(HUD_PAL + p * 16 + c * 2, False)))))
    return bytes(flags), bytes(pal), bytes(glyphs), bytes(pixels)


def all_blocks(rom_path, rom0):
    planes = load_tiles(rom_path)
    return [stage_block(rom0, planes, i) for i in range(15)], font_page(planes, rom0)


# ---------------------------------------------------------------------------
# reference scroll state (OTiles::h_scroll_tilemaps / v_scroll_tilemaps, no split)

def s32(v):
    v &= 0xFFFFFFFF
    return v - (1 << 32) if v & 0x80000000 else v


def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def tilemap_target(path_words):
    """ORoad::set_tilemap_x from the next 8 path words (x, y pairs)."""
    x = s16(path_words[0] + path_words[2] + path_words[4] + path_words[6])
    y = s16(path_words[1] + path_words[3] + path_words[5] + path_words[7])
    xa, ya = abs(x), abs(y)

    def div(a, b):                      # 68000 divs: truncates towards zero
        q = abs(a) // abs(b)
        return q if (a < 0) == (b < 0) else -q
    if ya > xa:
        sx = div(0x100 * x, y)
    else:
        sx = div(-0x100 * y, x) if x else 0
    if x > 0:
        sx += 0x200
    elif x < 0:
        sx += 0x600
    elif y >= 0:
        sx += 0x200
    else:
        sx += 0x600
    if ya > xa:
        sx += -0x200 if x * y >= 0 else 0x200
    return s16(sx)


class Scroll:
    def __init__(self):
        self.h_scr = 0          # tilemap_h_scr (32-bit)
        self.target = 0         # oroad.tilemap_h_target
        self.hb = 0             # horizon_y_bak
        self.hy2 = 0            # horizon_y2

    def tick(self):
        tgt = ((self.target << 5) & 0xFFFF) << 16
        dx = s32(tgt - (self.h_scr << 5))
        if dx:
            dx >>= 8
            if dx == 0:
                self.h_scr = (self.h_scr & 0xFFFF) | ((self.target & 0xFFFF) << 16)
            else:
                self.h_scr = s32(self.h_scr + dx)
        self.hb = (self.hb + self.hy2) >> 1

    # The hardware takes only the low 9 bits of each layer's scroll; bits 9-10 pick
    # which two 512-pixel name tables sit left (TL) and right (TR) in its 1024 window.
    def fg_hs(self):
        return (-(self.h_scr >> 16)) & 0xFFFF

    def bg_hs(self):
        h = (-(self.h_scr >> 16)) & 0x7FF
        return (h + (h << 1)) >> 2

    @staticmethod
    def col_map(hs, pages):
        """Panorama x (page * 512 + x in page) of each of the 320 screen columns."""
        tl, tr = pages[(hs >> 9) & 3]
        s = (192 - (hs & 0x1FF)) & 1023
        out = []
        for c in range(320):
            v = (s + c) & 1023
            out.append((tl if v < 512 else tr) * 512 + (v & 511))
        return out

    def bottom(self):
        """Arcade line just below the layers' last row."""
        return self.hb + V_OFF


def render(frame, block, scroll, road_top):
    """Draw both layers over frame[x][y] (Layer 2 rows, arcade line + 16) above road_top
    (first arcade line of road)."""
    fh, bh = block[0], block[1]
    tiles_off = struct.unpack_from("<H", block, 6)[0]
    bot = scroll.bottom()
    fg_map = MAP_OFF
    bg_map = MAP_OFF + FG_COLS * fh * 2
    for base, cols, h, cmap in ((bg_map, BG_COLS, bh, Scroll.col_map(scroll.bg_hs(), BG_PAGES)),
                                (fg_map, FG_COLS, fh, Scroll.col_map(scroll.fg_hs(), FG_PAGES))):
        if not h:
            continue
        top = bot - 8 * h
        for c in range(320):
            px = cmap[c]
            t = px >> 3
            for r in range(h):
                n = struct.unpack_from("<H", block, base + (t * h + r) * 2)[0]
                if not n:
                    continue
                src = tiles_off + (n - 1) * 64 + (px & 7) * 8
                for yy in range(8):
                    y = top + r * 8 + yy
                    if 0 <= y < 224 and y < road_top:
                        v = block[src + yy]
                        if v:
                            frame[c][y + 16] = v
