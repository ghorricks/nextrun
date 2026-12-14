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
        ei
        ; the road shown (one only): the kept one at a split, else the one nearer the car
        ld      a, (road_ctrl)
        cp      2
        jr      z, cf_r0
        cp      3
        jr      z, cf_r1
        ld      hl, (co0)
        bit     7, h
        call    nz, neg_hl
        push    hl
        ld      hl, (co1)
        bit     7, h
        call    nz, neg_hl
        pop     de
        or      a
        sbc     hl, de                  ; |co1| - |co0|
        jr      nc, cf_r0
cf_r1:
        ld      hl, (co1)
        ld      a, (road_ctrl)          ; modes 1 and 3: road 1 mirrored
        and     1
        jr      cf_rs
cf_r0:
        ld      hl, (co0)
        xor     a
cf_rs:
        ld      (cf_co), hl
        ld      (cf_inv), a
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
        ld      b, 7
cf_cur:
        ld      (hl), 0FFh
        inc     hl
        djnz    cf_cur
        ld      hl, 0FFFFh
        ld      (cl_lim), hl
        ld      hl, CL_TAIL
        ld      (cl_ptr), hl
        ; the border above the picture (line total - 48): the sky's top colour
        ld      hl, (cop_tot)
        ld      de, -48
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

; do_row: copper entries for screen row A (0, 16-240)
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
        ; defaults: no X scroll, palette offset 0, no clip
        ld      (des+1), a
        ld      (des+2), a
        ld      (des+5), a
        ld      a, 10h
        ld      (des+3), a
        ld      a, 159
        ld      (des+6), a
        ld      a, (dr_r)
        or      a
        jr      z, dr_hud
        cp      240
        jr      nc, dr_hud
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
        jp      emit
dr_hud:
        xor     a
        ld      (des+0), a
        ld      a, (cur+4)              ; fallback unchanged
        ld      (des+4), a
        ld      a, (dr_r)
        or      a
        jp      z, emit                 ; row 0: the border colour kept
        ld      a, 01h                  ; below the picture: the bands' dark blue
        ld      (des+4), a
        jp      emit

dr_road:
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
        ld      a, (cf_inv)
        ld      (hs_inv), a
        ld      de, (cf_co)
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
        ld      a, l
        ld      (des+1), a
        ld      a, h
        ld      (des+2), a
        ; colours: palette block 4 + stripe pattern, fallback = ground
        ld      a, (dr_cb)
        and     0Fh
        ld      e, a
        ld      d, 0
        ld      hl, vmap
        add     hl, de
        ld      a, (hl)
        add     a, 14h
        ld      (des+3), a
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
        jr      z, dr_off               ; no road on this row
        ld      hl, (dr_u)
        add     hl, de
        ld      (dr_lf), hl             ; left
        ld      hl, (dr_u)
        add     hl, bc
        ld      (dr_rt), hl             ; right
        dec     hl
        bit     7, h
        jr      nz, dr_off              ; right <= 0
        ld      hl, (dr_lf)
        ld      de, 320
        call    cmps
        jr      nc, dr_off              ; left >= 320
        ; the row
        ld      a, (dr_j)
        add     a, ROAD_R0
        ld      hl, dr_r
        sub     (hl)
        ld      (des+0), a
        ; clip only when an edge is off the screen
        ld      hl, (dr_lf)
        bit     7, h
        jr      nz, dr_cl
        ld      hl, (dr_rt)
        ld      de, 321
        call    cmps
        jp      c, emit
dr_cl:
        ld      hl, (dr_lf)             ; x1 = max(left, 0) / 2
        bit     7, h
        jr      z, dr_c1
        ld      hl, 0
dr_c1:
        srl     h
        rr      l
        ld      a, l
        ld      (des+5), a
        ld      hl, (dr_rt)             ; x2 = (min(right, 320) - 1) / 2
        ld      de, 320
        call    cmps
        jr      c, dr_c2
        ex      de, hl
dr_c2:
        dec     hl
        srl     h
        rr      l
        ld      a, l
        ld      (des+6), a
        jp      emit
dr_off:
        ld      a, (dr_r)               ; road off the screen: only the ground
        neg
        add     a, TROW
        ld      (des+0), a
        ; fall into emit

; emit: the changes from cur to des after this row's WAIT
emit:
        ld      hl, (cl_ptr)
        ld      de, (cl_lim)
        or      a
        sbc     hl, de
        jr      c, em_go
        ld      a, (dr_r)               ; list full: only the HUD row
        cp      240
        ret     nz
em_go:
        ld      c, 0
em_lp:
        ld      b, 0
        ld      hl, des
        add     hl, bc
        ld      a, (hl)
        ld      hl, cur
        add     hl, bc
        cp      (hl)
        jr      z, em_nx
        ld      (hl), a
        ld      (em_v), a
        call    em_wait
        ld      hl, em_regs
        add     hl, bc
        ld      a, (hl)
        call    em_put
        ld      a, (em_v)
        call    em_put
em_nx:
        inc     c
        ld      a, c
        cp      5
        jr      nz, em_lp
        ld      hl, (des+5)
        ld      de, (cur+5)
        or      a
        sbc     hl, de
        ret     z
        ld      hl, (des+5)
        ld      (cur+5), hl
        call    em_wait
        ld      a, 1Ch
        call    em_put
        ld      a, 1
        call    em_put
        ld      a, 18h
        call    em_put
        ld      a, (des+5)
        call    em_put
        ld      a, 18h
        call    em_put
        ld      a, (des+6)
        ; fall into em_put
em_put:
        push    hl
        ld      hl, (cl_ptr)
        ld      (hl), a
        inc     hl
        ld      (cl_ptr), hl
        pop     hl
        ret
em_wait:
        ld      a, (dr_wf)
        or      a
        ret     nz
        inc     a
        ld      (dr_wf), a
        ld      a, (dr_w0)
        call    em_put
        ld      a, (dr_w1)
        jr      em_put

; kmul: HL = HL * KNUM / 256 (signed; the magnitude rounded down)
kmul:
        ld      a, h
        ld      (km_s), a
        bit     7, h
        call    nz, neg_hl
        ld      d, l
        ld      e, KNUM
        MULDE
        ld      c, d
        ld      d, h
        ld      e, KNUM
        MULDE
        ld      a, c
        add     a, e
        ld      l, a
        ld      a, d
        adc     a, 0
        ld      h, a
        ld      a, (km_s)
        bit     7, a
        ret     z
        jp      neg_hl

; ---------------------------------------------------------------------------
; stripe patterns of palette blocks 4-7, and each pattern's block (nearest)
vpat        DB  0, 12, 15, 3
vmap        DB  0, 0, 0, 3, 0, 0, 0, 2, 0, 0, 0, 2, 1, 1, 1, 2
em_regs     DB  17h, 16h, 71h, 70h, 4Ah
cop_ready   DB  0
top_col     DB  1, 1                    ; the top band's colour (NextReg 44h bytes)
cop_tot     DW  312
cl_max      DW  0
ci_n        DW  0
cl_ptr      DW  0
cl_lim      DW  0
cl_hlen     DB  0
cl_tlen     DB  0
cl_hprev    DB  0
cf_ix       DB  0
cf_co       DW  0
cf_inv      DB  0
cf_rtop     DB  0
cf_band     DB  0
cf_ymin     DB  0
dr_r        DB  0
dr_y        DB  0
dr_w0       DB  0
dr_w1       DB  0
dr_wf       DB  0
dr_cb       DB  0
dr_j        DB  0
dr_u        DW  0
dr_lf       DW  0
dr_rt       DW  0
em_v        DB  0
km_s        DB  0
des         DS  7                       ; Y, X lo, X hi, Layer 2 control, fallback, clip x1, x2
cur         DS  7
rb_j        DB  0
rb_k        DB  0
rb_pg       DB  0
rb_col      DW  0
rb_xfp      DW  0
rb_sl       DW  0
rb_sr       DW  0
cb_bya      DB  0FFh                    ; (with cb_bn: one word)
cb_bn       DB  0
cb_pa       DB  BAND_BOT, BAND_BOT      ; band rows drawn last time in buffer A: top, bottom
cb_pb       DB  BAND_BOT, BAND_BOT
