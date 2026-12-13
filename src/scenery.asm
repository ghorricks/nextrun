; ---------------------------------------------------------------------------
; Next-Run: roadside scenery (bank 0, through b0_call). Step 1: placement.
;
; As CannonBall's OSprites::sprite_control / OLevelObjs::setup_sprite and
; set_spr_zoom_priority: each stage's scenery list (in CPU 0's ROM, from the
; player's own ROM set via NEXTRUN.DAT) says at which road position which
; pattern of objects starts; objects come in at z 1.0 and move towards the
; camera by speed * z / 64 a tick, until z reaches 200h.
;
; For now each object is shown as an outline marker of about its size (the
; real graphics come next), as hardware sprites 40.. written by the ISR from a
; buffer the main loop fills each frame.
; ---------------------------------------------------------------------------

SCN_PG      EQU 170                     ; CPU 0 E000h-1FFFFh in pages 170-178
SCN_OBJ     EQU 42                      ; scenery objects at once (the arcade has 79)
SCN_TAB     EQU 5E00h                   ; their table (bank 5, after SKYCOL: 42 x 12 bytes)
SCN_N       EQU 24                      ; of them on screen at once: hardware sprites 40-63
SCN_SPR     EQU 40                      ; (written by the ISR)
SCN_BUF_A   EQU 7C00h                   ; sprite attributes: SCN_N x 5 bytes, two buffers
SCN_BUF_B   EQU 7C78h
scn_show    EQU 7CF0h                   ; (word) the buffer the ISR shows
scn_next    EQU 7CF2h                   ; (word) the buffer for the picture being drawn: the
                                        ; ISR switches to it with the picture (no lead or lag)
SCN_PAT     EQU 63                      ; marker pattern (8-bit slot 63 = 4-bit pattern 126)
SCN_PAL     EQU 15                      ; its sprite palette (entry 1: yellow)
R_SEGTAB    EQU 0E528h                  ; CPU 0: stage table (ROAD_SEG_TABLE)
R_MASTER    EQU 0A43Ch                  ; 1A43Ch: scenery pattern table (SPRITE_MASTER_TABLE)
R_TYPES     EQU 1ED2h                   ; 11ED2h: sprite type -> frame table (SPRITE_TYPE_TABLE)
O_Z         EQU 0                       ; entry: z (4 bytes, 16.16), 0 = free
O_XW        EQU 4                       ; x world (word)
O_YW        EQU 6                       ; y world (word)
O_W         EQU 8                       ; largest frame's width, height
O_H         EQU 9
O_FL        EQU 10                      ; ROM flags: bit 0 h-flip, 1 shadow, 7:4 routine
O_WIDE      EQU 11                      ; road wider than 118h when it started
O_LEN       EQU 12

; ---------------------------------------------------------------------------
; scn_init: at start-up: the ROM pages, the marker pattern and colour, empty buffers
scn_init:
        ld      hl, SCN_BUF_A           ; the ISR shows buffer A (empty) until there's more
        ld      (scn_show), hl
        ld      (scn_next), hl
        xor     a
        ld      (scn_live), a
        call    scn_clear
        ld      a, (scn_n)
        or      a
        ret     z
        ld      b, a
        ld      a, (scn_fidx)
        ld      c, SCN_PG
        call    load_pages
        ; marker: 16x16 outline in colour 1, inside transparent (3)
        ld      bc, 303Bh
        ld      a, SCN_PAT
        out     (c), a
        ld      c, 5Bh
        ld      d, 0
si_row:
        ld      e, 8                    ; 8 bytes = 16 pixels a row
        ld      a, d
        or      a
        jr      z, si_full
        cp      15
        jr      z, si_full
        ld      a, 10h                  ; edge, inside (0: transparent)
        out     (c), a
        ld      a, 00h
        dec     e
        dec     e
si_mid:
        out     (c), a
        dec     e
        jr      nz, si_mid
        ld      a, 01h
        out     (c), a
        jr      si_next
si_full:
        ld      a, 11h
si_f:
        out     (c), a
        dec     e
        jr      nz, si_f
si_next:
        inc     d
        ld      a, d
        cp      16
        jr      nz, si_row
        NREG    43h, 20h                ; sprite palette: SCN_PAL entry 1 = yellow
        NREG    40h, SCN_PAL*16+1
        NREG    44h, 0FCh
        NREG    44h, 0
        ret

