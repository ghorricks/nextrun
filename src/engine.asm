; ---------------------------------------------------------------------------
; Next-Run - milestone 2: arcade road pipeline, hills, full screen.
; ZX Spectrum Next, Z80N @ 28MHz. Assemble with pasmo (tools/build_engine.py).
;
; The engine contains no Sega data. Track, hill, colour and road-shape data are
; converted from the user's own OutRun ROM set by tools/nextrun_convert.py.
;
; Memory:  0000-3FFF Layer 2 window while drawing (2 x 8K pages = 64 columns)
;          4000-5BFF unused (ULA off, 5B00 = NextZXOS sysvars)  5C00-7FFF work RAM (bank 5)
;          8000-BEFF code (bank 2), BF00-BFFF start-up stack; IM2 table 7D00h, jump 7E7Eh, game stack below 8000h
;          C000-FFFF data windows (height / path / runs / colours / stage info)
; Layer 2: 320x256, buffers in 16K banks 9-13 and 14-18.
; ---------------------------------------------------------------------------

NREG    MACRO   reg, val
        DB      0EDh, 091h, reg, val
        ENDM
NREGA   MACRO   reg
        DB      0EDh, 092h, reg
        ENDM
MULDE   MACRO
        DB      0EDh, 030h
        ENDM

L2_BANK_A   EQU 9
L2_BANK_B   EQU 14
HEIGHT_PAGE EQU 40
COLOUR_PAGE EQU 42
RUNS_PAGE   EQU 44
STAGE_PAGE0 EQU 46
ROAD_END    EQU 079Ch
MAX_SPEED   EQU 294
LOW_MAX     EQU 190
OFFROAD_MAX EQU 120
ON_ROAD     EQU 230

; work RAM tables
ROAD_Y      EQU 4000h          ; 512 words (ULA screen memory: the ULA is off; keeps 5B00-5CFF free for NextZXOS)
SKYCOL      EQU 5D00h          ; 224 bytes: sky colour of each line above the horizon
IMGOFF      EQU 4400h          ; 256 words: offset of each road line's image within a variant block
ROAD_X      EQU 6000h          ; 512 words
LINE_SEL    EQU 6400h          ; 224 words
COLSLICE    EQU 6600h          ; 512 bytes
LSTATE_A    EQU 6800h          ; 224 bytes
LSTATE_B    EQU 6900h          ; 224 bytes
ROAD_UNK    EQU 6A00h          ; 64 words
WHLIST      EQU 6A80h          ; 32 x 8 bytes
CURV        EQU 6B80h          ; 079Ch+320 bytes
COLTAB      EQU 7B00h          ; colour tables col0 / col1 (one page, for fast lookups)
col0        EQU COLTAB
col1        EQU COLTAB+8
CARINFO     EQU 7500h          ; car / passenger sprite info from NEXTRUN.DAT (512 bytes)
BAND        EQU 31             ; palette entry of the border bands (dark blue)
PG_AY       EQU 75             ; the 128's music player and tunes (C000h-DFFFh)
PG_AYF      EQU 76             ; NEXTRUN.AY as read
PG_FONT     EQU 74             ; the arcade's glyph pixels (4K)
HZ_DIR_PAGE EQU 98             ; horizon directory in NEXTRUN.DAT
CAR_PAGE0   EQU 91             ; sprite patterns (2 pages)
CAR_INFO_PG EQU 94

; stage info page offsets (tools/pack.py)
I_PAL       EQU 010h
I_GND       EQU 030h
I_SKY       EQU 050h
I_WIDTH     EQU 0D0h
I_NWH       EQU 0D2h
I_WH        EQU 0100h
I_CURV      EQU 0400h

; ---- variables ------------------------------------------------------------
        ORG     7A00h                   ; engine variables (clear of the NextZXOS system variables at 5B00-5BFF)
road_pos        DS 4
road_pos_old    DW 0
pos_change      DW 0
pos_fine        DW 0
pos_fine_old    DW 0
pos_fine_diff   DW 0
granular_rem    DB 0
speed           DW 0
car_x           DW 0
road_width      DS 4
road_width_next DW 0
road_width_adj  DW 0
change_width    DB 0
wh_offset       DB 0
nwh             DB 0
x_first         DB 0
horizon_set     DB 0
horizon_base    DW 0
height_ctrl     DB 0
height_lookup   DW 0
height_lookup_wrk DW 0
height_index    DW 0
height_inc      DW 0
height_step     DW 0
height_start    DW 0
height_end      DW 0
height_ctrl2    DB 0
height_addr     DW 0
elevation       DB 0
height_delay    DW 0
step_adjust     DB 0
do_height_inc   DB 0
up_mult         DB 0
down_mult       DB 0
horizon_mod     DW 0
height_final    DS 4
cpe             DS 4
d5_o            DS 4
total           DS 4
a3_o            DW 0
y_addr          DW 0
scanline        DW 0
length_offset   DB 0
seclen          DS 14
counter         DB 0
a1_lookup       DW 0
vars_end:
; non-road state
stage           DB 0
back_bank       DB 0
flip_req        DB 0
frames          DB 0
last_frames     DB 0
tick_acc        DB 0
fps_cnt         DB 0                    ; frames drawn since the last FPS update
fps_disp        DB 0                    ; frames drawn in the last second
fps_mark        DB 0                    ; vblank count at the last FPS update
vb_rate         DB 50
game_on         DB 0
lock_n          DB 0                    ; frame-rate lock: 0 off, 2 or 3 refreshes per frame (key L)
lock_old        DB 0
mark_old        DB 0
fps_on          DB 1                    ; menu settings (NEXTRUN.CFG)
hz_user         DB 1
brk_now         DB 0
brk_old         DB 0
f_now           DB 0
f_old           DB 0
mn_next         DB 0
tr_t            DB 0                    ; stage change tick (0 = none)
route_hist      DS 5
st_score        DS 4                    ; BCD, low byte first
st_time         DB 0
st_tsub         DB 0
st_lm           DB 0                    ; lap: minutes, seconds, hundredths, thirds
st_ls           DB 0
st_lc           DB 0
st_lf           DB 0
ay_ok           DB 0                    ; NEXTRUN.AY loaded
ay_n            DB 0                    ; its tunes (up to 2)
ay_on           DB 0                    ; a tune is playing
ay_req          DB 0                    ; tune to start (1..), FFh: stop
ay_sel          DB 0                    ; menu: 0 off, 1.. tune (NEXTRUN.CFG)
ay_init         DW 0
ay_int          DW 0
ay_regs         DS 2                    ; each tune's register value (its number)                    ; column taken in each pyramid row (FFh = not yet)
hz_voff         DB 0                    ; horizon pushed down (unused now)
lock_mark       DB 0
hud_sig_a       DS 5                    ; HUD last drawn in each buffer: speed, gear, fps, lock
hud_sig_b       DS 5                    ; 1 once IM2 is set up and interrupts are on
car_incl        DB 0                    ; car slope frame 0-2 (patterns loaded for it)
car_src         DS 9                    ; each car frame's first pattern in NEXTRUN.DAT
dma_ok          DB 0                    ; 1 = core 3.03+ blitter (zxnDDMA) is used
img_ok          DB 0                    ; 1 = road line images built (blitter renderer)
tick_mul        DB 3                    ; set from NextReg 05h (50/60Hz) at start
tick_div        DB 5
controls        DB 0
space_old       DB 0
steer_dir       DB 0
sprite_dirty    DB 0
gear            DB 0                    ; 0 low, 1 high
steer_adj       DB 0                    ; -127..127, ramps while steering
wheel_cnt       DB 0
wheel_pal       DB 0
hair_cnt        DB 0
hair            DB 0
gear_old        DB 0
hud_buf         DS 12
bld_txt         DB "BUILD ", 0,0,0,0,0,0,0,0,0, 0

