# nrsound: Next-Run's arcade sound for NextPi.
#   make            native build (tests)
#   make pi         static ARMv6 (Pi Zero) build with zig: nrsound.arm
CXXSRC = nrsound.cpp nr_new.cpp cannonball/romloader.cpp cannonball/engine/audio/osound.cpp \
         cannonball/hwaudio/segapcm.cpp cannonball/hwaudio/soundchip.cpp cannonball/hwaudio/ym2151.cpp
INC    = -Icannonball -Itinyalsa/include
FLAGS  = -Oz -w -fno-exceptions -fno-rtti -ffunction-sections -fdata-sections

nrsound: $(CXXSRC) tinyalsa/pcm.c
	gcc -Os -w $(INC) -c tinyalsa/pcm.c -o pcm.o
	g++ $(FLAGS) $(INC) -o $@ $(CXXSRC) pcm.o
	rm -f pcm.o

ZIG    = python3 -m ziglang
TARGET = -target arm-linux-musleabihf -mcpu=arm1176jzf_s
pi: $(CXXSRC) tinyalsa/pcm.c
	$(ZIG) cc $(TARGET) -Oz -w -ffunction-sections -fdata-sections $(INC) -c tinyalsa/pcm.c -o pcm_arm.o
	for f in $(CXXSRC); do $(ZIG) c++ $(TARGET) $(FLAGS) $(INC) -c $$f -o $$(basename $$f .cpp)_arm.o || exit 1; done
	$(ZIG) c++ $(TARGET) -nostdlib++ -static -s -Wl,--gc-sections -o nrsound.arm *_arm.o
	rm -f *_arm.o
