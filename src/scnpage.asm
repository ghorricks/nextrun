; ---------------------------------------------------------------------------
; Next-Run: roadside scenery (its own code page, SCN_PAGE in slot 6 via sc_call).
;
; As CannonBall's OSprites::sprite_control / OLevelObjs::setup_sprite and
; set_spr_zoom_priority: each stage's scenery list (CPU 0's ROM, from the
; player's own ROM set via NEXTRUN.DAT) says at which road position which
; pattern of objects starts; objects come in at z 1.0 and move towards the
; camera by speed * z / 64 a tick, until z reaches 200h.
;
; Graphics: NEXTRUN.SPR (made by the converter from the player's sprite ROMs):
; the four smaller frames of each object, as 4-bit 16x16 patterns. Each frame
; drawn, the visible objects pick a frame and a hardware scale (x1, x2, x4) for
; their size, get sprites (0-57; nearer ones higher, so on top), pattern room in
; the half of pattern memory not on show (the car's smoke first), and one of 9 sprite
; palettes (6-14).
; The ISR shows the new sprites with the new picture.
; ---------------------------------------------------------------------------
        INCLUDE "macros.inc"
        INCLUDE "scn_shared.inc"
        INCLUDE "engine_syms.inc"

R_SEGTAB    EQU 0E528h                  ; CPU 0: stage table (ROAD_SEG_TABLE)
R_MASTER    EQU 0A43Ch                  ; 1A43Ch: scenery pattern table (SPRITE_MASTER_TABLE)
R_SPAL      EQU 4ED8h                   ; 14ED8h: sprite palettes, 32 bytes each
SCN_OBJ     EQU 110
SCN_SIGNS_ONLY EQU 1                    ; 1: roadside scenery parked, only the signs (turn
                                        ; signs, the split sign); 0: all, thinned to budget                     ; scenery objects at once (the arcade has 79)
O_Z         EQU 0                       ; object: z (4 bytes, 16.16), z16 0 = free
O_XW        EQU 4                       ; x world (word)
O_YW        EQU 6                       ; y world (word)
O_TYPE      EQU 8                       ; sprite type
O_PAL       EQU 9                       ; arcade sprite palette
O_FL        EQU 10                      ; ROM flags: bit 0 h-flip, 1 shadow, 7:4 routine
O_WIDE      EQU 11                      ; road wider than 118h when it started
O_DP        EQU 12                      ; draw_props: bits 1:0 x anchor, 3:2 y anchor
O_LEN       EQU 13
V_Z         EQU 0                       ; visible object: z16 (word)
V_X         EQU 2                       ; top left on screen (words)
V_Y         EQU 4
V_FIRST     EQU 6                       ; its frame's first pattern in NEXTRUN.SPR (word)
V_TW        EQU 8                       ; tiles across, down
V_TH        EQU 9
V_S         EQU 10                      ; scale: 0 x1, 1 x2, 2 x4
V_PAL       EQU 11                      ; arcade palette
V_FL        EQU 12                      ; flags (bit 0: mirrored)
V_PAT       EQU 13                      ; pattern given (4-bit pattern number), 0 = none
V_PSL       EQU 14                      ; sprite palette given (6-15)
V_HS        EQU 15                      ; its first hardware sprite
V_TYPE      EQU 16                      ; (for the debug text) type, ROM flags, x/y world
V_RFL       EQU 17
V_XW        EQU 18
V_YW        EQU 20
V_LEN       EQU 22
PAT_A       EQU 64                      ; 4-bit patterns 64-95 and 96-127: the two halves
PAT_HALF    EQU 32                      ; (0-53: the car, 54-61: the passengers)
NPAL        EQU 9                       ; sprite palettes 6-14 (15: the smoke)

        ORG     SCN_ENTRY
        jp      scn_init
        jp      scn_stage
        jp      scn_tick
        jp      scn_draw
        jp      scn_list                ; +12 the next stage's list after the split (objects kept)
        jp      scn_split               ; +15 the split section's list (the checkpoint)

; ---------------------------------------------------------------------------
; scn_init: at start-up: CPU 0's tables, NEXTRUN.SPR, empty buffers
scn_init:
        ld      hl, 0E000h
        ld      (scn_show), hl
        ld      (scn_next), hl
        ld      a, 57h
        call    nr_rd
        push    af
        NREG    57h, SCN_BUFPG
        ld      hl, 0E000h
        call    buf_empty
        ld      hl, 0E200h
        call    buf_empty
        pop     af
        NREGA   57h
        NREG    1Ch, 2                  ; sprite clip window: x 0-319 (halved values: over
        NREG    19h, 0                  ; border mode), y 16-239 (the picture, not the bands)
        NREG    19h, 159
        NREG    19h, 16
        NREG    19h, 239
        NREG    15h, 23h                ; sprites on, over the border, clipped there too
        xor     a
        ld      (scn_live), a
        ld      (spr_ok), a
        ld      (sc_half), a
        call    scn_clear
        ld      hl, pal_id
        ld      b, NPAL
si_pc:
        ld      (hl), 0FFh
        inc     hl
        djnz    si_pc
        ld      a, (scn_n)
        or      a
        ret     z
        ld      b, a
        ld      a, (scn_fidx)
        ld      c, SCN_PG
        call    load_pages
        ; NEXTRUN.SPR: header, index page, pattern pages
        ld      ix, fn_spr
        call    f_open_r
        ret     c
        ld      (fh), a
        ld      ix, sp_hdr
        ld      bc, 16
        rst     8
        DB      F_READ
        jr      c, si_close
        ld      hl, sp_hdr
        ld      de, s_nrspr
        ld      b, 6
si_m:
        ld      a, (de)
        cp      (hl)
        jr      nz, si_close
        inc     hl
        inc     de
        djnz    si_m
        ld      a, SPR_IDX_PG
        call    si_page
        jr      c, si_close
        ld      a, (sp_hdr+6)
        or      a
        jr      z, si_close
        cp      36
        jr      nc, si_close
        ld      b, a
        ld      c, SPR_PAT_PG
si_pp:
        push    bc
        ld      a, c
        call    si_page
        pop     bc
        jr      c, si_close
        inc     c
        djnz    si_pp
        ld      a, (sp_hdr+7)           ; the traffic: its index and patterns (216-223)
        dec     a
        cp      7
        jr      nc, si_ok
        add     a, 2
        ld      b, a
        ld      c, 216
si_tp:
        push    bc
        ld      a, c
        call    si_page
        pop     bc
        jr      c, si_ok
        inc     c
        djnz    si_tp
si_ok:
        ld      a, 1
        ld      (spr_ok), a
si_close:
        ld      a, (fh)
        call    f_close
        NREG    50h, 0FFh
        ret
si_page:                                ; 8K from the file into page A (slot 7)
        NREGA   57h
        ld      a, (fh)
        ld      ix, 0E000h
        ld      bc, 2000h
        rst     8
        DB      F_READ
        ret     c
        ld      a, b
        cp      20h
        ret     z
        scf
        ret

; buf_empty: SCN_HW hidden sprites at HL (00 00 00 40 00: hidden, but still 5 bytes
; long - with attribute 3 = 0 the hardware takes the next byte as the next sprite's)
buf_empty:
        ld      b, SCN_HW
be_l:
        xor     a
        ld      (hl), a
        inc     hl
        ld      (hl), a
        inc     hl
        ld      (hl), a
        inc     hl
        ld      (hl), 40h
        inc     hl
        ld      (hl), a
        inc     hl
        djnz    be_l
        ret

; scn_clear: no objects
scn_clear:
        ld      a, 1                    ; the frame budget starts a stage a notch thinned
        ld      (thin_lv), a
        ld      hl, so_cnt
        ld      b, 16
sc_cc:
        ld      (hl), 0
        inc     hl
        djnz    sc_cc
        ld      hl, scn_tab
        ld      de, scn_tab+1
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
scn_list:
        xor     a
        ld      (scn_total), a          ; (no segment under way)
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
sc_lst:
        ld      (scn_ptr), hl
        ld      (scn_ptr+2), a
        ; (sl_init, the arcade's start line, is not used: too much for the Next's sprites)
        ld      a, 1
        ld      (scn_live), a
        jp      rom_close

; scn_split: the split section's scenery (ROAD_SEG_TABLE_SPLIT 1DFA4h + 8: the
; checkpoint sign), from its position 0; the objects on the way stay
scn_split:
        xor     a
        ld      (scn_total), a
        ld      a, (scn_n)
        or      a
        ret     z
        call    rom_open
        ld      hl, 0DFACh
        ld      a, 1
        call    rd32
        jp      sc_lst

; sl_init: OLevelObjs::init_startline_sprites: 68 entries of 16 bytes at CPU 0 2B70h:
; +0 control (bit 0 h-flip, bit 2 wide road), +1 draw_props, +3 palette, +4 type * 4,
; +6 x world, +8 y world, +10 z16. Into the first object slots (all free after scn_clear).
sl_init:
        ld      ix, scn_tab
        ld      hl, 2B70h
        ld      b, 68
sl_l:
        push    bc
        ld      (sl_a), hl
        ld      e, 0
        call    sl_rd8                  ; control
        ld      c, a
        and     1
        ld      (ix+O_FL), a            ; mirrored; routine 0
        pop     de                      ; (B: entries left; 20 and fewer: the crowd, 48-67,
        push    de                      ; do_sprite_routine 8: zoom 2, half size)
        ld      a, d
        cp      21
        jr      nc, sl_z1
        set     3, (ix+O_FL)
sl_z1:
        ld      a, c
        rrca
        rrca
        and     1
        ld      (ix+O_WIDE), a
        ld      e, 1
        call    sl_rd8
        ld      (ix+O_DP), a
        ld      e, 3
        call    sl_rd8
        ld      (ix+O_PAL), a
        ld      e, 4
        call    sl_rd16
        srl     h
        rr      l
        srl     h
        rr      l
        ld      (ix+O_TYPE), l
        ld      e, 6
        call    sl_rd16
        ld      (ix+O_XW), l
        ld      (ix+O_XW+1), h
        ld      e, 8
        call    sl_rd16
        ld      (ix+O_YW), l
        ld      (ix+O_YW+1), h
        ld      e, 10
        call    sl_rd16
        ld      a, (ix+O_TYPE)          ; the crowd on the road (types 89h, 8Bh-8Fh): left out
        cp      89h                     ; for now, so the banner, flag man, lights and signs
        jr      z, sl_drop              ; get the sprites
        cp      8Bh
        jr      c, sl_keep
        cp      90h
        jr      nc, sl_keep
sl_drop:
        ld      hl, 0                   ; (z 0: a free slot)
sl_keep:
        ld      (ix+O_Z), 0
        ld      (ix+O_Z+1), 0
        ld      (ix+O_Z+2), l
        ld      (ix+O_Z+3), h
        ld      de, O_LEN
        add     ix, de
        ld      hl, (sl_a)
        ld      de, 16
        add     hl, de
        pop     bc
        dec     b
        jp      nz, sl_l
        ret
sl_rd8:                                 ; A = byte at 2B70h entry + E
        ld      hl, (sl_a)
        ld      d, 0
        add     hl, de
        xor     a
        jp      rd8
sl_rd16:                                ; HL = word (big-endian) at entry + E
        ld      hl, (sl_a)
        ld      d, 0
        add     hl, de
        xor     a
        jp      rd16
sl_a        DW  0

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
        ld      ix, scn_tab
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
        ld      ix, scn_tab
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
        and     0F3h                    ; bit 2: ours, started at z 1.0400 (first of the pair)
        ld      c, a                    ; bit 3: ours, drawn at zoom 2 (half size: routines 8, 13)
        and     0F0h
        cp      80h
        jr      z, ss_z2
        cp      0D0h
        jr      nz, ss_z1
ss_z2:
        set     3, c
ss_z1:
        ld      a, (ix+O_Z+1)
        or      a
        ld      a, c
        jr      z, ss_fl
        or      4
ss_fl:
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
        call    rd8                     ; +5 type
        ld      (ix+O_TYPE), a
        call    ss_next
        call    ss_next
        call    rd8                     ; +7 palette
        ld      (ix+O_PAL), a
        ld      hl, (road_width+2)      ; wide road when it started (> 118h)
        ld      de, 119h
        or      a
        sbc     hl, de
        ld      a, 0
        jr      c, ss_w
        ld      a, (ix+O_FL)            ; (routines 4-6, the checkpoint: never; as
        sub     40h                     ; set_spr_zoom_priority, right side always beyond
        cp      30h                     ; the road width)
        ld      a, 0
        jr      c, ss_w
        inc     a
ss_w:
        ld      (ix+O_WIDE), a
        call    sa_dp
        ld      (ix+O_DP), a
        call    sc_omit
        ret     nz
        ld      (ix+O_Z+2), 0           ; omitted on this stage: the slot stays free
        ld      (ix+O_Z+3), 0
        ret
ss_next:
        ld      hl, (ss_e)
        ld      a, (ss_e+2)
        inc     hl
        ld      (ss_e), hl
        ret                             ; (A:HL = the next byte's address)

; ---------------------------------------------------------------------------

; ---------------------------------------------------------------------------
; scn_draw: once a frame, after the road: the visible objects as sprites
scn_draw:
        ld      a, 0FDh                 ; D: debug text on / off (new presses)
        in      a, (0FEh)
        cpl
        and     04h
        ld      hl, dbg_old
        ld      b, (hl)
        ld      (hl), a
        jr      z, sdd_n
        ld      a, b
        or      a
        jr      nz, sdd_n
        ld      a, (DBG_ON)
        xor     1
        ld      (DBG_ON), a
sdd_n:
        ld      a, (scn_live)
        or      a
        ret     z
        ld      a, (spr_ok)
        or      a
        ret     z
        ld      a, 57h
        call    nr_rd
        ld      (sd_s7), a
        ld      hl, fr_cnt
        inc     (hl)
        ld      hl, (scn_show)          ; the buffer not on show
        ld      a, h
        xor     02h                     ; E000h <-> E200h
        ld      h, a
        ld      (sd_buf), hl
        ld      a, (sc_half)
        or      a
        ld      a, PAT_A
        jr      z, sd_h0
        ld      a, PAT_A+PAT_HALF
sd_h0:
        ld      (pp_base), a
        ld      (pp), a
        call    sd_collect
        call    sd_sort
        call    sd_band                 ; (after sd_assign, below: last frame's result)
        ld      a, (DBG_ON)
        or      a
        call    nz, dbg_text
        call    sd_assign
        call    sd_write
        call    sd_upload
        ld      hl, (sd_buf)
        ld      (scn_next), hl          ; shown with this picture (ISR, at the flip)
        ld      a, (sc_half)
        xor     1
        ld      (sc_half), a
        ld      a, (sd_s7)
        NREGA   57h
        ret

; sd_collect: vis[] = the objects on screen, with frame, scale and top left
sd_collect:
        xor     a
        ld      (nvis), a
        ld      ix, scn_tab
        ld      iy, vis
        ld      b, SCN_OBJ
sc_l:
        push    bc
        call    sc_one_v
        ld      de, O_LEN
        add     ix, de
        pop     bc
        djnz    sc_l
        ; then the traffic's records (trf_draw, the HUD page)
        NREG    57h, SCN_BUFPG
        ld      a, 0FFh
        ld      (ro_pg), a
        ld      a, (TRF_N)
        or      a
        ret     z
        ld      b, a
        ld      a, (nvis)
        add     a, b
        cp      SCN_OBJ+1
        ret     nc
        ld      (nvis), a
        ld      e, b
        ld      d, V_LEN
        MULDE
        ld      b, d
        ld      c, e
        push    iy
        pop     de
        ld      hl, TRF_VIS
        ldir
        ret

sc_one_v:
        ld      l, (ix+O_Z+2)
        ld      h, (ix+O_Z+3)
        ld      a, h
        cp      2
        ret     nc
        ld      (sd_z16), hl
        ; frame and scale for the distance: size = SIZE2 * z16 / 128
        ld      de, 12
        or      a
        sbc     hl, de
        ret     c                       ; too far to see
        ; size step from the distance; the first of a pair started 1/64 nearer, so take
        ; that off here, or the two halves of one thing change size at different times
        ld      hl, (sd_z16)
        bit     2, (ix+O_FL)
        jr      z, sv_tz
        ld      e, l
        ld      d, h
        ld      b, 6
sv_sh:
        srl     d
        rr      e
        djnz    sv_sh
        or      a
        sbc     hl, de
sv_tz:
        bit     3, (ix+O_FL)            ; zoom 2: half the size for the distance
        jr      z, sv_tz1
        srl     h
        rr      l
sv_tz1:
        ld      (sd_tz), hl
        ld      hl, sv_tab
sv_l:
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        push    hl
        ld      hl, (sd_tz)
        or      a
        sbc     hl, de
        pop     hl
        jr      c, sv_got
        inc     hl
        inc     hl
        inc     hl
        inc     hl
        jr      sv_l
sv_got:
        ld      a, (hl)                 ; frame 1-4
        ld      (sd_k), a
        inc     hl
        ld      c, (hl)                 ; scale
        inc     hl
        ld      e, (hl)                 ; the distance this size is right for: heights
        inc     hl                      ; above the road use it, so the parts of one
        ld      d, (hl)                 ; thing (an arch) stay together at every size
        bit     3, (ix+O_FL)
        jr      z, sv_ze
        sla     e                       ; (zoom 2: heights still at the real distance)
        rl      d
sv_ze:
        ld      (sd_zeff), de
        ld      (iy+V_S), c
        ; the frame's index entry: type * 32 + (k - 1) * 8
        dec     a
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      l, (ix+O_TYPE)
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      d, 0E0h
        add     hl, de
        NREG    57h, SPR_IDX_PG
        ld      a, (hl)
        ld      (iy+V_FIRST), a
        inc     hl
        ld      a, (hl)
        ld      (iy+V_FIRST+1), a
        inc     hl
        ld      a, (hl)
        or      a
        ret     z                       ; not converted
        ld      (iy+V_TW), a
        inc     hl
        ld      a, (hl)
        ld      (iy+V_TH), a
        inc     hl
        ld      e, (hl)                 ; width
        inc     hl
        ld      a, (hl)                 ; rows
        ld      (sd_rows), a
        inc     hl
        ld      a, (hl)                 ; (frame 1) the biggest frame's rows
        ld      (sd_hbig), a
        call    sv_fix
        ld      a, (sd_rows)
        ld      d, 0
        ld      l, a
        ld      h, d
        ld      b, (iy+V_S)
        inc     b
        jr      sc_s1
sc_s:
        sla     e
        rl      d
        add     hl, hl
sc_s1:
        djnz    sc_s
        ld      (sd_dw), de             ; size on screen
        ld      (sd_dh), hl
        ; centre: y = 223 - (road_y[z16] >> 4) (- (yw * z16) >> 16), +16 (first picture row)
        ld      hl, (sd_z16)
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
        ld      hl, 223+16
        or      a
        sbc     hl, de
        ld      (sd_y), hl
        ld      e, (ix+O_YW)
        ld      d, (ix+O_YW+1)
        ld      a, d
        or      e
        jr      z, sc_x
        ld      bc, (sd_zeff)
        call    smul16                  ; DE:HL = yw * z16 (for the size drawn)
        ld      hl, (sd_y)
        or      a
        sbc     hl, de
        ld      (sd_y), hl
sc_x:
        ; x = road0_h[z16] + (xw1 * z16) >> 9, xw1 = xw (+ road width * 2 outside, unless wide)
        ld      hl, (sd_z16)
        ld      (rsel), hl
        xor     a
        ld      (hs_inv), a
        ld      de, (co0)
        call    hscroll
        ld      (sd_x0), hl
        ; the object's own x at the distance its drawn size is right for (as heights), so
        ; the pieces of one thing (the start banner's halves) meet at every size step; the
        ; road width part at the real distance
        ld      e, (ix+O_XW)
        ld      d, (ix+O_XW+1)
        ld      bc, (sd_zeff)
        ld      a, (sd_fixed)
        or      a
        jr      z, sc_xz
        ld      bc, (sd_z16)            ; (sized by its biggest frame: the real distance)
sc_xz:
        call    smul16
        ld      l, h
        ld      h, e
        sra     d
        rr      h
        rr      l
        push    hl
        ld      hl, 0
        bit     7, (ix+O_XW+1)
        jr      nz, sc_xr
        ld      a, (ix+O_WIDE)
        or      a
        jr      nz, sc_xr
        ld      de, (road_width+2)
        sla     e
        rl      d                       ; road width * 2 (outside, unless wide)
        ld      bc, (sd_z16)
        call    smul16
        ld      l, h
        ld      h, e
        sra     d
        rr      h
        rr      l
sc_xr:
        pop     de
        add     hl, de
        ld      de, (sd_x0)
        add     hl, de
        call    kmul                    ; as narrow as the copper road
        ld      de, 160
        add     hl, de
        ; top left from the anchor (OLevelObjs::setup_sprite_routine): routine 3 from
        ; the left (right when mirrored), routine 7 from the right (left when
        ; mirrored), others from the centre
        push    hl
        call    sc_anchor               ; C: x anchor (0 centre, 1 left, 2 right), B: y (0 centre, 2 bottom)
        pop     hl
        ld      a, c
        ld      (sd_ay), a
        ld      a, b
        ld      (sd_ayy), a
        ld      a, (sd_ay)
        or      a
        jr      z, sc_axc
        dec     a
        jr      z, sc_axd               ; left: x as it is
        ld      de, (sd_dw)             ; right: x - width
        jr      sc_axs
sc_axc:
        ld      de, (sd_dw)
        srl     d
        rr      e
sc_axs:
        or      a
        sbc     hl, de
sc_axd:
        ld      (iy+V_X), l
        ld      (iy+V_X+1), h
        ; on screen? x < 320, x + w > 0
        push    hl
        ld      de, 320
        call    cmps
        pop     hl
        ret     nc
        ld      de, (sd_dw)
        add     hl, de
        bit     7, h
        ret     nz
        ld      a, h
        or      l
        ret     z
        ld      hl, (sd_y)
        ld      de, (sd_dh)
        ld      a, (sd_ayy)
        cp      1
        jr      z, sc_ayd               ; top: y as it is
        or      a
        jr      nz, sc_ayb              ; bottom: y - height
        srl     d
        rr      e
sc_ayb:
        or      a
        sbc     hl, de
sc_ayd:
        ld      (iy+V_Y), l
        ld      (iy+V_Y+1), h
        push    hl
        ld      de, 256
        call    cmps
        pop     hl
        ret     nc
        ld      de, (sd_dh)
        add     hl, de
        bit     7, h
        ret     nz
        ld      a, h
        or      l
        ret     z
        ; keep it
        ld      hl, (sd_z16)
        ld      a, (ix+O_TYPE)          ; signs (turn signs, the split sign): sorted as the
        call    is_sign                 ; nearest, so they always get sprites first
        jr      nz, sv_ns
        ld      de, 0400h
        add     hl, de
sv_ns:
        ld      (iy+V_Z), l
        ld      (iy+V_Z+1), h
        ld      a, (ix+O_PAL)
        ld      (iy+V_PAL), a
        ld      a, (ix+O_FL)
        ld      (iy+V_RFL), a
        and     1
        ld      (iy+V_FL), a
        ld      (iy+V_PAT), 0
        ld      a, (ix+O_TYPE)
        ld      (iy+V_TYPE), a
        ld      a, (ix+O_XW)
        ld      (iy+V_XW), a
        ld      a, (ix+O_XW+1)
        ld      (iy+V_XW+1), a
        ld      a, (ix+O_YW)
        ld      (iy+V_YW), a
        ld      a, (ix+O_YW+1)
        ld      (iy+V_YW+1), a
        ld      de, V_LEN
        add     iy, de
        ld      hl, nvis
        inc     (hl)
        ret

; sc_anchor: anchors for object IX (OLevelObjs::setup_sprite_routine draw_props):
; C = x (0 centre, 1 left, 2 right), B = y (0 centre, 1 top, 2 bottom)
sc_anchor:
        ld      a, (ix+O_DP)
        jr      sa_conv
sa_dp:                                  ; A = draw_props for object IX's routine and flip
        ld      a, (ix+O_FL)
        ld      d, a
        rrca
        rrca
        rrca
        and     1Eh                     ; routine * 2
        bit     0, d
        jr      z, sa_nf
        inc     a                       ; mirrored: the second of the pair
sa_nf:
        ld      e, a
        ld      d, 0
        ld      hl, sa_tab
        add     hl, de
        ld      a, (hl)                 ; draw_props: bits 1:0 x, 3:2 y (3 = centre)
        ret
sa_conv:
        ld      c, a
        rrca
        rrca
        and     3
        cp      3
        jr      nz, sa_y
        xor     a
sa_y:
        ld      b, a
        ld      a, c
        and     3
        cp      3
        jr      nz, sa_x
        xor     a
sa_x:
        ld      c, a
        ret
; per routine 0-15: draw_props normal, mirrored
sa_tab      DB  08h, 08h                ; 0 normal: centre, bottom
            DB  01h, 02h                ; 1 grass
            DB  09h, 0Ah                ; 2 overhead clouds
            DB  01h, 02h                ; 3 water
            DB  08h, 08h, 08h, 08h, 08h, 08h  ; 4 lights, 5-6 checkpoint
            DB  0Ah, 09h                ; 7
            DB  08h, 08h, 08h, 08h      ; 8 no collision, 9 wide rocks
            DB  01h, 02h                ; 10
            DB  01h, 02h                ; 11 stone strips
            DB  09h, 0Ah                ; 12
            DB  00h, 00h                ; 13
            DB  01h, 02h                ; 14
            DB  08h, 08h                ; 15

; dbg_text: DBG_TXT lines for the D key: road position, width, objects seen; then the
; nearest 5: type, z16, top left x y, world x y, scale, ROM flags (all hex)
dbg_text:
        ld      hl, DBG_TXT
        ld      de, DBG_TXT+1
        ld      bc, DBG_LINES*DBG_W-1
        ld      (hl), ' '
        ldir
        ld      de, DBG_TXT
        ld      hl, dt_hdr
        call    dt_str
        ld      hl, (road_pos+2)
        call    hx16
        inc     de
        ld      hl, dt_wid
        call    dt_str
        ld      hl, (road_width+2)
        call    hx16
        inc     de
        ld      hl, dt_n
        call    dt_str
        ld      a, (nvis)
        call    hx8
        ld      a, (nvis)               ; nearest = last in order[]
        ld      c, a
        ld      b, DBG_LINES-1
        ld      de, DBG_TXT+DBG_W
db_o:
        ld      a, c
        or      a
        jp      z, db_end
        dec     c
        push    bc
        push    de
        ld      hl, order
        ld      b, 0
        add     hl, bc
        ld      a, (hl)
        ld      l, a
        ld      h, 0
        ld      bc, V_LEN
        call    mul_hl_bc
        ld      bc, vis
        add     hl, bc
        push    hl
        pop     iy
        pop     de
        push    de
        ld      a, 'T'
        ld      (de), a
        inc     de
        ld      a, (iy+V_TYPE)
        call    hx8
        ld      a, 'Z'
        call    db_sp
        ld      l, (iy+V_Z)
        ld      h, (iy+V_Z+1)
        call    hx16
        ld      a, 'X'
        call    db_sp
        ld      l, (iy+V_X)
        ld      h, (iy+V_X+1)
        call    hx16
        ld      a, 'Y'
        call    db_sp
        ld      l, (iy+V_Y)
        ld      h, (iy+V_Y+1)
        call    hx16
        ld      a, 'W'
        call    db_sp
        ld      l, (iy+V_XW)
        ld      h, (iy+V_XW+1)
        call    hx16
        ld      a, 'H'
        call    db_sp
        ld      l, (iy+V_YW)
        ld      h, (iy+V_YW+1)
        call    hx16
        ld      a, 'S'
        call    db_sp
        ld      a, (iy+V_S)
        call    hx4
        ld      a, 'F'
        call    db_sp
        ld      a, (iy+V_RFL)
        call    hx8
        pop     de
        ld      hl, DBG_W
        add     hl, de
        ex      de, hl
        pop     bc
        dec     b
        jp      nz, db_o
db_end:
        ld      hl, DBG_TXT+DBG_W-1     ; each line ends with 0
        ld      de, DBG_W
        ld      b, DBG_LINES
db_z:
        ld      (hl), 0
        add     hl, de
        djnz    db_z
        ret
db_sp:
        inc     de
        ld      (de), a
        inc     de
        ret
dt_str:
        ld      a, (hl)
        or      a
        ret     z
        ld      (de), a
        inc     de
        inc     hl
        jr      dt_str
hx16:
        ld      a, h
        call    hx8
        ld      a, l
hx8:
        push    af
        rrca
        rrca
        rrca
        rrca
        call    hx4
        pop     af
hx4:
        and     0Fh
        add     a, '0'
        cp      '9'+1
        jr      c, hx_s
        add     a, 7
hx_s:
        ld      (de), a
        inc     de
        ret
mul_hl_bc:                              ; HL = L * C (small)
        ld      a, l
        ld      hl, 0
        or      a
        ret     z
mh_l:
        add     hl, bc
        dec     a
        jr      nz, mh_l
        ret
dt_hdr      DB  "POS ", 0
dt_wid      DB  "WID ", 0
dt_n        DB  "OBJ ", 0
dbg_old     DB  0

; sv_fix: frame 1's scale from the arcade's own size: the zoom table draws the biggest
; frame (SIZE1) at zoom / 128 (zoom = z16 >> 1, or >> 2), and not every type's frames halve
; (the start line crowd: five people of one size), so: the nearest of x1, x2, x4 to that
sv_fix:
        xor     a
        ld      (sd_fixed), a
        ld      a, (sd_k)
        dec     a
        ret     nz
        ld      a, (sd_hbig)
        or      a
        ret     z                       ; (not known)
        push    de
        ld      d, a
        ld      hl, (sd_tz)
        srl     h
        rr      l
        ld      e, l                    ; zoom (sd_tz is already halved for zoom 2)
        MULDE                           ; DE = rows * zoom
        ex      de, hl
        add     hl, hl                  ; / 128: in carry:H
        ld      c, h
        jr      nc, fx_c
        ld      c, 255
fx_c:
        ld      a, (sd_rows)
        ld      b, a
        srl     a
        add     a, b                    ; 1.5 x frame 1's rows
        jr      c, fx_s0
        cp      c
        jr      nc, fx_s0               ; wanted below that: x1
        ld      a, b
        add     a, a
        jr      c, vfx_s1
        add     a, b                    ; 3 x
        jr      c, vfx_s1
        cp      c
        jr      nc, vfx_s1               ; below that: x2
        ld      a, 2
        jr      fx_set
vfx_s1:
        ld      a, 1
        jr      fx_set
fx_s0:
        xor     a
fx_set:
        ld      (iy+V_S), a
        ld      c, a
        ld      a, (sd_rows)            ; the biggest frame itself (rows near h0: the types
        ld      b, a                    ; whose frames do not halve)? then x at the real
        srl     a                       ; distance; else the distance for this scale
        srl     a
        add     a, b                    ; 1.25 x rows: past h0 when rows is h0's half
        jr      c, vfx_big
        ld      hl, sd_hbig
        cp      (hl)
        jr      c, vfx_half
vfx_big:
        ld      a, 1
        ld      (sd_fixed), a
        pop     de
        ret
vfx_half:
        ld      hl, 128
        inc     c
        jr      vfz_s1
vfx_sh:
        add     hl, hl
vfz_s1:
        dec     c
        jr      nz, vfx_sh
        bit     3, (ix+O_FL)
        jr      z, vfx_z1
        add     hl, hl                  ; (zoom 2: the real distance is twice)
vfx_z1:
        ld      (sd_zeff), hl
        pop     de
        ret
sd_k        DB  0
sd_rows     DB  0
sd_hbig     DB  0
sd_fixed    DB  0

; sa_full: an object that did not fit (sprites, patterns or frame cache): noted for the band
sa_full:
        ld      a, 1
        ld      (scn_over), a
        jp      sa_next

; sd_band: the top band (layer 2 palette entry TOPBAND): red when last frame's sprites ran
; out (something visible was left out), the border's blue when everything was drawn
sd_band:
        ld      hl, th_wait
        ld      a, (hl)
        or      a
        jr      z, sb_w0
        dec     (hl)
sb_w0:
        ld      a, (scn_over)
        or      a
        jr      z, sb_clean
        ld      hl, 0
        ld      (th_clean), hl
        ld      a, (th_wait)
        or      a
        jr      nz, sb_pal
        ld      a, 30                   ; (objects appear far ahead: let a change show)
        ld      (th_wait), a
        ld      a, (thin_lv)
        cp      3
        jr      nc, sb_pal
        inc     a
        ld      (thin_lv), a
        jr      sb_pal
sb_clean:
        ld      hl, (th_clean)
        inc     hl
        ld      (th_clean), hl
        ld      de, 300                 ; a long clean run: a little more scenery again
        or      a
        sbc     hl, de
        jr      c, sb_pal
        ld      hl, 0
        ld      (th_clean), hl
        ld      a, (thin_lv)
        or      a
        jr      z, sb_pal
        dec     a
        ld      (thin_lv), a
sb_pal:
        NREG    43h, 10h
        NREG    40h, TOPBAND
        ld      a, (scn_over)
        or      a
        jr      z, sb_blue
        NREG    44h, 0A0h               ; red
        NREG    44h, 0
        ret
sb_blue:
        ld      a, (top_col)            ; the sky's top colour (cop_frame)
        NREGA   44h
        ld      a, (top_col+1)
        NREGA   44h
        ret
scn_over    DB  0

; sc_omit: Z when object IX is to be left out on this stage. scn_omits: per stage 8 pairs
; (type, n): n 0 = always left out, n >= 2 = keep 1 in n (counted per side, as patterns
; alternate left and right), type 0 ends a list. Made per stage from testing (the top band).
sc_omit:
        ld      a, (ix+O_FL)            ; the checkpoint (routines 4 its lit posts, 5 the
        and     0F0h                    ; sign's bottom, 6 its top): always
        cp      40h
        jr      z, so_keep
        cp      50h
        jr      z, so_keep
        cp      60h
        jr      z, so_keep
        ld      a, (ix+O_TYPE)
        call    is_sign
        jr      z, so_keep              ; signs always stay
        IF      SCN_SIGNS_ONLY          ; parked: only the turn signs and the split sign
        xor     a                       ; Z: left out
        ret
        ENDIF
        ld      a, (ix+O_TYPE)
        cp      3Bh                     ; the stacked flower fields (stages 2-5, 15): out
        ret     z
        cp      03h
        ret     z
        call    is_sign
        jr      z, so_keep              ; signs always stay
        call    so_list
        ret     z                       ; this stage's list: left out
        ; then the frame budget: keep 1 in (thin_lv + 1), per side
        ld      a, (thin_lv)
        or      a
        jr      z, so_keep
        inc     a
        ld      b, a
        ld      hl, th_cnt
        bit     7, (ix+O_XW+1)
        jr      z, so_tr
        inc     hl
so_tr:
        ld      a, (hl)
        ld      c, a
        inc     a
        cp      b
        jr      c, so_ts
        xor     a
so_ts:
        ld      (hl), a
        ld      a, c
        or      a
        jr      z, so_keep
        xor     a
        ret
so_list:
        ld      a, (stage)
        add     a, a
        add     a, a
        add     a, a
        add     a, a                    ; * 16
        ld      e, a
        ld      d, 0
        ld      hl, scn_omits
        add     hl, de
        ld      c, 0                    ; entry number
so_l:
        ld      a, (hl)
        or      a
        jr      z, so_keep
        cp      (ix+O_TYPE)
        jr      z, so_hit
        inc     hl
        inc     hl
        inc     c
        ld      a, c
        cp      8
        jr      nz, so_l
so_keep:
        or      1                       ; NZ: keep it
        ret
so_hit:
        inc     hl
        ld      b, (hl)                 ; n
        ld      a, b
        or      a
        ret     z                       ; n 0: always left out (Z)
        ld      a, c
        add     a, a
        bit     7, (ix+O_XW+1)
        jr      z, so_r
        inc     a                       ; left side: its own count
so_r:
        ld      e, a
        ld      d, 0
        ld      hl, so_cnt
        add     hl, de
        ld      a, (hl)                 ; this one's place in its 1 in n
        ld      c, a
        inc     a
        cp      b
        jr      c, so_st
        xor     a
so_st:
        ld      (hl), a
        ld      a, c
        or      a
        jr      z, so_keep              ; the first of each n: kept
        xor     a                       ; Z: left out
        ret
so_cnt      DS  16                      ; counts (entry * 2 + side), cleared at a stage start
th_cnt      DS  2                       ; the frame budget's counts (right, left)
thin_lv     DB  0                       ; 0-3: keep 1 in (thin_lv + 1) of the non-signs
th_wait     DB  0                       ; frames before it may go up again
th_clean    DW  0                       ; frames in a row with everything drawn

; is_sign: Z when type A is a sign the player needs (turn signs, the stage end's split)
is_sign:
        push    hl
        push    bc
        ld      hl, sign_types
        ld      b, a
is_l:
        ld      a, (hl)
        or      a
        jr      z, is_no
        cp      b
        jr      z, is_y
        inc     hl
        jr      is_l
is_no:
        or      1
is_y:
        ld      a, b
        pop     bc
        pop     hl
        ret
sign_types  DB  05h, 2Dh, 5Dh, 23h, 46h, 4Dh, 57h, 2Eh, 16h, 60h, 61h, 0

; the omit lists, in the stage index order (stage 1 first)
scn_omits:
        DB      3Eh, 0, 1Bh, 0          ; stage 1: the ocean (water) and the boats out;
        DB      34h, 2, 0, 0            ; the stands 1 in 2
        DB      0, 0, 0, 0
        DB      0, 0, 0, 0
        DS      14*16

; distance (z16 below) -> frame, scale: SIZE2 at z16 128 is its own size
sv_tab      DW  24
            DB  4, 0
            DW  16
            DW  48
            DB  3, 0
            DW  32
            DW  96
            DB  2, 0
            DW  64
            DW  192
            DB  1, 0
            DW  128
            DW  384
            DB  1, 1
            DW  256
            DW  0FFFFh
            DB  1, 2
            DW  512

; sd_sort: order[] = vis indices, furthest first
sd_sort:
        ld      a, (nvis)
        or      a
        ret     z
        ld      b, a
        ld      hl, order
        xor     a
so_i:
        ld      (hl), a
        inc     hl
        inc     a
        djnz    so_i
        ld      a, 1
        ld      (so_i1), a
so_out:
        ld      a, (so_i1)
        ld      hl, nvis
        cp      (hl)
        ret     nc
        ld      (so_j), a
so_in:
        ; while j > 0 and z(order[j-1]) > z(order[j]): swap
        ld      a, (so_j)
        or      a
        jr      z, so_next
        ld      e, a
        ld      d, 0
        ld      hl, order-1
        add     hl, de                  ; &order[j-1]
        push    hl
        ld      a, (hl)
        call    vis_at                  ; HL = &vis[a]
        ld      c, (hl)
        inc     hl
        ld      b, (hl)                 ; BC = z of j-1
        pop     hl
        push    hl
        inc     hl
        ld      a, (hl)
        call    vis_at
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; DE = z of j
        ld      h, b
        ld      l, c
        or      a
        sbc     hl, de                  ; z(j-1) - z(j)
        pop     hl
        jr      c, so_next
        jr      z, so_next
        ld      a, (hl)                 ; swap
        inc     hl
        ld      b, (hl)
        ld      (hl), a
        dec     hl
        ld      (hl), b
        ld      hl, so_j
        dec     (hl)
        jr      so_in
so_next:
        ld      hl, so_i1
        inc     (hl)
        jr      so_out

vis_at:                                 ; HL = vis + A * 22 (V_LEN), BC kept
        ld      l, a
        ld      h, 0
        add     hl, hl
        ld      e, l
        ld      d, h                    ; 2a
        add     hl, hl
        add     hl, hl
        add     hl, hl                  ; 16a
        add     hl, de
        add     hl, de
        add     hl, de                  ; 22a
        ld      de, vis
        add     hl, de
        ret

; sd_assign: nearest first: sprites (from the top down), patterns (shared by
; objects with the same frame), palettes. Room runs out: the furthest go without.
sd_assign:
        xor     a
        ld      (scn_over), a           ; 1: something visible was left out (the top band red)
        ld      a, SCN_HW
        ld      (hs_left), a
        xor     a
        ld      (fc_n), a
        call    sd_smoke
        ld      a, (nvis)
        or      a
        ret     z
        ld      (sa_i), a
sa_l:
        ld      hl, sa_i
        dec     (hl)
        ld      e, (hl)
        ld      d, 0
        ld      hl, order
        add     hl, de
        ld      a, (hl)
        call    vis_at
        push    hl
        pop     iy
        ; tiles
        ld      a, (iy+V_TW)
        ld      b, (iy+V_TH)
        ld      c, a
        xor     a
sa_t:
        add     a, c
        djnz    sa_t
        ld      (sa_n), a
        ld      b, a
        ld      a, (hs_left)
        cp      b
        jp      c, sa_full              ; no sprites left for it
        ; pattern: the same frame already given this time?
        ld      a, (fc_n)
        or      a
        jr      z, sa_new
        ld      b, a
        ld      hl, fc_tab
sa_f:
        ld      a, (hl)
        cp      (iy+V_FIRST)
        jr      nz, sa_fn
        inc     hl
        ld      a, (hl)
        dec     hl
        cp      (iy+V_FIRST+1)
        jr      nz, sa_fn
        inc     hl
        inc     hl
        ld      a, (hl)                 ; its patterns
        jr      sa_pat
sa_fn:
        inc     hl
        inc     hl
        inc     hl
        inc     hl
        djnz    sa_f
sa_new:
        ld      a, (fc_n)
        cp      16
        jp      nc, sa_full
        ld      a, (sa_n)
        ld      b, a
        ld      a, (pp_base)
        add     a, PAT_HALF
        ld      c, a                    ; end of this half
        ld      a, (pp)
        add     a, b
        cp      c
        jr      z, sa_room
        jp      nc, sa_full             ; no pattern room
sa_room:
        ld      a, (fc_n)
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, fc_tab
        add     hl, de
        ld      a, (iy+V_FIRST)
        ld      (hl), a
        inc     hl
        ld      a, (iy+V_FIRST+1)
        ld      (hl), a
        inc     hl
        ld      a, (pp)
        ld      (hl), a
        inc     hl
        ld      a, (sa_n)
        ld      (hl), a
        ld      hl, fc_n
        inc     (hl)
        ld      a, (pp)
        ld      c, a
        ld      a, (sa_n)
        add     a, c
        ld      (pp), a
        ld      a, c
sa_pat:
        ld      (sa_p), a
        ; palette
        ld      a, (iy+V_PAL)
        call    pal_get
        jr      c, sa_next
        ld      (iy+V_PSL), a
        ld      a, (sa_p)
        ld      (iy+V_PAT), a
        ld      a, (sa_n)
        ld      b, a
        ld      a, (hs_left)
        sub     b
        ld      (hs_left), a
        ld      (iy+V_HS), a
sa_next:
        ld      a, (sa_i)
        or      a
        jp      nz, sa_l
        ret

; sd_smoke: the car's smoke (HUD page's record at SMK_REC) first: its frame's patterns
; at the start of the half, the record and that pattern into the back buffer (+1F0h)
sd_smoke:
        NREG    57h, SCN_BUFPG
        ld      a, 0FFh
        ld      (ro_pg), a
        ld      hl, (sd_buf)
        inc     h
        ld      l, SMK_BREC
        ex      de, hl
        ld      hl, SMK_REC
        ld      bc, SMK_LEN
        ldir
        ld      a, (pp)
        ld      (de), a
        ld      a, (SMK_REC)
        or      a
        ret     z
        ld      hl, (SMK_REC+1)
        ld      (fc_tab), hl
        ld      a, (pp)
        ld      (fc_tab+2), a
        ld      b, a
        ld      a, (SMK_REC+7)
        ld      (fc_tab+3), a
        add     a, b
        ld      (pp), a
        ld      a, 1
        ld      (fc_n), a
        ret

; pal_get: sprite palette (6-15) holding arcade palette A, loaded if need be; carry: none free
pal_get:
        ld      c, a
        ld      hl, pal_id
        ld      b, 0
pg_f:
        ld      a, (hl)
        cp      c
        jr      z, pg_hit
        inc     hl
        inc     b
        ld      a, b
        cp      NPAL
        jr      nz, pg_f
        ; the least recently used, if not used this frame or the last
        ld      hl, pal_st
        ld      b, 0                    ; best slot
        ld      d, 0                    ; best age
        ld      e, 0
pg_a:
        ld      a, (fr_cnt)
        sub     (hl)                    ; age
        cp      d
        jr      c, pg_an
        jr      z, pg_an
        ld      d, a
        ld      b, e
pg_an:
        inc     hl
        inc     e
        ld      a, e
        cp      NPAL
        jr      nz, pg_a
        ld      a, d
        cp      2
        ret     c                       ; (carry) all in use now or a moment ago
        ; load arcade palette C into slot B
        ld      e, b
        ld      d, 0
        ld      hl, pal_id
        add     hl, de
        ld      (hl), c
        push    bc
        call    pal_load
        pop     bc
        ld      a, b
        jr      pg_set
pg_hit:
        ld      a, b
pg_set:
        ld      e, a
        ld      d, 0
        ld      hl, pal_st
        add     hl, de
        ld      a, (fr_cnt)
        ld      (hl), a
        ld      a, e
        add     a, 6
        or      a
        ret

; pal_load: arcade sprite palette C (14ED8h + C * 32) into sprite palette B + 6
pal_load:
        ld      a, 0FFh                 ; slot 7 was used for other things: map afresh
        ld      (ro_pg), a
        push    bc
        ld      l, c
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, R_SPAL
        add     hl, de
        ld      (pl_a), hl
        ld      ix, pl_buf
        ld      b, 16
pl_l:
        push    bc
        ld      hl, (pl_a)
        ld      a, 1
        call    rd16
        call    nreg9_ix
        ld      hl, (pl_a)
        inc     hl
        inc     hl
        ld      (pl_a), hl
        pop     bc
        djnz    pl_l
        ld      a, 6Dh                  ; colour 10 is the arcade's shadow (it darkens what
        ld      (pl_buf+20), a          ; is under it): sprites can't, so a dark grey
        ld      a, 1
        ld      (pl_buf+21), a
        pop     bc
        NREG    43h, 20h                ; sprites, first palette
        ld      a, b
        add     a, 6
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        NREGA   40h
        ld      hl, pl_buf
        ld      b, 32
pl_w:
        ld      a, (hl)
        NREGA   44h
        inc     hl
        djnz    pl_w
        ret

; sd_write: the back attribute buffer: each object's tiles at its sprites
sd_write:
        NREG    57h, SCN_BUFPG
        ld      hl, (sd_buf)
        call    buf_empty
        ld      a, (nvis)
        or      a
        ret     z
        ld      b, a
        ld      iy, vis
sw_o:
        push    bc
        ld      a, (iy+V_PAT)
        or      a
        call    nz, sw_obj
        ld      de, V_LEN
        add     iy, de
        pop     bc
        djnz    sw_o
        ret

sw_obj:
        ; out = buf + first sprite * 5
        ld      l, (iy+V_HS)
        ld      h, 0
        ld      d, h
        ld      e, l
        add     hl, hl
        add     hl, hl
        add     hl, de
        ld      de, (sd_buf)
        add     hl, de
        ld      (sw_out), hl
        ; tile step on screen: 16 << scale
        ld      a, (iy+V_S)
        ld      hl, 16
        or      a
        jr      z, sw_st
        ld      b, a
sw_sh:
        add     hl, hl
        djnz    sw_sh
sw_st:
        ld      (sw_step), hl
        ; attribute 2: palette, mirror; 4: 4-bit, scale X and Y
        ld      a, (iy+V_PSL)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      b, a
        ld      a, (iy+V_FL)
        or      a
        jr      z, sw_nm
        ld      a, 8
sw_nm:
        or      b
        ld      (sw_a2), a
        ld      a, (iy+V_S)
        add     a, a
        add     a, a
        add     a, a
        ld      b, a
        ld      a, (iy+V_S)
        add     a, a
        or      b
        or      80h
        ld      (sw_a4), a
        ; rows
        ld      l, (iy+V_Y)
        ld      h, (iy+V_Y+1)
        ld      (sw_y), hl
        ld      a, (iy+V_PAT)
        ld      (sw_n), a
        ld      a, (iy+V_TH)
        ld      (sw_ty), a
sw_row:
        ld      l, (iy+V_X)
        ld      h, (iy+V_X+1)
        ld      (sw_x), hl
        ld      a, (iy+V_TW)
        ld      (sw_tx), a
        ; mirrored: the row's tiles right to left (pattern n + tw - 1 first)
        ld      a, (sw_n)
        ld      (sw_np), a
        ld      a, (iy+V_FL)
        or      a
        jr      z, sw_col
        ld      a, (iy+V_TW)
        dec     a
        ld      b, a
        ld      a, (sw_n)
        add     a, b
        ld      (sw_np), a
sw_col:
        call    sw_tile
        ld      hl, (sw_x)
        ld      de, (sw_step)
        add     hl, de
        ld      (sw_x), hl
        ld      a, (iy+V_FL)
        or      a
        ld      a, (sw_np)
        jr      z, sw_inc
        dec     a
        dec     a
sw_inc:
        inc     a
        ld      (sw_np), a
        ld      hl, sw_tx
        dec     (hl)
        jr      nz, sw_col
        ld      a, (sw_n)
        add     a, (iy+V_TW)
        ld      (sw_n), a
        ld      hl, (sw_y)
        ld      de, (sw_step)
        add     hl, de
        ld      (sw_y), hl
        ld      hl, sw_ty
        dec     (hl)
        jr      nz, sw_row
        ret

; sw_tile: pattern sw_np at (sw_x, sw_y), unless wholly off the screen
sw_tile:
        ld      hl, (sw_out)
        push    hl
        ld      de, 5
        add     hl, de
        ld      (sw_out), hl
        pop     hl
        ; x in -step .. 319, y in -step .. 255
        ld      de, (sw_x)
        ld      a, d
        bit     7, a
        jr      z, st_xp
        push    hl
        ld      hl, (sw_step)
        add     hl, de
        bit     7, h
        pop     hl
        ret     nz
        jr      st_x
st_xp:
        push    hl
        ex      de, hl
        ld      de, 320
        or      a
        sbc     hl, de
        pop     hl
        ret     nc
st_x:
        ld      de, (sw_y)
        bit     7, d
        jr      z, st_yp
        push    hl
        ld      hl, (sw_step)
        add     hl, de
        bit     7, h
        pop     hl
        ret     nz
        jr      st_y
st_yp:
        ld      a, d
        or      a
        ret     nz                      ; y >= 256
st_y:
        ld      a, (sw_x)
        ld      (hl), a
        inc     hl
        ld      a, (sw_y)
        ld      (hl), a
        inc     hl
        ld      a, (sw_x+1)
        and     1
        ld      b, a
        ld      a, (sw_a2)
        or      b
        ld      (hl), a
        inc     hl
        ld      a, (sw_np)
        srl     a
        or      0C0h
        ld      (hl), a
        inc     hl
        ld      a, (sw_np)
        and     1
        rrca
        rrca                            ; N6 -> bit 6
        ld      b, a
        ld      a, (sw_y+1)
        and     1
        or      b
        ld      b, a
        ld      a, (sw_a4)
        or      b
        ld      (hl), a
        ret

; sd_upload: this frame's patterns into the half not on show
sd_upload:
        ld      a, (fc_n)
        or      a
        ret     z
        ld      hl, spr_busy            ; (the ISR leaves port 303Bh alone meanwhile)
        inc     (hl)
        ld      a, (pp_base)
        srl     a                       ; pattern slot (both halves start even)
        ld      bc, 303Bh
        out     (c), a
        ld      a, (fc_n)
        ld      b, a
        ld      ix, fc_tab
su_f:
        push    bc
        ld      l, (ix+0)
        ld      h, (ix+1)               ; first pattern in NEXTRUN.SPR
        ld      b, (ix+3)               ; count
su_p:
        push    bc
        push    hl
        ; page SPR_PAT_PG + g >> 6, offset (g & 63) * 128
        ld      a, h                    ; g >> 6 = H << 2 | L >> 6
        add     a, a
        add     a, a
        ld      b, a
        ld      a, l
        rlca
        rlca
        and     3
        or      b
        add     a, SPR_PAT_PG
        NREGA   57h
        ld      a, l
        and     3Fh
        ld      l, 0
        srl     a
        rr      l
        or      0E0h
        ld      h, a
        ld      bc, 80h*256+5Bh
        otir
        pop     hl
        inc     hl
        pop     bc
        djnz    su_p
        ld      de, 4
        add     ix, de
        pop     bc
        djnz    su_f
        xor     a
        ld      (spr_busy), a
        ret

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

; rd8: A = byte at A:HL (A = address bits 16-17); HL kept
rd8:
        push    hl
        push    bc
        add     a, a
        add     a, a
        add     a, a                    ; bits 16-17 x 8 pages
        ld      c, a
        ld      a, h
        rlca
        rlca
        rlca
        and     7
        add     a, c                    ; CPU 0 page (8K)
        sub     7
        jr      nc, r8_hi
        ld      a, -1                   ; below E000h: only 2000h-3FFFh is kept
r8_hi:
        add     a, SCN_PG+1             ; E000h is the second page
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

; rd32: A:HL = the low 18 bits of the big-endian long at A:HL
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
        and     3
        ld      hl, (r32_lo)
        ret


r32_lo      DW  0
ro_s7       DB  0
ro_pg       DB  0
scn_live    DB  0
spr_ok      DB  0
scn_ptr     DS  3
scn_total   DB  0
seg_pos     DW  0
seg_freq    DW  0
seg_off1    DW  0
seg_off2    DW  0
seg_addr    DS  3
ss_e        DS  3
sc_spd      DB  0
sc_half     DB  0
fr_cnt      DB  0
sd_s7       DB  0
sd_buf      DW  0
sd_z16      DW  0
sd_x0       DW  0
sd_y        DW  0
sd_dw       DW  0
sd_dh       DW  0
sd_tz       DW  0
sd_zeff     DW  0
sd_ay       DB  0
sd_ayy      DB  0
nvis        DB  0
so_i1       DB  0
so_j        DB  0
sa_i        DB  0
sa_n        DB  0
sa_p        DB  0
hs_left     DB  0
pp          DB  0
pp_base     DB  0
fc_n        DB  0
fc_tab      DS  16*4
pal_id      DS  NPAL
pal_st      DS  NPAL
pl_a        DW  0
pl_buf      DS  32
sw_out      DW  0
sw_step     DW  0
sw_a2       DB  0
sw_a4       DB  0
sw_x        DW  0
sw_y        DW  0
sw_n        DB  0
sw_np       DB  0
sw_tx       DB  0
sw_ty       DB  0
sp_hdr      DS  16
s_nrspr     DB  "NRSPR", 3
fn_spr      DB  "NEXTRUN.SPR", 0
order       DS  SCN_OBJ
vis         DS  SCN_OBJ*V_LEN
scn_tab     DS  SCN_OBJ*O_LEN
scn_end:
        IF      scn_end > 0E000h
        .ERROR  scenery page too large
        ENDIF
        END
