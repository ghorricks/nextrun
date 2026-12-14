; ---------------------------------------------------------------------------
; Next-Run road pipeline: a Z80 port of OutRun's road generator, following
; CannonBall's oroad.cpp / oinitengine.cpp (see LICENSE-CANNONBALL.txt).
; Reference implementation: tools/arcade_road.py (same steps, same integers).
; ---------------------------------------------------------------------------

; read big-endian signed word at (HL) into DE, HL += 2
rd_be:
        ld      d, (hl)
        inc     hl
        ld      e, (hl)
        inc     hl
        ret

; DE:HL = sign-extended HL
sext:
        ld      de, 0
        bit     7, h
        ret     z
        dec     de
        ret

; arithmetic shift right DE:HL by B
sar32:
        sra     d
        rr      e
        rr      h
        rr      l
        djnz    sar32
        ret

; shift left DE:HL by B
shl32:
        add     hl, hl
        rl      e
        rl      d
        djnz    shl32
        ret

; ===========================================================================
; move: one arcade tick of road position (oferrari.update_road_pos, set_granular_position)
move:
        ld      bc, (speed)
        ld      de, 012Fh
        call    umul16
        ld      bc, (road_pos)
        add     hl, bc
        ld      (road_pos), hl
        ex      de, hl
        ld      bc, (road_pos+2)
        adc     hl, bc
        ld      (road_pos+2), hl
        ; pos_fine += speed / 64 (with remainder carried), three times a tick: the arcade
        ; calls set_granular_position in the game tick and in both vertical interrupts
        ; (60 Hz) of each 30 Hz tick. Hills, road stripes and scenery all run on pos_fine.
        call    mv_gran
        call    mv_gran
        call    mv_gran
        jp      update_road
mv_gran:
        ld      a, (speed)
        and     3Fh
        ld      b, a
        ld      hl, (speed)
        ld      a, l
        rla
        ld      a, h
        rla
        ld      l, a                    ; (speed << 1) >> 8 = speed >> 7 ... see below
        ld      hl, (speed)
        add     hl, hl
        add     hl, hl                  ; speed << 2: high byte = speed >> 6
        ld      l, h
        ld      h, 0
        ld      a, (granular_rem)
        add     a, b
        cp      40h
        jr      c, mv_g
        sub     40h
        inc     hl
mv_g:
        ld      (granular_rem), a
        ld      de, (pos_fine)
        add     hl, de
        ld      (pos_fine), hl
        ret

; update_road: width / height lookup events (OInitEngine::update_road)
update_road:
        call    check_split             ; end of stage: the road split
        ld      a, (wh_offset)
        ld      hl, nwh
        cp      (hl)
        jp      nc, ur_width
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, WHLIST
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; p
        inc     hl
        push    hl
        ld      hl, (road_pos+2)        ; road_pos >> 16
        ex      de, hl                  ; HL = p, DE = pos
        call    cmps                    ; p < pos ?
        jr      c, ur_due
        or      a
        sbc     hl, de
        jr      z, ur_due               ; p == pos
        pop     hl
        jp      ur_width
ur_due:
        pop     hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; flag
        inc     hl
        ld      a, d
        or      e
        jr      nz, ur_wev
        ; height event
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      hl, (height_lookup)
        ld      a, h
        or      l
        jr      nz, ur_next
        ld      (height_lookup), de
        jr      ur_next
ur_wev:
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; width
        inc     hl
        ld      c, (hl)
        inc     hl
        ld      b, (hl)                 ; change
        ld      hl, (road_width+2)      ; cur
        ex      de, hl                  ; HL = width, DE = cur
        or      a
        sbc     hl, de
        add     hl, de
        jr      z, ur_next              ; width == cur
        push    hl
        call    cmps                    ; width < cur ?
        jr      c, ur_neg
        jr      ur_set
ur_neg:
        ld      h, b
        ld      l, c
        call    neg_hl
        ld      b, h
        ld      c, l
ur_set:
        pop     hl
        ld      (road_width_next), hl
        ld      (road_width_adj), bc
        ld      a, 1
        ld      (change_width), a
ur_next:
        ld      hl, wh_offset
        inc     (hl)
ur_width:
        ld      a, (change_width)
        or      a
        ret     z
        ld      hl, (speed)
        ld      a, h
        or      l
        ret     z
        ld      b, h
        ld      c, l
        ld      de, (road_width_adj)
        call    smul16
        ld      b, 4
        call    shl32                   ; d0
        ld      (uw_d0), hl
        ld      (uw_d0+2), de
        ld      bc, (road_width)
        add     hl, bc
        ld      (road_width), hl
        ex      de, hl
        ld      bc, (road_width+2)
        adc     hl, bc
        ld      (road_width+2), hl      ; HL = new width (hi word)
        ex      de, hl                  ; DE = cur
        ld      hl, (uw_d0+2)
        bit     7, h
        jr      nz, uw_down
        ld      a, h
        or      l
        ld      hl, (uw_d0)
        or      h
        or      l
        jr      z, uw_down              ; d0 == 0 counts as "not > 0"
        ; d0 > 0: stop if next < cur
        ld      hl, (road_width_next)
        call    cmps
        ret     nc
        jr      uw_stop
uw_down:
        ; stop if next >= cur
        ld      hl, (road_width_next)
        call    cmps
        ret     c
uw_stop:
        xor     a
        ld      (change_width), a
        ld      hl, (road_width_next)
        ld      (road_width+2), hl
        ld      hl, 0
        ld      (road_width), hl
        ret
uw_d0   DS      4
s2_ptr  DW      0
x_due   DB      0                       ; road position moved since the curve was worked out
x_alt   DB      0
s2_t    DS      4
s2_sp   DW      0
ry_write DB     1                       ; 0: tick without a frame after it (no height writes)
cpe4    DS      4

; ===========================================================================
; pipeline: rotate_values, setup_road_x, setup_road_y, set_road_y, set_horizon_y, do_road_data
pipeline:
        ld      hl, (road_pos+2)
        ld      de, (road_pos_old)
        ld      (road_pos_old), hl
        or      a
        sbc     hl, de
        ld      (pos_change), hl
        ld      a, h                    ; road curve: every second frame (it is worked
        or      l                       ; out afresh from the position each time)
        jr      z, pl_nc
        ld      a, 1
        ld      (x_due), a
        call    hz_target               ; horizon scroll target from the path