; scn_clear: no objects, nothing shown
scn_clear:
        ld      hl, SCN_BUF_A
        ld      de, SCN_BUF_A+1
        ld      bc, 2*SCN_N*5-1
        ld      (hl), 0
        ldir
        ld      hl, SCN_TAB
        ld      de, SCN_TAB+1
        ld      bc, SCN_OBJ*O_LEN-1
        ld      (hl), 0
        ldir
        xor     a
        ld      (scn_total), a
        ret

; ---------------------------------------------------------------------------
; scn_stage: a stage starts: its scenery list from the stage table
scn_stage:
        call    scn_clear
        ld      a, (scn_n)
        or      a
        ret     z
        call    rom_open
        ld      a, (stage)
        ld      e, a
        ld      d, 0
        ld      hl, SCN_SID
        add     hl, de
        ld      l, (hl)                 ; stage id * 4
        ld      h, 0
        add     hl, hl
        add     hl, hl
        ld      de, R_SEGTAB
        add     hl, de
        xor     a
        call    rd32                    ; A:HL = the stage's entry
        ld      de, 32
        add     hl, de
        adc     a, 0
        call    rd32                    ; its scenery list
        ld      (scn_ptr), hl
        ld      (scn_ptr+2), a
        ld      a, 1
        ld      (scn_live), a
        jp      rom_close

; ---------------------------------------------------------------------------
; scn_tick: one game tick: new objects from the list, everything moves closer
scn_tick:
        ld      a, (scn_live)
        or      a
        ret     z
        call    rom_open
        call    sc_control
        call    rom_close
        ; move: z += speed * z16 * 400h (speed = pos_fine change this tick, max 15)
        ld      hl, (pos_fine_diff)
        ld      a, h
        or      a
        jr      nz, st_15
        ld      a, l
        cp      16
        jr      c, st_s
st_15:
        ld      a, 15
st_s:
        ld      (sc_spd), a
        ld      ix, SCN_TAB
        ld      b, SCN_OBJ
st_l:
        push    bc
        ld      a, (ix+O_Z+2)
        or      (ix+O_Z+3)
        jr      z, st_n                 ; free
        ; d = speed * z16 (z16 < 200h, speed < 16: fits 13 bits), z += d << 10
        ld      e, (ix+O_Z+2)
        ld      d, (ix+O_Z+3)
        ld      a, (sc_spd)
        ld      hl, 0
        or      a
        jr      z, st_m0
st_m:
        add     hl, de
        dec     a
        jr      nz, st_m
st_m0:
        add     hl, hl
        add     hl, hl                  ; << 2: bits 8.. of (d << 10) as H:L for z+1, z+2
        ld      a, (ix+O_Z+1)
        add     a, l
        ld      (ix+O_Z+1), a
        ld      a, (ix+O_Z+2)
        adc     a, h
        ld      (ix+O_Z+2), a
        ld      a, (ix+O_Z+3)
        adc     a, 0
        ld      (ix+O_Z+3), a
        ; gone past the camera (z16 >= 200h): free it
        cp      2
        jr      c, st_n
        xor     a
        ld      (ix+O_Z+2), a
        ld      (ix+O_Z+3), a
st_n:
        ld      de, O_LEN
        add     ix, de
        pop     bc
        djnz    st_l
        ret

; sc_control: OSprites::sprite_control
sc_control:
        ld      hl, (scn_ptr)
        ld      a, (scn_ptr+2)
        call    rd16                    ; position of the next scenery point
        ld      de, (road_pos+2)
        ex      de, hl                  ; HL = road position, DE = point
        or      a
        sbc     hl, de
        jr      c, sc_seg               ; not reached yet
        ; a new segment: count, pattern
        ld      (seg_pos), de
        ld      hl, (scn_ptr)
        ld      a, (scn_ptr+2)
        inc     hl
        inc     hl
        call    rd8
        ld      (scn_total), a
        ld      hl, (scn_ptr)
        ld      a, (scn_ptr+2)
        ld      de, 3
        add     hl, de
        adc     a, 0
        call    rd8
        push    af                      ; pattern index
        ld      hl, (scn_ptr)
        ld      a, (scn_ptr+2)
        ld      de, 4
        add     hl, de
        adc     a, 0
        ld      (scn_ptr), hl
        ld      (scn_ptr+2), a
        pop     af
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        ld      de, R_MASTER
        add     hl, de
        ld      a, 1
        adc     a, 0                    ; (1A43Ch: bit 16 set)
        call    rd32                    ; A:HL = the pattern
        push    af
        push    hl
        call    rd16
        ld      (seg_freq), hl
        pop     hl
        pop     af
        inc     hl
        inc     hl
        push    af
        push    hl
        call    rd16
        ld      (seg_off2), hl
        pop     hl
        pop     af
        inc     hl
        inc     hl
        ld      (seg_addr), hl
        ld      (seg_addr+2), a
        ld      hl, 0
        ld      (seg_off1), hl
