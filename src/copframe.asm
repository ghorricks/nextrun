; ---------------------------------------------------------------------------
; Next-Run copper road: the per-frame list builder and its data (in-game code, bank 5).
; See copper.asm.
; ---------------------------------------------------------------------------
; cop_frame: this frame's copper list (called by render, after the road pipeline)
cop_frame:
        ; ground and sky colours (8-bit) from TR_CUR (page 95)
        NREG    57h, PG_TRANS
        ld      hl, 0E000h + 64
        ld      de, CT_GND
        ld      b, 16
cf_g:
        ld      a, (hl)
        ld      (de), a
        inc     hl
        inc     hl
        inc     de
        djnz    cf_g
        ld      hl, 0E000h + 128
        ld      b, 64
cf_s:
        ld      a, (hl)
        ld      (de), a
        inc     hl
        inc     hl
        inc     de
        djnz    cf_s
        ; palette: entry 0 transparent (the horizon's empty pixels), blocks 4-7: the
        ; road's colours for the 4 stripe patterns (class k: entry 1 + 2k + bit k)
        di                              ; (the interrupt may select the sprite palette)
        NREG    43h, 10h
        NREG    40h, 0
        NREG    44h, 0E3h
        NREG    44h, 1
        ld      a, 64
        ld      (cf_ix), a
        ld      a, (SKYCOL)             ; the top band: the sky's top colour (9-bit)
        and     3Fh
        add     a, 64
        add     a, a
        ld      l, a
        ld      h, 0E0h
        jr      nc, cf_tb
        inc     h
cf_tb:
        ld      a, (hl)
        ld      (top_col), a
        inc     hl
        ld      a, (hl)
        ld      (top_col+1), a
        ld      hl, vpat
cf_blk:
        ld      a, (cf_ix)
        NREGA   40h
        NREG    44h, 0E3h
        NREG    44h, 1
        ld      c, (hl)                 ; the pattern's bits
        push    hl
        ld      b, 0                    ; class k
cf_cl:
        ld      a, c
        and     1
        add     a, b
        add     a, b
        inc     a                       ; entry 1 + 2k + bit
        add     a, a
        ld      l, a
        ld      h, 0E0h
        ld      a, (hl)
        NREGA   44h
        inc     l
        ld      a, (hl)
        NREGA   44h
        srl     c
        inc     b
        ld      a, b
        cp      4
        jr      nz, cf_cl
        pop     hl
        inc     hl
        ld      a, (cf_ix)
        add     a, 16
        ld      (cf_ix), a
        cp      128
        jr      nz, cf_blk
        call    tm_pal
        NREG    43h, 10h
        ei
        ; road 0 on Layer 2 unless only road 1 is kept; road 1 on the tilemap when it
        ; is apart from road 0 or kept at a split (modes 1 and 3: mirrored)
        ld      hl, (co0)
        ld      (cf_par0), hl
        ld      hl, (co1)
        ld      (cf_par1), hl
        ld      a, (road_ctrl)
        and     1
        ld      (cf_par1+2), a
        ld      a, (road_ctrl)
        cp      3
        ld      a, 0
        jr      z, cf_s0
        inc     a
cf_s0:
        ld      (cf_show0), a
        ld      a, (road_ctrl)
        cp      2
        ld      a, 0
        jr      z, cf_s1                ; mode 2: road 0 only
        ld      a, (road_ctrl)
        or      a
        ld      a, 1
        jr      nz, cf_s1               ; modes 1, 3: road 1 shown
        ld      hl, (road_width+2)      ; mode 0: when the roads are apart
        ld      a, h
        or      l
        jr      z, cf_s1
        ld      a, 1
cf_s1:
        ld      (cf_show1), a
        ; the first road line
        ld      hl, LINE_SEL
        ld      b, 0
cf_top:
        ld      a, (hl)
        inc     hl
        and     (hl)
        inc     hl
        inc     a
        jr      nz, cf_tf
        inc     b
        ld      a, b
        cp      224
        jr      nz, cf_top
cf_tf:
        ld      a, b
        ld      (cf_rtop), a
        ld      c, a
        ld      a, BAND_BOT
        sub     c
        ld      (hb_adj+1), a           ; the horizon's rows: arcade line + BAND_BOT - top
        sub     16
        ld      (cf_band), a            ; Y scroll above the road
        ld      a, c
        sub     BAND_BOT-17
        jr      nc, cf_ym
        xor     a
cf_ym:
        ld      (cf_ymin), a            ; lines above this one show row TROW
        ld      l, a
        ld      h, 0
        ld      (hz_ymin), hl
        ; the list
        NREG    57h, COP_PG
        ld      hl, cur
        ld      b, 13
cf_cur:
        ld      (hl), 0FFh
        inc     hl
        djnz    cf_cur
        xor     a
        ld      (cf_sdef), a
        ld      hl, 0FFFFh
        ld      (cl_lim), hl
        ld      hl, CL_TAIL
        ld      (cl_ptr), hl
        ; the border above the picture: the sky's top colour, set well before its first
        ; line (a change lands at the end of the line waited for, so total - 48 itself
        ; kept the bottom colour)
        ld      hl, (cop_tot)
        ld      de, -56
        add     hl, de
        ld      a, h
        and     1
        or      WAIT_H
        call    em_put
        ld      a, l
        call    em_put
        ld      a, 4Ah
        call    em_put
        ld      a, (SKYCOL)
        and     3Fh
        ld      l, a
        ld      h, CT_SKY/256
        ld      de, CT_SKY AND 0FFh
        add     hl, de
        ld      a, (hl)
        ld      (cur+4), a
        call    em_put
        xor     a
        call    do_row                  ; row 0: everything set for the top band
        ld      a, 16
cf_tl:
        push    af
        call    do_row
        pop     af
        inc     a
        cp      33
        jr      nz, cf_tl
        ld      a, 0FFh                 ; HALT
        call    em_put
        call    em_put
        ld      hl, CL_TAIL
        call    cf_pad
        ld      (cl_tlen), a
        ld      hl, CL_LIMIT
        ld      (cl_lim), hl
        ld      hl, CL_HEAD
        ld      (cl_ptr), hl
        ld      a, 33
cf_hd:
        push    af
        call    do_row
        pop     af
        inc     a
        cp      241
        jr      nz, cf_hd
        ld      hl, CL_HEAD
        call    cf_pad
        ld      (cl_hlen), a
        ld      a, 1
        ld      (cop_ready), a
        ret

; cf_pad: NOOPs from (cl_ptr) to a multiple of 16 bytes past HL; A = 16-byte blocks
cf_pad:
        ex      de, hl
        ld      hl, (cl_ptr)
        or      a
        sbc     hl, de                  ; length
        ld      a, l
        and     0Fh
        jr      z, cp_n
        neg
        add     a, 16
        ld      b, a
        ld      hl, (cl_ptr)
cp_z:
        ld      (hl), 0
        inc     hl
        djnz    cp_z
        ld      (cl_ptr), hl
        or      a
        sbc     hl, de
cp_n:
        ld      a, l                    ; length / 16
        srl     h
        rra
        srl     h
        rra
        srl     h
        rra
        srl     h
        rra
        ret

; do_row: copper entries for screen row A (0, 16-240). des / cur fields: 0 L2 Y, 1-2 L2 X,
; 3 L2 control (palette offset), 4 fallback, 5 tilemap Y, 6-7 tilemap X, 8 tilemap
; attribute (palette offset), 9-10 L2 clip x1 x2, 11-12 tilemap clip x1 x2.
do_row:
        ld      (dr_r), a
        sub     33                      ; WAIT for the line before: (r - 33) mod total
        ld      l, a
        ld      h, 0
        jr      nc, dr_v
        ld      de, (cop_tot)
        ld      h, 0FFh
        add     hl, de
dr_v:
        ld      a, h
        and     1
        or      WAIT_H
        ld      (dr_w0), a
        ld      a, l
        ld      (dr_w1), a
        xor     a
        ld      (dr_wf), a
        ld      a, (dr_r)
        or      a
        jp      z, dr_hud
        cp      240
        jp      nc, dr_hud
        sub     16
        ld      (dr_y), a
        ld      l, a
        ld      h, 0
        add     hl, hl
        ld      de, LINE_SEL
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      a, d
        and     e
        inc     a
        jp      nz, dr_road
        ; sky line: the horizon's rows above the road, else the transparent row
        ld      a, (cf_rtop)
        ld      b, a
        ld      a, (dr_y)
        cp      b
        jr      nc, dr_tr
        ld      hl, cf_ymin
        cp      (hl)
        jr      c, dr_tr
        ld      a, (cf_band)
        jr      dr_sy
dr_tr:
        ld      a, (dr_r)
        neg
        add     a, TROW
dr_sy:
        ld      b, a
        ld      a, (bon_txt)            ; the goal's bonus text: arcade rows 9-13 (screen
        or      a                       ; rows 88-127) show Layer 2 rows 17-56
        ld      a, b
        jr      z, dr_sb
        ld      a, (dr_r)
        sub     88
        cp      40
        ld      a, 17-88
        jr      c, dr_sb
        ld      a, (dr_r)               ; other sky lines that would show those rows:
        add     a, b                    ; the transparent row
        sub     17
        cp      40
        ld      a, b
        jr      nc, dr_sb
        ld      a, (dr_r)
        neg
        add     a, TROW
dr_sb:
        ld      (des+0), a
        ld      a, (dr_y)               ; fallback: the line's sky colour
        ld      l, a
        ld      h, SKYCOL/256
        ld      a, (hl)
        and     3Fh
        ld      l, a
        ld      h, CT_SKY/256
        ld      de, CT_SKY AND 0FFh
        add     hl, de
        ld      a, (hl)
        ld      (des+4), a
        ; sky rows after a sky row: only Y and the colour can change
        ld      a, (cf_sdef)
        or      a
        jr      z, dr_sf
        ld      hl, (cl_ptr)            ; (list full: nothing more)
        ld      de, (cl_lim)
        or      a
        sbc     hl, de
        ret     nc
        ld      hl, cur+0
        ld      a, (des+0)
        cp      (hl)
        jr      z, dr_sk1
        ld      (hl), a
        ld      c, a
        call    em_wait
        ld      a, 17h
        call    em_put
        ld      a, c
        call    em_put
dr_sk1:
        ld      hl, cur+4
        ld      a, (des+4)
        cp      (hl)
        ret     z
        ld      (hl), a
        ld      c, a
        call    em_wait
        ld      a, 4Ah
        call    em_put
        ld      a, c
        jp      em_put
dr_sf:
        ld      a, (des+0)
        ld      c, a
        ld      a, (des+4)
        ld      b, a
        call    dr_def
        ld      a, c
        ld      (des+0), a
        ld      a, b
        ld      (des+4), a
        call    emit
        ld      a, 1
        ld      (cf_sdef), a
        ret

