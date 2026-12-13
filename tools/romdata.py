"""Next-Run: read track data from a user-supplied OutRun (revision B) ROM set.

No ROM data is contained in this file. ROM names, checksums and table addresses
are taken from the CannonBall project (Copyright Chris White), whose licence
permits non-commercial derivative works - see LICENSE-CANNONBALL.txt.
"""
import math
import os
import zipfile
import zlib

PROGRAM_ROMS = {
    # name: (rom, offset) - both CPUs use 2-way interleaving (even/odd bytes)
    "epr-10380b.133": ("rom0", 0x00000, 0x1F6CADAD),
    "epr-10382b.118": ("rom0", 0x00001, 0xC4C3FA1A),
    "epr-10381b.132": ("rom0", 0x20000, 0xBE8C412B),
    "epr-10383b.117": ("rom0", 0x20001, 0x10A2014A),
    "epr-10327a.76":  ("rom1", 0x00000, 0xE28A5BAF),
    "epr-10329a.58":  ("rom1", 0x00001, 0xDA131C81),
    "epr-10328a.75":  ("rom1", 0x20000, 0xD5EC5E5D),
    "epr-10330a.57":  ("rom1", 0x20001, 0xBA9EC82A),
}

# Addresses (revision B / USA), from CannonBall's oaddresses.hpp
ROAD_SEG_TABLE   = 0xE528
ROAD_DATA_LOOKUP = 0x1224
ROAD_SEG_TABLE_SPLIT = 0x1DFA4                      # rom0: the stage-end split section (no palettes)
ROAD_DATA_SPLIT = 0x3A33E                           # rom1: its CPU1 path
PAL_SKY_TABLE    = 0x17590
PAL_GND_TABLE    = 0x17350
ROAD_END         = 0x79C    # stage length in road positions
ROAD_END_CPU1    = 0x904    # path entries available (includes look-ahead)
ROAD_HEIGHT_LOOKUP = 0x220A # CPU1 table of height block addresses

# Stage mapping (USA) and the order stages appear in the 15-stage pyramid
STAGE_MAPPING_USA = [
    0x3C, 0, 0, 0, 0, 0, 0, 0,
    0x1E, 0x3B, 0, 0, 0, 0, 0, 0,
    0x20, 0x2F, 0x2A, 0, 0, 0, 0, 0,
    0x2D, 0x35, 0x33, 0x21, 0, 0, 0, 0,
    0x32, 0x23, 0x38, 0x22, 0x26, 0, 0, 0,
]
STAGE_ORDER = [0, 0x8, 0x9, 0x10, 0x11, 0x12, 0x18, 0x19, 0x1A, 0x1B, 0x20, 0x21, 0x22, 0x23, 0x24]


class Rom:
    def __init__(self, size):
        self.b = bytearray(size)

    def r8(self, a):
        return self.b[a]

    def r16(self, a, signed=True):
        v = (self.b[a] << 8) | self.b[a + 1]
        return v - 0x10000 if signed and v & 0x8000 else v

    def r32(self, a):
        return (self.b[a] << 24) | (self.b[a + 1] << 16) | (self.b[a + 2] << 8) | self.b[a + 3]


def _open_files(path):
    """Return {lowercase filename: bytes} from a .zip or a folder."""
    files = {}
    if os.path.isdir(path):
        for n in os.listdir(path):
            p = os.path.join(path, n)
            if os.path.isfile(p):
                with open(p, "rb") as f:
                    files[n.lower()] = f.read()
    else:
        with zipfile.ZipFile(path) as z:
            for i in z.infolist():
                files[os.path.basename(i.filename).lower()] = z.read(i)
    return files


