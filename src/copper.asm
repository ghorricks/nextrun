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
TAILI       EQU 820                     ; the tail's first instruction
CL_TAIL     EQU 0E000h + 2*TAILI
CL_LIMIT    EQU CL_TAIL - 40            ; the head stops here (the HUD row always fits)
RMAPJ       EQU 0F000h                  ; 256: road ROM line -> road row j
SPANS       EQU 0F100h                  ; NRR x 4: row j's road columns [sl, sr)
KINC        EQU 32768/KNUM              ; ROM x per row column, in 1/128ths
TROW        EQU 16
BAND_BOT    EQU 128
ROAD_R0     EQU 128
NRR         EQU 112
TM_PG       EQU 14                      ; tilemap: bank 7's first half (page 14), below the
                                        ; OS's workspace at DB00h: map at 0, tiles at 300h
TM_TROW     EQU 112                     ; tilemap pixel row 112-119: tile row 14, transparent
TM_MAXT     EQU 192                     ; tiles that fit before DB00h
TM_CHK      EQU 0D800h                  ; tile checksums (page COP_PG in slot 6)
CT_GND      EQU 4400h                   ; this frame's ground colours (8-bit, 16)
CT_SKY      EQU 4410h                   ; and sky colours (64)
WAIT_H      EQU 0DAh                    ; WAIT byte 0: 80h + (horizontal 45 << 1): late in the
                                        ; blanking, so the line before is finished on the right

; ---------------------------------------------------------------------------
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
        call    tm_build
        NREG    50h, 0FFh
        NREG    51h, 0FFh
        ret

; tm_build: road 1's tilemap from buffer A's road rows: 14 tile rows of 40, each 8x8
; tile kept once (checksum, then compared). Tile 0: empty. Page 14 in slot 7.
tm_build:
        NREG    56h, COP_PG
        NREG    57h, TM_PG
        NREG    6Eh, 80h                ; map: bank 7 + 0
        NREG    6Fh, 83h                ; tiles: bank 7 + 300h
        NREG    4Ch, 0                  ; pixel 0 transparent
        NREG    6Ch, 0
        NREG    2Fh, 0
        NREG    30h, 0
        NREG    31h, 0
        ld      hl, 0E000h              ; map and tile 0: zeros
        ld      de, 0E001h
        ld      bc, 300h + 32 - 1
        ld      (hl), 0
        ldir
        ld      hl, 0
        ld      (TM_CHK), hl
        ld      a, 1
        ld      (tb_nt), a
        xor     a
        ld      (tb_tr), a
tb_row:
        xor     a
        ld      (tb_cl), a
tb_col:
        ; the tile's pixels: columns 8c.., rows ROAD_R0 + 8t.. of buffer A (slot 0)
        ld      a, (tb_cl)
        rrca
        rrca
        and     3Fh                     ; (8c) >> 5 = c >> 2
        add     a, 2*L2_BANK_A
        NREGA   50h
        ld      a, (tb_cl)
        and     3
        add     a, a
        add     a, a
        add     a, a                    ; (8c) & 31
        ld      h, a
        ld      a, (tb_tr)
        add     a, a
        add     a, a
        add     a, a
        add     a, ROAD_R0
        ld      l, a
        ld      de, tb_buf
        ld      b, 8                    ; rows
tb_y:
        push    bc
        push    hl
        ld      b, 4                    ; pixel pairs
tb_x:
        ld      a, (hl)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        inc     h
        or      (hl)
        inc     h
        ld      (de), a
        inc     de
        djnz    tb_x
        pop     hl
        pop     bc
        inc     l
        djnz    tb_y
        ; checksum
        ld      hl, tb_buf
        ld      de, 0
        ld      b, 32
tb_ck:
        ld      a, e
        rlca
        xor     (hl)
        ld      e, a
        ld      a, d
        add     a, (hl)
        ld      d, a
        inc     hl
        djnz    tb_ck
        ld      (tb_sum), de
        ; look for it
        ld      c, 0
tb_f:
        ld      a, (tb_nt)
        cp      c
        jr      z, tb_new
        ld      l, c
        ld      h, 0
        add     hl, hl
        ld      de, TM_CHK
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      hl, (tb_sum)
        or      a
        sbc     hl, de
        jr      nz, tb_fn
        call    tm_addr                 ; same sum: compare
        ld      de, tb_buf
        ld      b, 32
tb_cmp:
        ld      a, (de)
        cp      (hl)
        jr      nz, tb_fn
        inc     hl
        inc     de
        djnz    tb_cmp
        ld      a, c
        jr      tb_put
tb_fn:
        inc     c
        jr      tb_f
tb_new:
        xor     a
        ld      a, (tb_nt)
        cp      TM_MAXT
        ld      a, 0
        jr      nc, tb_put              ; (no room: empty)
        ld      a, c
        inc     a
        ld      (tb_nt), a
        ld      l, c
        ld      h, 0
        add     hl, hl
        ld      de, TM_CHK
        add     hl, de
        ld      de, (tb_sum)
        ld      (hl), e
        inc     hl
        ld      (hl), d
        call    tm_addr
        ex      de, hl
        ld      hl, tb_buf
        ld      bc, 32
        ldir
        ld      a, (tb_nt)
        dec     a