sc_seg:
        ld      a, (scn_total)
        or      a
        ret     z
        ld      hl, (road_pos+2)
        ld      de, (seg_pos)
        or      a
        sbc     hl, de
        ret     c                       ; segment ahead of us
        ld      de, 0400h               ; first object: z 1.0400
        call    sc_one
        ld      a, (scn_total)
        or      a
        jr      z, sc_next
        ld      de, 0                   ; second one: z 1.0000 (a little further)
        call    sc_one
sc_next:
        ld      hl, (seg_pos)
        inc     hl
        ld      (seg_pos), hl
        ret

; sc_one: the frequency bit decides whether an object starts (z fraction DE)
sc_one:
        ld      hl, (seg_freq)
        add     hl, hl                  ; rotate left, top bit into bit 0
        jr      nc, so_nc
        inc     hl
        ld      (seg_freq), hl
        ld      hl, scn_total
        dec     (hl)
        ld      hl, (seg_off1)
        ld      bc, -8
        add     hl, bc
        bit     7, h
        jr      z, so_off
        ld      hl, (seg_off2)          ; past the start: back to the last entry
so_off:
        ld      (seg_off1), hl
        jp      sc_setup
so_nc:
        ld      (seg_freq), hl
        ret

; sc_setup: OLevelObjs::setup_sprite from the entry at seg_addr + seg_off1, z 1.DE
sc_setup:
        ld      ix, SCN_TAB
        ld      b, SCN_OBJ
ss_f:
        ld      a, (ix+O_Z+2)
        or      (ix+O_Z+3)
        jr      z, ss_got
        push    de
        ld      de, O_LEN
        add     ix, de
        pop     de
        djnz    ss_f
        ret                             ; all in use
ss_got:
        ld      (ix+O_Z+0), e
        ld      (ix+O_Z+1), d
        ld      (ix+O_Z+2), 1
        ld      (ix+O_Z+3), 0
        ld      hl, (seg_addr)
        ld      a, (seg_addr+2)
        ld      de, (seg_off1)
        add     hl, de
        adc     a, 0
        ld      (ss_e), hl
        ld      (ss_e+2), a
        call    rd8                     ; +0 flags
        ld      (ix+O_FL), a
        call    ss_next
        call    rd8                     ; +1 x (signed byte) << 4
        ld      l, a
        rla
        sbc     a, a
        ld      h, a
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      (ix+O_XW), l
        ld      (ix+O_XW+1), h
        call    ss_next
        call    rd16                    ; +2 y << 7
        ld      b, 7
ss_y7:
        add     hl, hl
        djnz    ss_y7
        ld      (ix+O_YW), l
        ld      (ix+O_YW+1), h
        call    ss_next
        call    ss_next
        call    ss_next
        call    rd8                     ; +5 type (x 4)
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        ld      de, R_TYPES
        add     hl, de
        ld      a, 1                    ; 11ED2h
        call    rd32                    ; its frame table: the largest frame first
        push    af
        push    hl
        inc     hl
        inc     hl
        inc     hl
        call    rd8                     ; +3 height (drawn one more)
        inc     a
        ld      (ix+O_H), a
        pop     hl
        pop     af
        ld      de, 5
        add     hl, de
        adc     a, 0
        call    rd8                     ; +5 line length in words: x 8 pixels
        add     a, a
        add     a, a
        add     a, a
        ld      (ix+O_W), a
        ld      hl, (road_width+2)      ; wide road when it started (> 118h)
        ld      de, 119h
        or      a
        sbc     hl, de
        ld      a, 0
        jr      c, ss_w
        inc     a
ss_w:
        ld      (ix+O_WIDE), a
        ret