; ---------------------------------------------------------------------------
        ORG     8000h
        jp      start
; unrolled column fill (kept inside one 256-byte page so callers patch only the low byte
; of the address): enter at cf_end - 2n with A = colour, HL = first pixel
cf_block:
        REPT    64
        ld      (hl), a
        inc     h
        ENDM
cf_end:
        ret
start:
        di
        ld      sp, 0C000h              ; start-up stack: BF00-BFFF (the code stops at BF00h)
        NREG    07h, 3                  ; 28MHz
        NREG    68h, 80h                ; ULA off
        NREG    15h, 03h                ; sprites on, over border, order S L U
        NREG    4Bh, 0                  ; sprite transparent index 0
        NREG    70h, 10h                ; Layer 2 320x256 8bpp
        NREG    12h, L2_BANK_A
        NREG    1Ch, 03h                ; reset Layer 2 and sprite clip indices
        NREG    18h, 0
        NREG    18h, 159
        NREG    18h, 0
        NREG    18h, 255
        NREG    19h, 0
        NREG    19h, 159
        NREG    19h, 0
        NREG    19h, 255
        NREG    16h, 0                  ; Layer 2 scroll 0
        NREG    71h, 0
        NREG    17h, 0
        ld      bc, 123Bh
        ld      a, 2
        out     (c), a                  ; Layer 2 visible
        ld      a, L2_BANK_B
        ld      (back_bank), a
        xor     a
        ld      (flip_req), a
        ld      (frames), a
        ld      (last_frames), a
        ld      (tick_acc), a
        ld      (stage), a
        ld      (space_old), a
        ld      (steer_dir), a
        ; 50 or 60Hz video (NextReg 05h bit 2): keep the arcade's 30 ticks a second
        ld      bc, 243Bh
        ld      a, 05h
        out     (c), a
        inc     b
        in      a, (c)
        and     04h
        ld      hl, 0503h               ; 50Hz: 3 per vblank, tick at 5
        ld      c, 50
        jr      z, hz50
        ld      hl, 0201h               ; 60Hz: 1 per vblank, tick at 2
        ld      c, 60
hz50:
        ld      (tick_mul), hl          ; tick_mul, tick_div
        ld      a, c
        ld      (vb_rate), a
        xor     a
        ld      (fps_cnt), a
        ld      (fps_disp), a
        ld      (fps_mark), a
        ; blitter: core 3.03 or later (NextReg 01h = major << 4 | minor)
        ld      bc, 243Bh
        ld      a, 01h
        out     (c), a
        inc     b
        in      a, (c)
        cp      33h
        ld      a, 0
        jr      c, no_dma
        inc     a
