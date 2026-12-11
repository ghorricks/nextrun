# Next-Run — milestone 2: arcade road, hills, full screen (online updates)

A ZX Spectrum Next engine that drives OutRun's real tracks, read from **your own**
OutRun revision B ROM set. Like CannonBall, the engine contains no Sega data: it reads
your ROM zip on the Next itself and makes its data file there. No PC is needed.

## What milestone 2 does

- **Arcade road pipeline:** a Z80 port of OutRun's own road generator (via CannonBall).
  - **Hills:** every hill mode the arcade uses: standard, delayed, mixed, and the horizon
    shifts on stages like Gateway. Crests hide the road behind them.
  - **Bends:** worked out from the stage's road path the way the arcade does it.
  - **Two roads:** they separate, merge and overlap, using the arcade's rule for which
    road draws on top.
  - **Road graphics:** each line copies the road ROM's own line shapes: lane markings,
    kerbs and centre line.
  - **Stripes:** colours come from the ROM's per-line stripe tables, so they scroll as the
    arcade's do.
- **Full screen:** Layer 2 at 320×256. The arcade's 320×224 picture is shown 1:1 horizontally,
  centred, with a 16-line letterbox above and below.
- **All 15 stages** in pyramid order, with each stage's road, kerb, sand and sky colours.
- **The arcade car and passengers:** decoded from your own sprite ROMs by the converter.
  - **Steering:** the three steering frames, mirrored for left turns.
  - **Passengers:** placed at the arcade's offsets, with their hair frames.
  - **Wheels and brakes:** the wheels spin using the arcade's two-palette trick, and the
    brake lights come on when you brake.
  - Shown as Next hardware sprites. Neither the engine nor this repo contains any of these
    graphics.

Not yet: horizon backgrounds, roadside scenery, traffic, the timer, route forks,
sound, and full arcade car handling (gears, skids).

## Controls

| Key | Kempston | Action |
|---|---|---|
| Q | Up | Accelerate |
| A | Down | Brake |
| O / P | Left / Right | Steer |
| SPACE | Fire | Change gear (LOW / HIGH) |
| N | | Skip to the next stage |

Gears work like OutRun's two-speed shifter. Low gear accelerates quickly and tops out
around 190 km/h. High gear is slow to pull away below 120 km/h and reaches 294 km/h.
Speed is shown top left, the build number top centre, and the gear top right.

## Getting started

1. Download the engine, `releases/NextRun_<build>.nex`, and save it on the Next's SD card as
   `NEXTRUN.NEX`. It contains no Sega data.
2. Copy your own OutRun revision B ROM zip into the same folder, named `OUTRUN.ZIP`
   (the MAME `outrun.zip` set; files are found by checksum, so their names don't matter).
3. Open `NEXTRUN.NEX` from the Browser. On the first run it shows `PREPARING GAME DATA nn%`
   while it reads the zip and writes `NEXTRUN.DAT` (once only; roughly a minute). Later runs
   load NEXTRUN.DAT straight away. Needs a 1MB Next.

When a new build changes the data format, the engine rebuilds NEXTRUN.DAT from OUTRUN.ZIP
by itself. NEXTRUN.DAT and OUTRUN.ZIP are yours: keep them for your own use and never commit
them here. The current data format is 3.

The PC converter still exists for development and makes an identical file:
`python3 tools/nextrun_convert.py path/to/outrun.zip` (add `--preview 1` for a picture).

## Online updates

At start-up the engine checks for a newer build with the `.http` dot command:
`/?version` on the Next-Run Cloudflare worker (`worker/`), whose host is in `net_host.txt`.
If there is one, it offers `UPDATE TO yymmdd.xx?`:

- **Y** downloads `/?download=<path>&part=0`, checks the "Next" header and the exact size,
  then saves the current file as `NEXTRUN.OLD` and the new one as `NEXTRUN.NEX`, and restarts.
- **N** plays the current build.

Offline, it carries on after a short "OFFLINE" note. The worker reads `version.txt` and
`releases/` from this repo, so a push is a release. See RELEASING.md.

## Rebuilding the engine (only if you change the source)

Needs [pasmo](https://pasmo.speccy.org/) on the path.

```
python3 tools/build_engine.py        # src/engine.asm -> build/engine.bin
```

## How it is tested

- `tools/arcade_road.py` is a Python port of CannonBall's road code. It is the reference.
- `tools/next_render.py` is the reference for the full-screen renderer.
- `tools/z80sim.py` is a small Z80N interpreter.
- `tools/test_m2.py` runs the .nex in the interpreter. Before each frame it copies the
  engine's state into the Python reference. Afterwards it compares the hill heights, bend
  offsets, line table and every road pixel on screen.
- `tools/test_m2b.py` drives the Python reference through each stage, loads states from
  every hill mode into the engine, and compares the results.
- `tools/speed.py` estimates the frame rate from approximate cycle counts.

Results at release: 90 frames across all 15 stages and 126 hill-mode cases matched
exactly. The speed estimate is about 12 frames per second at 28MHz.

## Memory layout

| Area | Contents |
|---|---|
| Bank 2 (0x8000) | Code |
| Bank 0 (0xC000) | Car sprites (used at start-up) |
| Bank 5 (0x5B00–0x7FFF) | Work tables |
| Banks 9–13 and 14–18 | The two Layer 2 screens (320×256, stored in columns) |
| 8K pages 40–41 | Hill blocks |
| 8K pages 42–43 | Stripe colour tables |
| 8K pages 44–45 | Road line shapes |
| 8K pages 46 onwards | Three pages per stage: info, then road path |

## Credits and licence

The road generator follows CannonBall by Chris White (https://github.com/djyt/cannonball).
The ROM names, checksums and data addresses also come from CannonBall. Its licence (in
LICENSE-CANNONBALL.txt) allows non-commercial derivative works, and requires the full source
with any modified release. Next-Run follows the same terms: no sale, no commercial use,
source included. OutRun is a trademark of SEGA. This project is not affiliated with SEGA.
