import struct
def lzss(rom, p, n):
    """OutRun MD LZSS: 4KB ring (zero-filled) starting at $FEE, flag byte LSB first,
    1 = literal, 0 = 12-bit pos (b0 | (b1&$F0)<<4), len (b1&$F)+3. n = packed size."""
    ring = bytearray(4096); r = 0xFEE; out = bytearray(); end = p + n; flags = 0
    while p < end:
        flags >>= 1
        if not flags & 0x100:
            flags = rom[p] | 0xFF00; p += 1
            if p >= end: break
        if flags & 1:
            c = rom[p]; p += 1; out.append(c); ring[r] = c; r = (r + 1) & 0xFFF
        else:
            if p + 1 >= end: break
            b0, b1 = rom[p], rom[p + 1]; p += 2
            pos = b0 | ((b1 & 0xF0) << 4)
            for k in range((b1 & 0xF) + 3):
                c = ring[(pos + k) & 0xFFF]; out.append(c); ring[r] = c; r = (r + 1) & 0xFFF
    return bytes(out)
