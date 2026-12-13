// Next-Run: the parts of CannonBall's RomLoader the sound code uses
// (the ROM images are filled in by nrsound.cpp from files on the Pi's RAM disk)
#include <cstring>
#include "romloader.hpp"

RomLoader::RomLoader() { rom = 0; length = 0; loaded = false; }
RomLoader::~RomLoader() { unload(); }
void RomLoader::init(const uint32_t len)
{
    unload();
    length = len;
    rom = new uint8_t[len];
    memset(rom, 0, len);
}
void RomLoader::unload() { delete[] rom; rom = 0; loaded = false; }
