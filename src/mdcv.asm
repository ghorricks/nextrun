; ---------------------------------------------------------------------------
; Next-Run: the Mega Drive graphics (traffic cars, the Ferrari) from the player's own
; OUTRUN.MD, made at every start (about a second): the reference is
; tools/genesis/next_md.py. Part of the front end's page (fepage.asm).
;
; The ROM's resource directory (ROM 11020h: id, pointer, size) gives each sprite set; a
; set's piece lists (16 sizes, or the Ferrari's 11 poses) are drawn into a bitmap (pieces of
; 8x8 4-bit tiles, column by column, flipped as they say), then cut into the Next's 16x16
; patterns. Traffic: MD_IDX_PG (the arcade's index format, pictures = the arcade's kinds),
; patterns from MD_TPG; the Ferrari's 6 poses from MD_FPG.
; ---------------------------------------------------------------------------

MD_RES      EQU 200                     ; a resource as read (3 pages; boot-only pages)
MD_BMP      EQU 203                     ; the bitmap: 96 x 80, a byte a pixel (slot 0)
MD_DIR      EQU 204                     ; the directory as read
MD_STRIDE   EQU 96
MD_BH       EQU 80

; md_conv: OUTRUN.MD -> the Mega Drive traffic and Ferrari; md_ok = 1 when done
md_conv:
        xor     a
        ld      (md_ok), a
        ld      ix, fn_md
        call    f_open_r
        ret     c
        ld      (md_fh), a
        ld      bc, 1                   ; the directory (11020h)
        ld      de, 1020h
        call    md_seek
        jp      c, mc_close
        NREG    57h, MD_DIR
        ld      ix, 0E000h
        ld      bc, 2000h
        call    md_read
        jp      c, mc_close
        ld      hl, 0E000h              ; it must start with the arcade's first resource ids
        ld      a, (hl)                 ; (any id: a sanity check that this is the ROM)
        inc     hl
        or      (hl)
        jp      z, mc_close
        ; the index page: empty, then the map and props from the arcade's (page 49)
        NREG    57h, MD_IDX_PG
        ld      hl, 0E000h
        ld      de, 0E001h
        ld      bc, 1FFFh
        ld      (hl), 0
        ldir
        NREG    50h, 49
        ld      hl, 1800h
        ld      de, 0F800h
        ld      b, 0
mc_map:
        ld      a, (hl)                 ; map: kind * 8 + .. -> the kind
        cp      0FFh
        jr      z, mc_m1
        ld      a, l
        rrca
        rrca
        rrca
        and     1Fh
mc_m1:
        ld      (de), a
        inc     hl
        inc     de
        djnz    mc_map
        ld      hl, 1A00h               ; props, the palette byte 88h + 2 * kind
        ld      de, 0FA00h
        ld      bc, 0A0h
        ldir
        ld      hl, 0FA04h
        ld      b, 20
