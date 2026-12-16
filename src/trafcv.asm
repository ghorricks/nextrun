; ---------------------------------------------------------------------------
; Next-Run: the traffic pictures for NEXTRUN.SPR (converter, HUD page in slot 6 while the
; sprite ROM halves are in: tools/sprites.py traffic_section, the same steps and integers).
;
; The 27 pictures (traffic props' kinds x 3 angles x flat / uphill) at 12 sizes (256 .. 20
; / 256 of the biggest frame), each sampled nearest-pixel from the arcade's smallest frame
; at least that tall. Index page TRF_IDX_PG: picture p, size i at p * 96 + i * 8: first
; pattern (LE), tiles across, down, width, rows; map (kind * 8 + uphill * 4 + angle) at
; 1800h. Patterns from TRF_PAT_PG (7 pages at most). Written through slot 0.
; ---------------------------------------------------------------------------

TRF_IDX_PG  EQU 49                      ; the game's pages (scnpage loads them there)
TRF_PAT_PG  EQU 50
TRF_MAXPAT  EQU 23*64
TC_IDX      EQU 172                     ; the converter's (PG_SND: the sound ROMs are written)
TC_PAT      EQU 173
R_TPROPS    EQU 4CFAh                   ; CPU 0: traffic props, 20 x 8
R_TDATA     EQU 5424h                   ; traffic pictures: kind * 32 + angle * 4 (+16 uphill)

; tc_half: this half's pictures and sizes (sp_half 0 first: the list and the pages)
tc_half:
        ld      a, (sp_half)
        or      a
        call    z, tc_init
        xor     a
        ld      (tc_p), a
tc_pl:
        ld      a, (tc_np)
        ld      b, a
        ld      a, (tc_p)
        cp      b
        jr      nc, tc_done
        xor     a
        ld      (tc_i), a
tc_il:
        call    tc_one
        ld      hl, tc_i
        inc     (hl)
        ld      a, (hl)
        cp      12
        jr      c, tc_il
        ld      hl, tc_p
        inc     (hl)
        jr      tc_pl
tc_done:
        NREG    50h, 0FFh
        ld      hl, (tc_pat)            ; pages: (n + 63) / 64
        ld      de, 63
        add     hl, de
        add     hl, hl
        add     hl, hl
        ld      a, h
        ld      (sp_hdr+7), a
        ret

; tc_init: pages cleared, the index's map FFh, the picture list
tc_init:
        ld      b, 24
        ld      a, TC_IDX
ti_c:
        push    bc
        push    af
        NREGA   50h
        ld      hl, 0
        ld      de, 1
        ld      bc, 1FFFh
        ld      (hl), 0
        ldir
        pop     af
        pop     bc
        inc     a
        djnz    ti_c
        NREG    50h, TC_IDX
        ld      hl, 1800h
        ld      de, 1801h
        ld      bc, 0FFh
        ld      (hl), 0FFh
        ldir
        ld      hl, 1FFEh               ; "TR": the game's check
        ld      (hl), 'T'
        inc     hl
        ld      (hl), 'R'
        ld      hl, R_TPROPS            ; the props at 1A00h (the game reads them there)
        ld      de, 1A00h
        ld      b, 20*8
ti_pr:
        push    bc
        xor     a
        call    c8
        ld      (de), a
        inc     hl
        inc     de
        pop     bc
        djnz    ti_pr
        ld      hl, 0
        ld      (tc_pat), hl
        xor     a
        ld      (tc_np), a
        ; the kinds: a bit each
        ld      hl, tc_kmap
        ld      de, tc_kmap+1
        ld      bc, 31
        ld      (hl), 0
        ldir
        ld      hl, R_TPROPS+7
        ld      b, 20
ti_k:
        push    bc
        push    hl
        xor     a
        call    c8
        call    tc_bit
        or      (hl)
        ld      (hl), a
        pop     hl
        ld      de, 8
        add     hl, de
        pop     bc
        djnz    ti_k
        ; kinds in order: their 6 pictures each (uphill 0, 1; angle 1-3)
        xor     a
        ld      (tc_tt), a
ti_t:
        ld      a, (tc_tt)
        call    tc_bit
        and     (hl)
        jp      z, ti_tn
        xor     a
        ld      (tc_inc), a
