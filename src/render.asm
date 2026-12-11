; ---------------------------------------------------------------------------
; Next-Run full-screen renderer: Layer 2 320x256, column-major memory.
; Arcade line y (0..223) is drawn on screen row y+16. Reference: tools/next_render.py
; ---------------------------------------------------------------------------

; render: draw all 224 arcade lines into the back buffer
render:
        ; per-frame values
        ld      hl, (road_width+2)
        ld      de, (car_x)
        push    hl
        ex      de, hl
        or      a
        sbc     hl, de
        ld      (co0), hl               ; car_x - w
        pop     de
        ld      hl, (car_x)
        add     hl, de
        ld      (co1), hl               ; car_x + w
        call    copy_colours
        NREG    56h, RUNS_PAGE          ; road line data at 0C000h-0FFFFh
        NREG    57h, RUNS_PAGE+1
        ld      a, (back_bank)
        add     a, a
        ld      (win_base), a
        ld      a, 0FFh
        ld      (win_cur), a
        ld      hl, LSTATE_A
        ld      a, (back_bank)
        cp      L2_BANK_A
        jr      z, rn_ls
        ld      hl, LSTATE_B
rn_ls:
        ld      (lstate), hl
        xor     a
        ld      (ry), a
rn_line:
        ld      a, (ry)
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
        jr      nz, rn_road
        ; sky line: draw only if this buffer doesn't already show sky here
        ld      hl, (lstate)
        ld      a, (ry)
        ld      e, a
        ld      d, 0
        add     hl, de
        ld      a, (hl)
        cp      1
        jr      z, rn_next
        ld      (hl), 1
        ld      hl, SKYIDX
        add     hl, de
        ld      a, (hl)
        add     a, 64
        ld      hl, 0
        ld      (seg_x0), hl
        ld      hl, 320
        call    emit
        jr      rn_next
rn_road:
        ld      (rsel), de
        ld      hl, (lstate)
        ld      a, (ry)
        ld      c, a
        ld      b, 0
        add     hl, bc
        ld      (hl), 0
        call    road_line
rn_next:
        ld      hl, ry
        inc     (hl)
        ld      a, (hl)
        cp      224
        jp      nz, rn_line
        NREG    50h, 0FFh
        NREG    51h, 0FFh
        ret

; copy the 512-byte colour slice for pos_fine & 31 into COLSLICE
copy_colours:
        ld      a, (pos_fine)
        and     1Fh
        ld      b, a
        srl     a
        srl     a
        srl     a
        srl     a
        add     a, COLOUR_PAGE
        NREGA   57h
        ld      a, b
        and     0Fh
        add     a, a                    ; *2 -> high byte of offset (*512)
        add     a, 0E0h
        ld      h, a
        ld      l, 0
        ld      de, COLSLICE
        ld      bc, 512
        ldir
        ret

; hscroll for road with car offset in DE: HL = h(sel)
;   h = (rx == 3210h ? 0 : (co * sel) >> 9) + (rx >> 6)
hscroll:
        push    de
        ld      hl, (rsel)
        add     hl, hl
        ld      bc, ROAD_X
        add     hl, bc
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
        ld      (hs_rx), hl
        pop     de
        ld      bc, 3210h
        or      a
        sbc     hl, bc
        ld      hl, 0
        jr      z, hs_add
        ld      bc, (rsel)
        call    smul16                  ; DE:HL = co * sel
        ; >> 9: bits 9..24
        ld      l, h
        ld      h, e
        ld      a, d                    ; now D:H:L = bits 8..31 as (A,H,L)
        sra     a
        rr      h
        rr      l
hs_add:
        ex      de, hl
        ld      hl, (hs_rx)
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        add     hl, de
        ret
hs_rx   DW      0

