; ---------------------------------------------------------------------------
; Next-Run: the car and passengers (interrupt, from hd_isr: HUD page in slot 6)
; ---------------------------------------------------------------------------
put_sprites:
        ld      bc, 303Bh
        ld      a, CAR_SPR
        out     (c), a                  ; the car from sprite 88
        ld      (ps_n), a
        ; steering level and mirror (as OFerrari::setup_ferrari_sprite)
        ld      a, (steer_adj)
        ld      e, a
        ld      d, 0                    ; D = level, flip in bit 7 of E
        ld      hl, (speed)
        ld      bc, 14h
        or      a
        sbc     hl, bc
        jr      c, ps_lvl               ; too slow: straight frame
        ld      a, e
        sra     a
        sra     a                       ; d4 >> 2
        bit     7, a
        jr      z, ps_abs
        neg
ps_abs:
        cp      12h
        jr      c, ps_lvl
        inc     d
        cp      1Eh
        jr      c, ps_lvl
        inc     d
ps_lvl:
        ld      a, d
        ld      (ps_level), a
        ld      a, (speed+1)
        or      a
        jr      nz, ps_fl
        ld      a, (speed)
        cp      14h
        jr      c, ps_nofl
ps_fl:
        ld      a, e
        and     80h
        jr      ps_sfl
ps_nofl:
        xor     a
