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
        call    il_copy                 ; interlaced: last frame's road into this buffer
        call    dma_frame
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
        call    em_row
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
        ld      a, (il_on)              ; interlaced: only this frame's field
        or      a
        jr      z, rn_draw
        ld      a, (field)
        xor     c
        rra
        jr      c, rn_next
rn_draw:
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

; stripe_phase: the colour slice (road markings and ground bands) follows the road
; position, sped up with the car: x1 at rest to x2 at top speed (294), at most 12 of
; the 32-step cycle per frame so it can't strobe. A = slice 0-31.
stripe_phase:
        ld      a, (pos_fine)
        ld      hl, sp_last
        ld      b, (hl)
        ld      (hl), a
        sub     b                       ; d: steps moved since the last frame
        cp      40
        jr      c, sp_d
        xor     a                       ; (a jump: new stage)
sp_d:
        ld      c, a
        ld      d, a
        ld      a, (speed)
        ld      e, a
        MULDE                           ; d * (speed & 255)
        ld      a, (speed+1)
        or      a
        jr      z, sp_lo
        ld      a, d
        add     a, c                    ; + d * 256
        ld      d, a
sp_lo:
        ex      de, hl                  ; d * speed (<= 40 * 294)
        ld      d, h
        ld      e, l
        add     hl, hl
        add     hl, hl
        add     hl, hl
        or      a
        sbc     hl, de                  ; * 7
        ld      a, h
        rrca
        rrca
        rrca
        and     1Fh                     ; >> 11: about d * speed / 294
        add     a, c
        cp      13
        jr      c, sp_cap
        ld      a, 12
sp_cap:
        ld      hl, sp_ph
        add     a, (hl)
        ld      (hl), a
        and     1Fh
        ret
sp_last DB      0
sp_ph   DB      0

; copy the 512-byte colour slice (stripe_phase) into COLSLICE
copy_colours:
        call    stripe_phase            ; A = colour slice 0-31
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
        ld      a, b                    ; stripe pattern -> image variant (FFh: none)
        and     0Fh
        ld      e, 0
        jr      z, rv_ok
        inc     e
        cp      12
        jr      z, rv_ok
        inc     e
        cp      15
        jr      z, rv_ok
        ld      e, 0FFh
rv_ok:
        ld      a, e
        ld      (rl_var), a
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
        ld      a, (img_ok)             ; blitter images: the whole line in 2-3 transfers
        or      a
        jr      z, rl_slow
        ld      a, (rl_var)
        inc     a
        jp      nz, rl_fast
rl_slow:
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
; colour are filled together). IX road state, IY colour table (col0 / col1 in COLTAB).
rl_draw:
        ld      a, (col0+3)
        ld      l, (ix+7)
        ld      h, (ix+8)
        call    emit                    ; [x0, start)
        ld      l, (ix+5)
        ld      h, (ix+6)
        ld      (rdw_hs+1), hl
        push    iy
        pop     hl
        ld      a, l
        ld      (rdw_t0+1), a
        ld      (rdw_t1+1), a
        ld      hl, (run_base)
        ld      de, 5
        add     hl, de
        ex      de, hl                  ; DE -> value of run 0
        ld      a, (de)
rdw_t0:
        add     a, 0
        ld      l, a
        ld      h, COLTAB / 256
        ld      c, (hl)                 ; colour of the current run
        ld      a, (rl_n)
        ld      b, a
rdw_loop:
        dec     b
        jr      z, rdw_last
        inc     de                      ; next run's value
        ld      a, (de)
rdw_t1:
        add     a, 0
        ld      l, a
        ld      a, (hl)
        cp      c
        jr      z, rdw_loop             ; same colour: carry on
        push    af
        push    bc
        push    de
        ld      a, e                    ; its start x is at (DE & FFC0h) + 20 + 2k
        and     3Fh
        add     a, a
        add     a, 10
        ld      l, a
        ld      a, e
        and     0C0h
        or      l
        ld      l, a
        ld      h, d
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
rdw_hs:
        ld      de, 0
        or      a
        sbc     hl, de
        ld      a, c
        call    emit
        pop     de
        pop     bc
        jr      c, rdw_full
        pop     af
        ld      c, a
        ld      h, COLTAB / 256
        jr      rdw_loop
rdw_full:
        pop     af
        scf
        ret                             ; line complete
rdw_last:
        ld      hl, (rl_hi)
        ld      de, (rdw_hs+1)
        or      a
        sbc     hl, de
        ld      a, c
        jp      emit


