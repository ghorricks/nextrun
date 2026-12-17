# Genesis / Mega Drive OutRun – data extraction tools

These are research tools for the 1991 Sega Mega Drive port of OutRun. Next-Run can use them
as an optional second art source alongside the arcade ROMs.

**No ROM data or ROM-derived graphics belong in this repo.** The scripts read your own ROM
and write into `tools/genesis/out/`, which git ignores.

See [FORMATS.md](FORMATS.md) for the resource directory, sprite, LZSS and stage formats.

## Requirements

Python 3 with `numpy` and `Pillow`. `dis.py` also needs `capstone`.

## Usage

Run each script with your ROM and an output folder:

```sh
ROM=path/to/OutRun.md
python3 tools/genesis/sprites.py   $ROM tools/genesis/out/spr80   # $80 sprite sets (trackside, signs, CHECK gate)
python3 tools/genesis/sprites81.py $ROM tools/genesis/out/spr81   # $81 sets (traffic, Ferrari, crashes, endings)
python3 tools/genesis/stages.py    $ROM tools/genesis/out/stages.png   # 15 stage horizons
python3 tools/genesis/overview.py  tools/genesis/out/spr80 tools/genesis/out/overview.png
python3 tools/genesis/tilesheet.py $ROM tools/genesis/out          # raw 4bpp view of each 64 KB of the ROM
python3 tools/genesis/dis.py $ROM 200 20000 tools/genesis/out/dis.txt   # 68000 disassembly of a range (hex)
```

The expected ROM is SHA-1 `95d2055ffd679ab19f0d4ca0af62a0d565bc258e`
(OutRun USA/Europe, GM 00004052-00, checksum $D2B5).

## Status

| area | status |
|---|---|
| $80 sprite sets | 51 decoded |
| $81 streamed sets | 34 of 34, each matching its stored size exactly |
| stage horizons | 15 of 15, each matching its stored size exactly |
| $83 packed resources | not decoded yet |
| 4004 / 4017 start-line gantry | not decoded yet |
| road rendering code | not traced yet |

Palettes are paired by ID, so some may be slightly off.

## Next step

Convert these into Next sprite and palette data, as an optional Genesis input to the
`NEXTRUN.DAT` builder. Start with traffic (5000–5005) and the CHECK gate (4014).
