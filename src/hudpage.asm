; ---------------------------------------------------------------------------
; Next-Run: the arcade's HUD and the goal's bonus (its own code page, HUD_PAGE in slot 6
; via hd_call). Jump table at HUD_ENTRY: +0 init, +3 update, +6 everything again,
; +9 bonus tick.
; ---------------------------------------------------------------------------
        INCLUDE "macros.inc"
        INCLUDE "scn_shared.inc"
        INCLUDE "hud_syms.inc"

        ORG     HUD_ENTRY
        jp      hud_init
        jp      hud_update
        jp      hd_inval
        jp      hd_tick                 ; +9 each game tick: the bonus, the smoke
        jp      car_isr                 ; +12 (interrupt) the car and its smoke
        jp      tc_half                 ; +15 (converter) a sprite ROM half's traffic pictures
        jp      trf_draw                ; +18 each picture: the traffic's sprites
        jp      trf_start               ; +21 a stage from its start: the traffic reset

; ---------------------------------------------------------------------------
; Next-Run: the arcade's HUD (bank 0, through b0_call), after CannonBall's OHud.
;
; The arcade draws its HUD with text-layer tiles (8x8, 3 bit planes, 8 palettes of 8).
; The converter puts tiles 0-511's planes, the palettes, the mini map table and the
; label blocks from the player's ROMs in two NEXTRUN.DAT pages (PG_HUDT). Here a
; copy of the text layer's HUD rows (arcade rows 1-2: the top band, 25-26: the bottom
; band) holds tile words as the arcade writes them; a cell that changes is drawn into
; each Layer 2 buffer once (dirty bits A, B). Palettes: 2 and 3 are the font's 17-30;
; the others at PMAP (entries free with the copper road).
; ---------------------------------------------------------------------------

PG_HUDT     EQU 214                     ; the HUD pages: slots 0-1 while drawing
HTXT        EQU 6800h                   ; 4 rows x 40 tile words (bank 5)
HDIRTY      EQU 6940h                   ; 160: bit 0 buffer A, bit 1 buffer B to draw
HP_PAL      EQU 3000h                   ; in the pages (slots 0-1)
HP_MAP      EQU 3080h
HP_TXT      EQU 3100h

; hud_init: the HUD pages from NEXTRUN.DAT, the palettes; everything drawn again
hud_init:
        call    smk_init
        ld      a, (hud_fidx)
        or      a
        ret     z
        ld      b, 2
        ld      c, PG_HUDT
        call    load_pages
        ld      a, 1
        ld      (hud_ok), a
        NREG    50h, PG_HUDT
        NREG    51h, PG_HUDT+1
        NREG    43h, 10h
        ld      hl, hpal_n
hi_p:
        ld      a, (hl)                 ; palette p -> its first entry
        cp      0FFh
        jr      z, hi_pd
        ld      c, a
        inc     hl
        ld      a, (hl)
        inc     hl
        NREGA   40h
        push    hl
        ld      l, c                    ; HP_PAL + p * 16 + 2 (colours 1-7)
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, HP_PAL+2
        add     hl, de
        ld      b, 14
hi_c:
        ld      a, (hl)
        NREGA   44h
        inc     hl
        djnz    hi_c
        pop     hl
        jr      hi_p
hi_pd:
        NREG    50h, 0FFh
        NREG    51h, 0FFh
        ; fall into hud_clear
; hud_clear: every cell empty and to be drawn in both buffers; labels again
hud_clear:
        ld      hl, HTXT
        ld      de, HTXT+1
        ld      bc, 320-1
        ld      (hl), 0
        ldir
        ld      a, 1
        ld      (hud_lbl), a
hd_inval:
        ld      hl, HDIRTY
        ld      de, HDIRTY+1
        ld      bc, 160-1
        ld      (hl), 3
        ldir
        ret

