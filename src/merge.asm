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
        ; 1. exterior over the whole line
        ld      hl, 0
        ld      (rf_x), hl
        ld      hl, 320
        call    rf_fill_to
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

; mx_runs: road IX's runs of value 0 (if A = 1) and 7, filled in their colours
mx_runs:
        ld      (mr_surf), a
        ld      l, (ix+5)
        ld      h, (ix+6)
        ld      (mr_hs), hl             ; screen x = run x - hs
        ld      hl, (run_base)
        push    hl
        pop     iy                      ; IY = this ROM line's record
        ld      a, (iy+4)
        or      a
        ret     z
        ld      b, a
        ld      c, 0                    ; run k
mr_run:
        push    bc
        ld      a, c
        add     a, 5
        ld      e, a
        ld      d, 0
        push    iy
        pop     hl
        add     hl, de
        ld      a, (hl)                 ; value
        cp      7
        jr      z, mr_want
        or      a
        jr      nz, mr_next
        ld      a, (mr_surf)
        or      a
        jr      z, mr_next
        xor     a
mr_want:
        ld      e, a                    ; colour: col0[value]
        ld      d, 0
        ld      hl, col0
        add     hl, de
        ld      a, (hl)
        ld      (mr_col), a
        ; [x[k], next) - hs, clipped to [0, 320)
        ld      a, c
        add     a, a
        add     a, 20
        ld      e, a
        ld      d, 0
        push    iy
        pop     hl
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; x[k]
        inc     hl
        dec     b
        jr      z, mr_last
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a                    ; x[k + 1]
        jr      mr_end
mr_last:
        ld      l, (iy+2)
        ld      h, (iy+3)               ; hi
mr_end:
        push    hl
        ld      hl, (mr_hs)
        ex      de, hl
        or      a
        sbc     hl, de                  ; x0 = x[k] - hs
        ex      (sp), hl                ; stack: x0, HL = run end
        or      a
        sbc     hl, de                  ; x1 = end - hs
        pop     de                      ; DE = x0, HL = x1
        call    mr_fill
mr_next:
        pop     bc
        inc     c
        dec     b
        jr      nz, mr_run
        ret

; mr_fill: colour mr_col over [DE, HL) clipped to [0, 320)
mr_fill:
        bit     7, d
        jr      z, mf_x0
        ld      de, 0
mf_x0:
        push    de
        ex      de, hl
        ld      hl, 320
        call    cmps                    ; 320 < x1 ?
        ex      de, hl
        jr      nc, mf_x1
        ld      hl, 320
mf_x1:
        pop     de
        call    cmps                    ; x1 < x0 ?
        ret     c
        or      a
        sbc     hl, de                  ; count
        ret     z
        ld      b, h
        ld      c, l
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

mr_surf DB      0
mr_col  DB      0
mr_hs   DW      0