pl_nc:
        ld      a, (x_first)
        or      a
        jr      nz, pl_x
        ld      a, (x_alt)
        xor     1
        ld      (x_alt), a
        jr      z, pl_y                 ; the other frame
        ld      a, (x_due)
        or      a
        jr      z, pl_y
pl_x:
        xor     a
        ld      (x_due), a
        xor     a
        ld      (x_first), a
        call    map_path
        call    setup_x_data
pl_y:
        jp      do_road_data

; road_tick: the arcade's per-tick height work (a state machine stepped by road
; position: must run every tick, as on the arcade, not once per drawn frame)
road_tick:
        call    map_height
        call    setup_road_y
        call    set_road_y
        jp      set_horizon_y

map_path:
        ld      a, STAGE_PAGE0+1        ; the current stage is always loaded at 46-48
        NREGA   56h
        inc     a
        NREGA   57h
        ret

map_height:
        NREG    56h, HEIGHT_PAGE
        NREG    57h, HEIGHT_PAGE+1
        ret

; ---------------------------------------------------------------------------
; setup_x_data: road_x[] from the path at road_pos (ORoad::setup_x_data)
setup_x_data:
        ld      hl, (road_pos+2)
        add     hl, hl
        add     hl, hl
        ld      de, 0C000h
        add     hl, de
        ld      (sx_a), hl
        ; x = rp(a) + rp(a+4), y = rp(a+2) + rp(a+6)
        call    sx_pair
        ld      (sx_x), hl
        ld      (sx_y), de
        ; distance = isqrt(x*x + y*y) or 1
        ld      b, h
        ld      c, l
        ld      d, h
        ld      e, l
        call    smul16
        ld      (sx_t), hl
        ld      (sx_t+2), de
        ld      bc, (sx_y)
        ld      d, b
        ld      e, c
        call    smul16
        ld      bc, (sx_t)
        add     hl, bc
        ex      de, hl
        ld      bc, (sx_t+2)
        adc     hl, bc
        ex      de, hl
        call    isqrt32
        ld      a, h
        or      l
        jr      nz, sx_dok
        inc     hl
sx_dok:
        ld      (sx_dist), hl
        ; cxd = (x << 14) / distance, cyd likewise
        ld      hl, (sx_x)
        call    sx_shdiv
        ld      (sx_cxd), hl
        ld      hl, (sx_y)
        call    sx_shdiv
        ld      (sx_cyd), hl
        ; road_x[0..7F] = 3210h
        ld      hl, ROAD_X
        ld      b, 128
sx_mark:
        ld      (hl), 10h
        inc     hl
        ld      (hl), 32h
        inc     hl
        djnz    sx_mark
        ld      hl, 0
        ld      (sx_cxt), hl
        ld      (sx_cxt+2), hl
        ld      (sx_cyt), hl
        ld      (sx_cyt+2), hl
        ld      (sx_cstart), hl
        ld      (sx_cinc_old), hl
        ld      hl, 01BFh
        ld      (sx_scan), hl
        ld      a, 21h
        ld      (sx_count), a
sx_loop:
        call    sx_pair                 ; HL = xn, DE = yn  (a += 8 below)
        push    de
        call    sext
        ld      bc, (sx_cxt)
        add     hl, bc
        ld      (sx_cxt), hl
        ex      de, hl
        ld      bc, (sx_cxt+2)
        adc     hl, bc
        ld      (sx_cxt+2), hl
        pop     hl
        call    sext
        ld      bc, (sx_cyt)
        add     hl, bc
        ld      (sx_cyt), hl
        ex      de, hl
        ld      bc, (sx_cyt+2)
        adc     hl, bc
        ld      (sx_cyt+2), hl
        ld      hl, (sx_a)
        ld      de, 8
        add     hl, de
        ld      (sx_a), hl
        ; X5 = cxt >> 5, Y5 = cyt >> 5 (fit 16 bits)
        ld      hl, (sx_cxt)
        ld      de, (sx_cxt+2)
        ld      b, 5
        call    sar32
        ld      (sx_x5), hl
        ld      hl, (sx_cyt)
        ld      de, (sx_cyt+2)
        ld      b, 5
        call    sar32
        ld      (sx_y5), hl
        ; d0 = X5*cyd - Y5*cxd
        ld      bc, (sx_x5)
        ld      de, (sx_cyd)
        call    smul16
        ld      (sx_d0), hl
        ld      (sx_d0+2), de
        ld      bc, (sx_y5)
        ld      de, (sx_cxd)
        call    smul16
        ld      b, d
        ld      c, e
        ex      de, hl                  ; DE = low of Y5*cxd, BC = high
        ld      hl, (sx_d0)
        or      a
        sbc     hl, de
        ld      (sx_d0), hl
        ld      hl, (sx_d0+2)
        sbc     hl, bc
        ld      (sx_d0+2), hl
        ; d2 = X5*cxd + Y5*cyd, then >> 7
        ld      bc, (sx_x5)
        ld      de, (sx_cxd)
        call    smul16
        ld      (sx_d2), hl
        ld      (sx_d2+2), de
        ld      bc, (sx_y5)
        ld      de, (sx_cyd)
        call    smul16
        ld      bc, (sx_d2)
        add     hl, bc
        ex      de, hl
        ld      bc, (sx_d2+2)
        adc     hl, bc
        ex      de, hl
        ld      b, 7
        call    sar32
        ld      (sx_d2), hl
        ld      (sx_d2+2), de
        ; d1 = (d2 >> 7) + 410h
        ld      b, 7
        call    sar32
        ld      de, 0410h
        add     hl, de
        ld      (sx_d1), hl
        ; cinc = d0 / d1
        ld      b, h
        ld      c, l
        ld      hl, (sx_d0)
        ld      de, (sx_d0+2)
        call    sdiv32_16
        ld      (sx_cinc), hl
        ; cend = (d2 / d1) * 4
        ld      bc, (sx_d1)
        ld      hl, (sx_d2)
        ld      de, (sx_d2+2)
        call    sdiv32_16
        add     hl, hl
        add     hl, hl
        ld      (sx_cend), hl
        ; steps = cend - cstart
        ld      de, (sx_cstart)
        or      a
        sbc     hl, de
        ret     m                       ; steps < 0 (fits: both small)
        jp      z, sx_cont
        ld      (sx_steps), hl
        ; xinc = (cinc - cinc_old) / steps
        ld      b, h
        ld      c, l
        ld      hl, (sx_cinc)
        ld      de, (sx_cinc_old)
        or      a
        sbc     hl, de
        call    sdiv16
        ld      (sx_xinc), hl
        ; write steps+1 entries going away from the camera
        ld      hl, (sx_steps)
        inc     hl
        ld      b, h
        ld      c, l                    ; count
        ld      hl, (sx_scan)
        add     hl, hl
        ld      de, ROAD_X
        add     hl, de
        ex      de, hl                  ; DE -> road_x[scan]
        ld      hl, (sx_cinc_old)       ; xv