; hud_update: this frame's values into the cells, then the changed cells drawn
hud_update:
        ld      a, (hud_ok)
        or      a
        ret     z
        NREG    50h, PG_HUDT
        NREG    51h, PG_HUDT+1
        ld      a, (hud_lbl)
        or      a
        call    nz, hu_labels
        ; time: the big digits, columns 7-8 (blank tens of 0)
        ld      a, (st_time)
        ld      bc, 0007h
        ld      hl, 8C80h
        call    hu_big
        ; score: 8 digits, row 1 columns 16-23, leading zeros blank
        ld      hl, st_score+3
        ld      bc, 0110h
        ld      a, 0
        ld      (hu_seen), a
        ld      d, 4
hu_sc:
        push    de
        ld      a, (hl)
        rrca
        rrca
        rrca
        rrca
        call    hu_sd
        pop     de
        push    de
        ld      a, d
        dec     a                       ; the last digit: always
        jr      nz, hu_s1
        ld      a, 1
        ld      (hu_seen), a
hu_s1:
        ld      a, (hl)
        call    hu_sd
        dec     hl
        pop     de
        dec     d
        jr      nz, hu_sc
        ; lap: m ' s s " c c at row 1 columns 30-36
        ld      bc, 011Eh
        ld      a, (st_lm)
        call    hu_lapd
        ld      de, 835Eh
        call    hud_put
        ld      a, (st_ls)
        call    bin_dig
        push    de
        ld      a, e
        call    hu_lapd
        pop     de
        ld      a, d
        call    hu_lapd
        ld      de, 835Fh
        call    hud_put
        ld      a, (st_lc)
        call    bin_dig
        push    de
        ld      a, e
        call    hu_lapd
        pop     de
        ld      a, d
        call    hu_lapd
        ; speed: big digits, bottom columns 0-2 (blank leading zeros)
        ld      hl, (speed)
        ld      e, 0
hu_h:
        ld      bc, -100
        add     hl, bc
        jr      nc, hu_hd
        inc     e
        jr      hu_h
hu_hd:
        ld      bc, 100
        add     hl, bc
        push    de
        ld      a, l
        call    bin_dig                 ; E tens, D ones
        pop     bc                      ; C hundreds
        ld      a, c
        or      a
        jr      nz, hu_v3
        ld      a, e
        or      a
        jr      nz, hu_v2
        ld      e, 0FFh                 ; (tens blank too)
hu_v2:
        ld      c, 0FFh
hu_v3:
        push    de
        ld      a, c
        ld      bc, 0200h
        ld      hl, 8C60h
        call    hu_one
        pop     de
        push    de
        ld      a, e
        ld      bc, 0201h
        ld      hl, 8C60h
        call    hu_one
        pop     de
        ld      a, d
        ld      bc, 0202h
        ld      hl, 8C60h
        call    hu_one
        ; gear: H (green) or L (grey) at row 3 column 6
        ld      de, 844Ch
        ld      a, (gear)
        or      a
        jr      z, hu_g
        ld      de, 9248h
hu_g:
        ld      bc, 0306h
        call    hud_put
        ; revs from speed and gear (0-20), the bar at row 3 columns 8-17
        call    hu_revs
        ; frames per second (F): row 3 columns 19-20, the font's grey
        call    hu_fps
        ld      bc, 0313h               ; (the middle of the bottom band)
        cp      0FEh
        jr      nz, hu_f
        ld      b, 6                    ; F off: digits and label blank
hu_fb:
        push    bc
        ld      b, 3
        ld      de, 0
        call    hud_put
        pop     de
        ld      b, d
        djnz    hu_fb
        jr      hu_st
hu_f:
        call    bin_dig
        push    de
        ld      a, e
        add     a, 30h
        ld      e, a
        ld      d, 84h
        call    hud_put
        pop     de
        ld      a, d
        add     a, 30h
        ld      e, a
        ld      d, 84h
        call    hud_put
        ld      de, 0                   ; " FPS" (the font, grey)
        call    hud_put
        ld      de, 8446h
        call    hud_put
        ld      de, 8450h
        call    hud_put
        ld      de, 8453h
        call    hud_put