; emit: A = colour, HL = end x (signed). Fills [seg_x0, min(end, 320)) on row (ry) + 16
; (em_row, set per line). Carry set when the line is complete. Splits at the 64-column
; windows mapped in slots 0-1 and jumps into the unrolled column fill (cf_block).
emit:
        ld      (em_c1+1), a
        ld      (em_c2+1), a
        ld      de, (seg_x0)
        or      a
        sbc     hl, de                  ; count
        jp      z, em_no
        jp      m, em_no
        ld      b, h
        ld      c, l
        add     hl, de                  ; end
        ld      a, h
        or      a
        jr      z, em_go                ; end < 256
        dec     a
        jr      nz, em_clamp            ; end >= 512
        ld      a, l
        cp      41h
        jr      c, em_go                ; end <= 320
em_clamp:
        ld      hl, 320
        or      a
        sbc     hl, de
        ld      b, h
        ld      c, l
        ld      a, (dma_ok)                 ; long runs go to the blitter
        or      a
        jr      z, em_go
        ld      a, b
        or      a
        jp      nz, em_dma
        ld      a, c
        cp      DMA_MIN
        jp      nc, em_dma
em_go:                                  ; DE = x, BC = count >= 1
        ld      a, e
        rlca
        rlca
        and     3
        bit     0, d
        jr      z, em_w
        or      4
em_w:
        ld      hl, win_cur
        cp      (hl)
        jr      nz, em_map
em_mapped:
        ld      a, e
        and     3Fh
        ld      h, a                    ; column within the window
        neg
        add     a, 64                   ; room 1..64
        inc     b
        dec     b
        jr      nz, em_part
        cp      c
        jr      nc, em_last
em_part:                                ; fill to the end of this window and go on
        ld      l, a
        add     a, e
        ld      e, a
        jr      nc, em_p1
        inc     d
em_p1:
        ld      a, c
        sub     l
        ld      c, a
        jr      nc, em_p2
        dec     b
em_p2:
        ld      a, l
        add     a, a
        cpl
        add     a, (cf_end AND 0FFh) + 1
        ld      (em_j1+1), a
em_r1:
        ld      l, 0
em_c1:
        ld      a, 0
em_j1:
        call    cf_end
        jr      em_go
em_last:                                ; the rest fits in this window
        ld      a, c
        add     a, e
        ld      e, a
        jr      nc, em_l1
        inc     d
em_l1:
        ld      (seg_x0), de
        ld      a, c
        add     a, a
        cpl
        add     a, (cf_end AND 0FFh) + 1
        ld      (em_j2+1), a
em_r2:
        ld      l, 0
em_c2:
        ld      a, 0
em_j2:
        call    cf_end
em_end:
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
em_map:
        ld      (hl), a
        add     a, a
        ld      hl, win_base
        add     a, (hl)
        NREGA   50h
        inc     a
        NREGA   51h
        jr      em_mapped

; em_row: set the fill row for arcade line A
em_row:
        add     a, 16
        ld      (em_r1+1), a
        ld      (em_r2+1), a
        ld      (ed_row+1), a
        ret

; em_dma: fill BC pixels from x = DE with the zxnDDMA (2D fill, one byte a row, port B
; stride 256, physical address of the back buffer + x * 256 + row)
DMA_MIN     EQU 24
em_dma:
        ld      a, 0DFh                 ; physical, 2D, fill (another mode may be set)
        out     (6Bh), a
        ld      a, 0Bh
        out     (6Bh), a
        ld      hl, (dma_base)
        add     hl, de                  ; H = address bits 23:16, L = bits 15:8
        ld      a, 0E7h                 ; rows = count
        out     (6Bh), a
        ld      a, c
        out     (6Bh), a
        ld      a, b
        out     (6Bh), a
        ld      a, 0F7h                 ; fill value
        out     (6Bh), a
        ld      a, (em_c1+1)
        out     (6Bh), a
        ld      a, 0DBh                 ; port B bits 23:16
        out     (6Bh), a
        ld      a, h
        out     (6Bh), a
        ld      a, 0ADh                 ; WR4: continuous, port B address
        out     (6Bh), a
ed_row:
        ld      a, 0
        out     (6Bh), a
        ld      a, l
        out     (6Bh), a
        ld      a, 0CFh                 ; load
        out     (6Bh), a
        ld      a, 87h                  ; go (the CPU waits until it is done)
        out     (6Bh), a
        ex      de, hl
        add     hl, bc
        ex      de, hl
        ld      (seg_x0), de
        jp      em_end

; il_copy: when interlacing, flip the field and copy rows (first road line + 16)..239 of
; every column from the shown buffer into the back buffer in one 2D blitter transfer;
; the back buffer's sky state for those lines is cleared (they now hold copied pixels)
il_copy:
        xor     a
        ld      (il_on), a
        ld      a, (interlace)
        or      a
        ret     z
        ld      a, (field)
        xor     1
        ld      (field), a
        ; first road line
        ld      hl, LINE_SEL
        ld      b, 0