mc_pr:
        inc     hl
        inc     hl
        inc     hl
        ld      a, (hl)                 ; (+7 kind)
        push    hl
        ld      e, a
        ld      d, 0
        ld      hl, md_zc
        add     hl, de
        ld      c, (hl)                 ; its zoom code (the Mega Drive's own proportions)
        pop     hl
        dec     hl
        ld      (hl), c                 ; (+6)
        add     a, a
        add     a, 88h
        dec     hl
        dec     hl
        ld      (hl), a                 ; (+4)
        ld      de, 8
        add     hl, de
        djnz    mc_pr
        ld      a, 'T'
        ld      (0FFFEh), a
        ld      a, 'R'
        ld      (0FFFFh), a
        NREG    50h, 0FFh
        ; the cars, in the arcade's kinds' order
        ld      hl, 0
        ld      (md_out), hl
        ld      a, MD_TPG
        ld      (md_opg), a
        xor     a
        ld      (md_kind), a
mc_car:
        ld      a, (md_kind)
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, md_cars
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        call    md_load
        jp      c, mc_close
        call    md_lists
        xor     a
        ld      (md_nm), a
        ld      (md_li), a
mc_l:
        ld      a, (md_li)              ; each distinct list once
        ld      hl, md_n
        cp      (hl)
        jr      nc, mc_sz
        call    md_lget                 ; HL = list
        ld      (md_la), hl
        ld      a, (md_li)              ; the same as an earlier one?
        or      a
        jr      z, mc_new
        dec     a
        call    md_lget
        ld      de, (md_la)
        or      a
        sbc     hl, de
        jr      z, mc_ln
mc_new:
        ld      hl, (md_la)
        call    md_render
        ld      a, (md_w)
        or      a
        jr      z, mc_ln
        ld      a, (md_h)
        or      a
        jr      z, mc_ln
        ld      a, (md_nm)              ; made: h, first, tw, th, w
        ld      l, a
        ld      h, 0
        add     hl, hl
        ld      e, l
        ld      d, h
        add     hl, hl
        add     hl, de                  ; * 6
        ld      de, md_made
        add     hl, de
        ld      a, (md_h)
        ld      (hl), a
        inc     hl
        ld      de, (md_out)
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        push    hl
        call    md_pats                 ; (md_tw, md_th)
        pop     hl
        ld      a, (md_tw)
        ld      (hl), a
        inc     hl
        ld      a, (md_th)
        ld      (hl), a
        inc     hl
        ld      a, (md_w)
        ld      (hl), a
        ld      hl, md_nm
        inc     (hl)
mc_ln:
        ld      hl, md_li
        inc     (hl)
        jr      mc_l
mc_sz:
        ; sizes 0-11: the made list nearest in rows to hmax * T_SIZES[i] / 256
        NREG    57h, MD_IDX_PG
        ld      a, (md_nm)
        or      a
        jp      z, mc_close
        dec     a
        ld      l, a
        ld      h, 0
        add     hl, hl
        ld      e, l
        ld      d, h
        add     hl, hl
        add     hl, de
        ld      de, md_made
        add     hl, de
        ld      a, (hl)
        ld      (md_hmax), a
        xor     a
        ld      (md_i), a
mc_i:
        ld      a, (md_i)
        ld      e, a
        ld      d, 0
        ld      hl, md_tsz
        add     hl, de
        ld      a, (md_hmax)
        ld      d, a
        ld      a, (hl)
        or      a
        jr      nz, mc_t
        ld      a, d                    ; (256: the biggest)
        jr      mc_tt
mc_t:
        ld      e, a
        MULDE
        ld      a, d
mc_tt:
        ld      c, a                    ; C = target rows
        ld      b, 0FFh                 ; B = best distance
        ld      ix, md_made
        ld      a, (md_nm)
        ld      e, a
mc_b:
        ld      a, (ix+0)
        sub     c
        jr      nc, mc_b1
        neg
mc_b1:
        cp      b
        jr      z, mc_b2
        jr      nc, mc_bn
mc_b2:
        ld      b, a
        ld      (md_best), ix
mc_bn:
        push    de
        ld      de, 6
        add     ix, de
        pop     de
        dec     e
        jr      nz, mc_b
        ; entry kind * 96 + i * 8: first, tw, th, w, rows
        ld      a, (md_kind)
        ld      e, a
        ld      d, 96
        MULDE
        ld      a, (md_i)
        add     a, a
        add     a, a
        add     a, a
        ld      l, a
        ld      h, 0E0h
        add     hl, de
        ex      de, hl
        ld      ix, (md_best)
        ld      a, (ix+1)
        ld      (de), a
        inc     de
        ld      a, (ix+2)
        ld      (de), a
        inc     de
        ld      a, (ix+3)
        ld      (de), a
        inc     de
        ld      a, (ix+4)
        ld      (de), a
        inc     de
        ld      a, (ix+5)
        ld      (de), a
        inc     de
        ld      a, (ix+0)
        ld      (de), a
        ld      hl, md_i
        inc     (hl)
        ld      a, (hl)
        cp      12
        jp      c, mc_i
        ; its palette at 1C00h + kind * 32
        ld      a, (md_kind)
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, md_cpal
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      a, (md_kind)
        call    md_pal
        jp      c, mc_close
        ld      hl, md_kind
        inc     (hl)
        ld      a, (hl)
        cp      6
        jp      c, mc_car
        ; the Ferrari: its palette (6), its poses
        ld      de, 0FFEFh
        ld      a, 6
        call    md_pal
        jr      c, mc_close
        ld      de, 0FFE0h
        call    md_load
        jr      c, mc_close
        call    md_lists
        ld      hl, 0
        ld      (md_out), hl
        ld      a, MD_FPG
        ld      (md_opg), a
        ld      hl, md_poses
mc_f:
        ld      a, (hl)
        cp      0FFh
        jr      z, mc_done
        inc     hl
        push    hl
        call    md_lget
        call    md_render
        call    md_pats
        pop     hl
        jr      mc_f
mc_done:
        ld      a, 1
        ld      (md_ok), a
mc_close:
        call    rom_in
        ld      a, (md_fh)
        call    f_close
        NREG    50h, 0FFh
        NREG    51h, 0FFh
        ret

; md_pal: palette resource DE -> Next colours at 1C00h + A * 32 of the index page
md_pal:
        ld      (md_pk), a
        call    md_load
        ret     c
        ld      a, (md_pk)
        rrca
        rrca
        rrca
        ld      e, a
        ld      d, 1Ch
        ld      (md_pd), de
        ld      hl, 0
        ld      b, 16
mp_c:
        push    bc
        push    hl
        call    md_rw                   ; DE = 0000BBB0GGG0RRR0
        ld      a, e
        rrca
        and     7
        ld      c, a                    ; R
        ld      a, e
        rlca
        rlca
        rlca
        and     7
        ld      b, a                    ; G (bits 5-7)
        ld      a, d
        rrca
        and     7                       ; B (bits 9-11)
        ld      l, a
        ld      a, c
        rrca
        rrca
        rrca                            ; R << 5
        ld      c, a
        ld      a, b
        add     a, a
        add     a, a                    ; G << 2
        or      c
        ld      c, a
        ld      a, l
        srl     a
        or      c                       ; | B >> 1
        ld      c, a
        ld      a, l
        and     1
        ld      b, a
        NREG    57h, MD_IDX_PG
        ld      hl, (md_pd)
        ld      a, h
        or      0E0h
        ld      h, a
        ld      (hl), c
        inc     hl
        ld      (hl), b
        inc     hl
        ld      a, h
        and     1Fh
        ld      h, a
        ld      (md_pd), hl
        pop     hl
        inc     hl
        inc     hl
        pop     bc
        djnz    mp_c
        or      a
        ret

; md_load: resource DE into pages MD_RES.. (its size md_size); carry if not there
md_load:
        NREG    57h, MD_DIR
        ld      hl, 0E000h
ml_f:
        ld      a, (hl)
        inc     hl
        ld      c, (hl)
        inc     hl
        ld      b, a                    ; BC = id
        or      c
        scf
        ret     z                       ; end: not found
        ld      a, b
        cp      d
        jr      nz, ml_n
        ld      a, c
        cp      e
        jr      z, ml_y
ml_n:
        ld      bc, 6
        add     hl, bc
        ld      a, h
        cp      0E8h
        jr      c, ml_f
        scf
        ret
ml_y:
        ld      b, (hl)                 ; pointer (big-endian long)
        inc     hl
        ld      c, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      e, (hl)
        inc     hl
        ld      a, (hl)                 ; size (big-endian)
        inc     hl
        ld      l, (hl)
        ld      h, a
        ld      (md_size), hl
        call    md_seek
        ret     c
        ld      a, MD_RES
ml_p:
        push    af
        NREGA   57h
        ld      hl, (md_size)
        ld      bc, 2000h
        or      a
        sbc     hl, bc
        jr      nc, ml_full
        add     hl, bc
        ld      b, h
        ld      c, l
        ld      hl, 0
ml_full:
        ld      (md_size), hl
        ld      ix, 0E000h
        call    md_read
        pop     de
        ret     c
        ld      hl, (md_size)
        ld      a, h
        or      l
        ret     z
        ld      a, d
        inc     a
        cp      MD_RES+3
        jr      c, ml_p
        ret                             ; (bigger than 24K: the rest left out)

md_seek:                                ; to BCDE
        push    bc
        push    de
        call    rom_in
        pop     de
        pop     bc
        ld      a, (md_fh)
        ld      ix, 0
        ld      l, 0
        rst     8
        DB      F_SEEK
        ret
md_read:                                ; BC bytes to IX (slot 7 as mapped)
        push    bc
        push    ix
        call    rom_in
        pop     ix
        pop     bc
        ld      a, (md_fh)
        rst     8
        DB      F_READ
        ret

; md_rd8: A = the resource's byte HL; md_rw: DE = its big-endian word at HL (HL += 2... no: kept)
md_rd8:
        push    hl
        ld      a, h
        rlca
        rlca
        rlca
        and     7
        add     a, MD_RES
        NREGA   57h
        ld      a, h
        or      0E0h
        ld      h, a
        ld      a, (hl)
        pop     hl
        ret
md_rw:
        call    md_rd8
        ld      d, a
        inc     hl
        call    md_rd8
        ld      e, a
        dec     hl
        ret

; md_lists: the set's first frame: md_n lists at md_fs + W(md_fs + 8 + 2 i)
md_lists:
        ld      hl, 8
        call    md_rw
        ld      (md_fs), de
        ex      de, hl
        inc     hl
        inc     hl
        call    md_rw
        inc     e
        ld      a, e
        ld      (md_n), a
        ret
; md_lget: HL = list A
md_lget:
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, (md_fs)
        add     hl, de
        ld      de, 8
        add     hl, de
        call    md_rw
        ld      hl, (md_fs)
        add     hl, de
        ret

; md_render: list HL into the bitmap; md_w, md_h its size
md_render:
        ld      (md_q), hl
        call    md_rw
        ld      a, e
        ld      (md_w), a
        inc     hl
        inc     hl
        call    md_rw
        ld      a, e
        ld      (md_h), a
        ld      de, 4
        add     hl, de                  ; (+6)
        call    md_rw
        ld      hl, (md_q)
        add     hl, de
        ld      (md_td), hl
        NREG    50h, MD_BMP             ; clear the bitmap
        ld      hl, 0
        ld      de, 1
        ld      bc, MD_STRIDE*MD_BH-1
        ld      (hl), 0
        ldir
        ld      hl, (md_q)
        ld      de, 8
        add     hl, de
mr_pc:
        ld      (md_q), hl
        call    md_rw                   ; y
        ld      (md_y), de
        inc     hl
        inc     hl
        call    md_rd8                  ; size
        ld      (md_sz), a
        inc     hl
        call    md_rd8                  ; flag
        ld      (md_fl), a
        inc     hl
        call    md_rw                   ; tile word
        ld      (md_t), de
        inc     hl
        inc     hl
        call    md_rw                   ; x
        ld      (md_x), de
        ld      a, (md_sz)
        rrca
        rrca
        and     3
        inc     a
        ld      (md_cw), a
        ld      a, (md_sz)
        and     3
        inc     a
        ld      (md_ch), a
        ld      hl, (md_t)              ; first tile: td + (t & 7FFh) * 32
        ld      a, h
        and     7
        ld      h, a
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, (md_td)
        add     hl, de
        ld      (md_ta), hl
        xor     a
        ld      (md_cx), a
mr_cx:
        xor     a
        ld      (md_cy), a
mr_cy:
        ; cell's place: x + (hf ? cw - 1 - cx : cx) * 8, y the same with vf, ch, cy
        ld      a, (md_cx)
        ld      c, a
        ld      a, (md_t+1)
        bit     3, a
        jr      z, mr_hx
        ld      a, (md_cw)
        dec     a
        sub     c
        ld      c, a
mr_hx:
        ld      a, c
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, (md_x)
        add     hl, de
        ld      (md_px), hl
        ld      a, (md_cy)
        ld      c, a
        ld      a, (md_t+1)
        bit     4, a
        jr      z, mr_vy
        ld      a, (md_ch)
        dec     a
        sub     c
        ld      c, a
mr_vy:
        ld      a, c
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, (md_y)
        add     hl, de
        ld      (md_py), hl
        call    md_tile
        ld      hl, (md_ta)
        ld      de, 32
        add     hl, de
        ld      (md_ta), hl
        ld      hl, md_cy
        inc     (hl)
        ld      a, (md_ch)
        cp      (hl)
        jr      nz, mr_cy
        ld      hl, md_cx
        inc     (hl)
        ld      a, (md_cw)
        cp      (hl)
        jr      nz, mr_cx
        ld      hl, (md_q)
        ld      de, 8
        add     hl, de
        ld      a, (md_fl)
        cp      0FFh
        jp      nz, mr_pc
        ret

; md_tile: tile md_ta at md_px, md_py (flips from md_t) into the bitmap (slot 0)
md_tile:
        xor     a
        ld      (md_r), a
mt_r:
        ld      a, (md_r)               ; source row
        ld      c, a
        ld      a, (md_t+1)
        bit     4, a
        jr      z, mt_sr
        ld      a, 7
        sub     c
        ld      c, a
mt_sr:
        ld      a, c
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, (md_ta)
        add     hl, de
        ld      de, md_row              ; its 8 pixels
        ld      b, 4
mt_b:
        call    md_rd8
        push    af
        rrca
        rrca
        rrca
        rrca
        and     0Fh
        ld      (de), a
        inc     de
        pop     af
        and     0Fh
        ld      (de), a
        inc     de
        inc     hl
        djnz    mt_b
        ; screen row y = py + r: within 0..79?
        ld      a, (md_r)
        ld      e, a
        ld      d, 0
        ld      hl, (md_py)
        add     hl, de
        ld      a, h
        or      a
        jr      nz, mt_nr
        ld      a, l
        cp      MD_BH
        jr      nc, mt_nr
        ld      h, 0                    ; row address: y * 96
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl                  ; y * 32
        ld      d, h
        ld      e, l
        add     hl, hl
        add     hl, de                  ; y * 96
        ld      (md_ra), hl
        ld      c, 0                    ; columns
mt_c:
        ld      a, (md_t+1)             ; source column
        bit     3, a
        ld      a, c
        jr      z, mt_sc
        ld      a, 7
        sub     c
mt_sc:
        ld      e, a
        ld      d, 0
        ld      hl, md_row
        add     hl, de
        ld      a, (hl)
        or      a
        jr      z, mt_cn
        ld      b, a
        ld      e, c
        ld      hl, (md_px)
        add     hl, de
        ld      a, h
        or      a
        jr      nz, mt_cn
        ld      a, l
        cp      MD_STRIDE
        jr      nc, mt_cn
        ld      de, (md_ra)
        add     hl, de
        ld      (hl), b
mt_cn:
        inc     c
        ld      a, c
        cp      8
        jr      nz, mt_c
mt_nr:
        ld      hl, md_r
        inc     (hl)
        ld      a, (hl)
        cp      8
        jp      nz, mt_r
        ret

; md_pats: the bitmap's md_w x md_h as 16x16 patterns at md_out (pages md_opg..), slot 1
md_pats:
        ld      a, (md_w)
        add     a, 15
        rra
        rra
        rra
        rra
        and     0Fh
        ld      (md_tw), a
        ld      a, (md_h)
        add     a, 15
        rra
        rra
        rra
        rra
        and     0Fh
        ld      (md_th), a
        xor     a
        ld      (md_ty), a
mp_ty:
        xor     a
        ld      (md_tx), a
mp_tx:
        ld      hl, (md_out)            ; its page and place
        ld      a, l
        and     3Fh
        rra
        ld      d, a
        ld      a, 0
        rra
        ld      e, a
        ld      a, d
        or      20h
        ld      d, a
        add     hl, hl
        add     hl, hl
        ld      a, (md_opg)
        add     a, h
        NREGA   51h
        ld      hl, (md_out)
        inc     hl
        ld      (md_out), hl
        ld      a, (md_ty)              ; Y0 = ty * 16
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      (md_Y), a
        ld      b, 16
mp_y:
        push    bc
        ld      a, (md_tx)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      c, a                    ; X
        ld      b, 8
mp_x:
        push    bc
        call    mp_px                   ; left pixel
        rlca
        rlca
        rlca
        rlca
        ld      (md_v), a
        inc     c
        call    mp_px
        ld      hl, md_v
        or      (hl)
        ld      (de), a
        inc     de
        pop     bc
        inc     c
        inc     c
        djnz    mp_x
        ld      hl, md_Y
        inc     (hl)
        pop     bc
        djnz    mp_y
        ld      hl, md_tx
        inc     (hl)
        ld      a, (md_tw)
        cp      (hl)
        jr      nz, mp_tx
        ld      hl, md_ty
        inc     (hl)
        ld      a, (md_th)
        cp      (hl)
        jr      nz, mp_ty
        NREG    51h, 0FFh
        ret
; mp_px: A = bitmap pixel at X = C, Y = (md_Y) (0 outside md_w, md_h); keeps DE
mp_px:
        ld      a, (md_w)
        dec     a
        cp      c
        jr      c, mpx_0
        ld      a, (md_h)
        ld      b, a
        ld      a, (md_Y)
        cp      b
        jr      nc, mpx_0
        ld      l, a                    ; Y * 96 + X
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        push    de
        ld      d, h
        ld      e, l
        add     hl, hl
        add     hl, de
        ld      e, c
        ld      d, 0
        add     hl, de
        pop     de
        ld      a, (hl)
        ret
mpx_0:
        xor     a
        ret

; ---------------------------------------------------------------------------
; md_apply: at the race's start, GRAPHICS chosen: the traffic's pages, the Ferrari
md_apply:
        ld      a, (md_ok)
        or      a
        jp      z, ma_arc
        ld      a, (opt_gfx)
        or      a
        jp      z, ma_arc
        ld      a, MD_IDX_PG
        ld      (trf_ipg), a
        ld      hl, MD_TGB
        ld      (trf_gb), hl
        ld      a, 1
        ld      (car_md), a
        ld      a, MD_FPG
        ld      (pu_pg+1), a
        ; the car table: frame k = level * 3 + slope: pose (slope ? 3 : 0) + level,
        ; 15 patterns each; on screen 80 x 48 from sprite slot level * 18
        ld      ix, CARINFO
        ld      hl, car_src
        ld      b, 0
ma_k:
        ld      a, b                    ; level, slope
        ld      c, 0
ma_d:
        cp      3
        jr      c, ma_l
        sub     3
        inc     c
        jr      ma_d
ma_l:
        or      a                       ; A = slope, C = level
        ld      a, c
        jr      z, ma_p
        add     a, 3
ma_p:
        ld      e, a                    ; * 15
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        sub     e
        ld      (hl), a
        inc     hl
        ld      a, c                    ; slot level * 18
        add     a, a
        add     a, a
        add     a, a
        add     a, c
        add     a, a
        ld      (ix+0), a
        ld      (ix+1), 5
        ld      (ix+2), 3
        ld      (ix+3), 48
        ld      (ix+4), 0
        ld      (ix+5), 0
        ld      (ix+6), 0
        ld      (ix+7), 80
        ld      de, 8
        add     ix, de
        inc     b
        ld      a, b
        cp      9
        jr      nz, ma_k
        ; sprite palettes 0-3: the Ferrari's
        NREG    57h, MD_IDX_PG
        NREG    43h, 20h
        NREG    40h, 0
        ld      c, 4
ma_pl:
        ld      hl, 0FC00h+6*32
        ld      b, 32
ma_pb:
        ld      a, (hl)
        NREGA   44h
        inc     hl
        djnz    ma_pb
        dec     c
        jr      nz, ma_pl
        ld      a, (car_incl)
        ld      hl, car_upload
        jp      fe_b0
ma_arc:
        ld      a, 49
        ld      (trf_ipg), a
        ld      hl, ARC_TGB
        ld      (trf_gb), hl
        xor     a
        ld      (car_md), a
        ld      a, CAR_PAGE0
        ld      (pu_pg+1), a
        ld      hl, load_car
        jp      fe_b0

fn_md       DB  "OUTRUN.MD", 0
md_cars     DW  5005h, 5003h, 5001h, 5004h, 5002h, 5000h
md_cpal     DW  5105h, 5103h, 5101h, 5104h, 5102h, 5100h
md_zc       DB  4, 0, 0, 0, 0, 8        ; zoom codes: lorry +1/2, cars +1/8, Porsche as is
md_tsz      DB  0, 203, 161, 128, 102, 81, 64, 51, 40, 32, 25, 20
md_poses    DB  2, 1, 0, 7, 6, 5, 0FFh
md_fh       DB  0
md_kind     DB  0
md_size     DW  0
md_fs       DW  0
md_n        DB  0
md_li       DB  0
md_la       DW  0
md_nm       DB  0
md_made     DS  6*16
md_hmax     DB  0
md_i        DB  0
md_best     DW  0
md_pk       DB  0
md_pd       DW  0
md_out      DW  0
md_opg      DB  0
md_q        DW  0
md_w        DB  0
md_h        DB  0
md_td       DW  0
md_y        DW  0
md_x        DW  0
md_sz       DB  0
md_fl       DB  0
md_t        DW  0
md_cw       DB  0
md_ch       DB  0
md_cx       DB  0
md_cy       DB  0
md_ta       DW  0
md_px       DW  0
md_py       DW  0
md_r        DB  0
md_ra       DW  0
md_row      DS  8
md_tw       DB  0
md_th       DB  0
md_tx       DB  0
md_ty       DB  0
md_Y        DB  0
md_v        DB  0
