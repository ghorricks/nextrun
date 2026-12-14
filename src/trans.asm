; ---------------------------------------------------------------------------
; Next-Run: stage colours and the change between stages (runs from bank 0 through
; b0_call). At a split the road, ground and sky colours fade from the old stage to
; the new one over 64 ticks, while the horizon slides down behind the road (ticks
; 1-32), is swapped for the new stage's (tick 32) and comes back up (33-64).
;
; Page 95 holds palette entries 0-127 three times: shown now, fade start, target.
; ---------------------------------------------------------------------------

PG_TRANS    EQU 95
PG_NEXT     EQU 73                      ; the next stage's first page (colours)
TR_CUR      EQU 0E000h
TR_FROM     EQU 0E100h
TR_TO       EQU 0E200h
TR_TICKS    EQU 96

; pal_now: this stage's colours at once (stage start)
pal_now:
        call    pal_build_46
        NREG    57h, PG_TRANS
        ld      hl, TR_TO
        ld      de, TR_CUR
        ld      bc, 256
        ldir
        call    pal_write_cur
        NREG    40h, 0FFh               ; 255: white, for on-screen text
        ld      a, 0FFh
        NREGA   44h
        ld      a, 1
        NREGA   44h
        xor     a
        ld      (tr_t), a
        ld      (hz_voff), a
        ret

; split_trans: the route is chosen; the next stage (stage_off + 8) fades in: its
; colours from its first page (read into page 73) and its horizon panned in
split_trans:
        ld      a, (stage_off)
        push    af
        add     a, 8
        ld      (stage_off), a
        call    stage_from_off
        ld      (tr_next), a
        pop     af
        ld      (stage_off), a
        ld      a, (tr_next)
        ld      b, a
        add     a, a
        add     a, b
        add     a, 6
        ld      bc, 1*256+PG_NEXT
        call    load_pages
        NREG    57h, PG_TRANS
        ld      hl, TR_CUR
        ld      de, TR_FROM
        ld      bc, 256
        ldir
        ld      a, PG_NEXT
        call    pal_build
        ld      a, 1                    ; the colours fade in (tr_tick)
        ld      (tr_t), a
        ld      a, (tr_next)
        jp      hz_next0

; pal_build: TR_TO = the colours in the stage block's first page (A)
pal_build_46:
        ld      a, STAGE_PAGE0
pal_build:
        NREGA   50h
        NREG    57h, PG_TRANS
        ld      hl, TR_CUR              ; entries the stage does not set keep their colour
        ld      de, TR_TO
        ld      bc, 256
        ldir
        xor     a
        ld      (TR_TO), a              ; 0: black
        ld      (TR_TO+1), a
        ld      hl, I_PAL               ; 1-16 road
        ld      de, TR_TO+2
        ld      bc, 32
        ldir
        ld      hl, I_GND               ; 32-47 ground
        ld      de, TR_TO+64
        ld      bc, 32
        ldir
        ld      hl, I_SKY               ; 64-127 sky
        ld      de, TR_TO+128
        ld      bc, 128
        ldir
        NREG    50h, 0FFh
        ret

; pal_write_cur: entries 1-16 and 32-47 from TR_CUR (page 95 in slot 7). Copper road:
; entry 0 stays transparent and 64-127 hold the road's stripe blocks (cop_frame); the
; sky is the copper's fallback colour, read from TR_CUR.
pal_write_cur:
        ld      a, i                    ; interrupts held off (the interrupt may select
        push    af                      ; another palette), then as they were
        di
        NREG    43h, 10h
        NREG    40h, 1
        ld      hl, TR_CUR+2
        ld      b, 32
        call    pw_out
        NREG    40h, 32
        ld      hl, TR_CUR+64
        ld      b, 32
        call    pw_out
        pop     af
        ret     po
        ei
        ret
pw_out:
        ld      a, (hl)
        NREGA   44h
        inc     hl
        djnz    pw_out
        ret