hu_st:
        ; stage number: row 3 column 35, green
        ld      a, (stage_off)
        rrca
        rrca
        rrca
        and     7
        add     a, 31h
        ld      e, a
        ld      d, 92h
        ld      bc, 0323h
        call    hud_put
        ; the mini map: 2 x 2 tiles at columns 37-38 for the route so far
        call    hu_route
        call    hud_flush
        NREG    50h, 0FFh
        NREG    51h, 0FFh
        ret

; hu_big: A = 0-99 as two big digits (2 rows) at row B, column C (word base HL)
hu_big:
        push    hl
        push    bc
        call    bin_dig
        pop     bc
        pop     hl
        ld      a, e
        or      a
        jr      nz, hb_t
        ld      a, 0FFh
hb_t:
        push    de
        push    hl
        call    hu_one
        pop     hl
        pop     de
        ld      a, d
        ; fall into hu_one
; hu_one: digit A (FFh: blank) as tile words HL + 2A (row B) and + 1 (row B + 1), column C
hu_one:
        push    bc
        cp      0FFh
        ld      de, 0
        jr      z, ho_b
        add     a, a
        ld      e, a
        ld      d, 0
        add     hl, de
        ex      de, hl
ho_b:
        push    de
        call    hud_put
        pop     de
        pop     bc
        ld      a, d
        or      e
        jr      z, ho_z
        inc     de
ho_z:
        inc     b
        call    hud_put
        dec     b
        ret

; hu_sd: score digit A (low 4 bits) at B, C; C + 1. Blank (8020h) until the first
; non-zero digit (hu_seen)
hu_sd:
        and     0Fh
        ld      e, a
        ld      a, (hu_seen)
        or      e
        ld      (hu_seen), a
        ld      d, 80h
        ld      a, e
        ld      e, 20h
        jr      z, hsd_p
        add     a, 30h
        ld      e, a
        ld      d, 85h
hsd_p:
        push    hl
        call    hud_put
        pop     hl
        ret
; hu_lapd: lap digit A at B, C; C + 1
hu_lapd:
        ld      e, a
        ld      d, 82h
        set     4, e
        set     5, e                    ; 8230h | digit
        jp      hud_put

; hu_revs: the rev counter (CannonBall draw_rev_counter): 10 cells of two segments;
; segments lit = speed * 20 / 190 (low gear) or / 300 (high)
hu_revs:
        ld      hl, (eng_spd)
        ld      a, (gear)
        or      a
        ld      a, 27                   ; 20 / 190 * 256
        jr      z, hr_k
        ld      a, 17                   ; 20 / 300 * 256
hr_k:
        ld      d, l
        ld      e, a
        MULDE
        ld      c, d
        ld      d, h
        ld      e, a
        MULDE
        ld      a, e
        add     a, c                    ; (speed * k) >> 8
        cp      21
        jr      c, hr_c
        ld      a, 20
hr_c:
        ld      (hr_v), a
        ld      bc, 0308h
        ld      l, 1                    ; i = 2k + 1
huhr_l:
        ld      a, l                    ; colour: i >= 14 red, i <= 9 white, else green
        ld      d, 86h
        cp      14
        jr      nc, hr_col
        ld      d, 84h
        cp      10
        jr      c, hr_col
        ld      d, 82h
hr_col:
        ld      a, (hr_v)
        cp      l
        ld      e, 0FDh                 ; revs > i: both lit
        jr      z, hr_one
        jr      nc, hr_put
        ld      de, 8520h               ; off (white)
        jr      hr_put
hr_one:
        ld      e, 0FEh                 ; revs = i: one lit
hr_put:
        set     0, d                    ; (tiles 1FDh, 1FEh, 120h: bit 8)
        push    hl
        call    hud_put
        pop     hl
        inc     l
        inc     l
        ld      a, l
        cp      21
        jr      c, huhr_l
        ret
hr_v        DB  0

; hu_route: route info (CannonBall ostats.route_info): stage * 10h plus, for each
; split taken to the left at row k, 8 >> k; its mini map tiles (HP_MAP)
hu_route:
        ld      a, (stage_off)
        ld      c, a
        rrca
        rrca
        rrca
        and     7
        ld      b, a                    ; row
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      e, a                    ; route info
        ld      hl, route_hist
        ld      d, 8                    ; 8 >> k
        ld      a, b
        or      a
        jr      z, hr_now
hr_k2:
        push    bc
        ld      a, (hl)
        inc     hl
        ld      c, (hl)
        cp      c
        jr      z, hr_n
        ld      a, e
        add     a, d
        ld      e, a
hr_n:
        srl     d
        pop     bc
        djnz    hr_k2
hr_now:
        ld      a, c                    ; this row: the column now past its start?
        and     7
        cp      (hl)
        jr      z, hr_e
        ld      a, e
        add     a, d
        ld      e, a
hr_e:
        ld      a, e
        cp      50h
        jr      c, hr_m
        ld      a, 4Fh
hr_m:
        ld      e, a
        ld      d, 0
        ld      hl, rmap
        add     hl, de
        ld      a, (hl)
        add     a, a
        add     a, a
        ld      l, a
        ld      h, HP_MAP/256
        ld      de, HP_MAP AND 0FFh
        add     hl, de
        ld      bc, 0225h
        call    hr_t
        call    hr_t
        ld      bc, 0325h
        call    hr_t
hr_t:
        ld      e, (hl)
        inc     hl
        ld      d, 8Bh
        push    hl
        call    hud_put
        pop     hl
        ret
; CannonBall OHud::setup_mini_map: route info -> the map's tile block
rmap        DB  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
            DB  1,1,1,1,1,1,1,1,2,2,2,2,2,2,2,2
            DB  3,3,3,3,4,4,4,4,5,5,5,5,6,6,6,6
            DB  7,7,8,8,9,9,10,10,11,11,12,12,13,13,14,14
            DB  15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30

; hu_labels: the label blocks (as OHud::blit_text1) into the cells
hu_labels:
        xor     a
        ld      (hud_lbl), a
        ld      hl, hlbl
huhl_n:
        ld      a, (hl)
        cp      0FFh
        ret     z
        ld      (hl_o), a
        inc     hl
        push    hl
        ld      l, a
        ld      h, 0
        ld      de, HP_TXT
        add     hl, de
        inc     hl
        inc     hl
        ld      d, (hl)                 ; destination: text RAM offset (big-endian)
        inc     hl
        ld      e, (hl)
        inc     hl
        inc     hl
        ld      a, (hl)                 ; count - 1
        inc     a
        ld      (hl_c), a
        inc     hl
        ld      a, (hl)                 ; attribute byte
        ld      (hl_a), a
        inc     hl
        inc     hl
        push    hl
        ; row = offset >> 7: 1, 2 -> 0, 1; 25, 26 -> 2, 3. Column = (offset & 7Fh) / 2 - 24
        ld      a, e
        and     7Fh
        srl     a
        sub     24
        ld      c, a
        ld      a, e
        rla
        ld      a, d
        rla
        cp      25
        jr      c, hl_r
        sub     22
hl_r:
        dec     a
        ld      b, a
        ld      a, (hl_o)               ; km/h: 3 columns left (the speed is at the far left)
        cp      34h
        jr      z, hl_k
        cp      40h
        jr      nz, hl_k0
hl_k:
        dec     c
        dec     c
        dec     c
hl_k0:
        pop     hl
hl_t:
        ld      e, (hl)
        inc     hl
        ld      a, (hl_a)
        ld      d, a
        push    hl
        call    hud_put
        pop     hl
        ld      a, (hl_c)
        dec     a
        ld      (hl_c), a
        jr      nz, hl_t
        pop     hl
        jr      huhl_n
