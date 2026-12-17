# OutRun (Mega Drive, 1991) – data formats

ROM: 1 MB, header "(C)SEGA 1991.MAY", GM 00004052-00, checksum $D2B5 (valid).
SHA-1 95d2055ffd679ab19f0d4ca0af62a0d565bc258e

Worked out by static analysis (68000 disassembly plus decoding). No emulator was used.

## Resource directory – ROM $011020

Each entry is 8 bytes: `id.w, ptr.l, size.w`. An id of 0 ends the list. There are 221 entries.
The code looks resources up by id at $64F6 and $6520.

| kind | count | how to recognise it |
|---|---|---|
| palette | 78 | size = $20, 16 Mega Drive colours `0000BBB0GGG0RRR0` |
| sprite set ($80) | 51 | first byte $80: tiles are inside the resource |
| streamed sprite set ($81) | 34 | first byte $81: each list points at its own tiles |
| LZSS-packed | 55 | stage backgrounds, fonts, HUD and so on |
| other packed ($83) | 3 | not decoded yet (zero-tile bitmask / RLE unpackers at $68A8 and $6926) |

Palette pairing: sprite set $40xx uses palette $41xx, stage $10xx uses $102x
(for example $1001 → $1021), and traffic car $500n uses $510n.

## Sprite frames (shared by $80 and $81)

```
set:   type.b ?.b  tileoff.w  ntiles.w  nframes-1.w  frameoff.w × nframes
frame: attr.w  n-1.w  ?.w ?.w   normal[n].w   mirrored[n].w      (offsets from frame start)
list:  w.w h.w  ntiles-1.w  tdata.w    then pieces:
       y.w  size.b  flag.b  tile.w  x.w        (flag $FF = last piece in $81 sets;
                                                $80 sets use npieces-1 in place of tdata)
```

- `n` is 16 for size-scaled objects: index 0 is the smallest, 15 the largest, and small sizes repeat.
  For the player car, `n` is the number of poses (11 steering/hill frames).
- `size.b` is the VDP sprite size byte: width = ((s>>2)&3)+1 cells, height = (s&3)+1 cells.
- In `tile.w`, bit 11 is horizontal flip and bit 12 is vertical flip. Tiles run down each column first.
- In $81 sets, tiles are at `list + tdata`. The mirrored list points at the same tiles.
  All 34 sets decode to exactly their stored size.
- Piece x/y are relative to the object's anchor and can be negative.

## LZSS (decoder at $6722 / $67C2)

- 4 KB ring buffer, zero-filled, write position starting at $FEE.
- Flag byte, read least significant bit first: 1 means a literal byte.
- 0 means a 2-byte match: position = b0 | (b1&$F0)<<4, length = (b1&$0F)+3.
- Directory `size` = packed length.

## Stage backgrounds $1001–$100F

LZSS → `w.w=64 h.w=20 ntiles.w ?.w`, then ntiles×32 bytes of tiles, then a 64×20 name table
(VDP words). That makes each stage a 512×160 wrapping panorama: sky and far hills, plus a
near hill strip on the bottom rows for the second parallax layer. All 15 match their size exactly.

## Key resource IDs

| id | what |
|---|---|
| 5000–5005 | traffic: Porsche, Beetle, Corvette, pickup, convertible, truck (8 sizes; largest 64×48, truck 64×72). 5010–5015 are duplicates. |
| FFE0 / FFE1 | player Ferrari, 11 poses (straight, steering, hills), 80×40. Two variants. |
| FFE2 | Ferrari skid/spin, side-on |
| FFE3–FFE6 | crash roll sequences |
| FFE7 | thrown driver and passenger after a crash |
| 4005 / 4006 | curve-ahead and S-bend warning signs (16 sizes, plus their posts) |
| 4014 | CHECK banner (checkpoint gate) |
| 4015 | Left fork / Right fork sign |
| 4004, 4017 | start-line gantry pieces (layout looks odd: needs a closer look) |
| 4001–402A | trackside: palms, trees, boat house, windsurfer, billboards, windmill, rocks, cacti, statue, tower |
| FFE8–FFEA | off-road effects: dust, sand and water spray, smoke |
| 9010–9016, FFB0–FFB2 | flagman, crowd, ending driver/girl/trophy animations |
| 1001–100F | stage horizons (palettes 1021–102F) |

## Code landmarks

| address | what |
|---|---|
| $1814 / $1874 | palette DMA from RAM $FFF500 / $FFF580 (double-buffered) |
| $18F0 | sprite table DMA → VRAM $D800 |
| $1C0A–$1D90 | DMA queue at $FFB500 (8-byte entries: count, VRAM, source.l) |
| $1E14 | raw VDP command queue at $FFB540 |
| $7456 | loads the sprite-set directory into RAM $FFD000 (ids from table $74DA) |
