; ---------------------------------------------------------------------------
; Next-Run renderer (copper road, branch copper-road): the per-frame road values; the
; copper list is made by cop_frame (copper.asm). Arcade line y is screen row y+16.
; ---------------------------------------------------------------------------

; render: this frame's copper list
render:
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
        call    dma_frame               ; the blitter ready for the horizon
        jp      cop_frame

; stripe_phase: the colour slice (road markings and ground bands) follows pos_fine (as
; the arcade's), at most 12 of the 32-step cycle per frame so it can't strobe. A = slice 0-31.
stripe_phase:
        ld      a, (pos_fine)
        ld      hl, sp_last
        ld      b, (hl)
        ld      (hl), a
        sub     b                       ; d: steps moved since the last frame
        cp      160
        jr      c, sp_d
        xor     a                       ; (a jump: new stage)
sp_d:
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
; hs_mul: HL = (DE * BC) >> 9, rounded down (as an arithmetic shift of the product): DE
; signed, BC = a road line 0-511. Two hardware multiplies instead of the general smul16.
hs_mul:
        ld      a, b
        ld      (hm_sh), a              ; line bit 8
        ld      a, d
        ld      (hm_sg), a              ; sign
        bit     7, d
        jr      z, hm_p
        xor     a
        sub     e
        ld      e, a
        sbc     a, a
        sub     d
        ld      d, a
hm_p:
        ld      (hm_co), de             ; |co|
        ld      a, c                    ; line bits 0-7
        ld      h, d
        ld      d, e
        ld      e, a
        MULDE                           ; lo(co) * line
        ld      (hm_t0), de
        ld      d, h
        ld      e, a
        MULDE                           ; hi(co) * line
        ld      hl, (hm_t0)
        ld      a, h
        add     a, e
        ld      h, a
        ld      a, d
        adc     a, 0
        ld      c, a                    ; product C:H:L
        ld      a, (hm_sh)
        or      a
        jr      z, hm_n
        ld      de, (hm_co)             ; line bit 8: + co << 8
        ld      a, h
        add     a, e
        ld      h, a
        ld      a, c
        adc     a, d
        ld      c, a
hm_n:
        ld      a, (hm_sg)
        bit     7, a
        jr      nz, hm_neg
        srl     c                       ; >> 9
        rr      h
        ld      l, h
        ld      h, c
        ret
hm_neg:
        ld      de, 511                 ; -(p >> 9) rounded down: -((p + 511) >> 9)
        add     hl, de
        ld      a, c
        adc     a, 0
        srl     a
        rr      h
        ld      l, h
        ld      h, a
        jp      neg_hl
hm_sh   DB      0
hm_sg   DB      0
hm_co   DW      0
hm_t0   DW      0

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
        call    hs_mul                  ; HL = (co * sel) >> 9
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
        ld      a, (hs_inv)             ; road 1 mirrored (split): car part - path part
        or      a
        jr      nz, hs_sub
        add     hl, de
        ret
hs_sub:
        ex      de, hl
        or      a
        sbc     hl, de
        ret
hs_rx   DW      0
hs_inv  DB      0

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


co0       DW 0
co1       DW 0
rsel      DW 0
lstate    DW 0

win_cur   DB 0
mark_off  DB 1                          ; (menu setting kept; the copper road has one road)