; label blocks (offsets from BC3Eh): SCORE, TIME, KPH, STAGE, LAP (two rows each)
hlbl        DB  00h, 0Eh, 1Ch, 28h, 34h, 40h, 4Ch, 5Ah, 9Ch, 0A8h, 0FFh
hl_c        DB  0
hl_o        DB  0
hl_a        DB  0

; hud_put: tile word DE into the cell at row B, column C (C + 1 after)
hud_put:
        push    bc
        ld      a, b                    ; cell = row * 40 + column
        add     a, a
        add     a, a
        add     a, b
        add     a, a
        add     a, a
        add     a, a
        add     a, c
        ld      l, a
        ld      h, 0
        push    hl
        add     hl, hl
        ld      bc, HTXT
        add     hl, bc
        ld      a, (hl)
        cp      e
        jr      nz, hp_ch
        inc     hl
        ld      a, (hl)
        cp      d
        jr      z, hp_same
        dec     hl
hp_ch:
        ld      (hl), e
        inc     hl
        ld      (hl), d
        pop     hl
        ld      bc, HDIRTY
        add     hl, bc
        ld      (hl), 3
        pop     bc
        inc     c
        ret
hp_same:
        pop     hl
        pop     bc
        inc     c
        ret

; hud_flush: the cells this buffer still has to draw
hud_flush:
        ld      a, (back_bank)
        cp      L2_BANK_A
        ld      a, 1
        jr      z, hf_b
        inc     a
hf_b:
        ld      (hf_bit), a
        ld      hl, HDIRTY
        ld      bc, 0                   ; B row, C column
hf_l:
        ld      a, (hf_bit)
        and     (hl)
        jr      z, huhf_n
        ld      a, (hf_bit)
        cpl
        and     (hl)
        ld      (hl), a
        push    hl
        push    bc
        call    hc_draw
        pop     bc
        pop     hl
huhf_n:
        inc     hl
        inc     c
        ld      a, c
        cp      40
        jr      c, hf_l
        ld      c, 0
        inc     b
        ld      a, b
        cp      4
        jr      c, hf_l
        ret
hf_bit      DB  0

; hc_draw: the cell at row B, column C into the back buffer
hc_draw:
        ld      a, b                    ; rows 0, 8, 240, 248; background
        ld      e, TOPBAND
        cp      2
        jr      c, hc_rb
        ld      e, BAND
        add     a, 28
hc_rb:
        add     a, a
        add     a, a
        add     a, a
        ld      (hc_r), a
        ld      a, e
        ld      (hc_bg), a
        ld      a, b                    ; the word
        add     a, a
        add     a, a
        add     a, b
        add     a, a
        add     a, a
        add     a, a
        add     a, c
        ld      l, a
        ld      h, 0
        add     hl, hl
        ld      de, HTXT
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ; fall into hc_dw
; hc_dw: tile word DE at column C, rows (hc_r), background (hc_bg), into the back buffer
hc_dw:
        ld      a, (back_bank)          ; its 8 columns: page 2 * bank + c / 4, slot 7
        add     a, a
        ld      b, a
        ld      a, c
        srl     a
        srl     a
        add     a, b
        NREGA   57h
        ld      a, c
        and     3
        add     a, a
        add     a, a
        add     a, a
        add     a, 0E0h
        ld      (hc_hi), a
        ld      a, d
        and     1
        or      e
        jr      nz, hc_t
        ld      a, (hc_hi)              ; empty: the background
        ld      h, a
        ld      c, 8
hcb_x:
        ld      a, (hc_r)
        ld      l, a
        ld      a, (hc_bg)
        ld      b, 8
hcb_y:
        ld      (hl), a
        inc     l
        djnz    hcb_y
        inc     h
        dec     c
        jr      nz, hcb_x
        ret