ic_find:
        ld      a, (hl)
        inc     hl
        and     (hl)
        inc     hl
        inc     a
        jr      nz, ic_found
        inc     b
        ld      a, b
        cp      224
        jr      c, ic_find
        ret                             ; all sky: draw normally
ic_found:
        ld      a, b
        ld      (ic_first), a
        ld      a, 1
        ld      (il_on), a
        ; sky state of the copied lines: unknown
        ld      hl, (lstate)
        ld      e, b
        ld      d, 0
        add     hl, de
        ld      a, 224
        sub     b
        ld      b, a
ic_clr:
        ld      (hl), 0
        inc     hl
        djnz    ic_clr
        ; source: the shown buffer (the other bank)
        ld      a, (back_bank)
        cp      L2_BANK_A
        ld      a, L2_BANK_B
        jr      z, ic_src
        ld      a, L2_BANK_A
ic_src:
        call    l2_phys                 ; HL = (40000h + bank * 4000h) >> 8
        ld      (ic_a), hl
        ld      a, (back_bank)
        call    l2_phys
        ld      (ic_b), hl
        ld      a, (ic_first)
        add     a, 16
        ld      (ic_row), a             ; first screen row
        ld      b, a
        ld      a, 240
        sub     b
        ld      (ic_len), a             ; bytes per column
        ld      hl, ic_seq1
        ld      bc, ic_seq1_len * 256 + 6Bh
        otir
        ld      a, (ic_a+1)             ; port A bits 23:16
        out     (6Bh), a
        ld      a, 0DBh
        out     (6Bh), a
        ld      a, (ic_b+1)             ; port B bits 23:16
        out     (6Bh), a
        ld      a, 0E3h                 ; row length (bytes per column)
        out     (6Bh), a
        ld      a, (ic_len)
        out     (6Bh), a
        xor     a
        out     (6Bh), a
        ld      hl, ic_seq2
        ld      bc, ic_seq2_len * 256 + 6Bh
        otir
        ld      a, (ic_row)             ; WR0: A -> B, port A address
        out     (6Bh), a
        ld      a, (ic_a)
        out     (6Bh), a
        ld      a, 14h                  ; WR1, WR2: memory, incrementing
        out     (6Bh), a
        ld      a, 10h
        out     (6Bh), a
        ld      a, 0ADh                 ; WR4: continuous, port B address
        out     (6Bh), a
        ld      a, (ic_row)
        out     (6Bh), a
        ld      a, (ic_b)
        out     (6Bh), a
        ld      hl, ic_seq3
        ld      bc, ic_seq3_len * 256 + 6Bh
        otir
        ret
ic_seq1:
        DB      83h, 0C3h               ; stop, reset
        DB      0DFh, 03h               ; physical, 2D (copy)
        DB      0D7h                    ; port A bits 23:16 follow
ic_seq1_len EQU $ - ic_seq1
ic_seq2:
        DB      0E7h, 40h, 01h          ; 320 columns
        DB      0EBh, 0, 1              ; strides 256
        DB      0EFh, 0, 1
        DB      1Dh                     ; WR0 with port A address follows
ic_seq2_len EQU $ - ic_seq2
ic_seq3:
        DB      82h, 0CFh, 87h          ; stop at end, load, go
ic_seq3_len EQU $ - ic_seq3
ic_a    DW      0
ic_b    DW      0
ic_row  DB      0
ic_len  DB      0
ic_first DB     0
il_on   DB      0

; l2_phys: HL = (40000h + A * 4000h) >> 8 for Layer 2 bank A
l2_phys:
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, 0400h
        add     hl, de
        ret

; dma_frame: DMA ready for 2D fills into this frame's back buffer
dma_frame:
        ld      a, (dma_ok)
        or      a
        ret     z
        ld      a, (back_bank)          ; (40000h + bank * 4000h) >> 8
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl                  ; bank * 40h
        ld      de, 0400h
        add     hl, de
        ld      (dma_base), hl
        ld      hl, dma_setup
        ld      b, dma_setup_len
        ld      c, 6Bh
        otir
        ret
dma_setup:
        DB      83h, 0C3h               ; stop, reset
        DB      05h                     ; WR0: A -> B
        DB      54h, 02h                ; WR1: memory, incrementing, 2-cycle timing
        DB      50h, 02h                ; WR2: the same
        DB      82h                     ; WR5: stop at the end
        DB      0DFh, 0Bh               ; physical, 2D, fill
        DB      0E3h, 1, 0              ; row length 1
        DB      0EFh, 0, 1              ; port B stride 256 (next column)
        DB      0EBh, 1, 0              ; port A stride 1 (image copies)
        DB      0F3h, 0                 ; transparent colour 0 (image copies)
dma_setup_len EQU $ - dma_setup
dma_base    DW 0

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
st0       DS 11
st1       DS 11
