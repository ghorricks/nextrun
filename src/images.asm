; ---------------------------------------------------------------------------
; Next-Run: road line images for the blitter renderer.
;
; Every road ROM line (256) is expanded once, at start-up, into a strip of palette
; indices covering its road part [lo, hi): road 0's colour numbering (1-8), exterior
; = 0 (transparent for the blitter). There are 3 strips per line, one for each stripe
; pattern the game uses (colour bits 0, 12 and 15). Each pattern's strips sit in their
; own 64K block: pages 49-56, 57-64, 65-72 (physical A2000h + variant * 10000h).
; IMGOFF[line] is the strip's offset within a block (the same for all 3).
;
; A road line is then drawn by the blitter: fill the whole line with the exterior
; colour, then a transparent copy of each visible road's strip.
; ---------------------------------------------------------------------------

IMG_PAGE0   EQU 49
IMG_PHYS    EQU 0Ah                     ; bits 23:16 of A2000h (page 49: 40000h + 49 * 2000h)

img_bits    DB 0, 12, 15                ; colour bits of variants 0, 1, 2

; build_images: needs the road line data (pages 44-45) and the blitter
build_images:
        ld      a, (dma_ok)
        or      a
        ret     z
        xor     a
        ld      (bi_var), a
bi_var_l:
        ; colour of each road ROM value for this variant (0, 1, 2, 7 -> class 0-3; 3 exterior)
        ld      a, (bi_var)
        ld      e, a
        ld      d, 0
        ld      hl, img_bits
        add     hl, de
        ld      c, (hl)                 ; bits
        ld      hl, bi_cmap
        ld      b, 8
bi_clr:
        ld      (hl), 0
        inc     hl
        djnz    bi_clr
        ld      a, c
        and     1
        add     a, 1
        ld      (bi_cmap+0), a
        ld      a, c
        rrca
        and     1
        add     a, 3
        ld      (bi_cmap+1), a
        ld      a, c
        rrca
        rrca
        and     1
        add     a, 5
        ld      (bi_cmap+2), a
        ld      a, c
        rrca
        rrca
        rrca
        and     1
        add     a, 7
        ld      (bi_cmap+7), a
        ; output: page 49 + variant * 8 in slot 7
        ld      a, (bi_var)
        add     a, a
        add     a, a
        add     a, a
        add     a, IMG_PAGE0
        ld      (bi_page), a
        NREGA   57h
        ld      hl, 0E000h
        ld      (bi_ptr), hl
        ld      hl, 0
        ld      (bi_off), hl
        xor     a
        ld      (bi_line), a
bi_line_l:
        ; IMGOFF[line] = offset (written for variant 0; the same for all)
        ld      a, (bi_line)
        ld      l, a
        ld      h, 0
        add     hl, hl
        ld      de, IMGOFF
        add     hl, de
        ld      de, (bi_off)
        ld      (hl), e
        inc     hl
        ld      (hl), d
        ; record: RUNS_PAGE + line >> 7 in slot 6, at C000h + (line & 127) * 64
        ld      a, (bi_line)
        rlca
        and     1
        add     a, RUNS_PAGE
        NREGA   56h
        ld      a, (bi_line)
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
        pop     ix                      ; IX = record
        ld      a, (ix+4)               ; runs
        or      a
        jr      z, bi_next
        ld      b, a
        ld      c, 0                    ; run k
bi_run:
        ; count = (k + 1 < n ? x[k + 1] : hi) - x[k]
        push    bc
        ld      a, c
        add     a, a
        add     a, 20
        ld      e, a
        ld      d, 0
        push    ix
        pop     hl
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; x[k]
        inc     hl
        dec     b
        jr      z, bi_last
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a                    ; x[k + 1]
        jr      bi_cnt
bi_last:
        ld      l, (ix+2)
        ld      h, (ix+3)               ; hi
bi_cnt:
        or      a
        sbc     hl, de                  ; count
        push    hl
        ld      a, c                    ; value -> colour
        add     a, 5
        ld      e, a
        ld      d, 0
        push    ix
        pop     hl
        add     hl, de
        ld      a, (hl)
        and     7
        ld      e, a
        ld      hl, bi_cmap
        add     hl, de
        ld      a, (hl)
        pop     bc                      ; count
        ld      hl, (bi_ptr)
bi_put:
        ld      (hl), a
        inc     hl
        ld      e, a
        ld      a, h
        or      a
        ld      a, e
        jr      nz, bi_pn
        ld      h, 0E0h                 ; next page
        push    af
        ld      a, (bi_page)
        inc     a
        ld      (bi_page), a
        NREGA   57h
        pop     af