sx_w:
        push    bc
        ld      bc, (sx_xinc)
        add     hl, bc                  ; xv += xinc (16-bit wrap)
        ; if xv < -3200h or xv > 3200h: done
        push    hl
        ld      bc, 3200h
        add     hl, bc                  ; xv + 3200h in 0..6400h when in range
        bit     7, h
        jr      nz, sx_out
        ld      bc, 6401h
        or      a
        sbc     hl, bc
        jr      nc, sx_out
        pop     hl
        ex      de, hl
        ld      (hl), e
        inc     hl
        ld      (hl), d
        dec     hl
        dec     hl
        dec     hl
        ex      de, hl
        push    hl
        ld      hl, (sx_scan)
        dec     hl
        ld      (sx_scan), hl
        bit     7, h
        pop     hl
        pop     bc
        ret     nz                      ; scan < 0
        dec     bc
        ld      a, b
        or      c
        jr      nz, sx_w
        ld      hl, (sx_cinc)
        ld      (sx_cinc_old), hl
        ld      hl, (sx_cend)
        ld      (sx_cstart), hl
sx_cont:
        ld      hl, sx_count
        dec     (hl)
        jp      nz, sx_loop
        ret
sx_out:
        pop     hl
        pop     bc
        ret

; HL = rp(a) + rp(a+4), DE = rp(a+2) + rp(a+6), a = sx_a (unchanged)
sx_pair:
        ld      hl, (sx_a)
        call    rd_be
        push    de                      ; w0
        call    rd_be
        push    de                      ; w1
        call    rd_be                   ; w2
        ld      b, d
        ld      c, e
        call    rd_be                   ; w3
        pop     hl                      ; w1
        add     hl, de
        ex      de, hl                  ; DE = w1 + w3
        pop     hl                      ; w0
        add     hl, bc                  ; HL = w0 + w2
        ret

; HL = (HL << 14) / sx_dist  (signed)
sx_shdiv:
        ld      d, h
        ld      e, l
        ld      hl, 0                   ; DE:HL = v << 16
        ld      b, 2
        call    sar32                   ; v << 14
        ld      bc, (sx_dist)
        jp      sdiv32_16

sx_a        DW 0
sx_x        DW 0
sx_y        DW 0
sx_t        DS 4
sx_dist     DW 0
sx_cxd      DW 0
sx_cyd      DW 0
sx_cxt      DS 4
sx_cyt      DS 4
sx_x5       DW 0
sx_y5       DW 0
sx_d0       DS 4
sx_d2       DS 4
sx_d1       DW 0
sx_cinc     DW 0
sx_cend     DW 0
sx_cstart   DW 0
sx_cinc_old DW 0
sx_steps    DW 0
sx_xinc     DW 0
sx_scan     DW 0
sx_count    DB 0

; ---------------------------------------------------------------------------
; Height window reads (window at 0C000h, big-endian data)
hm8:                                    ; A = byte at HL
        ld      a, (hl)
        ret
hm16:                                   ; DE = signed BE word at HL
        ld      d, (hl)
        inc     hl
        ld      e, (hl)
        dec     hl
        ret

; diff12: HL = pos_fine_diff * 12
diff12:
        ld      hl, (pos_fine_diff)
        add     hl, hl
        add     hl, hl
        ld      d, h
        ld      e, l
        add     hl, hl
        add     hl, de
        ret

; step_add: height_step = (height_step + HL) & FFFF, result in HL
step_add:
        ld      de, (height_step)
        add     hl, de
        ld      (height_step), hl
        ret

; min_ff: HL = min(HL, 0FFh)
min_ff:
        ld      a, h
        or      a
        ret     z
        ld      hl, 0FFh
        ret

; inc_index: height_index += height_inc; height_inc = 0
inc_index:
        ld      hl, (height_index)
        ld      de, (height_inc)
        add     hl, de
        ld      (height_index), hl
        ld      hl, 0
        ld      (height_inc), hl
        ret

; end_entry: height_step = 1, height_inc = 1, elevation = 0
end_entry:
        ld      hl, 1
        ld      (height_step), hl
        ld      (height_inc), hl
        xor     a
        ld      (elevation), a
        ret

setup_road_y:
        ld      hl, (pos_fine)
        ld      de, (pos_fine_old)
        ld      (pos_fine_old), hl
        or      a
        sbc     hl, de
        ld      (pos_fine_diff), hl
        ld      a, (horizon_set)
        or      a
        jr      nz, sy_hs
        ld      hl, 0240h
        ld      (horizon_base), hl
        ld      a, 1
        ld      (horizon_set), a
sy_hs:
        ld      a, (height_ctrl)
        or      a
        jr      nz, sy_1
        ld      hl, 0
        ld      (height_lookup), hl
        jp      init_height_seg
sy_1:
        dec     a
        jp      z, init_height_seg
        dec     a
        jp      z, do_elevation
        dec     a
        jp      z, do_elevation_delay
        dec     a
        jp      z, do_elevation_mixed
        dec     a
        jp      z, do_horizon_adjust
        ret