no_dma:
        ld      (dma_ok), a
        xor     a
        ld      (img_ok), a
        ld      (game_on), a
        ld      (lock_n), a
        ld      (lock_old), a
        call    hud_reset
        ld      hl, hz_probe            ; horizon: 2MB and the blitter
        call    b0_call
        ld      a, 1                    ; menu defaults (NEXTRUN.CFG may change them)
        ld      (fps_on), a
        ld      (hz_user), a
        call    clear_layer2
        ld      hl, draw_build
        call    b0_call
        call    check_update            ; online: offer a newer engine build
        call    copy_game               ; in-game road code into bank 5 (after the OS's messages)
        call    load_data               ; NEXTRUN.DAT (made from the user's ROMs) into pages 40+
        call    load_car                ; car and passenger sprites from NEXTRUN.DAT
        ld      hl, cfg_load            ; settings from NEXTRUN.CFG
        call    b0_call
        ld      hl, ay_load             ; the 128's music, if NEXTRUN.AY is there
        call    b0_call
        ld      hl, stats_new           ; score 0, time 75
        call    b0_call
        call    build_images            ; road line images for the blitter
        call    build_masks             ; and which runs the overlap layers fill
        ; game stack and IM2 table in bank 5 (always mapped while playing), clear of the
        ; code: table 7D00-7E00, jump at 7E7E, stack below 8000h
        ld      sp, 8000h
        ld      hl, 7D00h
        ld      de, 7D01h
        ld      bc, 256
        ld      (hl), 7Eh
        ldir
        ld      a, 0C3h
        ld      (7E7Eh), a
        ld      hl, isr
        ld      (7E7Fh), hl
        ld      a, 7Dh
        ld      i, a
        im      2
        call    start_stage
        ld      hl, s_bldp              ; "BUILD yymmdd.xx" (the variables start zeroed)
        ld      de, bld_txt
        ld      bc, 6
        ldir
        ld      hl, BUILD_ID+8
        ld      bc, 9
        ldir
        ld      hl, s_blank             ; clear the loading messages
        call    message
        ld      hl, stage_hud
        call    b0_call
        ld      a, 1
        ld      (game_on), a
        ei
main_loop:
        call    update
        call    car_slope               ; car frames for uphill (arcade test)
        call    pipeline
        call    render
        call    hz_draw                 ; horizon over the sky
        call    fps_draw                ; frame rate, top middle (F)
        call    draw_hud
        call    request_flip
        jr      main_loop

; ---------------------------------------------------------------------------
isr:
        push    af
        push    bc
        push    de
        push    hl
        ld      hl, frames
        inc     (hl)
        ld      a, (flip_req)
        or      a
        jr      z, isr_nf
        NREGA   12h
        xor     a
        ld      (flip_req), a
isr_nf:
        push    ix
        call    put_sprites
        call    ay_isr                  ; the 128's music (NEXTRUN.AY), 50 times a second
        pop     ix
        pop     hl
        pop     de
        pop     bc
        pop     af
        ei
        reti

request_flip:
        ld      hl, fps_cnt
        inc     (hl)
        ld      a, (lock_n)             ; locked: flip every lock_n refreshes exactly
        or      a
        jr      z, rf_go
        dec     a
        ld      b, a                    ; the flip happens at the next refresh
rf_lock:
        ld      a, (lock_mark)
        ld      c, a
        ld      a, (frames)
        sub     c
        cp      b
        jr      c, rf_lock
rf_go:
        ld      a, (back_bank)
        ld      (flip_req), a
rf_wait:
        ld      a, (flip_req)
        or      a
        jr      nz, rf_wait
        ld      a, (frames)
        ld      (lock_mark), a
        ld      a, (back_bank)
        cp      L2_BANK_A
        ld      a, L2_BANK_B
        jr      z, rf_set
        ld      a, L2_BANK_A
rf_set:
        ld      (back_bank), a
        ret

; ---------------------------------------------------------------------------
clear_layer2:                           ; both buffers black (pages 18..37)
        ld      a, 18
        ld      b, 20
cl_page:
        push    bc
        push    af
        NREGA   50h
        ld      hl, 0
        ld      de, 1
        ld      bc, 1FFFh
        ld      (hl), 0
        ldir
        ld      h, 0                    ; each of its 32 columns: rows 0-15, 240-255
cl_col:
        ld      l, 0
        ld      b, 16
cl_t:
        ld      (hl), BAND
        inc     l
        djnz    cl_t
        ld      l, 240
        ld      b, 16
cl_b:
        ld      (hl), BAND
        inc     l
        djnz    cl_b
        inc     h
        ld      a, h
        cp      20h
        jr      nz, cl_col
        pop     af
        inc     a
        pop     bc
        djnz    cl_page
        NREG    50h, 0FFh
        NREG    43h, 10h                ; the bands' dark blue
        NREG    40h, BAND
        NREG    44h, 1
        NREG    44h, 1
        ret

; load_car: sprite palettes 0-5 and patterns from NEXTRUN.DAT pages, info to CARINFO
load_car:
        NREG    57h, CAR_INFO_PG
        NREG    43h, 20h                ; sprite palette, first
        NREG    40h, 0
        ld      hl, 0E000h
        ld      b, 6*32
lc_pal:
        ld      a, (hl)
        NREGA   44h
        inc     hl
        djnz    lc_pal
        ld      hl, 0E100h
        ld      de, CARINFO
        ld      bc, 0200h
        ldir
        ; car table (9 frames: steering level * 3 + slope): keep each frame's pattern
        ; number in NEXTRUN.DAT, then point it at its sprite slot (level * 18)
        ld      hl, CARINFO
        ld      de, car_src
        ld      b, 0
lc_car:
        ld      a, (hl)
        ld      (de), a
        inc     de
        ld      a, b                    ; level = k / 3
        ld      c, 0
lc_div:
        cp      3
        jr      c, lc_lv
        sub     3
        inc     c
        jr      lc_div
lc_lv:
        ld      a, c
        add     a, a
        add     a, a
        add     a, a
        add     a, c
        add     a, a                    ; level * 18
        ld      (hl), a
        push    de
        ld      de, 8
        add     hl, de
        pop     de
        inc     b
        ld      a, b
        cp      9
        jr      nz, lc_car
        ; passengers: their patterns follow the cars in the file; slots 54 on
        ld      a, (CARINFO+050h)
        ld      (lc_p0), a
        ld      hl, CARINFO+050h
        ld      b, 4
lc_pas:
        ld      a, (lc_p0)
        ld      c, a
        ld      a, (hl)
        sub     c
        add     a, 54
        ld      (hl), a
        inc     hl
        inc     hl
        inc     hl
        inc     hl
        djnz    lc_pas
        ld      a, (lc_p0)              ; upload them: count = total - first passenger
        ld      c, a
        ld      a, (CARINFO+1F0h)
        sub     c
        ld      b, a
        ld      a, c
        ld      c, 54
        call    pat_upload
        xor     a
        ld      (car_incl), a
        jp      car_upload
lc_p0   DB      0

; car_upload: the 3 steering frames for slope A (0-2) into sprite slots 0, 18, 36
car_upload:
        ld      (car_incl_up), a
        di                              ; the ISR uses port 303Bh too
        ld      c, 0
        ld      hl, car_src
        ld      a, (car_incl_up)
        ld      e, a
        ld      d, 0
        add     hl, de
cu_lv:
        push    hl
        push    bc
        ld      a, (hl)                 ; pattern in the file
        ld      b, 18
        call    pat_upload
        pop     bc
        pop     hl
        inc     hl
        inc     hl
        inc     hl                      ; next level, same slope
        ld      a, c
        add     a, 18
        ld      c, a
        cp      54
        jr      nz, cu_lv
        jp      ints_back
car_incl_up DB  0

; pat_upload: B patterns from NEXTRUN.DAT pattern A (pages 91-93) to sprite slot C (even)
pat_upload:
        push    bc
        ld      l, a                    ; source: page 91 + A / 64, C000h + (A & 63) * 128
        rlca
        rlca
        and     3
        add     a, CAR_PAGE0
        NREGA   56h
        inc     a
        NREGA   57h
        ld      a, l
        and     3Fh
        ld      h, 0
        ld      l, a
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl                  ; * 128
        ld      de, 0C000h
        add     hl, de
        pop     bc
        push    bc
        ld      a, c
        srl     a                       ; 256-byte pattern index
        ld      bc, 303Bh
        out     (c), a
        pop     bc
        ld      a, b                    ; B patterns = B / 2 blocks of 256 bytes
        srl     a
        ld      d, a
        ld      bc, 005Bh               ; B = 0: 256 bytes per OTIR
pu_blk:
        otir
        dec     d
        jr      nz, pu_blk
        ret

; ints_back: interrupts on again, but only once the game is running (not at start-up,
; where the OS calls may have left IFF2 set before our IM2 handler exists)
ints_back:
        ld      a, (game_on)
        or      a
        ret     z
        ei
        ret

; car_slope: the arcade's slope test (OFerrari): y = road_y[1E8h] - road_y[1F0h];
; 12h or more: slope 1, 13h or more: slope 2. New slope: upload its frames.
car_slope:
        ld      hl, (ROAD_Y+2*1E8h)
        ld      de, (ROAD_Y+2*1F0h)
        or      a
        sbc     hl, de
        ld      b, 0
        ld      de, 12h
        call    cmps
        jr      c, csl_set
        inc     b
        ld      de, 13h
        call    cmps
        jr      c, csl_set
        inc     b
csl_set:
        ld      a, (car_incl)
        cp      b
        ret     z
        ld      a, b
        call    car_upload
        ld      a, (car_incl_up)
        ld      (car_incl), a           ; the ISR switches once the patterns are in
        ret

; ---------------------------------------------------------------------------
; put_sprites (interrupt): the car (3 steering frames, mirrored for left turns,
; palette 0-3 = wheel frame + brake lights) and the two passengers on top.
; Arcade placement: car bottom on line 221, centred on x + frame offset.
put_sprites:
        ld      bc, 303Bh
        xor     a
        out     (c), a                  ; sprite 0
        ld      (ps_n), a
        ; steering level and mirror (as OFerrari::setup_ferrari_sprite)
        ld      a, (steer_adj)
        ld      e, a
        ld      d, 0                    ; D = level, flip in bit 7 of E
        ld      hl, (speed)
        ld      bc, 14h
        or      a
        sbc     hl, bc
        jr      c, ps_lvl               ; too slow: straight frame
        ld      a, e
        sra     a
        sra     a                       ; d4 >> 2
        bit     7, a
        jr      z, ps_abs
        neg
ps_abs:
        cp      12h
        jr      c, ps_lvl
        inc     d
        cp      1Eh
        jr      c, ps_lvl
        inc     d
ps_lvl:
        ld      a, d
        ld      (ps_level), a
        ld      a, (speed+1)
        or      a
        jr      nz, ps_fl
        ld      a, (speed)
        cp      14h
        jr      c, ps_nofl
ps_fl:
        ld      a, e
        and     80h
        jr      ps_sfl
ps_nofl:
        xor     a
ps_sfl:
        ld      (ps_flip), a
        ; car frame info: CARINFO + level * 8: first, tw, th, h, x_off (word), pass, w
        ld      a, (ps_level)       ; frame = level * 3 + slope
        ld      l, a
        add     a, a
        add     a, l
        ld      l, a
        ld      a, (car_incl)
        add     a, l
        add     a, a
        add     a, a
        add     a, a
        ld      l, a
        ld      h, CARINFO/256
        ld      a, (hl)
        ld      (ps_first), a
        inc     hl
        ld      a, (hl)
        ld      (ps_tw), a
        inc     hl
        ld      a, (hl)
        ld      (ps_th), a
        inc     hl
        ld      a, (hl)
        ld      (ps_h), a
        inc     hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; x_off
        inc     hl
        ld      a, (hl)
        ld      (ps_pass), a
        inc     hl
        ld      a, (hl)
        ld      (ps_w), a
        ld      a, (ps_flip)
        or      a
        jr      z, ps_xo
        ex      de, hl
        call    neg_hl
        ex      de, hl
ps_xo:
        ld      (ps_carx), de           ; centre offset from 160
        ; palette: wheel frame (0/1) + brake (2)
        ld      a, (wheel_pal)
        and     1
        ld      b, a
        ld      a, (controls)
        and     2
        add     a, b
        ld      (ps_pal), a
        ; draw the car
        ld      hl, 160
        add     hl, de
        ld      a, (ps_w)
        srl     a
        ld      e, a
        ld      d, 0
        or      a
        sbc     hl, de                  ; left edge
        ld      a, (ps_flip)
        or      a
        jr      z, ps_cl
        ; mirrored: the padding moves to the left side
        ld      a, (ps_tw)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      a, (ps_w)
        ld      b, a
        ld      a, e
        sub     b
        ld      e, a
        ld      d, 0
        or      a
        sbc     hl, de
ps_cl:
        ld      (ps_x0), hl
        ld      a, (ps_h)
        ld      b, a
        ld      a, 16+221
        sub     b
        ld      (ps_y0), a
        ld      a, (ps_first)
        ld      (ps_pat), a
        call    ps_object
        ; passengers: offsets from the arcade tables, frame = pass * 8 (+4 when moving and not mirrored)
        ld      a, (ps_pass)
        add     a, a                    ; *8 bytes / 4 bytes per entry = *2 entries
        ld      b, a
        ld      a, (ps_flip)
        or      a
        jr      nz, ps_pf
        ld      hl, (speed)
        ld      de, 14h
        or      a
        sbc     hl, de
        jr      c, ps_pf
        inc     b
ps_pf:
        ld      a, b
        ld      (ps_pent), a
        ld      a, (hair)
        and     1
        add     a, a                    ; frames 0/2 male, 1/3 female
        ld      (ps_hf), a
        ld      ix, CARINFO+080h        ; passenger 1 offsets
        ld      c, 0
        call    ps_passenger
        ld      ix, CARINFO+080h+96     ; passenger 2 offsets
        ld      c, 1
        call    ps_passenger
        ; hide the rest
        ld      bc, 57h
        ld      a, (ps_n)
        ld      d, a
ps_hide:
        ld      a, d
        cp      40
        ret     nc
        xor     a
        out     (c), a
        out     (c), a
        out     (c), a
        out     (c), a                  ; not visible
        out     (c), a
        inc     d
        jr      ps_hide

; passenger C (0 male, 1 female), offset table at IX
ps_passenger:
        ld      a, (ps_hf)
        add     a, c                    ; frame index 0..3
        add     a, a
        add     a, a
        ld      l, a
        ld      h, 0
        ld      de, CARINFO+050h        ; first, tw, th, h
        add     hl, de
        ld      a, (hl)
        ld      (ps_pat), a
        inc     hl
        ld      a, (hl)
        ld      (ps_tw), a
        inc     hl
        ld      a, (hl)
        ld      (ps_th), a
        inc     hl
        ld      a, (hl)
        ld      (ps_h), a
        ld      a, (ps_pent)
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        add     ix, de
        ld      l, (ix+0)
        ld      h, (ix+1)               ; x offset
        ld      de, (ps_carx)
        add     hl, de
        ld      de, 160
        add     hl, de
        ld      a, (ps_tw)
        add     a, a
        add     a, a
        add     a, a                    ; tw * 16 / 2
        ld      e, a
        ld      d, 0
        or      a
        sbc     hl, de
        ld      (ps_x0), hl
        ld      a, (ix+2)               ; y offset (small, negative)
        add     a, 16+221
        ld      b, a
        ld      a, (ps_h)
        ld      e, a
        ld      a, b
        sub     e
        ld      (ps_y0), a
        ld      a, 4
        add     a, c
        ld      (ps_pal), a
        xor     a
        ld      (ps_flip), a
        jp      ps_object

; ps_object: tw x th tiles from pattern ps_pat at (ps_x0, ps_y0), palette ps_pal, mirror ps_flip
ps_object:
        ld      a, (ps_th)
        ld      b, a
        xor     a
        ld      (ps_ty), a
po_row:
        push    bc
        ld      a, (ps_tw)
        ld      b, a
        xor     a
        ld      (ps_tx), a
po_col:
        push    bc
        ; screen column of this tile (mirrored: from the right)
        ld      a, (ps_flip)
        or      a
        ld      a, (ps_tx)
        jr      z, po_nm
        ld      c, a
        ld      a, (ps_tw)
        dec     a
        sub     c
po_nm:
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, (ps_x0)
        add     hl, de                  ; x
        ld      bc, 57h
        out     (c), l                  ; X low
        ld      a, (ps_ty)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      a, (ps_y0)
        add     a, e
        out     (c), a                  ; Y low
        ld      a, (ps_pal)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      a, (ps_flip)
        or      a
        jr      z, po_nx
        set     3, e                    ; X mirror
po_nx:
        ld      a, h
        and     1
        or      e
        out     (c), a                  ; palette, mirror, X8
        ; pattern = ps_pat + ty * tw + tx
        ld      a, (ps_ty)
        ld      e, a
        ld      a, (ps_tw)
        ld      d, a
        MULDE
        ld      a, (ps_pat)
        add     a, e
        ld      e, a
        ld      a, (ps_tx)
        add     a, e                    ; 4-bit pattern number
        ld      e, a
        srl     a
        or      0C0h                    ; visible, 5th byte follows
        out     (c), a
        ld      a, e
        and     1
        rrca
        rrca
        or      80h                     ; 4-bit pattern, N6
        out     (c), a
        ld      hl, ps_n
        inc     (hl)
        ld      hl, ps_tx
        inc     (hl)
        pop     bc
        dec     b
        jp      nz, po_col
        ld      hl, ps_ty
        inc     (hl)
        pop     bc
        dec     b
        jp      nz, po_row
        ret

ps_n     DB 0
ps_level DB 0
ps_flip  DB 0
ps_first DB 0
ps_tw    DB 0
ps_th    DB 0
ps_h     DB 0
ps_w     DB 0
ps_pass  DB 0
ps_pent  DB 0
ps_hf    DB 0
ps_pal   DB 0
ps_pat   DB 0
ps_tx    DB 0
ps_ty    DB 0
ps_carx  DW 0
ps_x0    DW 0
ps_y0    DB 0

; ---------------------------------------------------------------------------
; start_stage: palette, track tables, reset road state
start_stage:
        call    off_from_stage          ; pyramid position
        xor     a
        ld      (split_state), a
        ld      (road_ctrl), a
        ld      (route_upd), a
        ld      (route_sel), a
        call    load_stage              ; this stage's 3 pages from NEXTRUN.DAT into 46-48
        call    stage_pal
        call    hz_load                 ; its horizon (2MB)
        ; reset road state
        ld      hl, road_pos
        ld      de, road_pos+1
        ld      bc, vars_end-road_pos-1
        ld      (hl), 0
        ldir
        call    track_in                ; curves and width/height events (after the reset)
        NREG    57h, STAGE_PAGE0
        ld      hl, (0E000h+I_WIDTH)
        ld      (road_width+2), hl
        ld      (width_old), hl
        call    neg_hl
        ld      (car_x), hl             ; start centred on road 1
        ld      hl, LSTATE_A
        ld      de, LSTATE_A+1
        ld      bc, 511
        ld      (hl), 0FFh
        ldir
        ; road heights for the first frame: three road updates, as CannonBall does
        call    road_tick
        call    road_tick
        call    road_tick
        call    hz_target               ; horizon scroll target for the start
        ld      hl, route_set           ; stage number and route map (bottom left)
        call    b0_call
        ld      hl, stats_stage         ; this stage's lap time from zero
        call    b0_call
        ld      hl, stage_hud
        jp      b0_call

; stage_pal: Layer 2 palette (9-bit) from the stage info page (46):
; 0 black, 1-16 road, 32-47 ground, 64-127 sky, 255 white
stage_pal:
        ld      hl, pal_now             ; this stage's colours at once (trans.asm)
        jp      b0_call


; ---------------------------------------------------------------------------
; ay_isr: the music from NEXTRUN.AY: its player (page PG_AY at C000h) once per 50Hz
; frame (every 6th 60Hz frame skipped); ay_req starts tune n (1..) or stops it (FFh)
ay_isr:
        ld      a, (ay_ok)
        or      a
        ret     z
        ld      a, (ay_req)
        or      a
        jr      z, ai_run
        ld      b, a
        xor     a
        ld      (ay_req), a
        push    bc
        call    ay_quiet
        pop     bc
        ld      a, b
        inc     a
        jr      z, ai_off               ; FFh: stop
        ld      e, b                    ; tune b: its registers' value, then its init
        ld      d, 0
        ld      hl, ay_regs-1
        add     hl, de
        ld      a, (hl)
        ld      hl, (ay_init)
        call    ai_call
        ld      a, 1
        ld      (ay_on), a
        ret
ai_off:
        ld      (ay_on), a
        ret
ai_run:
        ld      a, (ay_on)
        or      a
        ret     z
        ld      a, (vb_rate)
        cp      60
        jr      nz, ai_go
        ld      hl, ay_div
        inc     (hl)
        ld      a, (hl)
        cp      6
        jr      c, ai_go
        ld      (hl), 0
        ret
ai_go:
        ld      hl, (ay_int)
        xor     a
; ai_call: the player's routine HL with A set, its page in slot 6, every register kept
ai_call:
        push    iy
        ex      af, af'
        push    af
        ex      af, af'
        exx
        push    bc
        push    de
        push    hl
        exx
        push    af
        ld      a, 56h
        call    nr_rd
        ld      (ai_s6), a
        NREG    56h, PG_AY
        pop     af
        ld      b, a
        ld      c, a
        ld      d, a
        ld      e, a
        call    ai_jp
        ld      a, (ai_s6)
        NREGA   56h
        exx
        pop     hl
        pop     de
        pop     bc
        exx
        ex      af, af'
        pop     af
        ex      af, af'
        pop     iy
        ret
ai_jp:
        jp      (hl)
; ay_quiet: all three channels silent
ay_quiet:
        ld      a, 8
aq_l:
        ld      bc, 0FFFDh
        out     (c), a
        ld      b, 0BFh
        ld      e, a
        xor     a
        out     (c), a
        ld      a, e
        inc     a
        cp      11
        jr      nz, aq_l
        ret
ai_s6   DB      0
ay_div  DB      0

; ---------------------------------------------------------------------------
; draw_hud: speed (top left) and gear (top right) in the top letterbox of the back screen
draw_hud:
        ld      hl, hud_top             ; time, score, lap (top band)
        call    b0_call
        ; frames per second, measured over each second of vblanks
        ld      a, (fps_mark)
        ld      b, a
        ld      a, (frames)
        sub     b
        ld      hl, vb_rate
        cp      (hl)
        jr      c, dh_same
        ld      a, (frames)
        ld      (fps_mark), a
        ld      a, (fps_cnt)
        ld      (fps_disp), a
        xor     a
        ld      (fps_cnt), a
dh_same:
        ; redraw only if speed, gear, fps or lock changed since this buffer was drawn
        ld      a, (back_bank)
        cp      L2_BANK_A
        ld      de, hud_sig_a
        jr      z, dh_sa
        ld      de, hud_sig_b
dh_sa:
        ld      hl, speed
        ld      a, (de)
        cp      (hl)
        jr      nz, dh_new
        inc     de
        inc     hl
        ld      a, (de)
        cp      (hl)
        jr      nz, dh_new
        inc     de
        ld      a, (gear)
        ex      de, hl
        cp      (hl)
        ex      de, hl
        jr      nz, dh_new
        inc     de
        ld      a, (fps_disp)
        ex      de, hl
        cp      (hl)
        ex      de, hl
        jr      nz, dh_new
        inc     de
        ld      a, (lock_n)
        ex      de, hl
        cp      (hl)
        ex      de, hl
        ret     z                       ; nothing to redraw
dh_new:
        ld      a, (back_bank)
        cp      L2_BANK_A
        ld      de, hud_sig_a
        jr      z, dh_sb
        ld      de, hud_sig_b
dh_sb:
        ld      hl, (speed)
        ex      de, hl
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      a, (gear)
        ld      (hl), a
        inc     hl
        ld      a, (fps_disp)
        ld      (hl), a
        inc     hl
        ld      a, (lock_n)
        ld      (hl), a
        ; "nnn KM/H"
        ld      hl, (speed)
        ld      ix, hud_buf
        ld      bc, 100
        call    hud_digit
        ld      bc, 10
        call    hud_digit
        ld      a, l
        add     a, '0'
        ld      (ix+0), a
        ld      a, (hud_buf)            ; blank leading zeros
        cp      '0'
        jr      nz, dh_lz
        ld      a, ' '
        ld      (hud_buf), a
        ld      a, (hud_buf+1)
        cp      '0'
        jr      nz, dh_lz
        ld      a, ' '
        ld      (hud_buf+1), a
dh_lz:
        ld      hl, hud_kmh
        ld      de, hud_buf+3
        ld      bc, 5
        ldir
        ld      a, 244                  ; speed: bottom left
        ld      (dt_row), a
        ld      hl, hud_buf
        ld      de, 8
        call    draw_text
        ld      a, 4
        ld      (dt_row), a
        ld      hl, hud_low
        ld      a, (gear)
        or      a
        jr      z, dh_g
        ld      hl, hud_high
dh_g:
        ld      a, 244                  ; gear: bottom middle
        ld      (dt_row), a
        ld      de, 160-9*4
        call    draw_text
        ld      a, 4
        ld      (dt_row), a
        NREG    50h, 0FFh
        ld      a, 0FFh
        ld      (win_cur), a
        ret

; fps_draw: "nn FPS" at the top middle of the picture (in the sky), every frame when
; it is on (F or the menu); those sky lines are drawn again next time
fps_draw:
        ld      a, (fps_on)
        or      a
        ret     z
        ld      a, (fps_disp)
        ld      l, a
        ld      h, 0
        ld      ix, fps_txt
        ld      bc, 10
        call    hud_digit
        ld      a, l
        add     a, '0'
        ld      (ix+0), a
        ld      a, (fps_txt)
        cp      '0'
        jr      nz, fd_1
        ld      a, ' '
        ld      (fps_txt), a
fd_1:
        ld      a, 1
        ld      (dt_trans), a
        ld      a, 16+4
        ld      (dt_row), a
        ld      hl, fps_txt
        ld      de, 160-6*4
        call    draw_text
        xor     a
        ld      (dt_trans), a
        ld      a, 4
        ld      (dt_row), a
        NREG    50h, 0FFh
        ld      hl, (lstate)            ; arcade lines 4-11: sky again next time
        ld      de, 4
        add     hl, de
        ld      b, 8
fd_l:
        ld      (hl), 0
        inc     hl
        djnz    fd_l
        ret
fps_txt DB      "00 FPS", 0

; hud_reset: both buffers' HUD must be redrawn
hud_reset:
        ld      a, 0FFh
        ld      hl, hud_sig_a
        ld      b, 10
hr_l:
        ld      (hl), a
        inc     hl
        djnz    hr_l
        ret

; ASCII digit of HL / BC into (ix), HL = remainder, ix += 1
hud_digit:
        ld      a, '0'-1
hd_l:
        inc     a
        or      a
        sbc     hl, bc
        jr      nc, hd_l
        add     hl, bc
        ld      (ix+0), a
        inc     ix
        ret

hud_kmh  DB      " KMH", 0
s_bldp   DB      "BUILD "
hud_fps  DB      " FPS   ", 0
hud_low  DB      "GEAR LOW ", 0
hud_high DB      "GEAR HIGH", 0

; nr_rd: A = the value of NextReg A, with interrupts held off between selecting it
; and reading it (the music, played from the interrupt, selects registers too)
nr_rd:
        push    bc
        ld      c, a
        ld      a, i                    ; P/V = interrupts on
        push    af
        ld      a, c
        ld      bc, 243Bh
        di
        out     (c), a
        inc     b
        in      a, (c)
        ld      c, a
        pop     af
        jp      po, nr_d
        ld      a, (game_on)            ; interrupts back only in the game (IM2): at
        or      a                       ; start-up an IM1 one would land in a mapped page
        jr      z, nr_d
        ei
nr_d:
        ld      a, c
        pop     bc
        ret

; b0_call: call routine HL in bank 0 (page 0 in slot 6 meanwhile)
b0_call:
        ld      a, 56h
        call    nr_rd
        push    af
        NREG    56h, 0
        call    b0_jp
        pop     af
        NREGA   56h
        ret
b0_jp:
        jp      (hl)

; draw_text: HL = string (0-terminated, ASCII 32..95), DE = x, rows 4..10 of the back screen
draw_text:
        ld      a, 56h                  ; font lives in page 0: map it into slot 6
        call    nr_rd
        push    af
        ld      a, 57h                  ; slot 7 holds the arcade glyphs meanwhile
        call    nr_rd
        push    af
        NREG    56h, 0
        call    dt_text
        pop     af
        NREGA   57h
        pop     af
        NREGA   56h
        ret
dt_text:
        ld      a, (back_bank)
        add     a, a
        ld      (dt_base), a
        ld      a, (dt_row)             ; background: the border's blue in the bands
        cp      16
        jr      c, dtt_b
        cp      240
        jr      nc, dtt_b
        xor     a
        jr      dtt_s
dtt_b:
        ld      a, BAND
dtt_s:
        ld      (dt_bg), a
dt_char:
        ld      a, (hl)
        or      a
        ret     z
        inc     hl
        push    hl
        sub     32
        cp      64
        jr      c, dt_ok
        xor     a
dt_ok:
        ld      c, a
        ld      b, 0
        ld      hl, font_flags
        add     hl, bc
        ld      a, (hl)
        or      a
        jr      nz, dt_colr             ; in the arcade's font: its coloured glyph
        ld      a, (font_ok)            ; stand-in glyph: the style's brightest colour
        or      a
        ld      a, 0FFh
        jr      z, dt_i
        ld      a, (dt_cbase)
        inc     a
dt_i:
        ld      (dt_ink+1), a
        ld      l, c
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl                  ; * 8
        ld      bc, FONT_TAB
        add     hl, bc
        ld      b, 8
dt_col:
        ld      a, (hl)
        inc     hl
        call    dt_column
        djnz    dt_col
        pop     hl
        jr      dt_char
dt_colr:
        NREG    57h, PG_FONT            ; pixels 0-7 at k * 64, column-major
        ld      l, c
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      a, h
        or      0E0h
        ld      h, a
        ld      b, 8
dt_cc:
        call    dt_pcol
        djnz    dt_cc
        pop     hl
        jr      dt_char
; dt_pcol: 8 pixels from HL (HL += 8) as the column at x = DE (DE += 1); colour n is
; palette entry dt_cbase + n, 0 stays black. Keeps B.
dt_pcol:
        push    bc
        ld      a, e
        and     0E0h
        or      d
        rlca
        rlca
        rlca
        ld      b, a
        ld      a, (dt_base)
        add     a, b
        NREGA   50h
        push    de
        ld      a, e
        and     1Fh
        ld      d, a
        ld      a, (dt_row)
        ld      e, a
        ld      b, 8
dp_r:
        ld      a, (hl)
        inc     hl
        or      a
        jr      nz, dp_c
        ld      a, (dt_trans)
        or      a
        jr      nz, dp_s
        ld      a, (dt_bg)
        jr      dp_w
dp_c:
        ld      c, a
        ld      a, (dt_cbase)
        add     a, c
dp_w:
        ld      (de), a
dp_s:
        inc     e
        djnz    dp_r
        pop     de
        inc     de
        pop     bc
        ret

; write column byte A at x = DE (rows 4..10), DE += 1. Keeps B, HL.
dt_column:
        push    hl
        push    bc
        ld      c, a
        ld      a, e
        and     0E0h
        or      d
        rlca
        rlca
        rlca
        ld      b, a
        ld      a, (dt_base)
        add     a, b
        NREGA   50h
        ld      a, e
        and     1Fh
        ld      h, a
        ld      a, (dt_row)
        ld      l, a
        ld      b, 8
dc_row:
        rrc     c
        jr      c, dc_on
        ld      a, (dt_trans)           ; off: the background, or left alone
        or      a
        jr      nz, dc_s
        ld      a, (dt_bg)
        jr      dc_w
dc_on:
dt_ink:
        ld      a, 0FFh                 ; ink colour (set per glyph)
dc_w:
        ld      (hl), a
dc_s:
        inc     l
        djnz    dc_row
        inc     de
        pop     bc
        pop     hl
        ret
dt_base DB      0
dt_row  DB      4
dt_bg   DB      0
dt_trans DB     0
dt_cbase DB     16                      ; text colours: 17-23 normal, 24-30 highlight
font_ok DB      0                       ; the arcade's font is in
font_flags DS   64                      ; which characters it has

pal_out:
        ld      a, (hl)
        NREGA   44h
        inc     hl
        djnz    pal_out
        ret

; ---------------------------------------------------------------------------
; update: controls and arcade ticks (30 per second: 3 ticks per 5 vblanks)
update:
        call    read_controls
        ld      a, (brk_now)            ; BREAK: the menu
        ld      hl, brk_old
        ld      b, (hl)
        ld      (hl), a
        or      a
        jr      z, up_nb
        ld      a, b
        or      a
        jr      nz, up_nb
        ld      hl, menu_main
        call    b0_call
        xor     a
        ld      (brk_old), a
        ld      a, (frames)             ; no catching up for the time in the menu
        ld      (last_frames), a
        call    hud_reset
        ld      hl, LSTATE_A            ; every sky line drawn again
        ld      de, LSTATE_A+1
        ld      bc, 511
        ld      (hl), 0
        ldir
        ld      a, (mn_next)
        or      a
        jp      nz, next_stage
up_nb:
        ; gear change on a new press of SPACE / fire
        ld      a, (controls)
        and     10h
        ld      hl, gear_old
        ld      b, (hl)
        ld      (hl), a
        jr      z, up_ng
        ld      a, b
        or      a
        jr      nz, up_ng
        ld      a, (gear)
        xor     1
        ld      (gear), a
up_ng:
        ; frame-rate lock on a new press of L: off, every 2nd, every 3rd refresh
        ld      a, (controls)
        and     80h
        ld      hl, lock_old
        ld      b, (hl)
        ld      (hl), a
        jr      z, up_nl
        ld      a, b
        or      a
        jr      nz, up_nl
        ld      a, (lock_n)
        inc     a
        cp      2
        jr      nc, up_l2
        ld      a, 2                    ; 0 -> 2
up_l2:
        cp      4
        jr      c, up_l3
        xor     a                       ; 3 -> off
up_l3:
        ld      (lock_n), a
up_nl:
        ld      a, (controls)           ; M toggles the markings on double road
        and     40h
        ld      hl, mark_old
        ld      b, (hl)
        ld      (hl), a
        jr      z, up_nm
        ld      a, b
        or      a
        jr      nz, up_nm
        ld      a, (mark_off)
        xor     1
        ld      (mark_off), a
up_nm:
        ld      a, (f_now)              ; F toggles the frame rate
        ld      hl, f_old
        ld      b, (hl)
        ld      (hl), a
        or      a
        jr      z, up_nf
        ld      a, b
        or      a
        jr      nz, up_nf
        ld      a, (fps_on)
        xor     1
        ld      (fps_on), a
up_nf:
        ; next stage on a new press of N
        ld      a, (controls)
        and     20h
        ld      hl, space_old
        ld      b, (hl)
        ld      (hl), a
        jr      z, up_go
        ld      a, b
        or      a
        jr      nz, up_go
        jp      next_stage
up_go:
        ; steering frame
        ld      a, (controls)
        ld      c, a
        xor     a
        bit     2, c
        jr      z, $+4
        ld      a, 1
        bit     3, c
        jr      z, $+4
        ld      a, 2
        ld      hl, steer_dir
        cp      (hl)
        jr      z, up_ticks
        ld      (hl), a
        ld      a, 1
        ld      (sprite_dirty), a
up_ticks:
        ld      a, (frames)
        ld      hl, last_frames
        ld      b, (hl)
        ld      (hl), a
        sub     b                       ; vblanks since last update
        ld      hl, tick_acc
        ld      c, (hl)
        jr      z, up_zero
        cp      10
        jr      c, up_cap
        ld      a, 10
up_cap:
        ld      b, a                    ; arcade ticks are 30 a second:
        ld      a, (tick_mul)           ; 50Hz: 3 per vblank, tick at 5
        ld      e, a                    ; 60Hz: 1 per vblank, tick at 2
        xor     a
up_mul:
        add     a, e
        djnz    up_mul
        ld      hl, tick_acc
        add     a, (hl)
up_tl:
        ld      b, a
        ld      a, (tick_div)
        ld      c, a
        ld      a, b
        cp      c
        jr      c, up_tdone
        sub     c
        ld      (hl), a
        cp      c                       ; another tick to come before this frame?
        ld      a, 0
        jr      nc, up_rw
        inc     a                       ; last tick: write the road heights
up_rw:
        ld      (ry_write), a
        push    hl
        call    physics
        call    move
        call    road_tick               ; hills: stepped every tick, like the arcade
        call    hz_tick                 ; horizon scroll
        ld      hl, stats_tick          ; time, score, lap
        call    b0_call
        ld      a, (tr_t)               ; stage change: colours and horizon
        or      a
        jr      z, $+8
        ld      hl, tr_tick
        call    b0_call
        pop     hl
        ld      a, (hl)
        jr      up_tl
up_tdone:
        ld      (hl), a
up_zero:
        ret                             ; (the end of a stage is handled by the split)
next_stage:
        ld      a, (stage)
        inc     a
        cp      15
        jr      c, ns_ok
        xor     a
ns_ok:
        ld      (stage), a
        jp      start_stage

; controls bits: 0 accel, 1 brake, 2 left, 3 right, 4 gear, 5 next stage
read_controls:
        ld      c, 0
        ld      a, 0FBh                 ; Q
        in      a, (0FEh)
        bit     0, a
        jr      nz, $+4
        set     0, c
        ld      a, 0FDh                 ; A
        in      a, (0FEh)
        bit     0, a
        jr      nz, $+4
        set     1, c
        ld      a, 0DFh                 ; O P
        in      a, (0FEh)
        bit     1, a
        jr      nz, $+4
        set     2, c
        bit     0, a
        jr      nz, $+4
        set     3, c
        ld      a, 0FEh                 ; CAPS SHIFT: with SPACE it is BREAK (menu)
        in      a, (0FEh)
        cpl
        and     1
        ld      b, a
        xor     a
        ld      (brk_now), a
        ld      a, 7Fh                  ; SPACE (gear), N (next stage)
        in      a, (0FEh)
        bit     0, a
        jr      nz, rc_nsp
        dec     b
        jr      nz, rc_gear
        ld      (brk_now), a            ; any non-zero
        jr      rc_nsp
rc_gear:
        set     4, c
rc_nsp:
        bit     3, a
        jr      nz, $+4
        set     5, c
        in      a, (1Fh)                ; Kempston
        cp      0FFh
        jr      z, rc_done
        bit     3, a
        jr      z, $+4
        set     0, c
        bit     2, a
        jr      z, $+4
        set     1, c
        bit     1, a
        jr      z, $+4
        set     2, c
        bit     0, a
        jr      z, $+4
        set     3, c
        bit     4, a
        jr      z, $+4
        set     4, c
        bit     7, a                    ; START (Mega Drive pad): the menu
        jr      z, rc_done
        ld      (brk_now), a
rc_done:
        ld      a, 0FDh                 ; F: frame rate on / off
        in      a, (0FEh)
        cpl
        and     08h
        ld      (f_now), a
        ld      a, 7Fh                  ; M: markings where both roads show
        in      a, (0FEh)
        bit     2, a
        jr      nz, $+4
        set     6, c
        ld      a, 0BFh                 ; L: frame-rate lock
        in      a, (0FEh)
        bit     1, a
        jr      nz, $+4
        set     7, c
        ld      a, c
        ld      (controls), a
        ret

; physics: one tick of speed and steering
physics:
        ld      a, (controls)
        ld      c, a
        ld      hl, (speed)
        bit     0, c
        jr      z, ph_coast
        ; accelerate: low gear +3, high gear +1 below 120 km/h, +2 above
        ld      de, 3
        ld      a, (gear)
        or      a
        jr      z, ph_acc
        ld      de, 120
        call    cmps
        ld      de, 1
        jr      c, ph_acc
        inc     de
ph_acc:
        add     hl, de
        jr      ph_brake
ph_coast:
        ld      a, h
        or      l
        jr      z, ph_brake
        dec     hl
ph_brake:
        bit     1, c
        jr      z, ph_lim
        ld      de, 6
        or      a
        sbc     hl, de
        jr      nc, ph_lim
        ld      hl, 0
ph_lim:
        ; top speed: high gear 294, low gear 190 (above that the engine holds it back)
        ld      a, (gear)
        or      a
        jr      z, ph_low
        ld      de, MAX_SPEED+1
        call    cmps
        jr      c, ph_l1
        ld      hl, MAX_SPEED
        jr      ph_l1
ph_low:
        ld      de, LOW_MAX+1
        call    cmps
        jr      c, ph_l1
        ld      de, 3
        or      a
        sbc     hl, de
ph_l1:
        ld      (speed), hl
        ; off road: cap speed
        call    on_road
        jr      z, ph_steer
        ld      hl, (speed)
        ld      de, OFFROAD_MAX
        call    cmps
        jr      c, ph_steer
        ld      de, 4
        or      a
        sbc     hl, de
        ld      (speed), hl
ph_steer:
        ; rate = 6 + speed / 16
        ld      hl, (speed)
        ld      b, 4
ph_sr:
        srl     h
        rr      l
        djnz    ph_sr
        ld      de, 6
        add     hl, de
        ex      de, hl
        ld      a, (controls)
        ld      c, a
        ld      hl, (car_x)
        bit     2, c                    ; left: road moves right
        jr      z, ph_nl
        add     hl, de
ph_nl:
        bit     3, c
        jr      z, ph_nr
        or      a
        sbc     hl, de
ph_nr:
        ld      (car_x), hl
        call    keep_on_road            ; the car moves with its road as the width changes
        call    car_anim
        ; curve adjust (OFerrari::set_curve_adjust): the road's bend pulls the car
        ld      hl, (ROAD_X+2*170)
        ld      de, (ROAD_X+2*511)
        or      a
        sbc     hl, de
        ld      a, (split_state)        ; taking the left road of a split: the other way
        or      a
        jr      z, ph_c1
        ld      a, (car_x+1)
        bit     7, a
        call    nz, neg_hl
ph_c1:
        ld      b, 6
        ld      a, (split_state)        ; split: half the pull (easier to stay on your road)
        or      a
        jr      z, ph_c2
        inc     b
ph_c2:
        sra     h
        rr      l
        djnz    ph_c2
        ld      a, h
        or      l
        jr      z, ph_bnd
        ex      de, hl
        ld      bc, (speed)
        call    smul16                  ; DE:HL = x_diff * speed
        ld      bc, 0DCh
        call    sdiv32_16
        add     hl, hl
        ld      de, (car_x)
        add     hl, de
        ld      (car_x), hl
ph_bnd:
        ; keep the car near its road (OFerrari::set_ferrari_bounds)
        ld      hl, (road_width+2)
        ld      bc, 1F4h                ; off-road allowance
        ld      a, (split_state)
        cp      4
        jr      nz, ph_b1
        ld      bc, 140h                ; split: both roads shown
        jr      ph_b2
ph_b1:
        ld      a, h
        or      a
        jr      nz, ph_b2               ; two lanes (width > FFh)
        add     hl, bc                  ; one road: -(w + 1F4h) .. w + 1F4h
        ex      de, hl                  ; DE = high
        ld      h, d
        ld      l, e
        call    neg_hl                  ; HL = low
        jr      ph_b3
ph_b2:
        ld      a, (car_x+1)            ; on the car's side: w - c .. w + c
        bit     7, a
        call    nz, neg_hl
        push    hl
        add     hl, bc
        ex      de, hl                  ; DE = high
        pop     hl
        or      a
        sbc     hl, bc                  ; HL = low
ph_b3:
        ld      (pb_lo), hl
        ld      (pb_hi), de
        ld      hl, (car_x)
        ld      de, (pb_lo)
        call    cmps                    ; x < low ?
        jr      nc, ph_b4
        ld      hl, (pb_lo)
        jr      ph_b6
ph_b4:
        ld      de, (pb_hi)
        ex      de, hl                  ; HL = high, DE = x
        call    cmps                    ; high < x ?
        ex      de, hl
        jr      nc, ph_b6
        ld      hl, (pb_hi)
ph_b6:
        ld      (car_x), hl
        ret
pb_lo   DW      0
pb_hi   DW      0

; car_anim: steering ramp for the car frame, wheel palette and hair timing (per tick)
car_anim:
        ld      a, (controls)
        ld      c, a
        ld      a, (steer_adj)
        bit     2, c
        jr      z, ca_nl
        sub     8                       ; left: towards -127
        jp      po, ca_set
        ld      a, -127
        jr      ca_set
ca_nl:
        bit     3, c
        jr      z, ca_centre
        add     a, 8                    ; right: towards +127
        jp      po, ca_set
        ld      a, 127
        jr      ca_set
ca_centre:
        or      a
        jr      z, ca_set
        jp      m, ca_up
        sub     8
        jp      p, ca_set
        xor     a
        jr      ca_set
ca_up:
        add     a, 8
        jp      m, ca_set
        xor     a
ca_set:
        ld      (steer_adj), a
        ; wheels: palette frame advances faster with speed (OFerrari::set_ferrari_palette)
        ld      hl, (speed)
        ld      a, h
        or      l
        jr      z, ca_hair
        ld      b, 5
ca_sr:
        srl     h
        rr      l
        djnz    ca_sr                   ; speed >> 5
        ld      a, 5
        sub     l
        jr      nc, ca_wr
        xor     a
ca_wr:
        ld      b, a                    ; reload
        ld      hl, wheel_cnt
        ld      a, (hl)
        or      a
        jr      z, ca_wtog
        dec     (hl)
        jr      ca_hair
ca_wtog:
        ld      (hl), b
        ld      hl, wheel_pal
        inc     (hl)
ca_hair:
        ; hair: flicks faster with speed (OFerrari::set_passenger_frame)
        ld      hl, (speed)
        ld      a, h
        or      l
        ret     z
        ld      a, h
        or      a
        ld      a, l
        jr      z, ca_h8
        ld      a, 0FFh
ca_h8:
        rlca
        rlca
        rlca
        and     7                       ; inc >> 5
        ld      b, a
        ld      a, 9
        sub     b
        ld      b, a
        ld      hl, hair_cnt
        ld      a, (hl)
        or      a
        jr      z, ca_htog
        dec     (hl)
        ret
ca_htog:
        ld      (hl), b
        ld      hl, hair
        inc     (hl)
        ret

; on_road: Z if |car_x - w| < ON_ROAD or |car_x + w| < ON_ROAD
on_road:
        ld      hl, (car_x)
        ld      de, (road_width+2)
        or      a
        sbc     hl, de
        call    abs_hl
        ld      de, ON_ROAD
        or      a
        sbc     hl, de
        jr      c, or_yes
        ld      hl, (car_x)
        ld      de, (road_width+2)
        add     hl, de
        call    abs_hl
        ld      de, ON_ROAD
        or      a
        sbc     hl, de
        jr      c, or_yes
        or      1
        ret
or_yes:
        xor     a
        ret

        INCLUDE "math.asm"
        INCLUDE "tables2.inc"
        INCLUDE "build.inc"
        INCLUDE "system.asm"
        INCLUDE "inflate.asm"
        INCLUDE "convert.asm"
        INCLUDE "merge.asm"
        INCLUDE "split.asm"
        INCLUDE "images.asm"
        INCLUDE "horizon.asm"

code_end:
        IF      code_end > 0BF00h
        .ERROR  code too large
        ENDIF

; copy_game: the road code (assembled for 4600h) from its store in bank 0
copy_game:
        NREG    56h, 0
        NREG    57h, 1
        ld      hl, GAME_STORE
        ld      de, GAME_ORG
        ld      bc, game_hi - game_lo
        ldir
        ret

; ---------------------------------------------------------------------------
; Horizon block builder (run once by the converter): assembled for 6000h, carried in
; bank 0 at HZCV_STORE, copied in by hz_pass
HZCV_STORE  EQU 0F400h
        ORG     6000h
hzcv_lo:
        INCLUDE "horizon_cv.asm"
hzcv_hi:
        IF      hzcv_hi > 7500h
        .ERROR  horizon builder too large for 6000h-74FFh
        ENDIF

; ---------------------------------------------------------------------------
; In-game road code: assembled for 4600h-5AFFh in bank 5 (ULA screen memory: the ULA
; is off), carried in the .nex in bank 0 at GAME_STORE and copied by copy_game.
; Bank 5 stays mapped in slots 2-3 for the whole game. Not usable before copy_game,
; nor while the converter's inflate maps slots 0-3.
GAME_ORG    EQU 4600h
GAME_STORE  EQU 0E000h
        ORG     GAME_ORG
game_lo:
        INCLUDE "road.asm"
        INCLUDE "render.asm"
game_hi:
        IF      game_hi > 5B00h
        .ERROR  game code too large for 4600h-5AFFh
        ENDIF

; ---------------------------------------------------------------------------
        ORG     0C000h                  ; bank 0, page 0: read with slot 6 mapped to page 0
        INCLUDE "font.inc"
        INCLUDE "update.asm"
        INCLUDE "menu.asm"
        INCLUDE "trans.asm"
        INCLUDE "hzload.asm"
        INCLUDE "stghud.asm"
        INCLUDE "ayload.asm"
        INCLUDE "stats.asm"
data_end:
        IF      data_end > 0E000h
        .ERROR  bank 0 code and data run into the road code store
        ENDIF