ti_u:
        ld      a, 1
        ld      (tc_f), a
ti_f:
        ld      a, (tc_tt)              ; 5424h + tt * 32 + f * 4 + inc * 16
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      a, (tc_f)
        add     a, a
        add     a, a
        ld      e, a
        ld      a, (tc_inc)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        add     a, e
        ld      e, a
        ld      d, 0
        add     hl, de
        ld      de, R_TDATA
        add     hl, de
        xor     a
        call    c32                     ; A:HL the picture's frame table
        ; in the list already?
        ld      c, a
        ld      ix, tc_pics
        ld      a, (tc_np)
        ld      b, a
        ld      e, 0
        or      a
        jr      z, ti_new
ti_s:
        ld      a, (ix+0)
        cp      l
        jr      nz, ti_sn
        ld      a, (ix+1)
        cp      h
        jr      nz, ti_sn
        ld      a, (ix+2)
        cp      c
        jr      z, ti_got
ti_sn:
        inc     ix
        inc     ix
        inc     ix
        inc     e
        djnz    ti_s
ti_new:
        ld      a, (tc_np)
        cp      32
        jr      nc, ti_tn
        ld      (ix+0), l
        ld      (ix+1), h
        ld      (ix+2), c
        ld      e, a
        inc     a
        ld      (tc_np), a
ti_got:
        ld      a, (tc_tt)              ; map[tt * 8 + inc * 4 + f] = e (tt < 32)
        cp      32
        jr      nc, ti_fn
        add     a, a
        add     a, a
        add     a, a
        ld      l, a
        ld      a, (tc_inc)
        add     a, a
        add     a, a
        add     a, l
        ld      l, a
        ld      a, (tc_f)
        add     a, l
        ld      l, a
        ld      h, 18h
        ld      (hl), e
ti_fn:
        ld      hl, tc_f
        inc     (hl)
        ld      a, (hl)
        cp      4
        jp      c, ti_f
        ld      hl, tc_inc
        inc     (hl)
        ld      a, (hl)
        cp      2
        jp      c, ti_u
ti_tn:
        ld      hl, tc_tt
        inc     (hl)
        jp      nz, ti_t
        ret

tc_bit:                                 ; HL = tc_kmap byte of bit A, A = its mask
        ld      c, a
        srl     a
        srl     a
        srl     a
        ld      e, a
        ld      d, 0
        ld      hl, tc_kmap
        add     hl, de
        ld      a, c
        and     7
        ld      b, a
        ld      a, 1
        ret     z
tb_l:
        add     a, a
        djnz    tb_l
        ret

