# Releasing

`version.txt` holds one line: `build,path,size,crc32`

    261211.03,releases/NextRun_261211.03.nex,33280,2913BF8F

* build  - `yymmdd.xx`, the number built into the engine and shown at the top of the screen
* path   - the engine `.nex` to download, relative to the repo root
* size   - bytes, to check the download is complete
* crc32  - upper-case hex CRC-32 of the file

`python3 tools/build_engine.py` does all of it: it bumps the build number, assembles the
engine, writes `releases/NextRun_<build>.nex` (engine only, no ROM data) and updates
`version.txt`. Commit and push; within a minute the worker offers the new build to every
Next that starts the game while online.

Never commit NEXTRUN.DAT or anything else made from the ROMs.
