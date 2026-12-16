; ---------------------------------------------------------------------------
; Next-Run: loading the horizon blocks (bank 0, through b0_call).
; Block 0 lives in pages 96-106, block 1 in 118-128; a stage change loads the new
; stage into the block not shown, with its colours after the shown block's, and
; pans across to it (horizon.asm: pan_view).
; ---------------------------------------------------------------------------

; hz_load0: this stage's horizon into block 0, shown at once
hz_load0:
        xor     a
        ld      (hz_on), a
        ld      (hz_pan), a
        ld      (hz_act), a
        ld      a, (hz_ok)
        or      a
        ret     z
        ld      a, (stage)
        ld      (hl_st), a
        ld      a, 128
        ld      (hz_ar+7), a
        xor     a
        call    hz_ld_area
        ret     c
        call    hz_rows
        ld      a, 1
        ld      (hz_snap), a
        ld      (hz_on), a
        ret

; hz_next0: stage A's horizon into the other block, then pan to it
hz_next0:
        ld      (hl_st), a
        ld      a, (hz_on)
        or      a
        ret     z
        ld      a, (hz_act)             ; the other block, colours after the shown one's
        ld      e, a
        xor     1
        ld      (hz_nxt), a
        ld      d, 0
        ld      hl, hz_ncol
        add     hl, de
        ld      b, (hl)
        ld      a, e
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      hl, hz_ar+7
        add     hl, de
        ld      a, (hl)                 ; shown block's base
        cp      128
        ld      a, 128
        jr      nz, hn_b
        add     a, b
hn_b:
        ld      c, a
        ld      a, (hz_nxt)
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      hl, hz_ar+7
        add     hl, de
        ld      (hl), c
        ld      a, (hz_nxt)
        call    hz_ld_area
        ret     c
        ; where each layer is now: that table and window start the pan
        call    hz_views
        ld      ix, hz_fg
        call    hn_layer
        ld      ix, hz_bg
        call    hn_layer
        call    hz_clear
        ; the pan over the fork's first bend (from its start to its end); its way by the
        ; fork: left (route_sel FFh) left to right, right to left on the right
        ld      a, (route_sel)
        ld      (hz_pdir), a
        ld      hl, (road_pos+2)
        ld      de, CURV
        add     hl, de
        ld      bc, (road_pos+2)
hn_s0:
        ld      a, (hl)                 ; not on the bend yet: up to its start
        or      a
        jr      nz, hn_s1
        inc     hl
        inc     bc
        jr      hn_s0
hn_s1:
        ld      (pan_p0), bc
        ld      b, 0
hn_s2:
        ld      a, (hl)                 ; then to its end
        or      a
        jr      z, hn_s3
        inc     hl
        inc     b
        jr      nz, hn_s2
        dec     b
hn_s3:
        ld      a, b
        or      a
        jr      nz, hn_s4
        inc     a
hn_s4:
        ld      (pan_len), a
        ld      a, 1
        ld      (hz_pan), a
        ret
hn_layer:
        ld      l, (ix+10)
        ld      h, (ix+11)
        ld      a, (ix+12)
        bit     1, h                    ; S >= 512: the right table is at the left edge
        jr      z, hl_l
        res     1, h
        ld      a, (ix+13)
hl_l:
        ld      (ix+16), l
        ld      (ix+17), h
        ld      (ix+18), a
        ; rows: the taller of the two blocks
        ld      a, (hz_nxt)
        call    hn_rows
        ld      b, a
        ld      a, (hz_act)
        call    hn_rows
        cp      b
        jr      nc, hl_h
        ld      a, b
hl_h:
        ld      (ix+0), a
        ret
hn_rows:                                ; A = layer IX's rows in block A
        add     a, a
        add     a, a
        add     a, a
        add     a, 3
        add     a, (ix+19)
        ld      e, a
        ld      d, 0
        ld      hl, hz_ar
        add     hl, de
        ld      a, (hl)
        ret

; hz_ld_area: stage (hl_st)'s block into block A: pages, header, colours at the
; block's palette base (tile pixels moved up to it). Carry if there is none.
hz_ld_area:
        ld      (hl_ar), a
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        ld      iy, hz_ar
        add     iy, de
        ld      a, (hl_st)
        add     a, a
        ld      l, a
        ld      h, 0
        ld      de, hz_dir
        add     hl, de
        ld      a, (hl)                 ; file page index
        inc     hl
        ld      b, (hl)                 ; pages
        or      a
        scf
        ret     z
        push    af
        ld      a, b
        ld      (hl_np), a
        pop     af
        ld      c, (iy+0)
        call    load_pages
        ld      a, (iy+0)
        NREGA   57h
        ld      a, (0E000h)
        ld      (iy+3), a
        ld      a, (0E001h)
        ld      (iy+4), a
        ld      hl, (0E006h)
        ld      (iy+5), l
        ld      (iy+6), h
        ld      a, (0E004h)             ; colours
        ld      c, a
        ld      a, (hl_ar)
        ld      e, a
        ld      d, 0
        ld      hl, hz_ncol
        add     hl, de
        ld      (hl), c
        ; palette at the base
        NREG    43h, 10h
        ld      a, (iy+7)
        NREGA   40h
        ld      hl, 0E020h
        ld      a, c
        or      a
        jr      z, hl_pd
        ld      b, a
hl_pal:
        ld      a, (hl)
        inc     hl
        NREGA   44h
        ld      a, (hl)
        inc     hl
        NREGA   44h
        djnz    hl_pal
hl_pd:
        ; pixels 128 + n -> base + n
        ld      a, (iy+7)
        sub     128
        or      a
        ret     z
        ld      (hl_dl), a
        ld      l, (iy+5)               ; from the first tile to the block's end
        ld      h, (iy+6)
        ld      a, h
        rlca
        rlca
        rlca
        and     7
        ld      c, a                    ; page within the block
        ld      a, h
        and     1Fh
        or      0E0h
        ld      h, a
hl_pg:
        ld      a, (iy+0)
        add     a, c
        NREGA   57h
hl_px:
        ld      a, (hl)
        or      a
        jr      z, hl_z
        ld      b, a
        ld      a, (hl_dl)
        add     a, b
        ld      (hl), a
hl_z:
        inc     l
        jr      nz, hl_px
        inc     h
        jr      nz, hl_px
        ld      h, 0E0h
        inc     c
        ld      a, (hl_np)
        cp      c
        jr      nz, hl_pg
        or      a
        ret

hl_st       DB  0
hl_ar       DB  0
hl_np       DB  0
hl_dl       DB  0

; hz_probe: horizon only with the blitter and RAM up to page 117
hz_probe:
        xor     a
        ld      (hz_ok), a
        ld      a, (dma_ok)
        or      a
        ret     z
        NREG    57h, PG_HZ_TOP
        ld      hl, 0E000h
        ld      (hl), 5Ah
        ld      a, (hl)
        cp      5Ah
        ret     nz
        ld      (hl), 0A5h
        ld      a, (hl)
        cp      0A5h
        ret     nz
        ld      a, 1
        ld      (hz_ok), a
        ret