def load_road_rom(path):
    """Decode the road graphics ROM (opr-10185.11): 256 lines x 512 pixels, values 0-3."""
    files = _open_files(path)
    r = files.get("opr-10185.11") or {zlib.crc32(v): v for v in files.values()}.get(0x22794426)
    lines = []
    for y in range(256):
        src = y * 0x40
        row = bytearray(512)
        for x in range(512):
            row[x] = ((r[src + x // 8] >> (~x & 7)) & 1) | (((r[src + x // 8 + 0x4000] >> (~x & 7)) & 1) << 1)
            if 248 <= x < 256 and row[x] == 3:
                row[x] = 7
        lines.append(row)
    return lines


def load(path):
    files = _open_files(path)
    by_crc = {zlib.crc32(v): v for v in files.values()}
    roms = {"rom0": Rom(0x40000), "rom1": Rom(0x40000)}
    problems = []
    for name, (rom, off, crc) in PROGRAM_ROMS.items():
        data = files.get(name) or by_crc.get(crc)
        if data is None:
            problems.append(f"missing {name}")
            continue
        if zlib.crc32(data) != crc:
            problems.append(f"{name}: checksum {zlib.crc32(data):08X}, expected {crc:08X} (not revision B?)")
            continue
        dst = roms[rom].b
        for i, v in enumerate(data):
            dst[off + i * 2] = v
    if problems:
        raise SystemExit("ROM set problem:\n  " + "\n  ".join(problems))
    return roms["rom0"], roms["rom1"]


def sega_colour(w):
    """System 16 xBGR word -> (r, g, b) 8-bit."""
    r = ((w & 0x000F) << 1) | ((w >> 12) & 1)
    g = ((w & 0x00F0) >> 3) | ((w >> 13) & 1)
    b = ((w & 0x0F00) >> 7) | ((w >> 14) & 1)
    return tuple(round(c * 255 / 31) for c in (r, g, b))


def _pair(rom, adr):
    v = rom.r32(adr)
    return sega_colour(v >> 16), sega_colour(v & 0xFFFF)


def read_stage(rom0, rom1, i):
    off = STAGE_MAPPING_USA[STAGE_ORDER[i]] << 2
    st = rom0.r32(ROAD_SEG_TABLE + off)
    lvl = {"index": i, "id": STAGE_MAPPING_USA[STAGE_ORDER[i]]}

    # palettes
    sky_idx = rom0.r16(rom0.r32(st + 0), signed=False)
    a = rom0.r32(PAL_SKY_TABLE + sky_idx * 4)
    sky = []
    for k in range(32):
        hi, lo = _pair(rom0, a + k * 4)
        sky += [hi, lo]
    lvl["sky"] = sky                                   # 64 colours, top -> horizon
    road = {}
    for name, o in (("centre", 4), ("stripe", 8), ("side", 12), ("road", 16)):
        road[name] = _pair(rom0, rom0.r32(st + o))     # (shade A, shade B), road 1
    lvl["road_pal"] = road
    gnd_idx = rom0.r16(rom0.r32(st + 20), signed=False)
    a = rom0.r32(PAL_GND_TABLE + gnd_idx * 4)
    gnd = []
    for k in range(8):
        hi, lo = _pair(rom0, a + k * 4)
        gnd += [hi, lo]
    lvl["ground"] = gnd                                 # 16 colours

    # curve segments: (position, curve, type) until position == -1
    ca = rom0.r32(st + 24)
    curves = []
    while True:
        p = rom0.r16(ca)
        if p == -1 or len(curves) > 200:
            break
        curves.append((p, rom0.r16(ca + 2), rom0.r16(ca + 4)))
        ca += 6
    lvl["curves"] = curves

    # width/height segments
    wa = rom0.r32(st + 28)
    wh = []
    while len(wh) < 200:
        p = rom0.r16(wa)
        if p == -1 or (wh and p < wh[-1][0]):
            break
        flag = rom0.r16(wa + 2)
        wh.append((p, flag, rom0.r16(wa + 4), rom0.r16(wa + 6)))
        wa += 8
    lvl["width_height"] = wh

    # CPU1 path: one (dx, dy) step per road position
    pa = rom1.r32(ROAD_DATA_LOOKUP + off)
    lvl["path"] = [(rom1.r16(pa + k * 4), rom1.r16(pa + k * 4 + 2)) for k in range(ROAD_END_CPU1)]
    lvl["path_bytes"] = bytes(rom1.b[pa:pa + ROAD_END_CPU1 * 4 + 16])
    lvl["heightmap_table"] = ROAD_HEIGHT_LOOKUP
    return lvl


def derive(lvl):
    """Per road position: heading (radians), curvature (radians/position), width."""
    path = lvl["path"]
    heads = []
    for k in range(len(path) - 3):
        # the game smooths over 4 steps (set_tilemap_x)
        x = sum(p[0] for p in path[k:k + 4])
        y = sum(p[1] for p in path[k:k + 4])
        heads.append(math.atan2(x, y))
    curv = []
    for k in range(len(heads) - 1):
        d = heads[k + 1] - heads[k]
        d = (d + math.pi) % (2 * math.pi) - math.pi
        curv.append(d)
    curv.append(0.0)
    # road width per position (instant changes ramped over the stated speed)
    width = []
    cur = 0x1C2 if lvl["index"] == 0 else None
    events = [(p, w, c) for (p, flag, w, c) in lvl["width_height"] if flag != 0]
    if cur is None:
        cur = events[0][1] if events else 0xD4
    target, rate, ei = cur, 0, 0
    for pos in range(ROAD_END + 64):
        while ei < len(events) and events[ei][0] <= pos:
            target, rate = events[ei][1], max(1, abs(events[ei][2]))
            ei += 1
        if cur < target:
            cur = min(target, cur + rate)
        elif cur > target:
            cur = max(target, cur - rate)
        width.append(cur)
    lvl["heading"], lvl["curvature"], lvl["width"] = heads, curv, width
    return lvl


def read_split(rom0, rom1):
    """The road split section shown at the end of stages 1-4 (curves, width/height, path)."""
    lvl = {"index": -1, "id": "split"}
    ca = rom0.r32(ROAD_SEG_TABLE_SPLIT + 0)
    curves = []
    while True:
        p = rom0.r16(ca)
        if p == -1 or len(curves) > 200:
            break
        curves.append((p, rom0.r16(ca + 2), rom0.r16(ca + 4)))
        ca += 6
    lvl["curves"] = curves
    wa = rom0.r32(ROAD_SEG_TABLE_SPLIT + 4)
    wh = []
    while len(wh) < 200:
        p = rom0.r16(wa)
        if p == -1 or (wh and p < wh[-1][0]):
            break
        wh.append((p, rom0.r16(wa + 2), rom0.r16(wa + 4), rom0.r16(wa + 6)))
        wa += 8
    lvl["width_height"] = wh
    pa = ROAD_DATA_SPLIT
    lvl["path_bytes"] = bytes(rom1.b[pa:pa + ROAD_END_CPU1 * 4 + 16])
    return lvl


# the sound board: Z80 program (with the music data) and the SegaPCM sample ROMs, in the
# order NEXTRUN.DAT keeps them (32K each); they only go to the Pi Zero's sound program
SOUND_ROMS = [("epr-10187.88", 0xA10ABAA9), ("opr-10193.66", 0xBCD10DDE),
              ("opr-10192.67", 0x770F1270), ("opr-10191.68", 0x20A284AB),
              ("opr-10190.69", 0x7CAB70E2), ("opr-10189.70", 0x01366B54),
              ("opr-10188.71", 0xBAD30AD9)]


def load_sound_roms(path):
    files = _open_files(path)
    by_crc = {zlib.crc32(v): v for v in files.values()}
    out = []
    for name, crc in SOUND_ROMS:
        data = files.get(name) or by_crc.get(crc)
        if data is None or zlib.crc32(data) != crc:
            raise SystemExit(f"missing or wrong {name}")
        out.append(data)
    return out