ss_next:
        ld      hl, (ss_e)
        ld      a, (ss_e+2)
        inc     hl
        ld      (ss_e), hl
        ret                             ; (A:HL = the next byte's address)

; ---------------------------------------------------------------------------
; scn_draw: once a frame, after the road: each object's screen position and size
; (OLevelObjs::set_spr_zoom_priority, OSprites::set_sprite_xy), into the buffer
; the ISR isn't showing, then hand it over
scn_draw:
        ld      a, (scn_live)
        or      a
        ret     z
        ld      hl, (scn_show)
        ld      de, SCN_BUF_A
        or      a
        sbc     hl, de
        ld      hl, SCN_BUF_B
        jr      z, sd_b
        ld      hl, SCN_BUF_A
sd_b:
        ld      (sd_buf), hl
        ld      (sd_out), hl
        xor     a
        ld      (sd_cnt), a
        ld      ix, SCN_TAB
        ld      b, SCN_OBJ
sd_l:
        push    bc
        call    sd_one
        ld      de, O_LEN
        add     ix, de
        pop     bc
        djnz    sd_l
        ; the rest of the buffer: not visible
        ld      hl, (sd_buf)
        ld      de, SCN_N*5
        add     hl, de
        ex      de, hl
        ld      hl, (sd_out)
sd_z:
        ld      a, l
        cp      e
        jr      z, sd_done
        ld      (hl), 0
        inc     hl
        jr      sd_z
sd_done:
        ld      hl, (sd_buf)
        ld      (scn_next), hl          ; shown when this picture is (ISR, at the flip)
        ret

sd_one:
        ld      a, (ix+O_Z+3)
        or      a
        ret     nz
        ld      a, (ix+O_Z+2)
        cp      4
        ret     c                       ; z16 < 4: not yet
        ; y = 223 - (road_y[z16] >> 4)  (- (yw * z16) >> 16 when raised)
        ld      l, a
        ld      h, 0
        ld      (sd_z16), hl
        add     hl, hl
        ld      de, ROAD_Y
        add     hl, de
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        ex      de, hl
        ld      hl, 223+16              ; (+16: the picture starts on row 16)
        or      a
        sbc     hl, de
        ld      (sd_y), hl
        ld      e, (ix+O_YW)
        ld      d, (ix+O_YW+1)
        ld      a, d
        or      e
        jr      z, sd_xs
        ld      bc, (sd_z16)
        call    smul16                  ; DE:HL = yw * z16
        ld      hl, (sd_y)
        or      a
        sbc     hl, de
        ld      (sd_y), hl
sd_xs:
        ; x = road0_h[z16] + (xw1 * z16) >> 9, xw1 = xw (+ road width * 2 outside, unless wide)
        ld      hl, (sd_z16)
        ld      (rsel), hl
        xor     a
        ld      (hs_inv), a
        ld      de, (co0)
        call    hscroll
        ld      (sd_x0), hl
        ld      e, (ix+O_XW)
        ld      d, (ix+O_XW+1)
        bit     7, d
        jr      nz, sd_xm
        ld      a, (ix+O_WIDE)
        or      a
        jr      nz, sd_xm
        ld      hl, (road_width+2)
        add     hl, hl
        add     hl, de
        ex      de, hl
sd_xm:
        ld      bc, (sd_z16)
        call    smul16                  ; DE:HL = xw1 * z16; >> 9
        ld      l, h
        ld      h, e
        sra     d
        rr      h
        rr      l
        ld      de, (sd_x0)
        add     hl, de
        ld      de, 160
        add     hl, de
        ld      (sd_x), hl
        ; size: largest frame * zoom / 128, zoom = z16 >> 1 -> marker x1, x2, x4 or x8
        ld      a, (ix+O_W)
        cp      (ix+O_H)
        jr      nc, sd_big
        ld      a, (ix+O_H)
sd_big:
        ld      e, a
        ld      d, 0
        ld      bc, (sd_z16)
        call    umul16                  ; DE:HL = size * z16; / 256 = size * zoom / 128
        ld      a, e
        or      a
        ld      a, h                    ; pixels
        jr      z, sd_px
        ld      a, 255
sd_px:
        cp      8                       ; under 8 pixels: not shown (a marker would be bigger)
        ret     c
        ld      bc, 0                   ; C = scale bits, B = half size
        ld      b, 8
        cp      24
        jr      c, sd_sc
        ld      c, 1
        ld      b, 16
        cp      48
        jr      c, sd_sc
        ld      c, 2
        ld      b, 32
        cp      96
        jr      c, sd_sc
        ld      c, 3
        ld      b, 64
sd_sc:
        ; centre on (x, y): top left = x - half, y - half
        ld      hl, (sd_x)
        ld      e, b
        ld      d, 0
        or      a
        sbc     hl, de
        ld      (sd_x), hl
        ld      hl, (sd_y)
        sbc     hl, de
        ld      (sd_y), hl
        ; on screen at all? (x -128..319, y -128..255)
        ld      hl, (sd_x)
        ld      de, 128
        add     hl, de
        ld      a, h
        or      a
        jr      z, sd_xok
        cp      1
        ret     nz
        ld      a, l
        cp      320+128-256
        ret     nc
sd_xok:
        ld      hl, (sd_y)
        ld      de, 128
        add     hl, de
        ld      a, h
        or      a
        jr      z, sd_yok
        cp      1
        ret     nz
        ld      a, l
        cp      128
        ret     nc
sd_yok:
        ld      a, (sd_cnt)             ; buffer full: the rest wait
        cp      SCN_N
        ret     nc
        inc     a
        ld      (sd_cnt), a
        ; the sprite: X, Y, palette | X8, visible | 5th byte | pattern, 4-bit | scale | Y8
        ld      hl, (sd_out)
        ld      a, (sd_x)
        ld      (hl), a
        inc     hl
        ld      a, (sd_y)
        ld      (hl), a
        inc     hl
        ld      a, (sd_x+1)
        and     1
        or      SCN_PAL*16
        ld      (hl), a
        inc     hl
        ld      (hl), 0C0h+SCN_PAT
        inc     hl
        ld      a, c                    ; XX = YY = scale
        add     a, a
        add     a, a
        add     a, a
        ld      b, a
        ld      a, c
        add     a, a
        or      b
        or      80h                     ; 4-bit pattern (N6 = 0: the first half of slot 63)
        ld      b, a
        ld      a, (sd_y+1)
        and     1
        or      b
        ld      (hl), a
        inc     hl
        ld      (sd_out), hl
        ret

; ---------------------------------------------------------------------------
; CPU 0 ROM reads (E000h-1FFFFh in pages SCN_PG..) through slot 7

rom_open:
        ld      a, 57h
        call    nr_rd
        ld      (ro_s7), a
        ld      a, 0FFh
        ld      (ro_pg), a
        ret
rom_close:
        ld      a, (ro_s7)
        NREGA   57h
        ret

; rd8: A = byte at A:HL (A = address bit 16); HL kept
rd8:
        push    hl
        push    bc
        ld      c, a
        ld      a, h
        rlca
        rlca
        rlca
        and     7
        bit     0, c
        jr      z, r8_lo
        add     a, 8
r8_lo:
        add     a, SCN_PG-7             ; E000h is the first page
        ld      b, a
        ld      a, (ro_pg)
        cp      b
        jr      z, r8_same
        ld      a, b
        ld      (ro_pg), a
        NREGA   57h
r8_same:
        ld      a, h
        or      0E0h
        ld      h, a
        ld      a, (hl)
        pop     bc
        pop     hl
        ret

; rd16: HL = big-endian word at A:HL
rd16:
        push    af
        call    rd8
        ld      b, a
        pop     af
        inc     hl
        call    rd8
        ld      l, a
        ld      h, b
        ret

; rd32: A:HL = the low 17 bits of the big-endian long at A:HL
rd32:
        push    af
        push    hl
        inc     hl
        inc     hl
        call    rd16                    ; low word (A unchanged: within the same 64K? see below)
        ld      (r32_lo), hl
        pop     hl
        pop     af
        inc     hl
        call    rd8                     ; byte 1 (bits 23:16)
        and     1
        ld      hl, (r32_lo)
        ret

r32_lo      DW  0
ro_s7       DB  0
ro_pg       DB  0
scn_live    DB  0
scn_ptr     DS  3
scn_total   DB  0
seg_pos     DW  0
seg_freq    DW  0
seg_off1    DW  0
seg_off2    DW  0
seg_addr    DS  3
ss_e        DS  3
sc_spd      DB  0
sd_buf      DW  0
sd_out      DW  0
sd_z16      DW  0
sd_x0       DW  0
sd_x        DW  0
sd_y        DW  0
sd_cnt      DB  0