; tr_tick: one tick of the colour change (tr_t = 1..96)
tr_tick:
        NREG    57h, PG_TRANS
        ld      a, (tr_t)
        cp      TR_TICKS
        jr      c, tt_mix
        ld      hl, TR_TO               ; done
        ld      de, TR_CUR
        ld      bc, 256
        ldir
        call    pal_write_cur
        xor     a
        ld      (tr_t), a
        ret
tt_mix:
        ; TR_CUR = FROM + (TO - FROM) * k / 64: road and ground first (k = t),
        ; the sky half a change later (k = t - 32)
        cp      64
        jr      c, tt_k1
        ld      a, 64
tt_k1:
        ld      (tm_k), a
        ld      hl, TR_FROM
        ld      de, TR_CUR
        ld      b, 64
        call    tt_e
        ld      a, (tr_t)
        sub     32
        jr      nc, tt_k2
        xor     a
tt_k2:
        ld      (tm_k), a
        ld      hl, TR_FROM+128
        ld      de, TR_CUR+128
        ld      b, 64
        call    tt_e
        call    pal_write_cur
        ld      hl, tr_t
        inc     (hl)
        ret
tt_e:
        push    bc
        push    de
        ld      a, (hl)                 ; from: RRRGGGBB, 0000000B
        inc     h
        ld      c, (hl)                 ; to (TR_TO = TR_FROM + 100h)
        dec     h
        inc     hl
        ld      d, (hl)
        inc     h
        ld      e, (hl)
        dec     h
        inc     hl
        push    hl
        ld      (tm_f), a
        ld      a, d
        ld      (tm_f+1), a
        ld      a, c
        ld      (tm_t), a
        ld      a, e
        ld      (tm_t+1), a
        ; red: bits 7-5
        ld      a, (tm_f)
        rlca
        rlca
        rlca
        and     7
        ld      b, a
        ld      a, (tm_t)
        rlca
        rlca
        rlca
        and     7
        call    tm_lerp
        rrca
        rrca
        rrca
        ld      (tm_o), a
        ; green: bits 4-2
        ld      a, (tm_f)
        rrca
        rrca
        and     7
        ld      b, a
        ld      a, (tm_t)
        rrca
        rrca
        and     7
        call    tm_lerp
        add     a, a
        add     a, a
        ld      hl, tm_o
        or      (hl)
        ld      (hl), a
        ; blue: bits 1-0 and the low bit
        ld      a, (tm_f)
        and     3
        add     a, a
        ld      hl, tm_f+1
        or      (hl)
        and     7
        ld      b, a
        ld      a, (tm_t)
        and     3
        add     a, a
        ld      hl, tm_t+1
        or      (hl)
        and     7
        call    tm_lerp
        ld      c, a
        srl     a
        ld      hl, tm_o
        or      (hl)
        pop     hl
        pop     de
        ld      (de), a
        inc     de
        ld      a, c
        and     1
        ld      (de), a
        inc     de
        pop     bc
        djnz    tt_e
        ret

; tm_lerp: A = B + (A - B) * t / 64 (3-bit channels)
tm_lerp:
        sub     b
        jr      nz, tl_d
        ld      a, b                    ; no change
        ret
tl_d:
        ld      c, 0
        jr      nc, tl_p
        neg
        dec     c
tl_p:
        push    bc
        ld      d, a
        ld      a, (tm_k)
        ld      e, a
        MULDE                           ; DE = |diff| * t
        ld      a, e
        rlca
        rlca
        and     3
        ld      e, a
        ld      a, d
        add     a, a
        add     a, a
        or      e                       ; >> 6
        pop     bc
        inc     c
        jr      z, tl_n
        add     a, b
        ret
tl_n:
        neg
        add     a, b
        ret

tm_f        DS  2
tm_t        DS  2
tm_o        DB  0
tm_k        DB  0
tr_next     DB  0