; road_line: draw arcade line (ry) for road ROM line select (rsel)
road_line:
        ; colour tables for this line
        ld      hl, (rsel)
        ld      de, COLSLICE
        add     hl, de
        ld      a, (hl)
        ld      b, a
        and     0F0h
        rrca
        rrca
        rrca
        rrca
        add     a, 32
        ld      (col0+3), a             ; exterior = ground
        ld      (col1+3), a
        ld      c, b
        ld      ix, col0
        ld      e, 1
        call    rl_cols
        ld      ix, col1
        ld      e, 9
        call    rl_cols
        ; line data: 0C000h + (sel >> 1) * 64
        ld      hl, (rsel)
        srl     h
        rr      l
        ld      h, l
        ld      l, 0
        srl     h
        rr      l
        srl     h
        rr      l                       ; * 64
        ld      de, 0C000h
        add     hl, de
        ld      (run_base), hl
        ld      a, (hl)
        ld      (rl_lo), a
        inc     hl
        ld      a, (hl)
        ld      (rl_lo+1), a
        inc     hl
        ld      a, (hl)
        ld      (rl_hi), a
        inc     hl
        ld      a, (hl)
        ld      (rl_hi+1), a
        inc     hl
        ld      a, (hl)
        ld      (rl_n), a
        ; hs for both roads, and each road's screen span [lo - hs, hi - hs)
        ld      de, (co0)
        call    hscroll
        ex      de, hl
        ld      hl, 005Ch
        or      a
        sbc     hl, de
        ld      (st0+5), hl
        ld      de, (co1)
        call    hscroll
        ex      de, hl
        ld      hl, 005Ch
        or      a
        sbc     hl, de
        ld      (st1+5), hl
        ld      hl, 0
        ld      (seg_x0), hl
        ld      a, (rl_n)
        or      a
        jp      z, rl_exterior          ; no road on this ROM line
        ; identical roads (spacing 0): road 0 has priority everywhere
        ld      hl, (st0+5)
        ld      de, (st1+5)
        or      a
        sbc     hl, de
        jr      nz, rl_two
        ld      ix, st0
        call    rl_span
        ld      (vis0), a
        xor     a
        ld      (vis1), a
        jr      rl_simple
rl_two:
        ld      ix, st0
        call    rl_span
        ld      (vis0), a
        ld      ix, st1
        call    rl_span
        ld      (vis1), a
        ld      b, a
        ld      a, (vis0)
        and     b
        jr      z, rl_simple
        ; both visible: overlap if road 0's end > road 1's start
        ld      hl, (st0+9)             ; end0
        ld      de, (st1+7)             ; start1
        ex      de, hl
        call    cmps                    ; start1 < end0 ?
        jp      c, rl_merge
rl_simple:
        ld      hl, 0
        ld      (seg_x0), hl
        ld      a, (vis0)
        or      a
        ld      ix, st0
        ld      iy, col0
        call    nz, rl_draw
        ld      a, (vis1)
        or      a
        ld      ix, st1
        ld      iy, col1
        call    nz, rl_draw
rl_exterior:
        ld      a, (col0+3)
        ld      hl, 320
        jp      emit

; rl_span: IX road state. start = lo - hs, end = hi - hs. A = 1 if it touches 0..319
rl_span:
        ld      e, (ix+5)
        ld      d, (ix+6)
        ld      hl, (rl_lo)
        or      a
        sbc     hl, de
        ld      (ix+7), l
        ld      (ix+8), h
        push    hl
        ld      hl, (rl_hi)
        or      a
        sbc     hl, de
        ld      (ix+9), l
        ld      (ix+10), h
        ; visible if end > 0 and start < 320
        dec     hl
        bit     7, h
        pop     hl
        jr      nz, rs_no
        ld      de, 320
        call    cmps
        jr      nc, rs_no
        ld      a, 1
        ret
rs_no:
        xor     a
        ret

; rl_draw: exterior up to the road's start, then its runs (adjacent runs of the same
; colour are filled together). IX road state, IY colour table.
rl_draw:
        ld      a, (col0+3)
        ld      l, (ix+7)
        ld      h, (ix+8)
        call    emit                    ; [x0, start)
        ld      l, (ix+5)
        ld      h, (ix+6)
        ld      (rd_hs), hl
        ld      hl, (run_base)
        ld      de, 5
        add     hl, de
        ld      (rd_vp), hl
        ld      de, 17
        add     hl, de
        ld      (rd_xp), hl             ; -> x[1]
        ld      hl, (rd_vp)
        call    rd_colour               ; C = colour of run 0
        ld      a, (rl_n)
rdw_loop:
        ld      (rd_cnt), a
        dec     a
        jr      z, rdw_last
        ld      b, c
        call    rd_colour               ; C = colour of the next run
        ld      a, c
        cp      b
        jr      nz, rdw_end
        ; same colour: just move past this boundary
        ld      hl, (rd_xp)
        inc     hl
        inc     hl
        ld      (rd_xp), hl
        ld      a, (rd_cnt)
        dec     a
        jr      rdw_loop
