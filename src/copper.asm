; ---------------------------------------------------------------------------
; Next-Run copper road (prototype, branch copper-road).
;
; The road is not drawn each frame. Each Layer 2 buffer holds, once, NRR road rows
; (rows ROAD_R0..239): road ROM lines of increasing width, drawn KNUM/256 as wide as
; the arcade's so the widest fits in 320 (Layer 2 wraps at 320). Their pixels are the
; road classes 1-4 (0 = transparent). Every frame the copper picks, for each screen
; line, the row to show (Layer 2 Y scroll), its position (X scroll), its stripe colours
; (Layer 2 palette offset: blocks 4-7 hold the 4 stripe patterns) and the ground colour
; (the fallback colour, shown through the transparent pixels). A clip window hides the
; wrapped-round part when a road edge is off the screen.
;
; Above the road: the horizon is drawn as before, but into rows 17..BAND_BOT-1 with
; its bottom at BAND_BOT; one Y scroll value shows it above the road, and the sky is
; the fallback colour behind it (palette entry 0 is transparent). Row TROW (16) stays
; transparent for lines that show only a colour.
;
; Copper memory: the head (screen rows 33-255, lines 0-222) from instruction 0, NOOPs
; up to TAILI, the tail (rows 0-32, the end of the frame before) from TAILI. Uploaded
; by the interrupt at each flip, while the copper waits in the tail for line total-33.
; ---------------------------------------------------------------------------

COP_PG      EQU 129                     ; list (E000h), row map (F000h), spans (F100h)
CL_HEAD     EQU 0E000h
TAILI       EQU 850                     ; the tail's first instruction
CL_TAIL     EQU 0E000h + 2*TAILI
CL_LIMIT    EQU CL_TAIL - 40            ; the head stops here (the HUD row always fits)
RMAPJ       EQU 0F000h                  ; 256: road ROM line -> road row j
SPANS       EQU 0F100h                  ; NRR x 4: row j's road columns [sl, sr)
KINC        EQU 32768/KNUM              ; ROM x per row column, in 1/128ths
TROW        EQU 16
BAND_BOT    EQU 128
ROAD_R0     EQU 128
NRR         EQU 112
CT_GND      EQU 4400h                   ; this frame's ground colours (8-bit, 16)
CT_SKY      EQU 4410h                   ; and sky colours (64)
WAIT_H      EQU 0DAh                    ; WAIT byte 0: 80h + (horizontal 45 << 1): late in the
                                        ; blanking, so the line before is finished on the right

; ---------------------------------------------------------------------------
; cop_init: the frame's line count, the copper cleared and started, the road rows
cop_init:
        ld      hl, LSTATE_A            ; (the horizon still marks sky lines here)
        ld      (lstate), hl
        ld      hl, 0
        ld      (cl_max), hl
        ld      hl, 0
        ld      (ci_n), hl
ci_ln:
        call    cur_line                ; HL = the line now
        ex      de, hl
        ld      hl, (cl_max)
        or      a
        sbc     hl, de                  ; max - now
        jr      nc, ci_le
        ld      (cl_max), de            ; a new maximum
        jr      ci_nx
ci_le:
        ld      bc, 100
        sbc     hl, bc
        jr      nc, ci_wr               ; dropped by more than 100: a new frame
ci_nx:
        ld      hl, (ci_n)
        dec     hl
        ld      (ci_n), hl
        ld      a, h
        or      l
        jr      nz, ci_ln
        ld      hl, 311                 ; (not seen: 50Hz)
        ld      (cl_max), hl
ci_wr:
        ld      hl, (cl_max)
        inc     hl
        ld      (cop_tot), hl
        ; copper memory: all NOOPs, then run (mode 3: restart at each frame)
        NREG    62h, 0
        NREG    61h, 0
        ld      bc, 2048
ci_z:
        NREG    60h, 0
        dec     bc
        ld      a, b
        or      c
        jr      nz, ci_z
        call    cop_on
        ; fall into cop_rows

; cop_rows: road rows in both buffers, the row map and spans (page COP_PG in slot 7);
; the band rows (16 to BAND_BOT-1) emptied. Slots 6 and 7 kept.
cop_rows:
        ld      a, 56h
        call    nr_rd
        push    af
        ld      a, 57h
        call    nr_rd
        push    af
        call    cr_go
        pop     af
        NREGA   57h
        pop     af
        NREGA   56h
        ret
cr_go:
        ld      a, BAND_BOT
        ld      hl, cb_pa
        ld      (hl), a
        inc     hl
        ld      (hl), a
        inc     hl
        ld      (hl), a
        inc     hl
        ld      (hl), a
        ld      c, 0                    ; band rows: 32 columns of each of 10 pages
cr_bp:
        ld      a, c
        add     a, 2*L2_BANK_A
        NREGA   50h
        ld      a, c
        add     a, 2*L2_BANK_B
        NREGA   51h
        ld      h, 0
cr_bc:
        ld      l, TROW
        ld      b, BAND_BOT-TROW
cr_bz:
        ld      (hl), 0
        set     5, h
        ld      (hl), 0
        res     5, h
        inc     l
        djnz    cr_bz
        inc     h
        ld      a, h
        cp      32
        jr      nz, cr_bc
        inc     c
        ld      a, c
        cp      10
        jr      nz, cr_bp
        NREG    57h, COP_PG
        ; RMAPJ[R] = (R * (NRR-1) + 127) / 255
        ld      c, 0
cr_map:
        ld      d, c
        ld      e, NRR-1
        MULDE
        ld      hl, 127
        add     hl, de
        ld      e, h                    ; x / 255 = (x + (x >> 8) + 1) >> 8
        ld      d, 0
        add     hl, de
        inc     hl
        ld      e, c
        ld      d, RMAPJ/256
        ld      a, h
        ld      (de), a
        inc     c
        jr      nz, cr_map
        ; rows j = 0..NRR-1, road ROM line R_j = (j * 255 + 55) / 111
        xor     a
        ld      (rb_j), a
cr_row:
        ld      a, (rb_j)
        ld      e, a
        ld      d, 255
        MULDE
        ld      hl, NRR/2-1
        add     hl, de
        ld      de, NRR-1
        ld      c, 0
cr_div:
        or      a
        sbc     hl, de
        jr      c, cr_q
        inc     c
        jr      cr_div
cr_q:
        ; record of line C: page RUNS_PAGE + C >> 7 in slot 6, C000h + (C & 127) * 64
        ld      a, c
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
        pop     ix
        ld      hl, 320
        ld      (rb_sl), hl
        ld      (rb_sr), hl
        xor     a
        ld      (rb_k), a
        ld      hl, 0
        ld      (rb_col), hl
        ld      hl, 252*128 - 160*KINC + 64
        ld      (rb_xfp), hl
        ld      a, 0FFh
        ld      (rb_pg), a
cr_col:
        ld      hl, (rb_xfp)            ; ROM x = xfp >> 7
        add     hl, hl
        ld      l, h
        ld      h, 0
        rl      h
        ex      de, hl                  ; DE = ROM x
        ld      c, 0                    ; pixel
        ld      a, (ix+4)
        or      a
        jp      z, cr_put
        ld      l, (ix+0)
        ld      h, (ix+1)
        ex      de, hl
        call    cmps                    ; x < lo ?
        ex      de, hl
        jr      c, cr_put
        ld      hl, (rb_sl)             ; first column at or past lo
        ld      a, h
        dec     a
        jr      nz, cr_s1
        ld      a, l
        cp      40h
        jr      nz, cr_s1
        ld      hl, (rb_col)
        ld      (rb_sl), hl
cr_s1:
        ld      l, (ix+2)
        ld      h, (ix+3)
        ex      de, hl
        call    cmps                    ; x < hi ?
        ex      de, hl
        jr      c, cr_in
        ld      hl, (rb_sr)             ; first column at or past hi
        ld      a, h
        dec     a
        jr      nz, cr_put
        ld      a, l
        cp      40h
        jr      nz, cr_put
        ld      hl, (rb_col)
        ld      (rb_sr), hl
        jr      cr_put
cr_in:
        ; the run: k + 1 < n and x[k + 1] <= x: k + 1
        ld      a, (rb_k)
        inc     a
        cp      (ix+4)
        jr      nc, cr_v
        add     a, a
        add     a, 20
        push    ix
        pop     hl
        add     a, l
        ld      l, a
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a                    ; x[k + 1]
        ex      de, hl
        call    cmps                    ; x < x[k + 1] ?
        ex      de, hl
        jr      c, cr_v
        ld      hl, rb_k
        inc     (hl)
        jr      cr_in
cr_v:
        ld      a, (rb_k)
        add     a, 5
        push    ix
        pop     hl
        add     a, l
        ld      l, a
        ld      a, (hl)                 ; value -> class + 1 (0, 1, 2, 7 -> 1-4)
        ld      c, 1
        or      a
        jr      z, cr_put
        inc     c
        dec     a
        jr      z, cr_put
        inc     c
        dec     a
        jr      z, cr_put
        inc     c
        cp      5
        jr      z, cr_put
        ld      c, 0
cr_put:
        ; buffer A page 2 * L2_BANK_A + col >> 5 in slot 0, B's in slot 1
        ld      hl, (rb_col)
        ld      a, l
        and     0E0h
        or      h
        rlca
        rlca
        rlca                            ; col >> 5
        ld      b, a
        ld      a, (rb_pg)
        cp      b
        jr      z, cr_mp
        ld      a, b
        ld      (rb_pg), a
        add     a, 2*L2_BANK_A
        NREGA   50h
        ld      a, b
        add     a, 2*L2_BANK_B
        NREGA   51h
cr_mp:
        ld      a, l
        and     1Fh
        ld      h, a
        ld      a, (rb_j)
        add     a, ROAD_R0
        ld      l, a
        ld      (hl), c
        set     5, h
        ld      (hl), c
        ; next column
        ld      hl, (rb_xfp)
        ld      de, KINC
        add     hl, de
        ld      (rb_xfp), hl
        ld      hl, (rb_col)
        inc     hl
        ld      (rb_col), hl
        ld      de, 320
        or      a
        sbc     hl, de
        jp      nz, cr_col
        ; spans[j]: the road's columns [160 + k(lo - 252), 160 + k(hi - 252)), past the
        ; row's ends for the widest rows (the clip window then finds the screen's edge)
        ld      hl, 0
        ld      (rb_sl), hl
        ld      (rb_sr), hl
        ld      a, (ix+4)
        or      a
        jr      z, cr_sp
        ld      l, (ix+0)
        ld      h, (ix+1)
        call    cr_kx
        ld      (rb_sl), hl
        ld      l, (ix+2)
        ld      h, (ix+3)
        call    cr_kx
        ld      (rb_sr), hl
cr_sp:
        ld      a, (rb_j)
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        ld      de, SPANS
        add     hl, de
        ld      de, (rb_sl)
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      de, (rb_sr)
        ld      (hl), e
        inc     hl
        ld      (hl), d
        ld      hl, rb_j
        inc     (hl)
        ld      a, (hl)
        cp      NRR
        jp      nz, cr_row
        NREG    50h, 0FFh
        NREG    51h, 0FFh
        ret

cr_kx:                                  ; HL = 160 + k(HL - 252)
        ld      de, -252
        add     hl, de
        call    kmul
        ld      de, 160
        add     hl, de
        ret

; cur_line: HL = the video line now (NextReg 1Eh-1Fh)
cur_line:
        ld      bc, 243Bh
        ld      a, 1Eh
        out     (c), a
        inc     b
        in      a, (c)
        and     1
        ld      h, a
        dec     b
        ld      a, 1Fh
        out     (c), a
        inc     b
        in      l, (c)
        ret

; cop_on / cop_off: the copper running (the game) or stopped with plain Layer 2 (menus)
cop_on:
        NREG    61h, 0
        NREG    62h, 0C0h               ; mode 3 from instruction 0
        ret
cop_off:
        NREG    62h, 0
        NREG    16h, 0
        NREG    71h, 0
        NREG    17h, 0
        NREG    70h, 10h
        NREG    1Ch, 1
        NREG    18h, 0
        NREG    18h, 159
        NREG    4Ah, 0
        ret

