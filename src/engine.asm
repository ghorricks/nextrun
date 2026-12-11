; ---------------------------------------------------------------------------
; Next-Run - milestone 2: arcade road pipeline, hills, full screen.
; ZX Spectrum Next, Z80N @ 28MHz. Assemble with pasmo (tools/build_engine.py).
;
; The engine contains no Sega data. Track, hill, colour and road-shape data are
; converted from the user's own OutRun ROM set by tools/nextrun_convert.py.
;
; Memory:  0000-3FFF Layer 2 window while drawing (2 x 8K pages = 64 columns)
;          4000-5AFF unused (ULA off)     5B00-7FFF work RAM (bank 5)
;          8000-BDFF code (bank 2)        BE00 IM2 table, BFBF jump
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
ROAD_Y      EQU 5C00h          ; 512 words
ROAD_X      EQU 6000h          ; 512 words
LINE_SEL    EQU 6400h          ; 224 words
COLSLICE    EQU 6600h          ; 512 bytes
LSTATE_A    EQU 6800h          ; 224 bytes
LSTATE_B    EQU 6900h          ; 224 bytes
ROAD_UNK    EQU 6A00h          ; 64 words
WHLIST      EQU 6A80h          ; 32 x 8 bytes
CURV        EQU 6B80h          ; 079Ch+320 bytes

; stage info page offsets (tools/pack.py)
I_PAL       EQU 010h
I_GND       EQU 030h
I_SKY       EQU 050h
I_WIDTH     EQU 0D0h
I_NWH       EQU 0D2h
I_WH        EQU 0100h
I_CURV      EQU 0400h

; ---- variables ------------------------------------------------------------
        ORG     5B00h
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
controls        DB 0
space_old       DB 0
steer_dir       DB 0
sprite_dirty    DB 0
gear            DB 0                    ; 0 low, 1 high
gear_old        DB 0
hud_buf         DS 12

; ---------------------------------------------------------------------------
        ORG     8000h