ps_sfl:
        ld      (ps_flip), a
        ld      a, (car_md)             ; Mega Drive: its own picture for each side (never
        or      a                       ; mirrored: the people, badge and plate stay right)
        jr      z, ps_arc
        ld      a, (ps_flip)            ; pose 2 straight, 2 +/- level, uphill + 5 (3-4 the
        or      a                       ; way the arcade's own frames lean, 0-1 the other)
        ld      a, (ps_level)
        jr      nz, ps_m1
        neg
ps_m1:
        add     a, 2
        ld      b, a
        ld      a, (car_incl)           ; (the arcade's slope: 0 down, 1 flat, 2 up)
        cp      2
        ld      a, b
        jr      c, ps_m2
        add     a, 5
ps_m2:
        call    md_carpat               ; (its patterns into slots 0-15 when it changes)
        xor     a
        ld      (ps_flip), a
        ld      bc, 303Bh
        ld      a, CAR_SPR
        out     (c), a
ps_arc:
        ; car frame info: CARINFO + level * 8: first, tw, th, h, x_off (word), pass, w
        ld      a, (ps_level)       ; frame = level * 3 + slope
        ld      l, a
        add     a, a
        add     a, l
        ld      l, a
        ld      a, (car_incl)
        add     a, l
        add     a, a
        add     a, a
        add     a, a
        ld      l, a
        ld      h, CARINFO/256
        ld      a, (hl)
        ld      (ps_first), a
        inc     hl
        ld      a, (hl)
        ld      (ps_tw), a
        inc     hl
        ld      a, (hl)
        ld      (ps_th), a
        inc     hl
        ld      a, (hl)
        ld      (ps_h), a
        inc     hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; x_off
        inc     hl
        ld      a, (hl)
        ld      (ps_pass), a
        inc     hl
        ld      a, (hl)
        ld      (ps_w), a
        ld      a, (ps_flip)
        or      a
        jr      z, ps_xo
        ex      de, hl
        call    neg_hl
        ex      de, hl
ps_xo:
        ld      (ps_carx), de           ; centre offset from 160
        ; palette: wheel frame (0/1) + brake (2)
        ld      a, (wheel_pal)
        and     1
        ld      b, a
        ld      a, (controls)
        and     2
        add     a, b
        ld      (ps_pal), a
        ; draw the car
        ld      hl, 160
        add     hl, de
        ld      a, (ps_w)
        srl     a
        ld      e, a
        ld      d, 0
        or      a
        sbc     hl, de                  ; left edge
        ld      a, (ps_flip)
        or      a
        jr      z, ps_cl
        ; mirrored: the padding moves to the left side
        ld      a, (ps_tw)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      a, (ps_w)
        ld      b, a
        ld      a, e
        sub     b
        ld      e, a
        ld      d, 0
        or      a
        sbc     hl, de
ps_cl:
        ld      (ps_x0), hl
        ld      a, (ps_h)
        ld      b, a
        ld      a, 16+221
        sub     b
        ld      (ps_y0), a
        ld      a, (ps_first)
        ld      (ps_pat), a
        call    ps_object
        ; passengers: offsets from the arcade tables, frame = pass * 8 (+4 when moving and not mirrored)
        ld      a, (ps_pass)
        add     a, a                    ; *8 bytes / 4 bytes per entry = *2 entries
        ld      b, a
        ld      a, (ps_flip)
        or      a
        jr      nz, ps_pf
        ld      hl, (speed)
        ld      de, 14h
        or      a
        sbc     hl, de
        jr      c, ps_pf
        inc     b
ps_pf:
        ld      a, b
        ld      (ps_pent), a
        ld      a, (hair)
        and     1
        add     a, a                    ; frames 0/2 male, 1/3 female
        ld      (ps_hf), a
        ld      a, (car_md)             ; the Mega Drive car has them in its picture
        or      a
        jr      nz, ps_np
        ld      ix, CARINFO+080h        ; passenger 1 offsets
        ld      c, 0
        call    ps_passenger
        ld      ix, CARINFO+080h+96     ; passenger 2 offsets
        ld      c, 1
        call    ps_passenger
ps_np:
        ; hide the rest
        ld      bc, 57h
        ld      a, (ps_n)
        ld      d, a
ps_hide:
        ld      a, d
        cp      CAR_SPR+40
        ret     nc
        xor     a
        out     (c), a
        out     (c), a
        out     (c), a
        out     (c), a                  ; not visible
        out     (c), a
        inc     d
        jr      ps_hide

; passenger C (0 male, 1 female), offset table at IX
ps_passenger:
        ld      a, (ps_hf)
        add     a, c                    ; frame index 0..3
        add     a, a
        add     a, a
        ld      l, a
        ld      h, 0
        ld      de, CARINFO+050h        ; first, tw, th, h
        add     hl, de
        ld      a, (hl)
        ld      (ps_pat), a
        inc     hl
        ld      a, (hl)
        ld      (ps_tw), a
        inc     hl
        ld      a, (hl)
        ld      (ps_th), a
        inc     hl
        ld      a, (hl)
        ld      (ps_h), a
        ld      a, (ps_pent)
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        add     ix, de
        ld      l, (ix+0)
        ld      h, (ix+1)               ; x offset
        ld      de, (ps_carx)
        add     hl, de
        ld      de, 160
        add     hl, de
        ld      a, (ps_tw)
        add     a, a
        add     a, a
        add     a, a                    ; tw * 16 / 2
        ld      e, a
        ld      d, 0
        or      a
        sbc     hl, de
        ld      (ps_x0), hl
        ld      a, (ix+2)               ; y offset (small, negative)
        add     a, 16+221
        ld      b, a
        ld      a, (ps_h)
        ld      e, a
        ld      a, b
        sub     e
        ld      (ps_y0), a
        ld      a, 4
        add     a, c
        ld      (ps_pal), a
        xor     a
        ld      (ps_flip), a
        jp      ps_object

; ps_object: tw x th tiles from pattern ps_pat at (ps_x0, ps_y0), palette ps_pal, mirror ps_flip
ps_object:
        ld      a, (ps_th)
        ld      b, a
        xor     a
        ld      (ps_ty), a
po_row:
        push    bc
        ld      a, (ps_tw)
        ld      b, a
        xor     a
        ld      (ps_tx), a
po_col:
        push    bc
        ; screen column of this tile (mirrored: from the right)
        ld      a, (ps_flip)
        or      a
        ld      a, (ps_tx)
        jr      z, po_nm
        ld      c, a
        ld      a, (ps_tw)
        dec     a
        sub     c
po_nm:
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, (ps_x0)
        add     hl, de                  ; x
        ld      bc, 57h
        out     (c), l                  ; X low
        ld      a, (ps_ty)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      a, (ps_y0)
        add     a, e
        out     (c), a                  ; Y low
        ld      a, (ps_pal)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      a, (ps_flip)
        or      a
        jr      z, po_nx
        set     3, e                    ; X mirror
po_nx:
        ld      a, h
        and     1
        or      e
        out     (c), a                  ; palette, mirror, X8
        ; pattern = ps_pat + ty * tw + tx
        ld      a, (ps_ty)
        ld      e, a
        ld      a, (ps_tw)
        ld      d, a
        MULDE
        ld      a, (ps_pat)
        add     a, e
        ld      e, a
        ld      a, (ps_tx)
        add     a, e                    ; 4-bit pattern number
        ld      e, a
        srl     a
        or      0C0h                    ; visible, 5th byte follows
        out     (c), a
        ld      a, e
        and     1
        rrca
        rrca
        or      80h                     ; 4-bit pattern, N6
        out     (c), a
        ld      hl, ps_n
        inc     (hl)
        ld      hl, ps_tx
        inc     (hl)
        pop     bc
        dec     b
        jp      nz, po_col
        ld      hl, ps_ty
        inc     (hl)
        pop     bc
        dec     b
        jp      nz, po_row
        ret

ps_n     DB 0
ps_level DB 0
ps_flip  DB 0
ps_first DB 0
ps_tw    DB 0
ps_th    DB 0
ps_h     DB 0
ps_w     DB 0
ps_pass  DB 0
ps_pent  DB 0
ps_hf    DB 0
ps_pal   DB 0
ps_pat   DB 0
ps_tx    DB 0
ps_ty    DB 0
ps_carx  DW 0
ps_x0    DW 0
ps_y0    DB 0