hc_t:
        ld      a, d                    ; palette (word >> 9) & 7 -> its entries
        srl     a
        and     7
        ld      l, a
        ld      h, 0
        push    de
        ld      de, pmap
        add     hl, de
        ld      a, (hl)
        ld      (hc_pb), a
        pop     hl                      ; tile (word & 1FFh) * 8: its rows in plane 0
        ld      a, h
        and     1
        ld      h, a
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      (hc_po), hl
        ld      b, 0
hc_y:
        ld      hl, (hc_po)
        ld      e, b
        ld      d, 0
        add     hl, de
        ld      a, (hl)
        ld      (hc_b0), a
        set     4, h
        ld      a, (hl)
        ld      (hc_b1), a
        res     4, h
        set     5, h
        ld      a, (hl)
        ld      (hc_b2), a
        ld      a, (hc_r)
        add     a, b
        ld      l, a
        ld      a, (hc_hi)
        ld      h, a
        ld      c, 8
hc_x:
        push    hl
        xor     a
        ld      hl, hc_b2
        sla     (hl)
        rla
        dec     hl
        sla     (hl)
        rla
        dec     hl
        sla     (hl)
        rla
        pop     hl
        or      a
        jr      nz, hc_c
        ld      a, (hc_bg)
        jr      hc_w
hc_c:
        ld      e, a
        ld      a, (hc_pb)
        add     a, e
hc_w:
        ld      (hl), a
        inc     h
        dec     c
        jr      nz, hc_x
        inc     b
        ld      a, b
        cp      8
        jr      nz, hc_y
        ret
hc_r        DB  0
hc_bg       DB  0
hc_hi       DB  0
hc_pb       DB  0
hc_po       DW  0
hc_b0       DB  0
hc_b1       DB  0
hc_b2       DB  0

; text palette p -> Layer 2 entries (first - 1); 2 and 3 are the font's 17-30
pmap        DB  32, 39, 16, 23, 48, 55, 68, 84
hpal_n      DB  0, 33, 1, 40, 4, 49, 5, 56, 6, 69, 7, 85, 0FFh

; bin_dig: A (0-99) -> E tens, D ones
bin_dig:
        ld      e, 0
bd_l:
        cp      10
        jr      c, bd_d
        sub     10
        inc     e
        jr      bd_l
bd_d:
        ld      d, a
        ret

hu_fps:                                 ; A = the frame rate shown, 0FEh when F is off
        ld      a, (fps_on)
        or      a
        ld      a, 0FEh
        ret     z
        ld      a, (fps_disp)
        ret

hud_ok      DB  0
hud_lbl     DB  0
hu_seen     DB  0

