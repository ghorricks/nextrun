#!/usr/bin/env python3
"""Next-Run converter: makes NEXTRUN.DAT from YOUR OutRun revision B ROM set.

    python3 nextrun_convert.py outrun.zip              -> NEXTRUN.DAT
    python3 nextrun_convert.py outrun.zip --preview 1  -> also full-screen previews of stage 1

Copy NEXTRUN.DAT next to NEXTRUN.NEX on the Next's SD card. The engine (.nex) holds no
Sega data and can be downloaded and updated freely; NEXTRUN.DAT is read from the ROMs
you own, so it is for your own use only. Rerun this when the engine says the data is
for another build.
"""
import argparse
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import pack  # noqa: E402


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("roms", help="OutRun revision B ROM set: .zip or folder")
    ap.add_argument("-o", "--out", default="NEXTRUN.DAT")
    ap.add_argument("--preview", type=int, metavar="STAGE", help="write full-screen previews of a stage (1-15)")
    a = ap.parse_args()
    pages, levels, rom0, rom1 = pack.all_pages(a.roms)
    pack.write_dat(pages, a.out)
    print(f"wrote {a.out} (data format {pack.DATA_FMT}, horizon blocks included)")
    import sprites
    spr = os.path.join(os.path.dirname(os.path.abspath(a.out)), "NEXTRUN.SPR")
    with open(spr, "wb") as f:
        f.write(sprites.spr_file(a.roms, rom0))
    print(f"wrote {spr} (roadside scenery graphics)")
    if a.preview:
        import subprocess
        subprocess.run([sys.executable, os.path.join(HERE, "ref_preview.py"), a.roms, str(a.preview - 1)], check=True)


if __name__ == "__main__":
    main()