init_height_seg:
        ld      hl, 0
        ld      (height_index), hl
        ld      (height_inc), hl
        xor     a
        ld      (elevation), a
        inc     hl
        ld      (height_step), hl
        ld      hl, (height_lookup)
        ld      (height_lookup_wrk), hl
        add     hl, hl
        ld      de, 0C000h
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; block address (little-endian table)
        ex      de, hl
        ld      a, (hl)
        ld      (height_ctrl2), a
        inc     hl
        ld      a, (hl)
        or      a
        jr      nz, ih_sa
        inc     a
ih_sa:
        ld      (step_adjust), a
        inc     hl
        ld      a, (height_ctrl2)
        or      a
        jr      nz, ih_1
        ld      a, (hl)
        ld      (down_mult), a
        inc     hl
        ld      a, (hl)
        ld      (up_mult), a
        inc     hl
        ld      (height_addr), hl
        ld      a, 2
        ld      (height_ctrl), a
        jp      do_elevation
ih_1:
        cp      3
        jr      z, ih_3
        jr      nc, ih_4
        ; 1, 2: delayed elevation
        call    hm16
        ld      (height_delay), de
        inc     hl
        inc     hl
        ld      (height_addr), hl
        ld      a, 1
        ld      (do_height_inc), a
        ld      hl, 0
        ld      (height_inc), hl
        ld      hl, 0100h
        ld      (height_end), hl
        ld      a, 3
        ld      (height_ctrl), a
        jp      do_elevation_delay
ih_3:
        call    hm16
        ld      (height_delay), de
        inc     hl
        inc     hl
        ld      (height_addr), hl
        ld      a, 1
        ld      (do_height_inc), a
        ld      hl, 0
        ld      (height_inc), hl
        ld      a, 4
        ld      (height_ctrl), a
        jp      do_elevation_mixed
ih_4:
        cp      4
        ret     nz
        ld      (height_addr), hl
        call    hm16
        ld      hl, (horizon_base)
        ex      de, hl
        or      a
        sbc     hl, de
        ld      (horizon_mod), hl
        ld      a, 5
        ld      (height_ctrl), a
        jp      do_horizon_adjust

do_elevation:
        call    diff12
        call    step_add
        ld      a, (step_adjust)
        ld      e, a
        ld      a, (elevation)
        cp      1
        jr      z, de_up
        cp      0FFh
        jr      nz, de_mul_done
        ld      a, (down_mult)
        jr      de_mul
de_up:
        ld      a, (up_mult)
de_mul:
        ld      d, a
        MULDE
        jr      de_div
de_mul_done:
        ld      d, 0
de_div:
        ld      a, d
        or      e
        jr      nz, de_d3
        inc     e                       ; max(1, d3)
de_d3:
        ld      b, d
        ld      c, e
        ld      hl, (height_step)
        call    udiv16
        call    min_ff
        inc     h                       ; + 100h
        ld      (height_start), hl
        ld      (height_end), hl
        call    inc_index
        ld      hl, (height_start)
        ld      de, 01FFh
        or      a
        sbc     hl, de
        jp      z, end_entry
        ld      hl, (height_lookup)
        ld      a, h
        or      l
        ret     z
        ld      hl, (height_lookup_wrk)
        ld      a, h
        or      l
        ret     nz
        ld      a, 1
        ld      (height_ctrl), a
        ret

do_elevation_delay:
        call    diff12
        ld      (ed_d1), hl
        call    inc_index
        ld      hl, (height_index)
        ld      a, h
        or      l
        jr      z, ed_part13
        ld      a, (do_height_inc)
        or      a
        jr      z, ed_part13
        ; part 2: height_delay -= d1 / step_adjust
        ld      hl, (ed_d1)
        ld      a, (step_adjust)
        ld      c, a
        ld      b, 0
        call    udiv16
        ex      de, hl
        ld      hl, (height_delay)
        or      a
        sbc     hl, de
        ld      (height_delay), hl
        ld      de, 01FFh
        ld      (height_start), de
        bit     7, h
        ret     z
        xor     a
        ld      (do_height_inc), a
        ret
ed_part13:
        ld      hl, (ed_d1)
        call    step_add
        ld      a, (step_adjust)
        ld      c, a
        ld      b, 0
        call    udiv16
        call    min_ff
        ld      (ed_d1), hl             ; d1
        ld      (height_start), hl
        ld      a, l
        cp      0FFh                    ; > FEh
        jr      c, ed_nf
        ld      hl, 0FFh
        ld      (height_start), hl
        call    end_entry
ed_nf:
        ld      hl, (height_index)
        ld      a, h
        or      l
        jr      z, ed_set
        ld      a, (height_start)
        cpl                             ; FFh - height_start
        ld      l, a
        ld      h, 0
        ld      (ed_d1), hl
ed_set:
        ld      hl, (ed_d1)
        inc     h
        ld      (height_start), hl
        ret
ed_d1   DW      0

do_elevation_mixed:
        call    diff12
        ld      (ed_d1), hl
        call    inc_index
        ld      hl, (height_index)
        ld      de, 6
        or      a
        sbc     hl, de
        jr      c, em_part1
        ld      a, (do_height_inc)
        or      a
        jr      z, em_part3
        ; part 2
        ld      hl, (ed_d1)
        ld      a, (step_adjust)
        ld      c, a
        ld      b, 0
        call    udiv16
        ex      de, hl
        ld      hl, (height_delay)
        or      a
        sbc     hl, de
        ld      (height_delay), hl
        ld      de, 01FFh
        ld      (height_start), de
        ld      de, 0100h
        ld      (height_end), de
        bit     7, h
        ret     z
        ld      hl, (height_addr)
        ld      de, 12
        add     hl, de
        ld      (height_addr), hl
        xor     a
        ld      (do_height_inc), a
        ret