rdw_end:
        push    bc
        ld      hl, (rd_xp)
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      (rd_xp), hl
        ex      de, hl
        ld      de, (rd_hs)
        or      a
        sbc     hl, de
        pop     bc
        ld      a, b
        push    bc
        call    emit
        pop     bc
        ret     c                       ; line complete
        ld      a, (rd_cnt)
        dec     a
        jr      rdw_loop
rdw_last:
        ld      hl, (rl_hi)
        ld      de, (rd_hs)
        or      a
        sbc     hl, de
        ld      a, c
        jp      emit

; C = colour (via IY table) of the value at (rd_vp); rd_vp += 1
rd_colour:
        ld      hl, (rd_vp)
        ld      e, (hl)
        inc     hl
        ld      (rd_vp), hl
        ld      d, 0
        push    iy
        pop     hl
        add     hl, de
        ld      c, (hl)
        ret
rd_hs   DW      0
rd_cnt  DB      0

; emit: A = colour, HL = end x (signed). Fills [seg_x0, min(end, 320)).
; Carry set when the line is complete.
emit:
        ld      (seg_col), a
        ld      de, (seg_x0)
        or      a
        sbc     hl, de                  ; count (small values: no overflow)
        jr      z, em_no
        jp      m, em_no
        push    hl
        add     hl, de
        ld      bc, -321
        add     hl, bc                  ; carry if x0 + count >= 321
        pop     hl
        jr      nc, em_go
        ld      hl, 320
        or      a
        sbc     hl, de
        ld      b, h
        ld      c, l
        call    fill_run
        ld      (seg_x0), de
        scf
        ret
em_go:
        ld      b, h
        ld      c, l
        call    fill_run
        ld      (seg_x0), de
        ld      a, d                    ; exactly 320 = 0140h ?
        dec     a
        jr      nz, em_no
        ld      a, e
        cp      40h
        scf
        ret     z
em_no:
        or      a
        ret

; fill_run: DE = x (0..319), BC = count >= 1, colour seg_col, row (ry) + 16. DE += count.
fill_run:
        ld      a, e
        rlca
        rlca
        and     3
        bit     0, d
        jr      z, fr_w
        or      4
fr_w:
        ld      hl, win_cur
        cp      (hl)
        jr      z, fr_mapped
        ld      (hl), a
        add     a, a
        ld      hl, win_base
        add     a, (hl)
        NREGA   50h
        inc     a
        NREGA   51h
fr_mapped:
        ld      a, e
        and     3Fh
        ld      h, a                    ; column in window
        neg
        add     a, 64                   ; room (1..64)
        inc     b
        dec     b
        jr      nz, fr_n
        cp      c
        jr      c, fr_n
        ld      a, c
fr_n:
        ld      (cf_n), a
        add     a, e                    ; x += n
        ld      e, a
        jr      nc, fr_nc
        inc     d
fr_nc:
        ld      a, (cf_n)
        neg
        add     a, c                    ; count -= n
        ld      c, a
        jr      c, fr_nb
        dec     b
fr_nb:
        push    de
        push    bc
        ld      a, (ry)
        add     a, 16
        ld      l, a
        ld      a, (cf_n)
        add     a, a
        ld      e, a
        ld      d, 0
        push    hl
        ld      hl, cf_end
        or      a
        sbc     hl, de
        ld      (cf_jp+1), hl
        pop     hl
        ld      a, (seg_col)
        call    cf_jp
        pop     bc
        pop     de
        ld      a, b
        or      c
        jr      nz, fill_run
        ret

; ---------------------------------------------------------------------------
; rl_merge: both roads overlap on this line - per-run merge with road priority
rl_merge:
        ld      ix, st0
        call    rd_init
        ld      ix, st1
        call    rd_init
        ld      a, 0FFh                 ; no pending colour yet
        ld      (rm_col), a
        ld      hl, 0
        ld      (rm_x), hl
rm_loop:
        ld      hl, 320
        ld      de, (st0+3)
        call    cmps_de_hl
        ld      de, (st1+3)
        call    cmps_de_hl
        push    hl
        ld      a, (st0+2)
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      a, (st1+2)
        ld      c, a
        add     a, e
        ld      e, a
        ld      d, 0
        ld      hl, WHOTAB
        add     hl, de
        ld      a, (hl)
        or      a
        jr      z, rm_r0
        ld      hl, col1
        ld      e, c
        jr      rm_pick
rm_r0:
        ld      hl, col0
        ld      a, (st0+2)
        ld      e, a
