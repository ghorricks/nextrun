// Next-Run: stand-in for CannonBall's roms.hpp: only the sound ROMs
#pragma once
#include "stdint.hpp"
#include "romloader.hpp"
class Roms
{
public:
    RomLoader z80;      // epr-10187.88 (sound program and music data), 64K space
    RomLoader pcm;      // opr-10193.66 ... opr-10188.71 (samples), 32K each at 64K steps
};
extern Roms roms;