start:
        di
        ld      sp, 0BE00h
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
        call    clear_layer2
        call    draw_build
        call    check_update            ; online: offer a newer engine build
        call    load_data               ; NEXTRUN.DAT (made from the user's ROMs) into pages 40+
        call    load_sprites
        ; IM2
        ld      hl, 0BE00h
        ld      de, 0BE01h
        ld      bc, 256
        ld      (hl), 0BFh
        ldir
        ld      a, 0C3h
        ld      (0BFBFh), a
        ld      hl, isr
        ld      (0BFC0h), hl
        ld      a, 0BEh
        ld      i, a
        im      2
        call    start_stage
        ei
main_loop:
        call    update
        call    pipeline
        call    render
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
        ld      a, (sprite_dirty)
        or      a
        call    nz, put_sprites
        pop     hl
        pop     de
        pop     bc
        pop     af
        ei
        reti

request_flip:
        ld      a, (back_bank)
        ld      (flip_req), a
rf_wait:
        ld      a, (flip_req)
        or      a
        jr      nz, rf_wait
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
        pop     af
        inc     a
        pop     bc
        djnz    cl_page
        NREG    50h, 0FFh
        ret

load_sprites:
        NREG    43h, 20h
        NREG    40h, 0
        ld      hl, CARPAL
        ld      b, 32
ls_pal:
        ld      a, (hl)
        NREGA   44h
        inc     hl
        djnz    ls_pal
        ld      bc, 303Bh
        xor     a
        out     (c), a
        ld      hl, CARPAT
        ld      de, CARPAT_LEN
        ld      bc, 5Bh
ls_pat:
        ld      a, (hl)
        out     (c), a
        inc     hl
        dec     de
        ld      a, d
        or      e
        jr      nz, ls_pat
        ld      a, 1
        ld      (sprite_dirty), a
        ret

; car: 4 x 3 sprites of 16x16, top-left at (128, 196) in 320x256 coordinates
put_sprites:
        xor     a
        ld      (sprite_dirty), a
        ld      bc, 303Bh
        out     (c), a
        ld      a, (steer_dir)
        ld      e, a
        add     a, a
        add     a, e
        add     a, a
        add     a, a
        ld      e, a                    ; first pattern = frame * 12
        ld      c, 57h
        ld      d, 0
ps_loop:
        ld      a, d
        and     3
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        add     a, 128
        out     (c), a                  ; X low
        ld      a, d
        srl     a
        srl     a
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        add     a, 196
        out     (c), a                  ; Y low
        xor     a
        out     (c), a                  ; X8 = 0
        ld      a, e
        add     a, d
        ld      h, a
        srl     a
        or      0C0h
        out     (c), a
        ld      a, h
        and     1
        rrca
        rrca
        or      80h
        out     (c), a
        inc     d
        ld      a, d
        cp      12
        jr      nz, ps_loop
        ret

; ---------------------------------------------------------------------------
; start_stage: palette, track tables, reset road state
start_stage:
        ld      a, (stage)
        ld      b, a
        add     a, a
        add     a, b
        add     a, STAGE_PAGE0
        NREGA   57h                     ; info page at 0E000h
        ; Layer 2 palette (9-bit): 0 black, 1-16 road, 32-47 ground, 64-127 sky
        NREG    43h, 10h
        NREG    40h, 0
        xor     a
        NREGA   44h
        NREGA   44h
        ld      hl, 0E000h+I_PAL
        ld      b, 32
        call    pal_out
        NREG    40h, 32
        ld      hl, 0E000h+I_GND
        ld      b, 32
        call    pal_out
        NREG    40h, 64
        ld      hl, 0E000h+I_SKY
        ld      b, 128
        call    pal_out
        NREG    40h, 0FFh               ; 255: white, for on-screen text
        ld      a, 0FFh
        NREGA   44h
        ld      a, 1
        NREGA   44h
        ; width/height events and curvature into work RAM
        ld      a, (0E000h+I_NWH)
        ld      (nwh), a
        ld      hl, 0E000h+I_WH
        ld      de, WHLIST
        ld      bc, 256
        ldir
        ld      hl, 0E000h+I_CURV
        ld      de, CURV
        ld      bc, ROAD_END+320
        ldir
        ; reset road state
        ld      hl, road_pos
        ld      de, road_pos+1
        ld      bc, vars_end-road_pos-1
        ld      (hl), 0
        ldir
        ld      hl, (0E000h+I_WIDTH)
        ld      (road_width+2), hl
        call    neg_hl
        ld      (car_x), hl             ; start centred on road 1
        ld      a, 1
        ld      (x_first), a
        ld      hl, LSTATE_A
        ld      de, LSTATE_A+1
        ld      bc, 511
        ld      (hl), 0FFh
        ldir
        ret

; draw_build: build label centred in the top letterbox (rows 4..10) of both screens
draw_build:
        ld      a, 18                   ; screen A first 8K page
        call    db_screen
        ld      a, 28                   ; screen B
db_screen:
        ld      (db_page), a
        ld      hl, BUILD_BMP
        ld      de, 160-BUILD_W/2       ; x
        ld      b, BUILD_W
db_col:
        push    bc
        push    hl
        ; page = base + x >> 5, address = (x & 31) << 8 + 4
        ld      a, e
        and     0E0h
        or      d
        rlca
        rlca
        rlca
        ld      c, a
        ld      a, (db_page)
        add     a, c
        NREGA   50h
        ld      a, e
        and     1Fh
        ld      h, a
        ld      l, 4
        pop     bc                      ; BC = bitmap pointer
        push    bc
        ld      a, (bc)
        ld      c, 7
db_row:
        rrca
        jr      nc, db_off
        ld      (hl), 0FFh
db_off:
        inc     l
        dec     c
        jr      nz, db_row
        pop     hl
        inc     hl
        inc     de
        pop     bc
        djnz    db_col
        NREG    50h, 0FFh
        ret
db_page DB      0

; ---------------------------------------------------------------------------
; draw_hud: speed (top left) and gear (top right) in the top letterbox of the back screen
draw_hud:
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
        ld      bc, 6
        ldir
        ld      hl, hud_buf
        ld      de, 8
        call    draw_text
        ld      hl, hud_low
        ld      a, (gear)
        or      a
        jr      z, dh_g
        ld      hl, hud_high
dh_g:
        ld      de, 320-8-9*6
        call    draw_text
        NREG    50h, 0FFh
        ld      a, 0FFh
        ld      (win_cur), a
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

hud_kmh  DB      " KM/H", 0
hud_low  DB      "GEAR LOW ", 0
hud_high DB      "GEAR HIGH", 0

; draw_text: HL = string (0-terminated, ASCII 32..95), DE = x, rows 4..10 of the back screen
draw_text:
        ld      a, (back_bank)
        add     a, a
        ld      (dt_base), a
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
        ld      l, a
        ld      h, 0
        ld      b, h
        ld      c, l
        add     hl, hl
        add     hl, hl
        add     hl, bc                  ; *5
        ld      bc, FONT_TAB
        add     hl, bc
        ld      b, 5
dt_col:
        ld      a, (hl)
        inc     hl
        call    dt_column
        djnz    dt_col
        xor     a
        call    dt_column               ; gap
        pop     hl
        jr      dt_char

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
        ld      b, 7
dc_row:
        rrc     c
        sbc     a, a                    ; FFh if the bit was set, else 0
        ld      (hl), a
        inc     l
        djnz    dc_row
        inc     de
        pop     bc
        pop     hl
        ret
dt_base DB      0
dt_row  DB      4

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
        cp      10
        jr      c, up_cap
        ld      a, 10
up_cap:
        ld      b, a
        add     a, a
        add     a, b                    ; *3
        ld      hl, tick_acc
        add     a, (hl)
up_tl:
        cp      5
        jr      c, up_tdone
        sub     5
        ld      (hl), a
        push    hl
        call    physics
        call    move
        pop     hl
        ld      a, (hl)
        jr      up_tl
up_tdone:
        ld      (hl), a
        ; end of stage?
        ld      hl, (road_pos+2)
        ld      de, ROAD_END
        or      a
        sbc     hl, de
        ret     c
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
        ld      a, 7Fh                  ; SPACE (gear), N (next stage)
        in      a, (0FEh)
        bit     0, a
        jr      nz, $+4
        set     4, c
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
rc_done:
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
        ; cornering push: car_x += curv * speed / 1024
        ld      hl, (road_pos+2)
        ld      de, 3
        add     hl, de
        ld      de, CURV
        add     hl, de
        ld      a, (hl)
        ld      e, a
        ld      d, 0
        bit     7, a
        jr      z, ph_cp
        dec     d
ph_cp:
        ld      bc, (speed)
        call    smul16
        ld      l, h
        ld      h, e                    ; >> 8
        sra     h
        rr      l
        sra     h
        rr      l                       ; >> 10
        ex      de, hl
        ld      hl, (car_x)
        add     hl, de
        ld      (car_x), hl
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
        INCLUDE "road.asm"
        INCLUDE "render.asm"
        INCLUDE "tables2.inc"
        INCLUDE "build.inc"
        INCLUDE "system.asm"

code_end:
        IF      code_end > 0BE00h
        .ERROR  code too large
        ENDIF

; ---------------------------------------------------------------------------
        ORG     0C000h
        INCLUDE "car.inc"
data_end:
