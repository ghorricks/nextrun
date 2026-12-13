; ---------------------------------------------------------------------------
; Next-Run: the car's steering, as CannonBall (in-game code area, bank 5)
; steer_x: CannonBall's steering (OInputs::digital_steering, adjust_inputs,
; OFerrari::set_ferrari_x) -> car_x, once a tick (bank 0)
steer_x:
        ; CannonBall's steering. OInputs::digital_steering: the wheel moves 3 a tick
        ; (48h-B8h, centre 80h); adjust_inputs: steering = (wheel - 80h) * 256 / 112
        ld      a, (controls)
        ld      c, a
        ld      a, (in_steer)
        bit     2, c
        jr      z, ps_r
        cp      81h                     ; left: from the centre at least, then down
        jr      c, ps_l1
        ld      a, 80h
ps_l1:
        sub     3
        cp      48h
        jr      nc, ps_set
        ld      a, 48h
        jr      ps_set
ps_r:
        bit     3, c
        jr      z, ps_c
        cp      80h
        jr      nc, ps_r1
        ld      a, 80h
ps_r1:
        add     a, 3
        cp      0B9h
        jr      c, ps_set
        ld      a, 0B8h
        jr      ps_set
ps_c:
        cp      80h                     ; nothing pressed: back to the centre
        jr      z, ps_set
        jr      c, ps_cu
        sub     3
        cp      80h
        jr      nc, ps_set
        ld      a, 80h
        jr      ps_set
ps_cu:
        add     a, 3
        cp      80h
        jr      c, ps_set
        ld      a, 80h
ps_set:
        ld      (in_steer), a
        ; steering = (wheel - 80h) * 16 / 7 (truncated), at most +-7Fh
        sub     80h
        ld      c, 0                    ; C: negative
        jp      p, ps_p
        neg
        inc     c
ps_p:
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, 7
        ld      b, -1
ps_div:
        inc     b
        or      a
        sbc     hl, de
        jr      nc, ps_div
        ld      a, b
        cp      80h
        jr      c, ps_q
        ld      a, 7Fh
ps_q:
        dec     c
        jr      nz, ps_qp
        neg
ps_qp:
        ; OFerrari::set_ferrari_x. Stage 1's start: less steering until position 7Fh
        ld      l, a
        rla
        sbc     a, a
        ld      h, a
        ld      a, (stage)
        or      a
        jr      nz, ps_ns
        ld      a, (split_state)
        or      a
        jr      nz, ps_ns
        ld      de, (road_pos+2)
        ld      a, d
        or      a
        jr      nz, ps_ns
        ld      a, e
        cp      80h
        jr      nc, ps_ns
        call    ps_mul7                 ; HL = HL * DE >> 7
ps_ns:
        ; change at most 40h a tick
        ld      de, (steer_old)
        or      a
        sbc     hl, de
        ld      de, 40h
        call    cmps
        jr      c, ps_m1                ; < 40h
        ld      hl, 40h
ps_m1:
        ld      de, -40h
        call    cmps
        jr      nc, ps_m2
        ld      hl, -40h
ps_m2:
        ld      de, (steer_old)
        add     hl, de
        ld      (steer_old), hl
        ; slow (wheels on the road, speed up to 7Fh): steering * speed >> 7
        push    hl
        call    on_road
        pop     hl
        jr      nz, ps_fast
        ld      de, (speed)
        ld      a, d
        or      a
        jr      nz, ps_fast
        ld      a, e
        cp      80h
        jr      nc, ps_fast
        call    ps_mul7
ps_fast:
        ; >> 3, plus a quarter of that, the other way; nothing when standing still
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        ld      d, h
        ld      e, l
        sra     h
        rr      l
        sra     h
        rr      l
        add     hl, de
        call    neg_hl
        ld      de, (speed)
        ld      a, d
        or      e
        ld      de, (car_x)
        ex      de, hl
        jr      z, sx_st                ; stopped: no change
        add     hl, de
sx_st:
        ld      (car_x), hl
        ret

; ps_mul7: HL = HL * DE >> 7 (signed HL, small DE; the product fits 16 bits)
ps_mul7:
        ld      b, h
        ld      c, l
        call    smul16
        ld      b, 7
pm7:
        sra     h
        rr      l
        djnz    pm7
        ret