; ---------------------------------------------------------------------------
; cop_isr: at a flip, the new picture's list into the copper (interrupts off)
cop_isr:
        ld      a, (cop_ready)
        or      a
        ret     z
        ld      a, 57h
        call    nr_rd
        push    af
        NREG    57h, COP_PG
        NREG    61h, 0
        NREG    62h, 0C0h               ; index 0 (the mode as it is)
        ld      bc, 243Bh
        ld      a, 60h
        out     (c), a
        inc     b
        ld      hl, CL_HEAD
        ld      a, (cl_hlen)
        call    ci_up
        ld      a, (cl_hprev)           ; the old head's rest: NOOPs
        ld      e, a
        ld      a, (cl_hlen)
        ld      (cl_hprev), a
        sub     e
        jr      nc, ci_t
        neg
        ld      d, a
ci_zb:
        ld      e, 16
ci_zw:
        DB      0EDh, 71h               ; out (c), 0
        dec     e
        jr      nz, ci_zw
        dec     d
        jr      nz, ci_zb
ci_t:
        NREG    61h, (2*TAILI) AND 0FFh
        NREG    62h, 0C0h + (2*TAILI)/256
        ld      bc, 243Bh
        ld      a, 60h
        out     (c), a
        inc     b
        ld      hl, CL_TAIL
        ld      a, (cl_tlen)
        call    ci_up
        pop     af
        NREGA   57h
        ret
ci_up:                                  ; A blocks of 16 bytes from HL (OUTINB)
        or      a
        ret     z
ci_b:
        REPT    16
        DB      0EDh, 90h
        ENDM
        dec     a
        jr      nz, ci_b
        ret

; ---------------------------------------------------------------------------
; cop_band: after the horizon (hz_draw): band rows it no longer covers made
; transparent in this buffer. cb_bya / cb_bn: the back layer's first arcade line and
; count (FFh: none drawn).
cb_none:
        ld      a, 0FFh
        ld      (cb_bya), a
cop_band:
        ld      a, (cb_bya)
        cp      0FFh
        ld      b, BAND_BOT
        ld      c, b
        jr      z, cb_s
        ld      hl, hb_adj+1
        add     a, (hl)
        ld      b, a                    ; top row
        ld      a, (cb_bn)
        add     a, b
        ld      c, a                    ; bottom row (exclusive)
cb_s:
        ld      hl, cb_pa
        ld      a, (back_bank)
        cp      L2_BANK_A
        jr      z, cb_b
        ld      hl, cb_pb
cb_b:
        ld      a, (hl)                 ; [old top, top) -> 0
        cp      b
        jr      nc, cb_1
        push    bc
        push    hl
        ld      c, a
        ld      a, b
        sub     c
        ld      b, a
        ld      a, c
        call    cb_fill
        pop     hl
        pop     bc
cb_1:
        ld      (hl), b
        inc     hl
        ld      a, c                    ; [bottom, old bottom) -> 0
        cp      (hl)
        jr      nc, cb_2
        push    hl
        ld      a, (hl)
        sub     c
        ld      b, a
        ld      a, c
        call    cb_fill
        pop     hl
cb_2:
        ld      (hl), c
        ret

; cb_fill: rows A.. (B of them) of the back buffer, all 320 columns, to 0 (blitter)
cb_fill:
        ld      e, a
        ld      a, 0DFh                 ; physical, 2D, fill
        out     (6Bh), a
        ld      a, 0Bh
        out     (6Bh), a
        ld      a, 0E3h                 ; row length: B bytes (rows of pixels)
        out     (6Bh), a
        ld      a, b
        out     (6Bh), a
        xor     a
        out     (6Bh), a
        ld      a, 0E7h                 ; rows: 320 columns
        out     (6Bh), a
        ld      a, 40h
        out     (6Bh), a
        ld      a, 1
        out     (6Bh), a
        ld      a, 0EFh                 ; port B stride 256
        out     (6Bh), a
        xor     a
        out     (6Bh), a
        inc     a
        out     (6Bh), a
        ld      a, 0F7h
        out     (6Bh), a
        xor     a
        out     (6Bh), a
        ld      hl, (dma_base)
        ld      a, 0DBh
        out     (6Bh), a
        ld      a, h
        out     (6Bh), a
        ld      a, 0ADh
        out     (6Bh), a
        ld      a, e
        out     (6Bh), a
        ld      a, l
        out     (6Bh), a
        ld      a, 0CFh
        out     (6Bh), a
        ld      a, 87h
        out     (6Bh), a
        ret

