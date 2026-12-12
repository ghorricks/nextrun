; ---------------------------------------------------------------------------
; Next-Run: overlapping roads with the blitter (the 6-lane stretches).
;
; The arcade's priority for overlapping roads (WHOTAB), by road ROM value:
; centre line (7) > road surface (0) > road 0's markings (1, 2) > road 1's
; markings > exterior (3). Drawn as layers, every layer a blitter transfer:
;   1. exterior across the line
;   2. road 1's strip, then road 0's strip (road 0's markings win ties)
;   3. road 1's surface and centre runs, filled back over road 0
;   4. road 0's centre runs, filled back over everything
; Lives in the main code (bank 2); uses images.asm's strip copy.
; ---------------------------------------------------------------------------

; rl_mergex: overlap path: the blitter layers when the images are there, else the Z80
rl_mergex:
        ld      a, (img_ok)
        or      a
        jp      z, rl_merge
        ld      a, (rl_var)
        inc     a
        jp      z, rl_merge
        ; strip offset of this ROM line
        ld      hl, (rsel)
        srl     h
        rr      l
        add     hl, hl
        ld      de, IMGOFF
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      (rf_off), de
        ld      a, (mark_off)       ; plain surfaces: each pixel drawn once
        or      a
        jp      nz, rl_plainx
        ; 1. exterior over the whole line
        ld      hl, 0
        ld      (rf_x), hl
        ld      hl, 320
        call    rf_fill_to
        ; 2. road 1's strip, then road 0's
        ld      ix, st1
        call    mx_copy
        ld      ix, st0
        call    mx_copy
        ; 3. road 1's surface (0) and centre (7) runs
        ld      ix, st1
        ld      a, 1
        call    mx_runs
        ; 4. road 0's centre runs
        ld      ix, st0
        xor     a
        jp      mx_runs

; rl_plainx: overlapping roads without markings, each pixel once: exterior, the left
; road's edge, one surface fill, the right road's edge, exterior
rl_plainx:
        ld      iy, (run_base)
        ld      e, (iy+54)
        ld      d, (iy+55)
        ld      a, d
        or      e
        jr      nz, px_go
        ld      hl, 0                   ; no surface on this line: strips only
        ld      (rf_x), hl
        ld      hl, 320
        call    rf_fill_to
        ld      ix, st1
        call    mx_copy
        ld      ix, st0
        jp      mx_copy
px_go:
        ; left road = the larger scroll (its strip starts further left)
        ld      ix, st0
        ld      iy, st1
        ld      l, (ix+5)
        ld      h, (ix+6)
        ld      e, (iy+5)
        ld      d, (iy+6)
        call    cmps
        jr      nc, px_lr               ; hs0 >= hs1: road 0 on the left
        ld      ix, st1
        ld      iy, st0
px_lr:
        ld      (px_l), ix
        ld      (px_r), iy
        ; U0 = x0 - hs(left), U1 = x1 - hs(right)
        ld      hl, (run_base)
        ld      de, 52
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      c, (hl)
        inc     hl
        ld      b, (hl)
        ex      de, hl
        ld      e, (ix+5)
        ld      d, (ix+6)
        or      a
        sbc     hl, de
        ld      (px_u0), hl
        ld      h, b
        ld      l, c
        ld      e, (iy+5)
        ld      d, (iy+6)
        or      a
        sbc     hl, de
        ld      (px_u1), hl
        ; 1. exterior left
        ld      hl, 0
        ld      (rf_x), hl
        ld      l, (ix+7)
        ld      h, (ix+8)
        call    clamp320
        call    rf_fill_to
        ; 2. left road's edge
        ld      ix, (px_l)
        ld      l, (ix+7)
        ld      h, (ix+8)
        ld      de, (px_u0)
        call    mx_part
        ; 3. the surface
        ld      hl, (px_u0)
        call    clamp320
        push    hl
        ld      hl, (px_u1)
        call    clamp320
        pop     de
        or      a
        sbc     hl, de
        jr      z, px_s0
        jr      c, px_s0
        ld      b, h
        ld      c, l
        ld      a, (col0)
        ld      (mr_col), a
        call    mr_dma
px_s0:
        ; 4. right road's edge
        ld      ix, (px_r)
        ld      hl, (px_u1)
        ld      e, (ix+9)
        ld      d, (ix+10)
        call    mx_part
        ; 5. exterior right
        ld      ix, (px_r)
        ld      l, (ix+9)
        ld      h, (ix+10)
        call    clamp320
        ld      (rf_x), hl
        ld      hl, 320
        jp      rf_fill_to

; mx_part: road IX's strip from max(HL, its start) to min(DE, 320)
mx_part:
        push    de
        ld      e, (ix+7)
        ld      d, (ix+8)
        ld      (ic_start), de
        call    cmps
        jr      nc, mpt_1
        ex      de, hl
mpt_1:
        bit     7, h
        jr      z, mpt_2
        ld      hl, 0
mpt_2:
        ld      (ic_cs), hl
        pop     hl
        ld      de, 320
        call    cmps
        jr      c, mpt_3
        ex      de, hl
mpt_3:
        ld      (ic_ce), hl
        ld      de, (ic_cs)
        call    cmps
        ret     c
        or      a
        sbc     hl, de
        ret     z
        ld      (ic_n), hl
        jp      img_copy

clamp320:                               ; HL = HL clamped to 0..320
        bit     7, h
        jr      z, c3_p
        ld      hl, 0
        ret
c3_p:
        push    de
        ld      de, 321
        call    cmps
        pop     de
        ret     c
        ld      hl, 320
        ret

px_l    DW      0
px_r    DW      0
px_u0   DW      0
px_u1   DW      0

; mx_copy: road IX's strip over its visible part (no exterior fill)
mx_copy:
        ld      hl, 0
        ld      (rf_x), hl
        ld      l, (ix+7)
        ld      h, (ix+8)               ; start
        ld      (ic_start), hl
        bit     7, h
        jr      z, mc_s
        ld      hl, 0
mc_s:
        ld      (ic_cs), hl
        ld      l, (ix+9)
        ld      h, (ix+10)              ; end
        ld      de, 320
        call    cmps
        jr      c, mc_e
        ex      de, hl
mc_e:
        ld      (ic_ce), hl
        ld      de, (ic_cs)
        call    cmps
        ret     c
        or      a
        sbc     hl, de
        ret     z
        ld      (ic_n), hl
        jp      img_copy

; build_masks: in each road line record (pages 44-45), bytes 48-49 = runs of value
; 0 or 7 (bit k = run k), bytes 50-51 = runs of value 7. Start-up only.
build_masks:
        xor     a
bm_line:
        push    af
        ld      c, a
        rlca
        and     1
        add     a, RUNS_PAGE
        NREGA   56h
        ld      a, c
        and     7Fh
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, 0C000h
        add     hl, de
        push    hl
        pop     iy                      ; record
        ld      hl, 0                   ; mask 0/7
        ld      de, 0                   ; mask 7
        ld      b, (iy+4)
        inc     b
        dec     b
        jr      z, bm_store
        push    iy
        pop     ix
        ld      bc, 1                   ; bit for run k
        ld      a, (iy+4)
bm_run:
        push    af
        ld      a, (ix+5)               ; value of run k
        and     7
        cp      7
        jr      nz, bm_n7
        ld      a, e
        or      c
        ld      e, a
        ld      a, d
        or      b
        ld      d, a
        jr      bm_s
bm_n7:
        or      a
        jr      nz, bm_nx
bm_s:
        ld      a, l
        or      c
        ld      l, a
        ld      a, h
        or      b
        ld      h, a
bm_nx:
        sla     c
        rl      b
        inc     ix
        pop     af
        dec     a
        jr      nz, bm_run
bm_store:
        ld      (iy+48), l
        ld      (iy+49), h
        ld      (iy+50), e
        ld      (iy+51), d
        call    surf_span
        pop     af
        inc     a
        jr      nz, bm_line
        ret

; mx_runs: road IX's runs of value 0 and 7 (A = 1) or of value 7 only (A = 0), filled
; in their colours, using the record's masks
mx_runs:
        ld      l, (ix+5)
        ld      h, (ix+6)
        ld      (mr_hs), hl             ; screen x = run x - hs
        ld      iy, (run_base)
        ld      e, (iy+48)
        ld      d, (iy+49)
        or      a
        jr      nz, mr_m
        ld      e, (iy+50)
        ld      d, (iy+51)
mr_m:
        ld      (mr_mask), de
        ld      a, (iy+4)
        ld      (mr_n), a
        ld      c, 0                    ; run k
mr_run:
        ld      hl, (mr_mask)
        ld      a, h
        or      l
        ret     z                       ; no more wanted runs
        srl     h
        rr      l
        ld      (mr_mask), hl
        jr      c, mr_take
        inc     c
        jr      mr_run
mr_take:
        push    bc
        ; colour: col0[value]
        push    iy
        pop     hl
        ld      a, c
        add     a, 5
        ld      e, a
        ld      d, 0
        add     hl, de
        ld      a, (hl)
        and     7
        ld      e, a
        ld      hl, col0
        add     hl, de
        ld      a, (hl)
        ld      (mr_col), a
        ; x0 = x[k] - hs, x1 = (k + 1 < n ? x[k + 1] : hi) - hs
        push    iy
        pop     hl
        ld      a, c
        add     a, a
        add     a, 20
        ld      e, a
        ld      d, 0
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      a, (mr_n)
        dec     a
        cp      c
        jr      nz, mr_nx1
        ld      l, (iy+2)
        ld      h, (iy+3)
        jr      mr_x1
mr_nx1:
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
mr_x1:
        ld      bc, (mr_hs)
        or      a
        sbc     hl, bc                  ; x1
        ex      de, hl
        or      a
        sbc     hl, bc                  ; x0
        ex      de, hl                  ; DE = x0, HL = x1
        ; x1 <= 0: off the left; x0 >= 320: this and the rest off the right
        bit     7, h
        jr      nz, mr_skip
        ld      a, h
        or      l
        jr      z, mr_skip
        bit     7, d
        jr      nz, mr_c0
        push    hl
        ld      hl, 319
        or      a
        sbc     hl, de
        pop     hl
        jr      c, mr_done              ; x0 > 319
        jr      mr_c1
mr_c0:
        ld      de, 0
mr_c1:
        push    hl                      ; x1 > 320 -> 320
        ld      bc, 321
        or      a
        sbc     hl, bc
        pop     hl
        jr      c, mr_c2
        ld      hl, 320
mr_c2:
        or      a
        sbc     hl, de                  ; count
        jr      z, mr_skip
        jr      c, mr_skip
        ld      b, h
        ld      c, l
        call    mr_dma
mr_skip:
        pop     bc
        inc     c
        jp      mr_run
mr_done:
        pop     bc
        ret

; surf_span: record IY's surface span (first value-0 run to the end of the last) into
; bytes 52-55 (x0, x1 in ROM columns; 0, 0 = none)
surf_span:
        xor     a
        ld      (iy+52), a
        ld      (iy+53), a
        ld      (iy+54), a
        ld      (iy+55), a
        ld      a, (iy+4)
        or      a
        ret     z
        ld      b, a                    ; n
        ld      c, 0
        ld      d, 0FFh                 ; first surface run
mp_l:
        push    iy
        pop     hl
        ld      a, c
        add     a, 5
        ld      e, a
        ld      a, d
        ld      d, 0
        add     hl, de
        ld      d, a
        ld      a, (hl)
        and     7
        jr      nz, mp_n
        ld      a, d
        inc     a
        jr      nz, mp_f
        ld      d, c                    ; first
mp_f:
        ld      e, c                    ; last so far
        ld      a, e
        ld      (mp_last), a
mp_n:
        inc     c
        ld      a, c
        cp      b
        jr      nz, mp_l
        ld      a, d
        inc     a
        ret     z                       ; no surface on this line
        ; x0 = x[first]
        ld      a, d
        call    mp_x
        ld      (iy+52), l
        ld      (iy+53), h
        ; x1 = last + 1 < n ? x[last + 1] : hi
        ld      a, (mp_last)
        inc     a
        cp      b
        jr      nz, mp_x1
        ld      l, (iy+2)
        ld      h, (iy+3)
        jr      mp_x2
mp_x1:
        call    mp_x
mp_x2:
        ld      (iy+54), l
        ld      (iy+55), h
        ret

; mx_plain: road IX's surface as one fill, from its first surface run (value 0) to the
; end of its last, in the road's surface colour (covers markings and the other road)
mx_plain:
        ld      iy, (run_base)
        ld      e, (iy+54)              ; surface span (build_masks)
        ld      d, (iy+55)
        ld      a, d
        or      e
        ret     z
        ld      l, (iy+52)
        ld      h, (iy+53)
        push    hl                      ; x0
        ex      de, hl                  ; HL = x1
        ld      e, (ix+5)
        ld      d, (ix+6)
        or      a
        sbc     hl, de                  ; x1 on screen
        ex      (sp), hl
        or      a
        sbc     hl, de
        ex      de, hl                  ; DE = x0
        pop     hl                      ; HL = x1
        bit     7, h
        ret     nz
        ld      a, h
        or      l
        ret     z
        bit     7, d
        jr      z, mp_c0
        ld      de, 0
mp_c0:
        push    hl
        ld      hl, 319
        or      a
        sbc     hl, de
        pop     hl
        ret     c                       ; x0 > 319
        push    hl
        ld      bc, 321
        or      a
        sbc     hl, bc
        pop     hl
        jr      c, mp_c1
        ld      hl, 320
mp_c1:
        or      a
        sbc     hl, de
        ret     z
        ret     c
        ld      b, h
        ld      c, l
        ld      a, (col0)
        ld      (mr_col), a
        jp      mr_dma
mp_x:                                   ; HL = x[A] of the run record IY
        push    iy
        pop     hl
        add     a, a
        add     a, 20
        ld      e, a
        ld      d, 0
        add     hl, de
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
        ret
mp_last DB      0
mark_off DB     1                       ; 1: plain road where both roads show (key M)

; mr_dma: blitter fill of BC pixels from x = DE in colour mr_col
mr_dma:
        ld      hl, (dma_base)
        add     hl, de
        ld      a, 0DFh                 ; physical, 2D, fill
        out     (6Bh), a
        ld      a, 0Bh
        out     (6Bh), a
        ld      a, 0F7h
        out     (6Bh), a
        ld      a, (mr_col)
        out     (6Bh), a
        ld      a, 0E7h
        out     (6Bh), a
        ld      a, c
        out     (6Bh), a
        ld      a, b
        out     (6Bh), a
        ld      a, 0DBh
        out     (6Bh), a
        ld      a, h
        out     (6Bh), a
        ld      a, 0ADh
        out     (6Bh), a
        ld      a, (ed_row+1)
        out     (6Bh), a
        ld      a, l
        out     (6Bh), a
        ld      a, 0CFh
        out     (6Bh), a
        ld      a, 87h
        out     (6Bh), a
        ret

mr_mask DW      0
mr_n    DB      0
mr_col  DB      0
mr_hs   DW      0
