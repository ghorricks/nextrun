; ---------------------------------------------------------------------------
; Next-Run: the smoke and dust at the car's wheels (HUD page), after CannonBall's
; OSmoke: sliding on the road, the stage's road smoke (speed paced); wheels off the
; road, the stage's verge dust (revs paced) at the side that is off. Two clouds of the
; same frame: SMOKE1 at the right wheels (its left edge there, mirrored), SMOKE2 at
; the left (its right edge there).
;
; The frames come from NEXTRUN.SPR (format 3, made by the converter from the
; player's ROMs): kind i's 8 animation steps at index (0E0h + i) * 32 + f * 4
; (frame u | flags << 6, z, arcade palette, x / y), frame u's patterns at
; (0F0h + u) * 32 (first, tiles across, down, width, rows).
;
; smk_tick (each game tick) picks the step and fills the record sm_*; car_isr (the
; interrupt, after the car) puts the frame's patterns in 112-126 when they change
; and the clouds in sprites 98-127, over the car.
; ---------------------------------------------------------------------------

SMK_IDX     EQU 0FC00h                  ; kinds, in the index page in slot 7
SMK_FRM     EQU 0FE00h                  ; frames

; car_isr (interrupt): the car, then the smoke of the picture on show (its record in
; the scenery's attribute buffer: the frame's patterns went in with the scenery's)
car_isr:
        call    put_sprites
        ld      bc, 243Bh               ; slot 7 kept
        ld      a, 57h
        out     (c), a
        inc     b
        in      a, (c)
        push    af
        NREG    57h, SCN_BUFPG
        ld      hl, (scn_show)
        inc     h
        ld      l, SMK_BREC
        ld      de, sm_rec
        ld      bc, SMK_LEN+1
        ldir
        pop     af
        NREGA   57h
        ld      a, (sm_mask)
        or      a
        jp      z, so_hide
so_pat:
        ld      bc, 303Bh
        ld      a, SMK_SPR
        out     (c), a
        ld      (so_n), a
        ; the clouds' size on screen: 16 << scale a tile
        ld      a, (sm_sc)
        ld      hl, 16
        or      a
        jr      z, so_ts
        add     hl, hl
so_ts:
        ld      (so_step), hl
        ; top: line 16 + 221 + y offset - rows (scaled)
        ld      a, (sm_h)
        ld      l, a
        ld      h, 0
        ld      a, (sm_sc)
        or      a
        jr      z, so_th
        add     hl, hl
so_th:
        ex      de, hl
        ld      a, (sm_yo)
        ld      l, a
        ld      h, 0
        ld      bc, 16+221
        add     hl, bc
        or      a
        sbc     hl, de
        ld      (so_top), hl
        ; padding of the tile grid: (tw * 16 - w) scaled, and w scaled
        ld      a, (sm_tw)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      b, a
        ld      a, (sm_w)
        ld      c, a
        ld      a, b
        sub     c
        ld      l, a
        ld      h, 0
        ld      b, 0
        ld      a, (sm_sc)
        or      a
        jr      z, so_pd
        add     hl, hl
        sla     c
        rl      b
so_pd:
        ld      (so_pad), hl
        ld      (so_wd), bc
        ; SMOKE1: the right wheels, left edge at the car's centre + x
        ld      a, (sm_mask)
        and     1
        jr      z, so_2
        ld      hl, (ps_carx)
        ld      de, 160
        add     hl, de
        ld      a, (sm_xo)
        ld      e, a
        ld      d, 0
        add     hl, de
        ld      a, (sm_fl)
        and     1
        ld      (so_mir), a
        jr      z, so_1x
        ld      de, (so_pad)
        or      a
        sbc     hl, de
so_1x:
        ld      (so_x0), hl
        call    so_cloud
so_2:
        ; SMOKE2: the left wheels, right edge at the car's centre - x
        ld      a, (sm_mask)
        and     2
        jr      z, so_rest
        ld      hl, (ps_carx)
        ld      de, 160
        add     hl, de
        ld      a, (sm_xo)
        ld      e, a
        ld      d, 0
        or      a
        sbc     hl, de
        ld      de, (so_wd)
        or      a
        sbc     hl, de
        ld      a, (sm_fl)
        and     2
        ld      (so_mir), a
        jr      z, so_2x
        ld      de, (so_pad)
        or      a
        sbc     hl, de
so_2x:
        ld      (so_x0), hl
        call    so_cloud
so_rest:
        ld      a, (so_n)               ; the sprites not used: hidden
        ld      d, a
        ld      bc, 57h
so_hl:
        ld      a, d
        cp      128
        ret     nc
        xor     a
        out     (c), a
        out     (c), a
        out     (c), a
        out     (c), a
        out     (c), a
        inc     d
        jr      so_hl
so_hide:
        ld      a, (so_shown)           ; hidden once
        or      a
        ret     z
        xor     a
        ld      (so_shown), a
        ld      bc, 303Bh
        ld      a, SMK_SPR
        out     (c), a
        ld      (so_n), a
        jr      so_rest

; so_cloud: one cloud's tiles from so_x0, so_top (mirrored: so_mir)
so_cloud:
        ld      a, 1
        ld      (so_shown), a
        ld      a, (sm_base)
        ld      (so_p), a
        ld      hl, (so_top)
        ld      (so_y), hl
        ld      a, (sm_th)
        ld      b, a
sc_row:
        push    bc
        ld      a, (sm_tw)
        ld      b, a
        ld      c, 0                    ; tx
sc_col:
        push    bc
        ; column on screen: tx, or tw - 1 - tx mirrored
        ld      a, (so_mir)
        or      a
        ld      a, c
        jr      z, sc_nm
        ld      a, (sm_tw)
        dec     a
        sub     c
sc_nm:
        ld      hl, 0
        ld      de, (so_step)
        or      a
        jr      z, sc_x
        ld      b, a
sc_xm:
        add     hl, de
        djnz    sc_xm
sc_x:
        ld      de, (so_x0)
        add     hl, de
        ld      bc, 57h
        out     (c), l                  ; X low
        ld      de, (so_y)
        out     (c), e                  ; Y low
        ld      a, (so_mir)
        or      a
        ld      a, SMK_PAL*16
        jr      z, sc_m
        or      8
sc_m:
        ld      e, a
        ld      a, h
        and     1
        or      e
        out     (c), a                  ; palette, mirror, X8
        ld      a, (so_p)
        srl     a
        or      0C0h
        out     (c), a                  ; visible, pattern slot, 5th byte
        ld      a, (so_p)
        and     1
        rrca
        rrca                            ; N6
        or      80h
        ld      e, a
        ld      a, (sm_sc)
        or      a
        jr      z, sc_s
        ld      a, e
        or      0Ah                     ; x2 across and down
        ld      e, a
sc_s:
        ld      a, (so_y+1)
        and     1
        or      e
        out     (c), a                  ; 4-bit, N6, scale, Y8
        ld      hl, so_p
        inc     (hl)
        ld      hl, so_n
        inc     (hl)
        pop     bc
        inc     c
        dec     b
        jp      nz, sc_col
        ld      hl, (so_y)
        ld      de, (so_step)
        add     hl, de
        ld      (so_y), hl
        pop     bc
        dec     b
        jp      nz, sc_row
        ret

; hd_tick (each game tick): the goal's bonus, then the smoke
hd_tick:
        call    bon_tick
        call    trf_tick
; ---------------------------------------------------------------------------
; smk_tick (each game tick): which smoke, its animation step, the record for the ISR
smk_tick:
        xor     a
        ld      (sk_mask), a
        ld      hl, (speed)
        ld      a, h
        or      l
        jp      z, sk_set               ; stopped: none
        ld      a, (bon_st)
        or      a
        jp      nz, sk_set
        ld      a, (stage_off)
        cp      40
        jr      c, sk_so
        xor     a
sk_so:
        ld      e, a
        ld      d, 0
        ld      a, (wheel_st)
        or      a
        jr      nz, sk_off
        ld      a, (car_slip)
        or      a
        jp      z, sk_set               ; on the road, not sliding: none
        ld      hl, sk_onr              ; sliding: the road smoke, paced by speed
        add     hl, de
        ld      a, (hl)
        ld      (sk_kind), a
        ld      a, 3
        ld      (sk_mask), a
        ld      hl, (speed)
        ld      a, h
        or      a
        ld      a, l
        jr      z, sk_sp
        ld      a, 0FFh
sk_sp:
        rlca
        rlca
        rlca
        and     7                       ; >> 5
        ld      b, a
        ld      a, 7
        sub     b
        ld      (sk_rel), a
        xor     a
        ld      (sk_base), a
        jr      sk_anim
sk_off:
        ld      b, a                    ; 1: left wheels off (SMOKE2), 2: right (SMOKE1), 3: both
        ld      a, 3
        sub     b
        jr      z, sk_b
        ld      a, b
        xor     3
sk_b:
        or      a
        jr      nz, sk_m
        ld      a, 3
sk_m:
        ld      (sk_mask), a
        ld      hl, sk_ofr              ; the verge dust, paced by revs
        add     hl, de
        ld      a, (hl)
        ld      (sk_kind), a
        ld      a, (hr_v)               ; revs 0-20 -> 0-240
        ld      b, a
        add     a, a
        add     a, b
        add     a, a
        add     a, a
        ld      b, a
        rlca
        rlca
        and     3                       ; >> 6
        ld      c, a
        ld      a, 3
        sub     c
        ld      (sk_rel), a
        ld      a, b
        srl     a
        ld      (sk_base), a
sk_anim:
        ld      hl, sk_cnt
        ld      a, (hl)
        or      a
        jr      z, sk_rl
        dec     (hl)
        jr      sk_ent
sk_rl:
        ld      a, (sk_rel)
        ld      (hl), a
        ld      hl, sk_frm
        inc     (hl)
sk_ent:
        ; the step's entry and the frame's, from the index page
        ld      a, 57h
        call    nr_rd
        push    af
        NREG    57h, SPR_IDX_PG
        ld      a, (sk_kind)
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      a, (sk_frm)
        and     7
        add     a, e                    ; kind * 8 + f
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        ld      de, SMK_IDX
        add     hl, de
        ld      a, (hl)                 ; u | flags << 6
        ld      (sk_uf), a
        inc     hl
        ld      c, (hl)                 ; z
        inc     hl
        ld      a, (hl)
        ld      (sk_pal), a
        inc     hl
        ld      a, (hl)
        ld      (sk_xy), a
        ; zoom: z + base (up to 255), halved by flag bit 1, at least 40h
        ld      a, (sk_base)
        add     a, c
        jr      nc, sk_z
        ld      a, 0FFh
sk_z:
        ld      c, a
        ld      a, (sk_uf)
        bit     7, a
        jr      z, sk_z1
        srl     c
sk_z1:
        ld      a, c
        cp      40h
        jr      nc, sk_z2
        ld      c, 40h
sk_z2:
        ld      a, c
        ld      (sk_zoom), a
        ; the frame: first pattern, tiles, width, rows
        ld      a, (sk_uf)
        and     0Fh
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, SMK_FRM
        add     hl, de
        ld      de, sk_rec+1            ; first, tw, th, w, h
        ld      bc, 6
        ldir
        pop     af
        NREGA   57h
        ld      a, (sk_rec+3)           ; tiles: tw * th, at most 15
        ld      e, a
        ld      a, (sk_rec+4)
        ld      d, a
        MULDE
        ld      a, e
        or      a
        jr      z, sk_none
        cp      16
        jr      nc, sk_none
        ld      a, d
        or      a
        jr      nz, sk_none
        ld      a, e
        ld      (sk_np), a
        ; scale: x2 from zoom E0h
        ld      a, (sk_zoom)
        cp      0E0h
        ld      a, 0
        jr      c, sk_scl
        inc     a
sk_scl:
        ld      (sk_sc), a
        ; x: (xy >> 3 & 1Eh) * zoom >> 7, y: (xy & 0Fh) * zoom >> 7
        ld      a, (sk_xy)
        rrca
        rrca
        rrca
        and     1Eh
        call    sk_mz
        ld      (sk_xo), a
        ld      a, (sk_xy)
        and     0Fh
        call    sk_mz
        ld      (sk_yo), a
        ; mirrors: SMOKE1 the frame's flip inverted, SMOKE2 as it is
        ld      a, (sk_uf)
        rrca
        rrca
        rrca
        rrca
        rrca
        rrca                            ; flags bit 0 (bit 6) to bit 0
        and     1
        ld      b, a
        xor     1
        ld      c, a                    ; SMOKE1
        ld      a, b
        add     a, a                    ; SMOKE2 in bit 1
        or      c
        ld      (sk_fl), a
        ; the palette into sprite palette 15 when it changes
        ld      a, (sk_pal)
        ld      hl, sm_pal
        cp      (hl)
        call    nz, sk_palload
        jr      sk_set
sk_none:
        xor     a
        ld      (sk_mask), a
sk_set:
        ; the record for the scenery's next picture (SMK_REC in its buffer page)
        ld      a, 57h
        call    nr_rd
        push    af
        NREG    57h, SCN_BUFPG
        ld      hl, sk_rec
        ld      de, SMK_REC
        ld      bc, SMK_LEN
        ldir
        pop     af
        NREGA   57h
        ret

; smk_init: no smoke in either buffer, nor the next
smk_init:
        ld      a, 57h
        call    nr_rd
        push    af
        NREG    57h, SCN_BUFPG
        xor     a
        ld      (SMK_REC), a
        ld      (TRF_N), a
        ld      (0E000h+100h+SMK_BREC), a
        ld      (0E200h+100h+SMK_BREC), a
        pop     af
        NREGA   57h
        ld      a, 0FFh
        ld      (sm_pal), a
        ret

; sk_mz: A = A * zoom >> 7
sk_mz:
        ld      e, a
        ld      a, (sk_zoom)
        ld      d, a
        MULDE
        ld      a, d
        sla     e
        rla
        ret

; sk_palload: arcade sprite palette A (14ED8h + A * 32 in CPU 0's ROM) into palette 15
sk_palload:
        ld      (hl), a
        ld      a, 57h
        call    nr_rd
        push    af
        ld      a, (sm_pal)
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, 4ED8h+10000h-0E000h ; from E000h, which is page SCN_PG + 1
        add     hl, de
        ld      ix, sk_pbuf
        ld      b, 16
sp_l:
        push    bc
        push    hl
        ld      a, h
        rlca
        rlca
        rlca
        and     7
        add     a, SCN_PG+1
        NREGA   57h
        ld      a, h
        or      0E0h
        ld      h, a
        ld      a, (hl)
        inc     hl
        ld      l, (hl)
        ld      h, a                    ; big-endian word
        call    nreg9_ix
        pop     hl
        inc     hl
        inc     hl
        pop     bc
        djnz    sp_l
        pop     af
        NREGA   57h
        ld      a, 6Dh                  ; colour 10: the arcade's shadow, a dark grey
        ld      (sk_pbuf+20), a
        ld      a, 1
        ld      (sk_pbuf+21), a
        di
        NREG    43h, 20h                ; sprites, first palette
        NREG    40h, SMK_PAL*16
        ld      hl, sk_pbuf
        ld      b, 32
sp_w:
        ld      a, (hl)
        NREGA   44h
        inc     hl
        djnz    sp_w
        ei
        ret

; the stages' smoke kinds by stage_off (CannonBall's ONROAD_SMOKE / OFFROAD_SMOKE, as
; indexes into the converter's kinds 0, 2, 5, 6, 7, 8, 9, 10)
sk_onr      DB  0, 0, 0, 0, 0, 0, 0, 0
            DB  0, 0, 0, 0, 0, 0, 0, 0
            DB  0, 0, 4, 0, 0, 0, 0, 0
            DB  0, 0, 7, 4, 0, 0, 0, 0
            DB  0, 0, 0, 0, 0, 0, 0, 0
sk_ofr      DB  5, 0, 0, 0, 0, 0, 0, 0
            DB  6, 6, 0, 0, 0, 0, 0, 0
            DB  1, 6, 3, 0, 0, 0, 0, 0
            DB  5, 2, 2, 3, 0, 0, 0, 0
            DB  5, 1, 5, 3, 6, 0, 0, 0

sk_kind     DB  0
sk_rel      DB  0
sk_base     DB  0
sk_cnt      DB  0
sk_frm      DB  0
sk_uf       DB  0
sk_pal      DB  0
sk_xy       DB  0
sk_zoom     DB  0
sk_pbuf     DS  32
; the record smk_tick makes (sk_) and the ISR's copy (sm_)
sk_rec:
sk_mask     DB  0
sk_first    DW  0
sk_tw       DB  0
sk_th       DB  0
sk_w        DB  0
sk_h        DB  0
sk_np       DB  0
sk_sc       DB  0
sk_xo       DB  0
sk_yo       DB  0
sk_fl       DB  0
sm_rec:
sm_mask     DB  0
sm_first    DW  0
sm_tw       DB  0
sm_th       DB  0
sm_w        DB  0
sm_h        DB  0
sm_np       DB  0
sm_sc       DB  0
sm_xo       DB  0
sm_yo       DB  0
sm_fl       DB  0
sm_base     DB  0                       ; (the scenery's: the frame's first pattern)
sm_pal      DB  0FFh
so_n        DB  0
so_shown    DB  1
so_mir      DB  0
so_p        DB  0
so_step     DW  0
so_top      DW  0
so_y        DW  0
so_x0       DW  0
so_pad      DW  0
so_wd       DW  0