em_part3:
        ld      hl, (ed_d1)
        call    step_add
        ld      a, (step_adjust)
        ld      c, a
        ld      b, 0
        call    udiv16
        call    min_ff
        ex      de, hl
        ld      hl, 01FFh
        or      a
        sbc     hl, de
        ld      (height_start), hl
        ld      de, 0100h
        or      a
        sbc     hl, de
        ret     nz
        jp      end_entry
em_part1:
        ld      hl, (ed_d1)
        call    step_add
        srl     h
        rr      l
        srl     h
        rr      l                       ; / 4
        call    min_ff
        inc     h
        ld      (height_start), hl
        ld      (height_end), hl
        ld      de, 01FFh
        or      a
        sbc     hl, de
        ret     c
        ld      (height_start), de
        ld      (height_end), de
        jp      end_entry

do_horizon_adjust:
        call    diff12
        call    step_add
        ld      a, (step_adjust)
        ld      c, a
        ld      b, 0
        call    udiv16
        call    min_ff
        inc     h
        ld      (height_start), hl
        ld      (height_end), hl
        ret

; ---------------------------------------------------------------------------
set_road_y:
        ld      a, (height_ctrl2)
        cp      4
        jp      nc, set_y_horizon
        ; set_y_interpolate: section lengths
        ld      hl, (height_end)
        ex      de, hl
        ld      hl, 01FFh
        or      a
        sbc     hl, de
        ld      (seclen), hl            ; sl0 = 1FF - he
        ld      b, h
        ld      c, l
        ex      de, hl
        srl     h
        rr      l
        ld      (seclen+2), hl          ; sl1 = he >> 1
        ex      de, hl                  ; DE = sl1
        ld      hl, 0200h
        or      a
        sbc     hl, bc
        or      a
        sbc     hl, de                  ; d3 = 200 - sl0 - sl1
        ld      d, h
        ld      e, l
        srl     h
        rr      l
        ld      (seclen+4), hl          ; sl2 = d3 >> 1
        ex      de, hl
        or      a
        sbc     hl, de
        ld      (seclen+6), hl          ; sl3 = d3 - sl2
        ld      ix, seclen+6
        ld      b, 3
sr_split:
        ld      l, (ix+0)
        ld      h, (ix+1)               ; d3 = sl[k]
        ld      d, h
        ld      e, l
        srl     h
        rr      l                       ; d3 >> 1
        ld      (ix+0), l
        ld      (ix+1), h               ; sl[k] = d3 >> 1
        ex      de, hl
        or      a
        sbc     hl, de
        ld      (ix+2), l
        ld      (ix+3), h               ; sl[k+1] = d3 - (d3 >> 1)
        inc     ix
        inc     ix
        djnz    sr_split
        xor     a
        ld      (length_offset), a
        ld      (counter), a
        ; a1_lookup = height_index * 2 + height_addr
        ld      hl, (height_index)
        add     hl, hl
        ld      de, (height_addr)
        add     hl, de
        ld      (a1_lookup), hl
        ld      hl, 512
        ld      (y_addr), hl
        ld      hl, 01FFh
        ld      (ROAD_UNK), hl
        ld      hl, 0
        ld      (ROAD_UNK+2), hl
        ld      hl, 2
        ld      (a3_o), hl
        ; height_final = (nh * (height_start - 100h)) >> 4
        ld      hl, (a1_lookup)
        call    hm16                    ; DE = nh
        ld      a, (height_start)       ; low byte = height_start - 100h
        ld      c, a
        ld      b, 0
        call    smul16
        ld      b, 4
        call    sar32
        ld      (height_final), hl
        ld      (height_final+2), de
        ; cpe = horizon_base << 4 (+ height_final in hold state)
        ld      hl, (horizon_base)
        call    sext
        ld      b, 4
        call    shl32
        ld      a, (height_ctrl2)
        cp      2
        jr      nz, sr_cpe
        ld      bc, (height_final)
        add     hl, bc
        ex      de, hl
        ld      bc, (height_final+2)
        adc     hl, bc
        ex      de, hl
sr_cpe:
        ld      (cpe), hl
        ld      (cpe+2), de
        ld      hl, 0200h
        ld      (scanline), hl
        ld      hl, 0
        ld      (total), hl
        ld      (total+2), hl
        ; fall into set_y_2044

set_y_2044:
        ; clamp cpe to 10000h
        ld      de, (cpe+2)
        bit     7, d
        jr      nz, s2_noclamp
        ld      a, d
        or      a
        jr      nz, s2_clamp
        ld      a, e
        cp      2
        jr      nc, s2_clamp            ; >= 20000h
        or      a
        jr      z, s2_noclamp           ; < 10000h
        ld      hl, (cpe)               ; 1xxxxh: clamp unless exactly 10000h
        ld      a, h
        or      l
        jr      z, s2_noclamp
s2_clamp:
        ld      hl, 0
        ld      (cpe), hl
        inc     hl
        ld      (cpe+2), hl
s2_noclamp:
        ld      hl, (cpe)
        ld      (d5_o), hl
        ld      hl, (cpe+2)
        ld      (d5_o+2), hl
        ; sec = seclen[length_offset] - 1
        ld      a, (length_offset)
        ld      l, a
        inc     a
        ld      (length_offset), a
        ld      h, 0
        add     hl, hl
        ld      de, seclen
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        dec     de                      ; sec
        ld      hl, (scanline)
        or      a
        sbc     hl, de
        ld      (scanline), hl
        bit     7, d
        jp      nz, s2_after            ; sec < 0
        inc     de                      ; sec + 1 entries
        ld      b, d
        ld      c, e
        ; IX -> road_y[y_addr]
        ld      hl, (y_addr)
        or      a
        sbc     hl, bc
        ld      (y_addr), hl
        ld      hl, (y_addr)
        add     hl, bc
        add     hl, hl
        ld      de, ROAD_Y
        add     hl, de
        ld      (s2_ptr), hl
        ; cpe4 = cpe << 4 (total is kept << 4, so road_y is its high word)
        push    bc
        ld      hl, (cpe)
        ld      de, (cpe+2)
        ld      b, 4
        call    shl32
        ld      (cpe4), hl
        ld      (cpe4+2), de
        pop     bc
        ld      a, (ry_write)           ; no frame after this tick: just the total
        or      a
        jr      nz, s2_write
        push    bc                      ; total += cpe4 * count (same sum, one step)
        ld      de, (cpe4)
        call    umul16                  ; DE:HL = count * low word
        ld      (s2_t), hl
        ld      (s2_t+2), de
        pop     bc
        ld      de, (cpe4+2)
        call    umul16                  ; HL = low word of count * high word
        ld      bc, (s2_t+2)
        add     hl, bc
        push    hl
        ld      hl, (total)
        ld      bc, (s2_t)
        add     hl, bc
        ld      (total), hl
        pop     bc
        ld      hl, (total+2)
        adc     hl, bc
        ld      (total+2), hl
        jp      s2_after
s2_write:
        ; the entries, written going down with PUSH (the stack pointer borrowed, interrupts
        ; held off meanwhile: at most 512 entries, about 1 ms): total += cpe4 each time
        ld      a, c
        dec     bc
        inc     b                       ; B = outer, C = inner count (as DJNZ on BC)
        ld      c, a
        push    bc
        exx
        pop     bc                      ; the counts in BC'
        exx
        push    ix
        ld      ix, (cpe4+2)            ; the step: high word in IX, low in BC
        ld      bc, (cpe4)
        ld      hl, (total)
        ld      de, (total+2)
        ld      a, i                    ; P/V = interrupts on?
        push    af
        di
        ld      (s2_sp), sp
        ld      sp, (s2_ptr)
s2_loop:
        add     hl, bc
        ld      a, e
        adc     a, ixl
        ld      e, a
        ld      a, d
        adc     a, ixh
        ld      d, a
        push    de                      ; road_y[]: the total's high word
        exx
        dec     c
        jr      nz, s2_cn
        dec     b
        jr      z, s2_wend
s2_cn:
        exx
        jp      s2_loop
s2_wend:
        exx
        ld      sp, (s2_sp)
        pop     af
        jp      po, s2_di
        ei
s2_di:
        pop     ix
        ld      (total), hl
        ld      (total+2), de
s2_after:
        ld      hl, counter
        inc     (hl)
        ld      a, (hl)
        cp      7
        jr      z, s2_end
        call    read_next_height
        jp      set_y_2044
s2_end:
        ld      hl, (a3_o)
        add     hl, hl
        ld      de, ROAD_UNK
        add     hl, de
        ld      (hl), 0
        inc     hl
        ld      (hl), 0
        ld      hl, (a1_lookup)
        call    hm16
        ld      a, d
        and     e
        inc     a
        ret     nz                      ; y != -1
        ld      hl, (height_lookup)
        ld      de, (height_lookup_wrk)
        or      a
        sbc     hl, de
        jr      nz, s2_e1
        ld      (height_lookup), hl     ; = 0
s2_e1:
        ld      a, 1
        ld      (height_ctrl), a
        ret

; cpe += height_final
add_hfinal:
        ld      hl, (cpe)
        ld      de, (height_final)
        add     hl, de
        ld      (cpe), hl
        ld      hl, (cpe+2)
        ld      de, (height_final+2)
        adc     hl, de
        ld      (cpe+2), hl
        ret

read_next_height:
        ld      a, (height_ctrl2)
        cp      1
        jr      nz, rn_2
        call    add_hfinal
        jp      set_elevation
rn_2:
        cp      2
        jp      z, set_elevation
        cp      3
        jr      nz, rn_flag
        ld      hl, (height_index)
        ld      de, 6
        or      a
        sbc     hl, de
        jr      c, rn_flag
        call    add_hfinal
        jp      set_elevation
rn_flag:
        ; cpe = (hm16(a1) << 4) + d5_o ; a1 += 2
        ld      hl, (a1_lookup)
        call    hm16
        inc     hl
        inc     hl
        ld      (a1_lookup), hl
        ex      de, hl
        call    sext
        ld      b, 4
        call    shl32
        ld      bc, (d5_o)
        add     hl, bc
        ex      de, hl
        ld      bc, (d5_o+2)
        adc     hl, bc
        ex      de, hl
        ld      (cpe), hl
        ld      (cpe+2), de
        ld      a, (counter)
        cp      1
        jr      nz, set_elevation
        ; cpe -= height_final; elevation from comparison with horizon_base << 4
        ld      bc, (height_final)
        or      a
        sbc     hl, bc
        ld      (cpe), hl
        ex      de, hl
        ld      bc, (height_final+2)
        sbc     hl, bc
        ld      (cpe+2), hl
        ld      hl, (horizon_base)
        call    sext
        ld      b, 4
        call    shl32                   ; hs
        ; compare cpe with hs (32-bit signed): t = cpe - hs
        ld      b, d
        ld      c, e
        ex      de, hl                  ; DE = hs low, BC = hs high
        ld      hl, (cpe)
        or      a
        sbc     hl, de
        push    af                      ; keep the borrow for the high word
        ld      a, h
        or      l
        ld      (rn_lowz), a
        pop     af
        ld      hl, (cpe+2)
        sbc     hl, bc
        jp      pe, rn_ovf
        jp      m, rn_down
        ld      a, h
        or      l
        ld      hl, rn_lowz
        or      (hl)
        jr      z, set_elevation        ; equal
        ld      a, 1
        ld      (elevation), a
        jr      set_elevation
rn_ovf:
        jp      p, rn_down              ; overflow flips the sign
        ld      a, 1
        ld      (elevation), a
        jr      set_elevation
rn_down:
        ld      a, 0FFh
        ld      (elevation), a
        ; fall into set_elevation

set_elevation:
        ; d5_o -= cpe
        ld      hl, (d5_o)
        ld      de, (cpe)
        or      a
        sbc     hl, de
        ld      (d5_o), hl
        ld      hl, (d5_o+2)
        ld      de, (cpe+2)
        sbc     hl, de
        ld      (d5_o+2), hl
        ld      de, (d5_o)
        ld      a, h
        or      l
        or      d
        or      e
        ret     z
        ; road_unk[a3++] = scanline; road_unk[a3++] = bits 12..27 of |total|
        ld      hl, (a3_o)
        add     hl, hl
        ld      de, ROAD_UNK
        add     hl, de
        ld      de, (scanline)
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        push    hl
        ld      hl, (total)             ; total is kept << 4: |total| bits 12..27
        ld      de, (total+2)           ; are the high word of |total << 4|
        bit     7, d
        call    nz, neg32
        pop     hl
        ld      (hl), e
        inc     hl
        ld      (hl), d
        ld      hl, (a3_o)
        inc     hl
        inc     hl
        ld      (a3_o), hl
        ret
rn_lowz DB      0

set_y_horizon:
        ; d2 = (horizon_base << 4) + ((horizon_mod * (height_start - 100h)) >> 4)
        ld      de, (horizon_mod)
        ld      a, (height_start)
        ld      c, a
        ld      b, 0
        call    smul16
        ld      b, 4
        call    sar32
        ld      (yh_d2), hl
        ld      (yh_d2+2), de
        ld      hl, (horizon_base)
        call    sext
        ld      b, 4
        call    shl32
        ld      bc, (yh_d2)
        add     hl, bc
        ld      (yh_d2), hl
        ex      de, hl
        ld      bc, (yh_d2+2)
        adc     hl, bc
        ld      (yh_d2+2), hl
        ; 512 entries: th += d2; road_y[--a0] = bits 12..27 of th
        ld      a, (ry_write)           ; (only when a frame follows)
        or      a
        jp      z, yh_done
        ld      ix, ROAD_Y+1024
        ld      hl, 0
        ld      de, 0
        ld      bc, 512
yh_loop:
        push    bc
        ld      bc, (yh_d2)
        add     hl, bc
        ex      de, hl
        ld      bc, (yh_d2+2)
        adc     hl, bc
        ex      de, hl
        ld      a, h
        ld      c, e
        ld      b, d
        srl     b
        rr      c
        rra
        srl     b
        rr      c
        rra
        srl     b
        rr      c
        rra
        srl     b
        rr      c
        rra
        dec     ix
        dec     ix
        ld      (ix+0), a
        ld      (ix+1), c
        pop     bc
        dec     bc
        ld      a, b
        or      c
        jr      nz, yh_loop
yh_done:
        ld      hl, 0
        ld      (ROAD_UNK), hl
        ld      hl, (height_start)
        ld      de, 01FFh
        or      a
        sbc     hl, de
        ret     nz
        ld      hl, (height_addr)
        call    hm16
        ld      (horizon_base), de
        ld      hl, (height_lookup)
        ld      de, (height_lookup_wrk)
        or      a
        sbc     hl, de
        jr      nz, yh_e
        ld      (height_lookup), hl
yh_e:
        ld      a, 1
        ld      (height_ctrl), a
        ret
yh_d2   DS      4

; ---------------------------------------------------------------------------
; set_horizon_y: smooth the crests listed in road_unk (ORoad::set_horizon_y)
set_horizon_y:
        ld      a, (ry_write)           ; smooths the written heights: only when drawn
        or      a
        ret     z
        ld      ix, ROAD_UNK
hy_loop:
        ld      l, (ix+0)
        ld      h, (ix+1)
        ld      a, h
        or      l
        ret     z
        ld      (hy_d0), hl
        ; d7 = d0 >> 3
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        ld      (hy_d7), hl
        ; d6 = d7 + d0 - 1FFh
        ld      de, (hy_d0)
        add     hl, de
        ld      de, 01FFh
        or      a
        sbc     hl, de
        jr      z, hy_nd6
        bit     7, h
        jr      nz, hy_nd6
        ; d6 > 0: d7 = (2*d7 - d6) >> 1, d0 = 1FFh - d7
        ex      de, hl                  ; DE = d6
        ld      hl, (hy_d7)
        add     hl, hl
        or      a
        sbc     hl, de
        sra     h
        rr      l
        ld      (hy_d7), hl
        ex      de, hl
        ld      hl, 01FFh
        or      a
        sbc     hl, de
        ld      (hy_d0), hl
hy_nd6:
        ld      hl, (hy_d7)
        sra     h
        rr      l                       ; d6 = d7 >> 1
        ld      (hy_d6), hl
        ld      de, 3
        call    cmps
        ret     c                       ; d6 <= 2
        ; indices
        ld      hl, (hy_d0)
        ld      de, (hy_d7)
        or      a
        sbc     hl, de
        ld      (hy_i0), hl             ; d0 - d7  (also a2)
        call    hy_ry
        ld      (hy_v0), de
        ld      hl, (hy_d0)
        ld      de, (hy_d6)
        or      a
        sbc     hl, de
        call    hy_ry
        ld      (hy_v1), de
        ld      hl, (hy_d0)
        call    hy_ry
        ld      (hy_v2), de
        ld      hl, (hy_d0)
        ld      de, (hy_d6)
        add     hl, de
        call    hy_ry
        ld      (hy_v3), de
        ld      hl, (hy_d0)
        ld      de, (hy_d7)
        add     hl, de
        call    hy_ry
        ld      (hy_v4), de
        ; t2 = ((v2 + v0 + v4) * 5555h) >> 16
        ld      hl, (hy_v2)
        ld      de, (hy_v0)
        add     hl, de
        ld      de, (hy_v4)
        add     hl, de
        call    hy_third
        ld      (hy_t2), de
        ; t1 = ((v1 + v0 + t2) * 5555h) >> 16
        ld      hl, (hy_v1)
        ld      de, (hy_v0)
        add     hl, de
        ld      de, (hy_t2)
        add     hl, de
        call    hy_third
        ld      (hy_t1), de
        ; t3 = ((v3 + v4 + t2) * 5555h) >> 16
        ld      hl, (hy_v3)
        ld      de, (hy_v4)
        add     hl, de
        ld      de, (hy_t2)
        add     hl, de
        call    hy_third
        ld      (hy_t3), de
        ; e0 = v0 - t1, e1 = t1 - t2, e2 = t2 - t3, e3 = t3 - v4, each (e << 2) / d6
        ld      hl, (hy_v0)
        ld      de, (hy_t1)
        call    hy_e
        ld      (hy_e0), hl
        ld      hl, (hy_t1)
        ld      de, (hy_t2)
        call    hy_e
        ld      (hy_e1), hl
        ld      hl, (hy_t2)
        ld      de, (hy_t3)
        call    hy_e
        ld      (hy_e2), hl
        ld      hl, (hy_t3)
        ld      de, (hy_v4)
        call    hy_e
        ld      (hy_e3), hl
        ; write 4 * d6 entries from a2: road_y = d5 >> 2, d5 -= e
        ld      hl, (hy_i0)
        add     hl, hl
        ld      de, ROAD_Y
        add     hl, de
        ld      (hy_ptr), hl
        ld      hl, (hy_v0)
        add     hl, hl
        add     hl, hl
        ld      (hy_d5), hl
        ld      iy, hy_e0
        ld      c, 4