rm_pick:
        ld      d, 0
        add     hl, de
        ld      a, (hl)                 ; colour of [x, nx)
        ld      hl, rm_col
        cp      (hl)
        jr      z, rm_same
        ; colour changes at x: flush the pending colour up to x
        ld      b, (hl)
        ld      (hl), a
        ld      hl, (rm_x)
        ld      a, b
        call    emit
rm_same:
        pop     de
        ld      (rm_x), de
        ld      hl, 320
        or      a
        sbc     hl, de
        jr      z, rm_flush
        ld      ix, st0
        call    rd_step
        ld      ix, st1
        call    rd_step
        jr      rm_loop

rm_flush:
        ld      a, (rm_col)
        ld      hl, 320
        jp      emit
rm_col  DB      0
rm_x    DW      0

; HL = min(HL, DE) signed
cmps_de_hl:
        call    cmps
        ret     c
        ex      de, hl
        ret

; colour table at IX for base E (1 = road 0, 9 = road 1), bits in C
rl_cols:
        ld      a, c
        and     1
        add     a, e
        ld      (ix+0), a
        ld      a, c
        srl     a
        and     1
        add     a, e
        add     a, 2
        ld      (ix+1), a
        ld      a, c
        srl     a
        srl     a
        and     1
        add     a, e
        add     a, 4
        ld      (ix+2), a
        ld      a, c
        srl     a
        srl     a
        srl     a
        and     1
        add     a, e
        add     a, 6
        ld      (ix+7), a
        ret

; road state at IX: +0 idx (byte), +2 p, +3 next (word), +5 hs, +7 start, +9 end
; boundaries: j < n: (x[j], value[j]); j = n: (hi, 3); after that none.
rd_init:
        ld      (ix+0), 0
        ld      (ix+2), 3
        call    rd_nextx
ri_loop:
        ld      l, (ix+3)
        ld      h, (ix+4)
        dec     hl
        bit     7, h
        ret     z                       ; next > 0
        call    rd_take
        jr      ri_loop

rd_step:
        ld      l, (ix+3)
        ld      h, (ix+4)
        or      a
        sbc     hl, de
        ret     nz
        ; fall into rd_take

rd_take:
        ld      a, (ix+0)
        ld      hl, rl_n
        cp      (hl)
        jr      c, rt_run
        jr      nz, rt_none
        ld      (ix+2), 3               ; the hi boundary: exterior from here
        jr      rt_adv
rt_run:
        ld      hl, (run_base)
        ld      e, a
        ld      d, 0
        add     hl, de
        ld      de, 5
        add     hl, de
        ld      a, (hl)
        ld      (ix+2), a
rt_adv:
        inc     (ix+0)
        ; fall into rd_nextx

; next = boundary x(idx) - hs, or 7FFFh past the hi boundary
rd_nextx:
        ld      a, (ix+0)
        ld      hl, rl_n
        cp      (hl)
        jr      c, rn_run
        jr      z, rn_hi
rt_none:
        ld      (ix+3), 0FFh
        ld      (ix+4), 7Fh
        ret
rn_hi:
        ld      hl, (rl_hi)
        jr      rn_sub
rn_run:
        ld      hl, (run_base)
        add     a, a
        add     a, 20
        ld      e, a
        ld      d, 0
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ex      de, hl
rn_sub:
        ld      e, (ix+5)
        ld      d, (ix+6)
        or      a
        sbc     hl, de
        ld      (ix+3), l
        ld      (ix+4), h
        ret

rl_lo   DW      0
rl_hi   DW      0
rl_n    DB      0
vis0    DB      0
vis1    DB      0
rd_vp   DW      0
rd_xp   DW      0

; ---------------------------------------------------------------------------
; colfill: B pixels (1..64) down the column direction: (hl) = a, h++
colfill:
        ex      af, af'
        ld      a, b
        ld      (cf_n), a
        add     a, a
        ld      e, a
        ld      d, 0
        push    hl
        ld      hl, cf_end
        or      a
        sbc     hl, de
        ld      (cf_jp+1), hl
        pop     hl
        ex      af, af'
cf_jp:
        jp      0
        REPT    64
        ld      (hl), a
        inc     h
        ENDM
cf_end:
        ret
cf_n    DB      0

; ---------------------------------------------------------------------------
co0       DW 0
co1       DW 0
rsel      DW 0
ry        DB 0
lstate    DW 0
seg_x0    DW 0
seg_x1    DW 0
seg_col   DB 0
win_base  DB 0
win_cur   DB 0
run_base  DW 0
col0      DS 8
col1      DS 8
st0       DS 11
st1       DS 11