bi_pn:
        dec     bc
        ld      e, a
        ld      a, b
        or      c
        ld      a, e
        jr      nz, bi_put
        ld      (bi_ptr), hl
        pop     bc
        inc     c
        dec     b
        jr      nz, bi_run
        ; offset += hi - lo
        ld      l, (ix+2)
        ld      h, (ix+3)
        ld      e, (ix+0)
        ld      d, (ix+1)
        or      a
        sbc     hl, de
        ld      de, (bi_off)
        add     hl, de
        ld      (bi_off), hl
bi_next:
        ld      hl, bi_line
        inc     (hl)
        jp      nz, bi_line_l
        ld      hl, bi_var
        inc     (hl)
        ld      a, (hl)
        cp      3
        jp      nz, bi_var_l
        ld      a, 1
        ld      (img_ok), a
        ret

bi_var      DB 0
bi_line     DB 0
bi_page     DB 0
bi_ptr      DW 0
bi_off      DW 0
bi_cmap     DS 8

; ---------------------------------------------------------------------------
; rl_fast: draw the current line (both roads apart or identical) with the blitter:
; exterior up to road 0, road 0's strip, exterior up to road 1, road 1's strip, exterior
; to the end. Every pixel written once (the strips hold no exterior: checked when built).
; In: rl_var (0-2), vis0 / vis1, st0 / st1 spans, rsel, em_row's row.
rl_fast:
        ld      hl, (rsel)              ; strip offset of this ROM line
        srl     h
        rr      l
        add     hl, hl
        ld      de, IMGOFF
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      (rf_off), de
        ld      hl, 0
        ld      (rf_x), hl
        ld      a, (vis0)
        or      a
        ld      ix, st0
        call    nz, rf_road
        ld      a, (vis1)
        or      a
        ld      ix, st1
        call    nz, rf_road
        ld      hl, 320
        jp      rf_fill_to
rf_off  DW      0
rf_x    DW      0

; rf_road: road IX: exterior from rf_x to its visible start, then its strip
rf_road:
        ld      l, (ix+7)
        ld      h, (ix+8)               ; start
        ld      (ic_start), hl
        ld      de, (rf_x)              ; visible start = max(start, rf_x)
        call    cmps                    ; start < rf_x ?
        jr      nc, rr_s
        ex      de, hl
rr_s:
        ld      (ic_cs), hl
        ld      l, (ix+9)
        ld      h, (ix+10)              ; end
        ld      de, 320
        call    cmps                    ; end < 320 ?
        jr      c, rr_e
        ex      de, hl
rr_e:
        ld      (ic_ce), hl
        ld      de, (ic_cs)
        call    cmps                    ; end < start: nothing visible
        ret     c
        or      a
        sbc     hl, de
        ret     z
        ld      (ic_n), hl
        ex      de, hl                  ; HL = visible start
        call    rf_fill_to              ; exterior up to it
        call    img_copy
        ld      hl, (ic_ce)
        ld      (rf_x), hl
        ret

; rf_fill_to: exterior colour over [rf_x, HL); rf_x = HL
rf_fill_to:
        ld      de, (rf_x)
        ld      (rf_x), hl
        or      a
        sbc     hl, de                  ; count
        ret     z
        ret     c
        ld      b, h
        ld      c, l
        ld      hl, (dma_base)
        add     hl, de                  ; H = bits 23:16, L = bits 15:8 of the column
        ld      a, 0DFh                 ; physical, 2D, fill
        out     (6Bh), a
        ld      a, 0Bh
        out     (6Bh), a
        ld      a, 0F7h
        out     (6Bh), a
        ld      a, (col0+3)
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

; img_copy: copy ic_n strip bytes, from strip byte (ic_cs - ic_start), to column ic_cs
img_copy:
        ld      hl, (ic_cs)
        ld      de, (ic_start)
        or      a
        sbc     hl, de                  ; skip
        ld      de, (rf_off)
        add     hl, de
        ld      de, 2000h
        add     hl, de
        ld      a, (rl_var)
        adc     a, IMG_PHYS
        ld      c, a                    ; bits 23:16
        push    hl
        ld      a, 0DFh                 ; physical, 2D (plain copy)
        out     (6Bh), a
        ld      a, 03h
        out     (6Bh), a
        ld      a, 0E7h
        out     (6Bh), a
        ld      a, (ic_n)
        out     (6Bh), a
        ld      a, (ic_n+1)
        out     (6Bh), a
        ld      a, 0D7h
        out     (6Bh), a
        ld      a, c
        out     (6Bh), a
        ld      a, 1Dh                  ; WR0: A -> B, port A address
        out     (6Bh), a
        pop     hl
        ld      a, l
        out     (6Bh), a
        ld      a, h
        out     (6Bh), a
        ld      hl, (dma_base)          ; destination: back buffer + cs * 256 + row
        ld      de, (ic_cs)
        add     hl, de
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
ic_ce   DW      0
ic_start DW     0
ic_cs   DW      0
ic_n    DW      0
rl_var  DB      0
