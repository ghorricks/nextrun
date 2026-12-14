; ---------------------------------------------------------------------------
; Next-Run maths helpers (Z80N). 32-bit values are DE:HL (DE = high word).
; ---------------------------------------------------------------------------

; neg_hl: HL = -HL
neg_hl:
        xor     a
        sub     l
        ld      l, a
        sbc     a, a
        sub     h
        ld      h, a
        ret

; neg32: DE:HL = -DE:HL
neg32:
        ld      a, l
        cpl
        ld      l, a
        ld      a, h
        cpl
        ld      h, a
        ld      a, e
        cpl
        ld      e, a
        ld      a, d
        cpl
        ld      d, a
        inc     l
        ret     nz
        inc     h
        ret     nz
        inc     e
        ret     nz
        inc     d
        ret

; abs_hl: HL = |HL|
abs_hl:
        bit     7, h
        ret     z
        jr      neg_hl

; umul16: DE:HL = BC * DE (unsigned)
umul16:                                 ; DE:HL = BC * DE (unsigned), hardware MULs
        ld      h, d
        ld      l, e                    ; HL = a
        ld      d, c
        MULDE                           ; p0 = al * bl
        push    de
        ld      d, h
        ld      e, c
        MULDE                           ; p1 = ah * bl
        push    de
        ld      d, l
        ld      e, b
        MULDE                           ; p2 = al * bh
        ld      a, h                    ; ah
        pop     hl
        add     hl, de                  ; mid = p1 + p2 (17 bits)
        ld      d, a
        ld      e, b
        ld      a, 0
        rla
        ld      (um_mc), a              ; mid bit 16
        MULDE                           ; p3 = ah * bh
        ex      (sp), hl                ; HL = p0, (SP) = mid
        pop     bc                      ; BC = mid
        ld      a, h
        add     a, c
        ld      h, a                    ; low word = p0 + (mid << 8)
        ld      a, e
        adc     a, b
        ld      e, a
        ld      a, (um_mc)
        adc     a, d
        ld      d, a                    ; high word = p3 + (mid >> 8)
        ret
um_mc   DB      0

; smul16: DE:HL = BC * DE (signed)
smul16:
        ld      a, b
        xor     d
        ld      (sm_sign), a
        bit     7, b
        jr      z, sm_bp
        push    hl
        ld      h, b
        ld      l, c
        call    neg_hl
        ld      b, h
        ld      c, l
        pop     hl
sm_bp:
        bit     7, d
        jr      z, sm_dp
        ex      de, hl
        call    neg_hl
        ex      de, hl
sm_dp:
        call    umul16
        ld      a, (sm_sign)
        bit     7, a
        ret     z
        jp      neg32
sm_sign DB      0

; udiv32_16: HL = DE:HL / BC, DE = remainder. Needs DE < BC (quotient < 65536).
udiv32_16:
        ld      a, 16
ud_loop:
        add     hl, hl
        rl      e
        rl      d
        jr      c, ud_sub               ; bit shifted out: certainly >= BC
        ex      de, hl
        or      a
        sbc     hl, bc
        jr      nc, ud_ok
        add     hl, bc
        ex      de, hl
        dec     a
        jr      nz, ud_loop
        ret
ud_sub:
        ex      de, hl
        or      a
        sbc     hl, bc
ud_ok:
        ex      de, hl
        inc     l
        dec     a
        jr      nz, ud_loop
        ret

; sdiv32_16: HL = DE:HL / BC, signed, truncated toward zero (like C).
; Clamps to +/-7FFFh if the quotient would not fit.
sdiv32_16:
        ld      a, d
        xor     b
        ld      (sd_sign), a
        bit     7, d
        call    nz, neg32
        bit     7, b
        jr      z, sd_bp
        push    hl
        ld      h, b
        ld      l, c
        call    neg_hl
        ld      b, h
        ld      c, l
        pop     hl
sd_bp:
        ; DE < BC ?
        push    hl
        ld      h, d
        ld      l, e
        or      a
        sbc     hl, bc
        pop     hl
        jr      c, sd_fits
        ld      hl, 7FFFh
        jr      sd_sgn
sd_fits:
        call    udiv32_16
        bit     7, h                    ; still too big for signed 16 bits
        jr      z, sd_sgn
        ld      hl, 7FFFh
sd_sgn:
        ld      a, (sd_sign)
        bit     7, a
        ret     z
        jp      neg_hl
sd_sign DB      0

; sdiv16: HL = HL / BC signed (truncated)
sdiv16:
        ld      de, 0
        bit     7, h
        jr      z, sdiv32_16
        dec     de                      ; sign-extend
        jr      sdiv32_16

; udiv16: HL = HL / BC unsigned
udiv16:
        ld      de, 0
        jr      udiv32_16

; isqrt32: HL = floor(sqrt(DE:HL)), input < 2^28
isqrt32:
        ld      (iq_n), hl
        ld      (iq_n+2), de
        ld      hl, 0
        ld      (iq_r), hl
        ld      hl, 2000h
        ld      (iq_bit), hl
iq_loop:
        ld      hl, (iq_r)
        ld      de, (iq_bit)
        ld      a, h
        or      d
        ld      h, a
        ld      a, l
        or      e
        ld      l, a                    ; cand
        ld      (iq_c), hl
        ld      b, h
        ld      c, l
        ld      d, h
        ld      e, l
        call    umul16                  ; cand^2 in DE:HL
        ld      (iq_sq), hl
        ld      (iq_sq+2), de
        ld      hl, (iq_n)              ; n - cand^2: borrow means cand^2 > n
        ld      bc, (iq_sq)
        or      a
        sbc     hl, bc
        ld      hl, (iq_n+2)
        ld      bc, (iq_sq+2)
        sbc     hl, bc
        jr      c, iq_next
iq_yes:
        ld      hl, (iq_c)
        ld      (iq_r), hl
iq_next:
        ld      hl, (iq_bit)
        srl     h
        rr      l
        ld      (iq_bit), hl
        ld      a, h
        or      l
        jr      nz, iq_loop
        ld      hl, (iq_r)
        ret
iq_n    DS      4
iq_r    DW      0
iq_bit  DW      0
iq_c    DW      0
iq_sq   DS      4

; cmps: carry set if HL < DE (signed). Preserves HL, DE.
cmps:
        ld      a, h
        xor     d
        jp      m, cm_diff
        push    hl
        or      a
        sbc     hl, de
        pop     hl
        ret
cm_diff:
        ld      a, h
        rla                             ; carry = sign of HL
        ret