tb_put:
        ld      e, a                    ; map[t * 40 + c]
        ld      a, (tb_tr)
        ld      d, a
        push    de
        ld      e, 40
        MULDE
        ld      a, (tb_cl)
        add     a, e
        ld      l, a
        ld      a, d
        adc     a, 0E0h
        ld      h, a
        pop     de
        ld      (hl), e
        ld      hl, tb_cl
        inc     (hl)
        ld      a, (hl)
        cp      40
        jp      nz, tb_col
        ld      hl, tb_tr
        inc     (hl)
        ld      a, (hl)
        cp      NRR/8
        jp      nz, tb_row
        ret
tm_addr:                                ; HL = tile C's address (E300h + 32C)
        ld      l, c
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, 0E300h
        add     hl, de
        ret
tb_nt        DB  0
tb_tr        DB  0
tb_cl        DB  0
tb_sum      DW  0
tb_buf      DS  32

cr_kx:                                  ; HL = 160 + k(HL - 252)
        ld      de, -252
        add     hl, de
        call    kmul
        ld      de, 160
        add     hl, de
        ret

; tp_lum: A = R + G + B of the 8-bit colour A (B doubled)
tp_lum:
        ld      b, a
        rlca
        rlca
        rlca
        and     7
        ld      c, a
        ld      a, b
        rrca
        rrca
        and     7
        add     a, c
        ld      c, a
        ld      a, b
        and     3
        add     a, a
        add     a, c
        ret

; tm_pal: the tilemap palette (cop_frame; TR_CUR in slot 7, interrupts off)
tm_pal:
        ; the bands' colour (31): the road's darker surface colour (entries 1, 2)
        ld      a, (0E002h)
        call    tp_lum
        ld      d, a
        ld      a, (0E004h)
        call    tp_lum
        ld      hl, 0E002h
        cp      d
        jr      nc, tp_d
        ld      hl, 0E004h
tp_d:
        NREG    40h, BAND
        ld      a, (hl)
        ld      (bot_col), a
        NREGA   44h
        inc     hl
        ld      a, (hl)
        NREGA   44h
        ; tilemap palette: road 1's colours (entries 9-16) for the 4 patterns at 16v + 1
        NREG    43h, 30h
        xor     a
        ld      (cf_ix), a
        ld      hl, vpat
cf_tbk:
        ld      a, (cf_ix)
        inc     a
        NREGA   40h
        ld      c, (hl)
        push    hl
        ld      b, 0
cf_tcl:
        ld      a, c
        and     1
        add     a, b
        add     a, b
        add     a, 9                    ; entry 9 + 2k + bit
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
        jr      nz, cf_tcl
        pop     hl
        inc     hl
        ld      a, (cf_ix)
        add     a, 16
        ld      (cf_ix), a
        cp      64
        jr      nz, cf_tbk
        ret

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
        ld      hl, des                 ; nothing changed: nothing to write
        ld      de, cur
        ld      b, 13
em_q:
        ld      a, (de)
        cp      (hl)
        jr      nz, em_ch
        inc     hl
        inc     de
        djnz    em_q
        ret
em_ch:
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
        cp      9
        jr      nz, em_lp
        ld      hl, des+9
        ld      de, cur+9
        ld      bc, 0118h               ; Layer 2: clip reset bit 0, register 18h
        call    em_clip
        ld      hl, des+11
        ld      de, cur+11
        ld      bc, 081Bh               ; tilemap: bit 3, register 1Bh
em_clip:
        ld      a, (de)
        cp      (hl)
        jr      nz, ec_ch
        inc     hl
        inc     de
        ld      a, (de)
        cp      (hl)
        ret     z
        dec     hl
        dec     de
ec_ch:
        push    bc
        ldi                             ; cur = des
        ldi
        pop     bc
        dec     hl
        dec     hl
        call    em_wait
        ld      a, 1Ch
        call    em_put
        ld      a, b
        call    em_put
        ld      a, c
        call    em_put
        ld      a, (hl)
        call    em_put
        inc     hl
        ld      a, c
        call    em_put
        ld      a, (hl)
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


; ---------------------------------------------------------------------------
; stripe patterns of palette blocks 4-7, and each pattern's block (nearest)
vpat        DB  0, 12, 15, 3
vmap        DB  0, 0, 0, 3, 0, 0, 0, 2, 0, 0, 0, 2, 1, 1, 1, 2
em_regs     DB  17h, 16h, 71h, 70h, 4Ah, 31h, 30h, 2Fh, 6Ch
cop_ready   DB  0
bot_col     DB  1                       ; the bands' colour (8-bit): the bottom border
cf_sdef     DB  0                       ; cur holds a sky row's state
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
des         DS  13                      ; (fields: do_row)
cur         DS  13
o_vis       DB  0
dr_l0       DW  0
dr_r0       DW  0
dr_v0       DB  0
o_y         DB  0                       ; dr_one's results
o_x         DW  0
o_c         DB  0, 0
cf_show0    DB  1
cf_show1    DB  0
cf_par0     DW  0                       ; road 0: co, mirrored, rows from, transparent row
            DB  0, ROAD_R0, TROW
cf_par1     DW  0                       ; road 1 (the tilemap)
            DB  0, 0, TM_TROW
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
