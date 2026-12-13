// ---------------------------------------------------------------------------
// nrsound: Next-Run's arcade sound on the Spectrum Next's Pi Zero (NextPi).
//
// Runs CannonBall's port of OutRun's sound program (YM2151 FM music and the
// SegaPCM samples) from the player's own sound ROMs, and plays it through the
// Pi's I2S output, which the Next mixes into its own audio. The Next sends
// short commands down the Pi's serial console:
//
//   01 c              play sound command c (CannonBall's sound::*, e.g. 81h music)
//   02 h l v a b c d  engine data: pitch high, pitch low, volume, traffic 1-4
//   03                quit
//   04                ping: answers 'K'
//   05 v              volume 0-16 (16 = full)
//
// Usage: nrsound DIR           (DIR holds snd.bin: sound program 32K, samples 192K)
//        nrsound DIR -w OUT.WAV SECONDS < commands   (test: write a WAV)
//
// The sound code is CannonBall's (cannonball/, see its LICENSE.txt);
// ALSA output through tinyalsa (tinyalsa/, see its NOTICE).
// ---------------------------------------------------------------------------
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <poll.h>
#include <signal.h>
#include <termios.h>
#include <unistd.h>

#include "roms.hpp"
#include "engine/audio/osound.hpp"
#include "hwaudio/segapcm.hpp"
#include "hwaudio/ym2151.hpp"
extern "C" {
#include <tinyalsa/pcm.h>
}

Roms roms;
OSound osound;

static const int RATE = 44100;
static const int FPS  = 60;                 // 735 samples a frame
static const uint32_t SOUND_CLOCK = 4000000;

// --- the 68000 side of CannonBall's OSoundInt: command queue and engine data ---
static uint8_t pcm_ram[0x100];
static uint8_t queue[32];
static int q_head, q_tail, q_n;
static uint8_t engine_data[8];
static double audio_ticks;

static void queue_sound(uint8_t snd)
{
    if (q_n < 32) { queue[q_tail] = snd; q_tail = (q_tail + 1) & 31; q_n++; }
}

static void play_queued_sound()
{
    if (q_n) { osound.command_input = queue[q_head]; q_head = (q_head + 1) & 31; q_n--; }
    else       osound.command_input = sound::RESET;
    for (int i = 1; i < 8; i++) osound.engine_data[i] = engine_data[i];
}

static void sound_tick()
{
    audio_ticks += 125.0 / FPS;             // the sound program runs 125 times a second
    int n = (int) audio_ticks;
    for (int i = 0; i < n; i++) { play_queued_sound(); osound.tick(); }
    audio_ticks -= n;
}

// --- files ---
static bool load(const char* dir, const char* name, uint8_t* dst, size_t len, long at = 0)
{
    char p[512];
    snprintf(p, sizeof p, "%s/%s", dir, name);
    FILE* f = fopen(p, "rb");
    if (!f) return false;
    fseek(f, at, SEEK_SET);
    size_t n = fread(dst, 1, len, f);
    fclose(f);
    return n == len;
}

// --- serial commands ---
static int volume = 16;
static bool quit = false;
static uint8_t pk[8];
static int pk_n, pk_len;

static void command_byte(uint8_t b)
{
    if (pk_n == 0)
    {
        switch (b)
        {
            case 1: pk_len = 2; break;
            case 2: pk_len = 8; break;
            case 3: quit = true; return;
            case 4: { ssize_t r = write(1, "K", 1); (void) r; } return;
            case 5: pk_len = 2; break;
            default: return;                // not a command: skip (resync)
        }
    }
    pk[pk_n++] = b;
    if (pk_n < pk_len) return;
    pk_n = 0;
    switch (pk[0])
    {
        case 1: queue_sound(pk[1]); break;
        case 2: for (int i = 1; i < 8; i++) engine_data[i] = pk[i]; break;
        case 5: volume = pk[1] > 16 ? 16 : pk[1]; break;
    }
}

static void read_commands(bool block_ok)
{
    struct pollfd p = { 0, POLLIN, 0 };
    while (poll(&p, 1, 0) > 0)
    {
        if (!(p.revents & POLLIN)) { if (!block_ok) quit = true; return; }
        uint8_t buf[256];
        ssize_t n = read(0, buf, sizeof buf);
        if (n <= 0) { if (!block_ok) quit = true; return; }
        for (ssize_t i = 0; i < n; i++) command_byte(buf[i]);
    }
}

// --- output: ALSA (tinyalsa), else aplay, else a WAV file for tests ---
static struct pcm* alsa;
static FILE* pipe_out;
static FILE* wav;
static uint32_t wav_bytes;