hy_seg:
        ld      a, (hy_d6)
        ld      b, a
hy_w:
        ld      hl, (hy_d5)
        ld      d, h
        ld      e, l
        sra     d
        rr      e
        sra     d
        rr      e
        push    hl
        ld      hl, (hy_ptr)
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      (hy_ptr), hl
        pop     hl
        ld      e, (iy+0)
        ld      d, (iy+1)
        or      a
        sbc     hl, de
        ld      (hy_d5), hl
        djnz    hy_w
        inc     iy
        inc     iy
        dec     c
        jr      nz, hy_seg
        inc     ix
        inc     ix
        inc     ix
        inc     ix
        jp      hy_loop

hy_ry:                                  ; DE = road_y[HL]
        add     hl, hl
        ld      de, ROAD_Y
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ret
hy_third:                               ; DE = (HL * 5555h) >> 16 (signed)
        ld      b, h
        ld      c, l
        ld      de, 5555h
        jp      smul16
hy_e:                                   ; HL = ((HL - DE) << 2) / d6
        or      a
        sbc     hl, de
        add     hl, hl
        add     hl, hl
        ld      bc, (hy_d6)
        jp      sdiv16

hy_d0   DW 0
hy_d7   DW 0
hy_d6   DW 0
hy_i0   DW 0
hy_v0   DW 0
hy_v1   DW 0
hy_v2   DW 0
hy_v3   DW 0
hy_v4   DW 0
hy_t1   DW 0
hy_t2   DW 0
hy_t3   DW 0
hy_e0   DW 0
hy_e1   DW 0
hy_e2   DW 0
hy_e3   DW 0
hy_d5   DW 0
hy_ptr  DW 0

; ---------------------------------------------------------------------------
; do_road_data: LINE_SEL[y] = road ROM line for arcade line y, FFFFh = sky.
; A new screen line starts when road_y >> 4 increases, i.e. when road_y reaches
; the threshold ((this) + 1) * 16.
do_road_data:
        ld      hl, LINE_SEL
        ld      de, LINE_SEL+1
        ld      bc, 2*224-1
        ld      (hl), 0FFh
        ldir
        ld      hl, 01FFh
        ld      (LINE_SEL+2*223), hl
        ld      hl, (ROAD_Y+2*511)
        call    rd_thresh               ; DE = threshold
        ld      a, 254
        ld      (rd_scan), a
        ld      ix, LINE_SEL+2*223
        ld      hl, ROAD_Y+2*510+1      ; high byte of road_y[510]
        ld      bc, 01FEh               ; sel
rd_loop:
        ld      a, (hl)
        dec     hl
        push    hl
        ld      l, (hl)
        ld      h, a                    ; nxt
        ; nxt >= threshold ? (no overflow: values are small)
        or      a
        sbc     hl, de
        jp      m, rd_skip
        add     hl, de
        call    rd_thresh
        ld      a, (rd_scan)
        dec     a
        jr      z, rd_done
        ld      (rd_scan), a
        dec     ix
        dec     ix
        push    ix
        pop     hl
        push    de
        ld      de, LINE_SEL
        or      a
        sbc     hl, de
        pop     de
        jr      c, rd_done              ; y < 0
        ld      (ix+0), c
        ld      (ix+1), b
rd_skip:
        pop     hl
        dec     hl
        dec     bc
        ld      a, b
        or      c
        jr      nz, rd_loop
        ; ------------------------------------------------------------------
        ; sky above the road (CannonBall do_road_data, "fill horizon"): colour
        ; d7 = 255 - (road_y[1] >> 4) - scanline, +1 every 2 lines going up, held
        ; at 3Fh (where the arcade's background layer shows). SKYCOL[y], y = line.
        ld      hl, (ROAD_Y+2)
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l                       ; src_next
        ex      de, hl
        ld      hl, 255
        or      a
        sbc     hl, de
        ld      a, (rd_scan)
        ld      e, a
        ld      d, 0
        or      a
        sbc     hl, de                  ; d7
        bit     7, h
        jr      z, sk_pos
        ld      hl, 0
sk_pos:
        ld      a, h
        or      a
        jr      nz, sk_top
        ld      a, l
        cp      40h
        jr      c, sk_go
sk_top:
        ld      a, 3Fh
sk_go:
        ld      c, a                    ; colour
        ld      a, (rd_scan)
        sub     32                      ; first sky line y = scanline - 32
        ret     c
        ld      e, a
        ld      d, 0
        ld      hl, SKYCOL
        add     hl, de
        inc     a
        ld      b, a                    ; lines y .. 0
        ld      e, 0                    ; k & 1
sk_line:
        ld      (hl), c
        dec     hl
        ld      a, e
        xor     1
        ld      e, a
        jr      nz, sk_nx               ; +1 every 2 lines
        ld      a, c
        cp      3Fh
        jr      nc, sk_nx
        inc     c
sk_nx:
        djnz    sk_line
        ret
rd_done:
        pop     hl
        ret

; DE = ((HL >> 4) + 1) << 4  (arithmetic)
rd_thresh:
        ld      a, l
        and     0F0h
        ld      e, a
        ld      d, h
        ex      de, hl
        ld      de, 16
        add     hl, de
        ex      de, hl
        ret

sar4:
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        ret
rd_this DW      0
rd_scan DB      0