; dr_def: defaults: no L2 X scroll, palette offset 0, no clip; the tilemap as it is
; (outside the road lines its clip window hides it). Not a sky row's state any more.
dr_def:
        push    bc
        ld      hl, cur+5
        ld      de, des+5
        ld      bc, 8
        ldir
        pop     bc
        xor     a
        ld      (cf_sdef), a
        ld      (des+1), a
        ld      (des+2), a
        ld      (des+9), a
        ld      a, 10h
        ld      (des+3), a
        ld      a, 159
        ld      (des+10), a
        ret
dr_hud:
        call    dr_def
        xor     a
        ld      (des+0), a
        ld      a, (cur+4)              ; fallback unchanged
        ld      (des+4), a
        ld      a, (dr_r)
        or      a
        jp      nz, dr_hb
        ; row 0 (the tail's first): the tilemap on or off for this picture, and its
        ; clip window's rows: the road's
        call    em_wait
        ld      a, 6Bh
        call    em_put
        ld      a, (cf_show1)
        or      a
        ld      a, 20h                  ; off (40x32, no attributes)
        jr      z, dr_t0
        ld      a, 0A0h                 ; on
dr_t0:
        call    em_put
        ld      a, 1Ch
        call    em_put
        ld      a, 8
        call    em_put
        ld      a, 1Bh
        call    em_put
        xor     a
        ld      (cur+11), a
        call    em_put
        ld      a, 1Bh
        call    em_put
        ld      a, 159
        ld      (cur+12), a
        call    em_put
        ld      a, 1Bh
        call    em_put
        ld      a, (cf_rtop)
        add     a, 16
        call    em_put
        ld      a, 1Bh
        call    em_put
        ld      a, 239
        call    em_put
        ld      hl, cur+11
        ld      de, des+11
        ldi
        ldi
        jp      emit
dr_hb:
        ld      a, (bot_col)            ; below the picture: the bands' colour
        ld      (des+4), a
        jp      emit

dr_road:
        push    de
        call    dr_def
        pop     de
        ld      (rsel), de
        ld      hl, COLSLICE
        add     hl, de
        ld      a, (hl)
        ld      (dr_cb), a
        ld      a, d                    ; road ROM line = sel >> 1 -> its row
        rra
        ld      a, e
        rra
        ld      l, a
        ld      h, RMAPJ/256
        ld      a, (hl)
        ld      (dr_j), a
        ; colours: L2 palette block 4 + stripe pattern, tilemap offset the pattern;
        ; fallback = ground
        ld      a, (dr_cb)
        and     0Fh
        ld      e, a
        ld      d, 0
        ld      hl, vmap
        add     hl, de
        ld      a, (hl)
        ld      b, a
        add     a, 14h
        ld      (des+3), a
        ld      a, b
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      (des+8), a
        ld      a, (dr_cb)
        rrca
        rrca
        rrca
        rrca
        and     0Fh
        ld      l, a
        ld      h, CT_GND/256
        ld      a, (hl)
        ld      (des+4), a
        ; road 0 on Layer 2
        ld      a, (cf_show0)
        or      a
        jr      z, dr_n0
        ld      ix, cf_par0
        call    dr_one
        ld      hl, (dr_lf)
        ld      (dr_l0), hl
        ld      hl, (dr_rt)
        ld      (dr_r0), hl
        ld      a, (o_vis)
        ld      (dr_v0), a
        ld      hl, o_y
        ld      de, des+0
        ldi
        ldi
        ldi
        ld      de, des+9
        ldi
        ldi
        jr      dr_1
dr_n0:
        ld      a, (dr_r)
        neg
        add     a, TROW
        ld      (des+0), a
dr_1:
        ; road 1 on the tilemap
        ld      a, (cf_show1)
        or      a
        jp      z, emit
        ld      ix, cf_par1
        call    dr_one
        ld      hl, o_y
        ld      de, des+5
        ldi
        ldi
        ldi
        ld      de, des+11
        ldi
        ldi
        ; overlapping roads (left0 < left1 < right0): each cut at the overlap's middle,
        ; so neither inner edge shows (the arcade shows plain road there)
        ld      a, (o_vis)
        or      a
        jp      z, emit
        ld      a, (cf_show0)
        or      a
        jp      z, emit
        ld      a, (dr_v0)
        or      a
        jp      z, emit
        ld      hl, (dr_lf)             ; left1
        ld      de, (dr_r0)
        call    cmps
        jp      nc, emit                ; left1 >= right0: apart
        ld      de, (dr_l0)
        call    cmps
        jp      c, emit                 ; left1 < left0
        ld      de, (dr_r0)
        add     hl, de
        sra     h
        rr      l                       ; mid = (left1 + right0) / 2
        bit     7, h
        jp      nz, emit
        ld      de, 320
        call    cmps
        jp      nc, emit
        srl     h
        rr      l                       ; mid / 2 (clip units)
        ld      a, l
        ld      hl, des+12              ; tilemap: from mid
        cp      (hl)
        jp      nc, emit                ; (past its own end)
        ld      hl, des+11
        cp      (hl)
        jr      c, dr_m1
        ld      (hl), a
dr_m1:
        or      a
        jp      z, emit
        dec     a                       ; Layer 2: up to mid - 1
        ld      hl, des+10
        cp      (hl)
        jp      nc, emit
        ld      (hl), a
        jp      emit

; dr_one: road IX (+0 co, +2 mirrored, +3 its rows' first, +4 its transparent row) on
; this line: o_y (row scroll), o_x (X scroll), o_c (clip x1, x2)
dr_one:
        ld      a, (ix+2)
        ld      (hs_inv), a
        ld      e, (ix+0)
        ld      d, (ix+1)
        call    hscroll
        call    kmul                    ; u = k * h: the road centre's offset
        ld      (dr_u), hl
        call    neg_hl                  ; X = -u mod 320
dr_xn:
        bit     7, h
        jr      z, dr_xp
        ld      de, 320
        add     hl, de
        jr      dr_xn
dr_xp:
        ld      de, 320
        or      a
        sbc     hl, de
        jr      nc, dr_xp
        add     hl, de
        ld      (o_x), hl
        xor     a
        ld      (o_vis), a
        ld      (o_c), a
        ld      a, 159
        ld      (o_c+1), a
        ; span [sl + u, sr + u)
        ld      a, (dr_j)
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        ld      de, SPANS
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      c, (hl)
        inc     hl
        ld      b, (hl)
        ld      h, b
        ld      l, c
        or      a
        sbc     hl, de
        jr      z, do_off               ; no road on this row
        ld      hl, (dr_u)
        add     hl, de
        ld      (dr_lf), hl             ; left
        ld      hl, (dr_u)
        add     hl, bc
        ld      (dr_rt), hl             ; right
        dec     hl
        bit     7, h
        jr      nz, do_off              ; right <= 0
        ld      hl, (dr_lf)
        ld      de, 320
        call    cmps
        jr      nc, do_off              ; left >= 320
        ld      a, 1
        ld      (o_vis), a
        ld      a, (dr_j)               ; the row
        add     a, (ix+3)
        ld      hl, dr_r
        sub     (hl)
        ld      (o_y), a
        ; clip only when an edge is off the screen
        ld      hl, (dr_lf)
        bit     7, h
        jr      nz, do_cl
        ld      hl, (dr_rt)
        ld      de, 321
        call    cmps
        ret     c
do_cl:
        ld      hl, (dr_lf)             ; x1 = max(left, 0) / 2
        bit     7, h
        jr      z, do_c1
        ld      hl, 0
do_c1:
        srl     h
        rr      l
        ld      a, l
        ld      (o_c), a
        ld      hl, (dr_rt)             ; x2 = (min(right, 320) - 1) / 2
        ld      de, 320
        call    cmps
        jr      c, do_c2
        ex      de, hl
do_c2:
        dec     hl
        srl     h
        rr      l
        ld      a, l
        ld      (o_c+1), a
        ret
do_off:
        ld      a, (dr_r)               ; off the screen: the transparent row
        neg
        add     a, (ix+4)
        ld      (o_y), a
        ret