static bool open_alsa()
{
    struct pcm_config c;
    memset(&c, 0, sizeof c);
    c.channels = 2; c.rate = RATE; c.period_size = 512; c.period_count = 4;
    c.format = PCM_FORMAT_S16_LE;
    for (unsigned card = 0; card < 4; card++)
    {
        alsa = pcm_open(card, 0, PCM_OUT, &c);
        if (alsa && pcm_is_ready(alsa)) return true;
        if (alsa) pcm_close(alsa);
        alsa = 0;
    }
    return false;
}

static void wav_header(uint32_t bytes)
{
    uint32_t v;
    fseek(wav, 0, SEEK_SET);
    fwrite("RIFF", 1, 4, wav); v = 36 + bytes; fwrite(&v, 4, 1, wav);
    fwrite("WAVEfmt ", 1, 8, wav); v = 16; fwrite(&v, 4, 1, wav);
    uint16_t s = 1; fwrite(&s, 2, 1, wav); s = 2; fwrite(&s, 2, 1, wav);
    v = RATE; fwrite(&v, 4, 1, wav); v = RATE * 4; fwrite(&v, 4, 1, wav);
    s = 4; fwrite(&s, 2, 1, wav); s = 16; fwrite(&s, 2, 1, wav);
    fwrite("data", 1, 4, wav); fwrite(&bytes, 4, 1, wav);
}

static void out(int16_t* buf, int frames)
{
    size_t bytes = frames * 4;
    if (wav) { fwrite(buf, 1, bytes, wav); wav_bytes += bytes; }
    else if (alsa) { if (pcm_write(alsa, buf, bytes)) { pcm_prepare(alsa); } }
    else if (pipe_out) fwrite(buf, 1, bytes, pipe_out);
}

static struct termios tio_old;
static bool tio_set;
static void tty_restore() { if (tio_set) tcsetattr(0, TCSANOW, &tio_old); }

int main(int argc, char** argv)
{
    if (argc < 2) { fprintf(stderr, "usage: nrsound DIR [-w OUT.WAV SECONDS]\n"); return 1; }
    const char* dir = argv[1];
    double seconds = 0;
    if (argc >= 5 && !strcmp(argv[2], "-w")) { wav = fopen(argv[3], "wb"); seconds = atof(argv[4]); }

    roms.z80.init(0x10000);
    roms.pcm.init(0x60000);
    // snd.bin: the sound program (32K) then the six sample ROMs (32K each, at 64K steps)
    bool ok = load(dir, "snd.bin", roms.z80.rom, 0x8000);
    for (int i = 0; i < 6 && ok; i++)
        ok = load(dir, "snd.bin", roms.pcm.rom + i * 0x10000, 0x8000, 0x8000L + i * 0x8000L);
    if (!ok) { printf("NRSOUND NOROMS\r\n"); fflush(stdout); return 2; }

    SegaPCM* pcm = new SegaPCM(SOUND_CLOCK, &roms.pcm, pcm_ram, SegaPCM::BANK_512);
    YM2151* ym = new YM2151(0.5f, SOUND_CLOCK);
    pcm->init(RATE, FPS);
    ym->init(RATE, FPS);
    osound.init(ym, pcm_ram);
    engine_data[sound::ENGINE_VOL] = 0x3F;

    if (!wav)
    {
        if (!open_alsa())
            pipe_out = popen("aplay -q -t raw -f S16_LE -c 2 -r 44100 --buffer-time=80000 -", "w");
        if (!alsa && !pipe_out) { printf("NRSOUND NOAUDIO\r\n"); fflush(stdout); return 3; }
        if (isatty(0) && tcgetattr(0, &tio_old) == 0)
        {
            struct termios t = tio_old;
            cfmakeraw(&t);
            t.c_cc[VMIN] = 0; t.c_cc[VTIME] = 0;
            tcsetattr(0, TCSANOW, &t);
            tio_set = true;
            atexit(tty_restore);
        }
        signal(SIGPIPE, SIG_IGN);
        printf("NRSOUND OK\r\n");
        fflush(stdout);
    }
    else wav_header(0);

    const int frames = RATE / FPS;
    static int16_t mix[2 * 2000];
    long frame_no = 0;
    while (!quit)
    {
        read_commands(wav != 0);
        sound_tick();
        pcm->stream_update();
        ym->stream_update();
        int16_t* a = pcm->get_buffer();
        int16_t* b = ym->get_buffer();
        for (int i = 0; i < frames * 2; i++)
        {
            int32_t v = ((int32_t) a[i] + b[i]) * volume / 16;
            mix[i] = v > 32767 ? 32767 : v < -32768 ? -32768 : v;
        }
        out(mix, frames);
        if (wav && ++frame_no >= (long) (seconds * FPS)) break;
    }
    if (wav) { wav_header(wav_bytes); fclose(wav); }
    if (alsa) pcm_close(alsa);
    if (pipe_out) pclose(pipe_out);
    return 0;
}