; tc_one: picture tc_p at size tc_i, if its frame is in this half
tc_one:
        ld      a, (tc_p)
        ld      l, a
        ld      h, 0
        ld      e, l
        ld      d, h
        add     hl, hl
        add     hl, de
        ld      de, tc_pics
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      a, (hl)
        ld      (tc_fr), de
        ld      (tc_fr+2), a
        ; h = max(1, (h0 * m + 128) >> 8)
        ld      b, 0
        call    tc_hk                   ; A = rows of frame 0 (h0)
        ld      e, a
        ld      d, 0
        ld      a, (tc_i)
        ld      c, a
        ld      b, 0
        ld      hl, tc_sizes
        add     hl, bc
        ld      a, (hl)
        ld      d, a                    ; m (0: 256, the frame's own height)
        or      a
        jr      nz, to_m
        ld      a, e
        jr      to_h1
to_m:
        ld      a, e
        or      a
        jr      nz, to_h0
        ld      hl, 256                 ; (h0 = 256)
        jr      to_hm
to_h0:
        ld      e, a
        MULDE                           ; DE = h0 * m
        ex      de, hl
        jr      to_hr
to_hm:
        ld      a, d                    ; 256 * m
        ld      h, a
        ld      l, 0
to_hr:
        ld      de, 128
        add     hl, de
        ld      a, h
        or      a
        jr      nz, to_h1
        inc     a
to_h1:
        ld      (tc_h), a
        ; k: the smallest frame (4 .. 0) at least h rows
        ld      b, 4
to_k:
        push    bc
        call    tc_hk
        pop     bc
        or      a
        jr      z, to_kg                ; (256 rows)
        ld      c, a
        ld      a, (tc_h)
        ld      e, a
        ld      a, c
        cp      e
        jr      nc, to_kg
        dec     b
        jp      p, to_k
        ld      b, 0
to_kg:
        ; fa = fr + k * 10
        ld      a, b
        add     a, a
        ld      c, a
        add     a, a
        add     a, a
        add     a, c                    ; k * 10
        ld      e, a
        ld      d, 0
        ld      hl, (tc_fr)
        ld      a, (tc_fr+2)
        add     hl, de
        adc     a, 0
        ld      (sp_F), hl
        ld      (sp_F+2), a
        ; this half?
        push    af
        push    hl
        ld      de, 7
        add     hl, de
        adc     a, 0
        call    c8
        ld      (sp_bank), a
        rrca
        and     1
        ld      hl, sp_half
        cp      (hl)
        pop     hl
        jr      z, to_this
        pop     af
        ret
to_this:
        pop     af
        ; its rows (hk = height + 1), pitch, words
        push    af
        push    hl
        inc     hl
        inc     hl
        inc     hl
        call    c8
        ld      (sp_h), a
        pop     hl
        pop     af
        push    af
        push    hl
        ld      de, 5
        add     hl, de
        adc     a, 0
        call    c8
        ld      (sp_pitch), a
        pop     hl
        pop     af
        ld      de, 8
        add     hl, de
        adc     a, 0
        call    c16
        ld      (sp_W), hl
        ld      a, (sp_bank)
        and     1
        ld      (sp_W+2), a
        ; step = (hk << 8) / h
        ld      a, (sp_h)
        ld      l, 0
        ld      h, a
        inc     h
        ld      a, 0
        jr      nz, to_s0
        inc     a                       ; (hk = 256)
to_s0:
        ld      (tc_div), hl
        ld      (tc_div+2), a
        ld      a, (tc_h)
        call    tc_divide               ; HL = quotient
        ld      (tc_step), hl
        ; the frame's width: the longest row (words * 8)
        xor     a
        ld      (sp_nw), a
        call    sp_rows0
to_w:
        call    sp_wcount
        ld      hl, sp_nw
        cp      (hl)
        jr      c, to_wn
        ld      (hl), a
to_wn:
        call    sp_rownext
        jr      nz, to_w
        ld      a, (sp_nw)
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      (tc_wk), hl
        ; out width: samples while ax >> 8 < wk
        ld      hl, (tc_wk)
        call    tc_count
        ld      (tc_w), hl
        ; out rows: samples while ay >> 8 < hk
        ld      a, (sp_h)
        ld      l, a
        ld      h, 0
        inc     hl
        call    tc_count
        ld      a, l
        ld      (tc_nh), a
        ; tiles
        ld      hl, (tc_w)
        ld      de, 15
        add     hl, de
        srl     h
        rr      l
        srl     l
        srl     l
        srl     l
        ld      a, l
        ld      (tc_tw), a
        ld      a, (tc_nh)
        add     a, 15
        rrca
        rrca
        rrca
        rrca
        and     0Fh
        ld      (tc_th), a
        ld      e, a
        ld      a, (tc_tw)
        ld      d, a
        MULDE
        ld      (tc_tn), de
        ld      hl, (tc_pat)            ; room?
        add     hl, de
        ld      de, TRF_MAXPAT+1
        or      a
        sbc     hl, de
        ret     nc
        ; index: p * 96 + i * 8
        NREG    50h, TC_IDX
        ld      a, (tc_p)
        ld      e, a
        ld      d, 96
        MULDE
        ld      a, (tc_i)
        add     a, a
        add     a, a
        add     a, a
        ld      l, a
        ld      h, 0
        add     hl, de
        ld      de, (tc_pat)
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      a, (tc_tw)
        ld      (hl), a
        inc     hl
        ld      a, (tc_th)
        ld      (hl), a
        inc     hl
        ld      a, (tc_w)
        ld      (hl), a
        inc     hl
        ld      a, (tc_nh)
        ld      (hl), a
        ; the rows
        call    sp_rows0
        xor     a
        ld      (tc_cr), a              ; source row now at sp_ra
        ld      (tc_y), a
        ld      hl, (tc_step)
        srl     h
        rr      l
        ld      (tc_ay), hl
        xor     a
        ld      (tc_ay+2), a
        ld      a, 0FFh
        ld      (tc_dr), a              ; row in the buffer (none)
to_row:
        ld      a, (tc_nh)
        ld      b, a
        ld      a, (tc_y)
        cp      b
        jp      nc, to_end
        ; source row r = ay >> 8: move the reader there
        ld      a, (tc_ay+1)
        ld      b, a
to_adv:
        ld      a, (tc_cr)
        cp      b
        jr      nc, to_at
        call    sp_rownext
        ld      hl, tc_cr
        inc     (hl)
        jr      to_adv
to_at:
        ld      a, (tc_dr)
        cp      b
        call    nz, tc_decode
        ; this row's first pattern tc_pat + (y >> 4) * tw, its byte (y & 15) * 8
        ld      a, (tc_y)
        rrca
        rrca
        rrca
        rrca
        and     0Fh
        ld      e, a
        ld      a, (tc_tw)
        ld      d, a
        MULDE
        ld      hl, (tc_pat)
        add     hl, de
        ld      (tc_ob), hl
        ld      a, (tc_y)
        and     0Fh
        add     a, a
        add     a, a
        add     a, a
        ld      (tc_ry), a
        ; the samples across
        ld      hl, (tc_step)
        srl     h
        rr      l
        ld      (tc_ax), hl
        xor     a
        ld      (tc_ax+2), a
        ld      hl, 0
        ld      (tc_x), hl
to_col:
        ld      hl, (tc_x)
        ld      de, (tc_w)
        or      a
        sbc     hl, de
        jr      nc, to_rowd
        ld      hl, (tc_ax+1)           ; source pixel ax >> 8
        ld      de, tc_rbuf
        add     hl, de
        ld      a, (hl)
        or      a
        jr      z, to_cn
        cp      15
        jr      z, to_cn
        ld      c, a
        ; pattern g = row's + x >> 4: page TC_PAT + g >> 6, byte (g & 63) * 128 + ...
        ld      hl, (tc_x)
        srl     h
        rr      l
        srl     h
        rr      l
        srl     h
        rr      l
        srl     h
        rr      l
        ld      de, (tc_ob)
        add     hl, de                  ; g
        ld      a, l
        and     3Fh
        ld      e, a
        ld      a, h                    ; page: g >> 6
        add     a, a
        add     a, a
        ld      b, a
        ld      a, l
        rlca
        rlca
        and     3
        or      b
        add     a, TC_PAT
        NREGA   50h
        xor     a
        srl     e
        rra
        ld      d, e
        ld      e, a                    ; DE = (g & 63) * 128
        ld      a, (tc_x)
        and     0Fh
        srl     a
        ld      hl, tc_ry
        add     a, (hl)
        ld      l, a
        ld      h, 0
        add     hl, de
        ld      a, (tc_x)
        and     1
        ld      a, c
        jr      nz, to_lo
        add     a, a
        add     a, a
        add     a, a
        add     a, a
to_lo:
        or      (hl)
        ld      (hl), a
to_cn:
        ld      hl, (tc_x)
        inc     hl
        ld      (tc_x), hl
        ld      hl, (tc_ax)
        ld      de, (tc_step)
        add     hl, de
        ld      (tc_ax), hl
        jr      nc, to_col
        ld      hl, tc_ax+2
        inc     (hl)
        jp      to_col
to_rowd:
        ld      hl, tc_y
        inc     (hl)
        ld      hl, (tc_ay)
        ld      de, (tc_step)
        add     hl, de
        ld      (tc_ay), hl
        jp      nc, to_row
        ld      hl, tc_ay+2
        inc     (hl)
        jp      to_row
to_end:
        ld      hl, (tc_pat)
        ld      de, (tc_tn)
        add     hl, de
        ld      (tc_pat), hl
        ret

; tc_hk: A = rows - 1 + 1 of frame B (0-4) of the picture (0: 256)
tc_hk:
        ld      a, b
        add     a, a
        ld      c, a
        add     a, a
        add     a, a
        add     a, c
        add     a, 3
        ld      e, a
        ld      d, 0
        ld      hl, (tc_fr)
        ld      a, (tc_fr+2)
        add     hl, de
        adc     a, 0
        call    c8
        inc     a
        ret

; tc_count: HL = samples (step / 2, + step ...) while sample >> 8 < HL
tc_count:
        ld      (tc_lim), hl
        ld      hl, (tc_step)
        srl     h
        rr      l
        ld      (tc_ax), hl
        xor     a
        ld      (tc_ax+2), a
        ld      hl, 0
        ld      (tc_x), hl
tcn_l:
        ld      hl, (tc_ax+1)
        ld      de, (tc_lim)
        or      a
        sbc     hl, de
        jr      nc, tcn_d
        ld      hl, (tc_x)
        inc     hl
        ld      (tc_x), hl
        ld      hl, (tc_ax)
        ld      de, (tc_step)
        add     hl, de
        ld      (tc_ax), hl
        jr      nc, tcn_l
        ld      hl, tc_ax+2
        inc     (hl)
        jr      tcn_l
tcn_d:
        ld      hl, (tc_x)
        ret

; tc_divide: HL = tc_div (24 bits) / A (16-bit result)
tc_divide:
        ld      c, a
        ld      hl, (tc_div)
        ld      a, (tc_div+2)
        ld      e, a                    ; E:H:L dividend
        xor     a                       ; remainder
        ld      b, 24
tdv_l:
        add     hl, hl
        rl      e
        rla
        jr      c, tdv_s
        cp      c
        jr      c, tdv_n
tdv_s:
        sub     c
        inc     l
tdv_n:
        djnz    tdv_l
        ret

; tc_decode: row B (the reader's row at sp_ra) into tc_rbuf, padded with 15 to wk
tc_decode:
        ld      a, b
        ld      (tc_dr), a
        ld      hl, (sp_ra)
        ld      a, (sp_ra+2)
        ld      (sp_wa), hl
        ld      (sp_wa+2), a
        ld      ix, tc_rbuf
        xor     a
        ld      (sp_j), a
td_w:
        ld      c, 3
td_b:
        push    bc
        call    sp_fbyte
        ld      (sp_lb), a
        ld      b, a
        rrca
        rrca
        rrca
        rrca
        and     0Fh
        ld      (ix+0), a
        ld      a, b
        and     0Fh
        ld      (ix+1), a
        inc     ix
        inc     ix
        pop     bc
        dec     c
        jp      p, td_b
        ld      a, (sp_lb)
        and     0F0h
        cp      0F0h
        jr      z, td_pad
        ld      hl, sp_j
        inc     (hl)
        ld      a, (hl)
        cp      64
        jr      z, td_pad
        ld      hl, (sp_wa)
        ld      a, (sp_wa+2)
        inc     hl
        ld      b, a
        ld      a, h
        or      l
        ld      a, b
        jr      nz, td_i
        inc     a
td_i:
        and     1
        ld      (sp_wa), hl
        ld      (sp_wa+2), a
        jr      td_w
td_pad:
        push    ix                      ; 15 to tc_rbuf + wk
        pop     de
        ld      hl, tc_rbuf
        ld      bc, (tc_wk)
        add     hl, bc
        or      a
        sbc     hl, de
        ret     c
        ret     z
        ld      b, h
        ld      c, l
td_p:
        ld      a, 15
        ld      (de), a
        inc     de
        dec     bc
        ld      a, b
        or      c
        jr      nz, td_p
        ret

tc_sizes    DB  0, 203, 161, 128, 102, 81, 64, 51, 40, 32, 25, 20
tc_np       DB  0
tc_p        DB  0
tc_i        DB  0
tc_tt       DB  0
tc_inc      DB  0
tc_f        DB  0
tc_h        DB  0
tc_nh       DB  0
tc_tw       DB  0
tc_th       DB  0
tc_cr       DB  0
tc_dr       DB  0
tc_y        DB  0
tc_ry       DB  0
tc_pat      DW  0
tc_tn       DW  0
tc_step     DW  0
tc_wk       DW  0
tc_w        DW  0
tc_x        DW  0
tc_lim      DW  0
tc_ob       DW  0
tc_fr       DS  3
tc_div      DS  3
tc_ax       DS  3
tc_ay       DS  3
tc_kmap     DS  32
tc_pics     DS  32*3
tc_rbuf     DS  520