; ---------------------------------------------------------------------------
; The bonus at the goal (CannonBall OBonus): the time left (in tenths) counted down,
; 100,000 points a tenth, the arcade's text on arcade rows 9-13. Those rows are drawn
; into Layer 2 rows BON_ROW.. of both buffers (above the final stages' low horizons)
; and the copper shows them there (bon_txt).
BON_ROW     EQU 17
HP_BON      EQU 31C0h                   ; the bonus text blocks (CPU 0 9C0Ch)

; bon_tick: one tick (stats_tick)
bon_tick:
        ld      a, (bon_st)
        or      a
        ret     z
        dec     a
        jr      nz, bt_2
        ; 1: braking to the goal: once stopped, the texts
        ld      hl, (speed)
        ld      a, h
        or      l
        ret     nz
        ld      a, (st_time)            ; tenths left
        ld      l, a
        ld      h, 0
        add     hl, hl
        ld      d, h
        ld      e, l
        add     hl, hl
        add     hl, hl
        add     hl, de
        ld      (bon_secs), hl
        call    bon_map
        call    bon_text
        call    bon_digits
        call    bon_unmap
        ld      a, 1
        ld      (bon_txt), a
        xor     a
        ld      (bon_cnt), a
        ld      a, 2
        ld      (bon_st), a
        ret
bt_2:
        dec     a
        jr      nz, bt_3
        ld      hl, bon_cnt             ; 2: a pause, then the count
        inc     (hl)
        ld      a, (hl)
        cp      60
        ret     c
        ld      a, 3
        ld      (bon_st), a
        ret
bt_3:
        dec     a
        jr      nz, bt_4
        ld      hl, st_score+2          ; 3: + 100,000 a tenth
        ld      a, (hl)
        add     a, 10h
        daa
        ld      (hl), a
        inc     hl
        ld      a, (hl)
        adc     a, 0
        daa
        ld      (hl), a
        ld      hl, (bon_secs)
        ld      a, h
        or      l
        jr      z, bt_done
        dec     hl
        ld      (bon_secs), hl
        call    bon_map
        call    bon_digits
        jp      bon_unmap
bt_done:
        xor     a
        ld      (bon_cnt), a
        ld      a, 4
        ld      (bon_st), a
        ret
bt_4:
        dec     a
        ret     nz                      ; (5: done; the road code starts a new game)
        ld      hl, bon_cnt             ; 4: the result shown a while, then cleared
        inc     (hl)
        ld      a, (hl)
        cp      90
        ret     c
        call    bon_map
        ld      b, 0
btc_r:
        ld      c, 10
btc_c:
        ld      de, 0
        push    bc
        call    tx_put
        pop     bc
        inc     c
        ld      a, c
        cp      35
        jr      c, btc_c
        inc     b
        ld      a, b
        cp      5
        jr      c, btc_r
        call    bon_unmap
        xor     a
        ld      (bon_txt), a
        ld      a, 5
        ld      (bon_st), a
        ret

bon_map:
        NREG    50h, PG_HUDT
        NREG    51h, PG_HUDT+1
        ret
bon_unmap:
        NREG    50h, 0FFh
        NREG    51h, 0FFh
        ret

; bon_text: "BONUS POINTS", ".", "SEC", "x", "PTS" and the big 1000000
bon_text:
        ld      hl, HP_BON              ; text block 2: offset, palette, count, characters
        ld      d, (hl)
        inc     hl
        ld      e, (hl)
        inc     hl
        call    tx_pos
        ld      a, (hl)                 ; palette word 80A0h | p << 9 | p >> 7
        inc     hl
        ld      d, a
        add     a, a
        or      80h
        ld      (bt2_hi), a
        ld      a, d
        rlca
        and     1
        or      0A0h
        ld      (bt2_lo), a
        ld      a, (hl)
        inc     hl
        inc     a
        ld      (bt2_n), a
bt2_l:
        ld      a, (hl)
        inc     hl
        push    hl
        ld      de, 0
        cp      20h
        jr      z, bt2_sp
        sub     41h
        add     a, a
        ld      e, a
        ld      a, (bt2_lo)
        add     a, e
        ld      e, a
        ld      a, (bt2_hi)
        adc     a, 0
        ld      d, a
bt2_sp:
        push    bc
        push    de
        call    tx_put
        pop     de
        pop     bc
        ld      a, d
        or      e
        jr      z, bt2_z
        inc     de
bt2_z:
        inc     b
        call    tx_put
        dec     b
        inc     c
        pop     hl
        ld      a, (bt2_n)
        dec     a
        ld      (bt2_n), a
        jr      nz, bt2_l
        ld      hl, HP_BON+10h          ; the text-1 blocks
        call    bt1
        ld      hl, HP_BON+1Ah
        call    bt1
        ld      hl, HP_BON+28h
        call    bt1
        ld      hl, HP_BON+32h
        call    bt1
        ld      hl, HP_BON+3Eh          ; the big 100K figure: count, characters, at row 12
        ld      a, (hl)                 ; column 21 (as OHud::blit_large_digit)
        inc     a
        ld      (bt2_n), a
        inc     hl
        ld      bc, 0315h
bt_k:
        ld      a, (hl)
        inc     hl
        push    hl
        sub     30h
        add     a, a
        add     a, 80h
        ld      e, a
        ld      d, 8Ch
        push    bc
        push    de
        call    tx_put
        pop     de
        pop     bc
        inc     de
        inc     b
        call    tx_put
        dec     b
        inc     c
        pop     hl
        ld      a, (bt2_n)
        dec     a
        ld      (bt2_n), a
        jr      nz, bt_k
        ret
; bt1: a text-1 block at HL (destination long, count word, data word, tiles)
bt1:
        inc     hl
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      e, (hl)
        inc     hl
        call    tx_pos
        inc     hl
        ld      a, (hl)
        inc     a
        ld      (bt2_n), a
        inc     hl
        ld      a, (hl)
        ld      (bt2_hi), a
        inc     hl
        inc     hl
bt1_l:
        ld      e, (hl)
        inc     hl
        ld      a, (bt2_hi)
        ld      d, a
        push    hl
        push    bc
        call    tx_put
        pop     bc
        pop     hl
        inc     c
        ld      a, (bt2_n)
        dec     a
        ld      (bt2_n), a
        jr      nz, bt1_l
        ret
; tx_pos: text RAM offset DE -> B = row - 9, C = column - 24
tx_pos:
        ld      a, e
        and     7Fh
        srl     a
        sub     24
        ld      c, a
        ld      a, e
        rla
        ld      a, d
        rla
        sub     9
        ld      b, a
        ret

; bon_digits: the seconds left as big digits at row 12 column 10: tens (or blank),
; ones, the point (row 13), tenths
bon_digits:
        ld      hl, (bon_secs)
        ld      c, 0
bd_h:
        ld      de, -100
        add     hl, de
        jr      nc, bd_hd
        inc     c
        jr      bd_h
bd_hd:
        ld      de, 100
        add     hl, de
        ld      a, l
        push    bc
        call    bin_dig                 ; E: ones of seconds, D: tenths
        pop     bc
        push    de
        ld      a, c
        ld      bc, 030Ah
        or      a
        ld      de, 8420h               ; (a blank tile)
        jr      z, bdg_1
        add     a, a
        add     a, 80h
        ld      e, a
        ld      d, 8Ch
bdg_1:
        call    bdg_2r
        pop     de
        push    de
        ld      a, e
        call    bdg_big
        ld      de, 8C2Eh               ; the point, lower row
        inc     b
        call    tx_put
        dec     b
        inc     c
        pop     de
        ld      a, d
        ; fall into bdg_big
bdg_big:
        add     a, a
        add     a, 80h
        ld      e, a
        ld      d, 8Ch
bdg_2r:                                 ; DE at row B, DE (+1 unless blank) below, C + 1
        push    bc
        push    de
        call    tx_put
        pop     de
        pop     bc
        ld      a, e
        cp      20h
        jr      z, bdg_s
        inc     de
bdg_s:
        inc     b
        call    tx_put
        dec     b
        inc     c
        ret

; tx_put: tile word DE at bonus row B (0-4), column C into both buffers now
tx_put:
        ld      a, b
        add     a, a
        add     a, a
        add     a, a
        add     a, BON_ROW
        ld      (hc_r), a
        xor     a
        ld      (hc_bg), a
        ld      a, (back_bank)
        push    af
        push    bc
        push    de
        ld      a, L2_BANK_A
        ld      (back_bank), a
        call    hc_dw
        pop     de
        pop     bc
        push    bc
        ld      a, L2_BANK_B
        ld      (back_bank), a
        call    hc_dw
        pop     bc
        pop     af
        ld      (back_bank), a
        ret

bon_cnt     DB  0
bon_secs    DW  0
bt2_hi      DB  0
bt2_lo      DB  0
bt2_n       DB  0

        INCLUDE "carspr.asm"
        INCLUDE "smoke.asm"
        INCLUDE "trafcv.asm"
        INCLUDE "trafgame.asm"
