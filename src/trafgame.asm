; ---------------------------------------------------------------------------
; Next-Run: traffic (HUD page), after CannonBall's OTraffic: up to 8 cars spawned at the
; horizon on alternate sides (a random lane, speed 200 + rnd, model from the TYPE
; table), closing on the player at their speed minus the player's, moving over a lane
; to get round a car ahead, slowing when hemmed in; overtaken: +20,000; hit: the
; player's speed falls to the car's - 80, the rebound sound.
;
; trf_tick runs each game tick (hd_tick), trf_draw each picture (before the scenery's
; draw): it projects each car as the arcade (x = road_x[z16] + xw * z16 >> 9, bottom on
; road_y[z16]), picks its picture (model, angle from where it is, flat / uphill) and
; size, and leaves vis records (scnpage's format) at TRF_VIS in SCN_BUFPG, where the
; scenery's sd_collect takes them into its depth sort.
; ---------------------------------------------------------------------------

TV_LEN      EQU 22                      ; scnpage's V_LEN
TRF_GBASE   EQU (TRF_PAT_PG-SPR_PAT_PG)*64  ; traffic pattern g in scnpage's numbering
NTRF        EQU 8
T_EN        EQU 0                       ; 0 free, 1 entry (no collisions yet), 2 running
T_RHS       EQU 1
T_Z         EQU 2                       ; 16.16, low byte first
T_Z16       EQU 4                       ; its whole part
T_XW1       EQU 6
T_XW2       EQU 8
T_TYPE      EQU 10                      ; props entry 0-19
T_OSPD      EQU 11
T_SPD       EQU 13
T_PROX      EQU 15
T_NSPD      EQU 16
T_FX        EQU 18
T_SX        EQU 19                      ; screen x from the centre (arcade pixels), last picture
T_SW        EQU 21                      ; width on screen
T_LEN       EQU 23

; trf_reset: no traffic; A = 1: stage 1's start (the cars on the grid ahead, right side)
trf_reset:
        push    af
        ld      hl, trf_tab
        ld      de, trf_tab+1
        ld      bc, NTRF*T_LEN-1
        ld      (hl), 0
        ldir
        xor     a
        ld      (tr_cnt), a
        ld      (tr_loc), a
        ld      hl, 0
        ld      (tr_avg), hl
        ld      a, 12
        ld      (tr_wc), a
        ld      (tr_wr), a
        pop     af
        or      a
        ret     z
        ld      hl, tr_grid             ; z16, z low, xw, type: init_stage1_traffic
        ld      ix, trf_tab
        ld      b, 5
tg_l:
        ld      (ix+T_EN), 1
        ld      (ix+T_RHS), 1
        ld      a, (hl)
        ld      (ix+T_Z16), a
        inc     hl
        ld      a, (hl)
        ld      (ix+T_Z16+1), a
        inc     hl
        ld      a, (hl)
        ld      (ix+T_Z), a
        inc     hl
        ld      a, (hl)
        ld      (ix+T_Z+1), a
        inc     hl
        ld      a, (hl)
        ld      (ix+T_XW1), a
        ld      (ix+T_XW2), a
        rlca
        sbc     a, a
        ld      (ix+T_XW1+1), a
        ld      (ix+T_XW2+1), a
        inc     hl
        ld      a, (hl)
        ld      (ix+T_TYPE), a
        inc     hl
        ld      (ix+T_OSPD), 0D4h
        ld      de, T_LEN
        add     ix, de
        djnz    tg_l
        ret
tr_grid     DB  40h, 01h, 20h, 0F5h, 0, 0
            DB  40h, 01h, 0E0h, 04h, 70h, 3
            DB  40h, 01h, 0E0h, 04h, 90h, 4
            DB  0D0h, 01h, 0E0h, 04h, 70h, 5
            DB  0D0h, 01h, 0E0h, 04h, 90h, 6

; ---------------------------------------------------------------------------
; trf_tick: each game tick
trf_tick:
        ld      a, (start_st)           ; the start's countdown: everyone waits for green
        or      a
        ret     nz
        ld      a, (split_state)        ; (none at the split for now)
        or      a
        jr      z, tt_ns
        xor     a
        jp      trf_reset
tt_ns:
        call    tr_spawn
        ; traffic to traffic: who is near whom (z order), the average speed
        call    tr_logic
        ld      ix, trf_tab
        ld      b, NTRF
tt_l:
        push    bc
        ld      a, (ix+T_EN)
        or      a
        call    nz, tr_car
        ld      de, T_LEN
        add     ix, de
        pop     bc
        djnz    tt_l
        ret

; tr_spawn: the wheel palette cycle; a new car every 32 ticks while under the stage's
; maximum (normal difficulty: 3, 4, 5, 6, 7)
tr_spawn:
        ld      a, (bon_st)
        ld      b, a
        ld      a, (start_st)           ; (not during the start's countdown)
        or      b
        ret     nz
        ld      hl, tr_spc
        inc     (hl)
        ld      hl, (tr_avg)
        ld      a, h
        or      l
        jr      z, ts_nw
        ld      b, 5                    ; wheel_reset = 11 - avg >> 5
ts_sh:
        srl     h
        rr      l
        djnz    ts_sh
        ld      a, 11
        sub     l
        ld      (tr_wr), a
        ld      hl, tr_wc
        dec     (hl)
        jr      nz, ts_w1
        ld      (hl), a
        xor     a
        ld      (tr_pcy), a
        jr      ts_nw
ts_w1:
        srl     a
        cp      (hl)
        jr      nz, ts_nw
        ld      a, 1
        ld      (tr_pcy), a
ts_nw:
        ld      a, (traf_max)           ; at most 1 / 2 / 3 on the road (LEVEL)
        ld      b, a
        call    tr_active
        cp      b
        ret     nc
        ld      ix, trf_tab             ; spread out: none still near the horizon
        ld      b, NTRF
ts_hz:
        ld      a, (ix+T_EN)
        or      a
        jr      z, ts_hn
        ld      a, (ix+T_Z16+1)
        or      a
        jr      nz, ts_hn
        ld      a, (ix+T_Z16)
        cp      0A0h
        ret     c
ts_hn:
        ld      de, T_LEN
        add     ix, de
        djnz    ts_hz
        ld      a, (tr_spc)             ; bit 5 changed: every 32 ticks
        ld      b, a
        dec     a
        xor     b
        and     20h
        ret     z
        ld      ix, trf_tab
        ld      b, NTRF
ts_f:
        ld      a, (ix+T_EN)
        or      a
        jr      z, tr_new
        ld      de, T_LEN
        add     ix, de
        djnz    ts_f
        ret

; tr_new: a car at the horizon in slot IX
tr_new:
        push    ix
        pop     hl
        ld      d, h
        ld      e, l
        inc     de
        ld      bc, T_LEN-1
        ld      (hl), 0
        ldir
        ld      (ix+T_EN), 2
        ld      (ix+T_Z16), 1           ; z 1.0
        call    tr_rnd                  ; HL random
        ld      a, l
        and     6
        rrca
        ld      e, a
        ld      d, 0
        ld      a, (tr_loc)
        inc     a
        ld      (tr_loc), a
        rrca
        push    hl
        ld      hl, tr_lane_l
        jr      c, tn_s
        ld      hl, tr_lane_r
        ld      (ix+T_RHS), 1
tn_s:
        add     hl, de
        ld      a, (hl)
        pop     hl
        ld      (ix+T_XW1), a
        ld      (ix+T_XW2), a
        rlca
        sbc     a, a
        ld      (ix+T_XW1+1), a
        ld      (ix+T_XW2+1), a
        ld      a, l                    ; rnd (byte, signed) >> 2
        sra     a
        sra     a
        ld      c, a
        add     a, 200                  ; speed: 200 + rnd >> 2 (168-231)
        ld      (ix+T_OSPD), a
        ld      (ix+T_OSPD+1), 0
        ld      hl, (tr_avg)
        ld      (ix+T_SPD), l
        ld      (ix+T_SPD+1), h
        ld      a, c                    ; model: TYPE[c + 20h]
        add     a, 20h
        ld      e, a
        ld      d, 0
        ld      hl, tr_types
        add     hl, de
        ld      a, (hl)
        ld      (ix+T_TYPE), a
        ret
tr_lane_l   DB  0, 90h, 90h, 70h        ; 0, -70h, -70h, 70h
tr_lane_r   DB  0, 90h, 70h, 70h
tr_types    DB  00h, 01h, 02h, 03h, 04h, 00h, 01h, 02h, 03h, 06h, 07h, 05h, 06h, 07h, 08h, 09h
            DB  0Ah, 0Bh, 08h, 09h, 0Ah, 0Bh, 08h, 09h, 0Ah, 0Bh, 0Ch, 0Dh, 0Ch, 0Dh, 0Ch, 0Dh
            DB  0Ch, 0Dh, 0Ch, 0Dh, 0Eh, 0Fh, 0Eh, 0Fh, 0Eh, 0Fh, 0Eh, 0Fh, 0Eh, 0Fh, 0Eh, 0Fh
            DB  11h, 11h, 11h, 10h, 10h, 10h, 12h, 12h, 12h, 13h, 13h, 13h, 0Fh, 0Fh, 0Fh, 0Fh

; tr_active: A = cars on the road
tr_active:
        ld      hl, trf_tab
        ld      de, T_LEN
        ld      c, 0
        ld      a, NTRF
ta_l:
        push    af
        ld      a, (hl)
        or      a
        jr      z, ta_n
        inc     c
ta_n:
        add     hl, de
        pop     af
        dec     a
        jr      nz, ta_l
        ld      a, c
        ret

; tr_rnd: HL = next xorshift value
tr_rnd:
        ld      hl, (tr_seed)
        ld      a, h
        rra
        ld      a, l
        rra
        xor     h
        ld      h, a
        ld      a, l
        rra
        ld      a, h
        rra
        xor     l
        ld      l, a
        xor     h
        ld      h, a
        ld      (tr_seed), hl
        ret

; tr_logic: the cars by distance, far to near; a car close behind another (within
; 1.75 x its z, lanes under 80h apart) is marked on that side and given its speed;
; the average speed
tr_logic:
        ld      ix, trf_tab
        ld      b, NTRF
        ld      c, 0
        ld      hl, tr_ord
tl_c:
        ld      (ix+T_PROX), 0
        ld      a, (ix+T_EN)
        or      a
        jr      z, tl_cn
        push    ix
        pop     de
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        inc     c
tl_cn:
        ld      de, T_LEN
        add     ix, de
        djnz    tl_c
        ld      a, c
        ld      (tr_cnt), a
        cp      2
        jp      c, tl_avg
        ; bubble sort on z16, far (small) first
tl_bs:
        xor     a
        ld      (tr_i), a               ; swapped
        ld      a, (tr_cnt)
        dec     a
        ld      b, a
        ld      iy, tr_ord
tl_b1:
        ld      l, (iy+0)
        ld      h, (iy+1)
        push    hl
        pop     ix
        ld      l, (iy+2)
        ld      h, (iy+3)
        push    hl
        ld      e, (ix+T_Z16)
        ld      d, (ix+T_Z16+1)
        pop     ix
        ld      l, (ix+T_Z16)
        ld      h, (ix+T_Z16+1)
        or      a
        sbc     hl, de                  ; z(k+1) - z(k) < 0: swap
        jr      nc, tl_b2
        ld      a, (iy+0)
        ld      c, (iy+2)
        ld      (iy+2), a
        ld      (iy+0), c
        ld      a, (iy+1)
        ld      c, (iy+3)
        ld      (iy+3), a
        ld      (iy+1), c
        ld      a, 1
        ld      (tr_i), a
tl_b2:
        inc     iy
        inc     iy
        djnz    tl_b1
        ld      a, (tr_i)
        or      a
        jr      nz, tl_bs
        ; pairs: first = ord[0], next = ord[k]
        ld      hl, (tr_ord)
        ld      (tr_first), hl
        ld      a, 1
        ld      (tr_i), a
tl_p:
        ld      a, (tr_cnt)
        ld      b, a
        ld      a, (tr_i)
        cp      b
        jp      nc, tl_avg
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, tr_ord
        add     hl, de
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
        push    hl
        pop     iy                      ; next
        ld      ix, (tr_first)
        ld      l, (ix+T_Z16)
        ld      h, (ix+T_Z16+1)
        ld      de, 40h
        call    cmps
        jr      c, tl_pn                ; first z16 < 40h
        ld      d, h                    ; z16 * 1.75
        ld      e, l
        srl     d
        rr      e
        add     hl, de
        srl     d
        rr      e
        add     hl, de
        ld      e, (iy+T_Z16)
        ld      d, (iy+T_Z16+1)
        or      a
        sbc     hl, de                  ; z * 1.75 <= next z: not close
        jr      c, tl_pn
        jr      z, tl_pn
        set     2, (iy+T_PROX)
        ld      l, (ix+T_XW1)
        ld      h, (ix+T_XW1+1)
        ld      e, (iy+T_XW1)
        ld      d, (iy+T_XW1+1)
        or      a
        sbc     hl, de                  ; first - next
        push    hl
        call    abs_hl
        ld      de, 80h
        call    cmps
        pop     hl
        jr      nc, tl_pn
        bit     7, h
        jr      nz, tl_neg
        set     1, (ix+T_PROX)
        set     0, (iy+T_PROX)
        jr      tl_sp
tl_neg:
        set     0, (ix+T_PROX)
        set     1, (iy+T_PROX)
tl_sp:
        ld      a, (ix+T_SPD)
        ld      (iy+T_NSPD), a
        ld      a, (ix+T_SPD+1)
        ld      (iy+T_NSPD+1), a
tl_pn:
        ld      (tr_first), iy
        ld      hl, tr_i
        inc     (hl)
        jp      tl_p
tl_avg:
        ; average speed of the cars
        ld      a, (tr_cnt)
        or      a
        ret     z
        ld      ix, trf_tab
        ld      b, NTRF
        ld      hl, 0
tl_a:
        ld      a, (ix+T_EN)
        or      a
        jr      z, tl_an
        ld      e, (ix+T_SPD)
        ld      d, (ix+T_SPD+1)
        add     hl, de
tl_an:
        ld      de, T_LEN
        add     ix, de
        djnz    tl_a
        ld      a, (tr_cnt)
        ld      c, a
        call    tr_div8                 ; HL = HL / C
        ld      (tr_avg), hl
        ret

tr_div8:                                ; HL = HL / C (C > 0)
        xor     a
        ld      b, 16
td8_l:
        add     hl, hl
        rla
        jr      c, td8_s
        cp      c
        jr      c, td8_n
td8_s:
        sub     c
        inc     l
td8_n:
        djnz    td8_l
        ret

; ---------------------------------------------------------------------------
; tr_car: car IX's tick (tick_spawned_sprite, move_spawned_sprite, update_props)
tr_car:
        ld      a, (ix+T_EN)
        cp      1
        jr      nz, tc_run
        ld      hl, (road_pos+2)        ; on the grid: no collisions before position 80h
        ld      de, 80h
        or      a
        sbc     hl, de
        jr      c, tc_move
        ld      (ix+T_EN), 2
tc_run:
        call    tr_coll
        ld      l, (ix+T_Z16)           ; far: no lane thinking
        ld      h, (ix+T_Z16+1)
        ld      de, 101h
        or      a
        sbc     hl, de
        jr      c, tc_move
        ; x_diff = xw1 + car_x - road_width
        ld      l, (ix+T_XW1)
        ld      h, (ix+T_XW1+1)
        ld      de, (car_x)
        add     hl, de
        ld      de, (road_width+2)
        or      a
        sbc     hl, de
        push    hl
        call    abs_hl
        ld      de, 0A0h
        or      a
        sbc     hl, de
        pop     hl
        jr      nc, tc_move
        bit     7, h
        jr      nz, tc_xl
        set     1, (ix+T_PROX)
        jr      tc_xr
tc_xl:
        set     0, (ix+T_PROX)
tc_xr:
        ld      l, (ix+T_XW1)           ; (Rev A) a car in an outside lane
        ld      h, (ix+T_XW1+1)
        ld      de, 70h
        or      a
        sbc     hl, de
        jr      nz, tc_x2
        set     0, (ix+T_PROX)
        jr      tc_move
tc_x2:
        ld      de, -0E0h
        add     hl, de                  ; xw1 + 70h == 0 ?
        ld      a, h
        or      l
        jr      nz, tc_move
        set     1, (ix+T_PROX)
tc_move:
        ld      a, (ix+T_PROX)
        and     3
        jr      z, tm_free
        xor     3
        jr      nz, tm_side
        ; hemmed in both sides: the speed of the car ahead (at least 70h)
        ld      l, (ix+T_NSPD)
        ld      h, (ix+T_NSPD+1)
        ld      de, 70h
        call    cmps
        jr      nc, tm_hs
        ex      de, hl
tm_hs:
        ld      (ix+T_SPD), l
        ld      (ix+T_SPD+1), h
        jp      tr_props
tm_side:
        rrca
        jr      nc, tm_left
        ld      l, (ix+T_XW2)           ; try right: xw2 <= 0: += 70h
        ld      h, (ix+T_XW2+1)
        ld      a, h
        or      l
        jr      z, tm_r
        bit     7, h
        jr      z, tm_lane
tm_r:
        ld      de, 70h
        add     hl, de
        jr      tm_sx
tm_left:
        ld      l, (ix+T_XW2)           ; try left: xw2 >= 0: -= 70h
        ld      h, (ix+T_XW2+1)
        bit     7, h
        jr      nz, tm_lane
        ld      de, -70h
        add     hl, de
tm_sx:
        ld      (ix+T_XW2), l
        ld      (ix+T_XW2+1), h
        jr      tm_lane
tm_free:
        ; back towards its own speed, 2 a tick at most
        ld      l, (ix+T_OSPD)
        ld      h, (ix+T_OSPD+1)
        ld      e, (ix+T_SPD)
        ld      d, (ix+T_SPD+1)
        or      a
        sbc     hl, de
        ld      de, 2
        call    cmps
        jr      c, tf_1
        ex      de, hl                  ; > 2: 2
tf_1:
        ld      de, -2
        call    cmps
        jr      nc, tf_2
        ex      de, hl                  ; < -2: -2
tf_2:
        ld      e, (ix+T_SPD)
        ld      d, (ix+T_SPD+1)
        add     hl, de
        ld      (ix+T_SPD), l
        ld      (ix+T_SPD+1), h
tm_lane:
        ; towards xw2, 4 a tick, if that side is clear
        ld      l, (ix+T_XW2)
        ld      h, (ix+T_XW2+1)
        ld      e, (ix+T_XW1)
        ld      d, (ix+T_XW1+1)
        or      a
        sbc     hl, de
        jr      z, tr_props
        bit     7, h
        jr      nz, tl_mr
        bit     0, (ix+T_PROX)
        jr      nz, tr_props
        ld      hl, 4
        jr      tl_mv
tl_mr:
        bit     1, (ix+T_PROX)
        jr      nz, tr_props
        ld      hl, -4
tl_mv:
        add     hl, de
        ld      (ix+T_XW1), l
        ld      (ix+T_XW1+1), h
; tr_props: z += ((speed - car speed) * z16) << 5; gone behind / overtaken
tr_props:
        ld      hl, (speed)
        ld      e, (ix+T_SPD)
        ld      d, (ix+T_SPD+1)
        or      a
        sbc     hl, de
        ex      de, hl
        ld      c, (ix+T_Z16)
        ld      b, (ix+T_Z16+1)
        call    smul16                  ; DE:HL
        ld      b, 5
tp_s:
        add     hl, hl
        rl      e
        rl      d
        djnz    tp_s
        ld      a, (ix+T_Z)
        add     a, l
        ld      (ix+T_Z), a
        ld      a, (ix+T_Z+1)
        adc     a, h
        ld      (ix+T_Z+1), a
        ld      a, (ix+T_Z+2)
        adc     a, e
        ld      (ix+T_Z+2), a
        ld      a, (ix+T_Z+3)
        adc     a, d
        ld      (ix+T_Z+3), a
        ld      l, (ix+T_Z16)
        ld      h, (ix+T_Z16+1)
        bit     7, h
        jr      nz, tr_hide             ; behind the horizon again
        ld      a, h
        or      l
        jr      z, tr_hide
        ld      de, 200h
        or      a
        sbc     hl, de
        ret     c
        ; overtaken: + 20,000 (BCD, low byte first)
        ld      a, (bon_st)
        or      a
        jr      nz, tr_hide
        ld      hl, st_score+2
        ld      a, (hl)
        add     a, 2
        daa
        ld      (hl), a
        inc     hl
        ld      a, (hl)
        adc     a, 0
        daa
        ld      (hl), a
tr_hide:
        ld      (ix+T_EN), 0
        ret

; tr_coll: car IX against the player (check_collision), from its last picture's x, width
tr_coll:
        ld      c, 0                    ; the sound (fx) this tick
        ld      l, (ix+T_Z16)
        ld      h, (ix+T_Z16+1)
        ld      de, 1D8h
        or      a
        sbc     hl, de
        jr      c, tco_fx
        ld      l, (ix+T_SW)            ; w/2 + w/8 + w/16
        ld      h, (ix+T_SW+1)
        srl     h
        rr      l
        ld      d, h
        ld      e, l
        srl     h
        rr      l
        srl     h
        rr      l
        push    hl
        srl     h
        rr      l
        pop     bc
        add     hl, bc
        add     hl, de
        ex      de, hl                  ; DE = w'
        ld      l, (ix+T_SX)
        ld      h, (ix+T_SX+1)
        push    hl
        or      a
        sbc     hl, de                  ; x - w' < 0 ?
        pop     hl
        ld      c, 0
        bit     7, h
        jr      nz, tco_l
        ; x >= 0: hit if x - w' < 0
        or      a
        sbc     hl, de
        jr      nc, tco_fx
        jr      tco_hit
tco_l:
        add     hl, de                  ; x < 0: hit if x + w' > 0
        bit     7, h
        jr      nz, tco_fx
        ld      a, h
        or      l
        jr      z, tco_fx
tco_hit:
        ld      l, (ix+T_SPD)           ; the player's speed: the car's - 80 (at least 0)
        ld      h, (ix+T_SPD+1)
        ld      de, 80
        or      a
        sbc     hl, de
        jr      nc, tco_s
        ld      hl, 0
tco_s:
        ld      (speed), hl
        ld      c, 90h                  ; REBOUND
tco_fx:
        ld      a, (ix+T_FX)
        ld      (ix+T_FX), c
        or      a
        ret     nz
        ld      a, c
        or      a
        ret     z
        ld      (trf_snd), a             ; a new hit: the sound, maybe all sides "near"
        call    tr_rnd
        bit     0, l
        ret     z
        ld      (ix+T_PROX), 0FFh
        ret

; ---------------------------------------------------------------------------
; trf_start: a new stage from the start: no traffic (stage 1: the cars on the grid)
trf_start:
        ld      a, (stage)
        or      a
        ld      a, 0
        jp      nz, trf_reset
        inc     a
        jp      trf_reset

; trf_draw: each picture: the cars' vis records for the scenery's depth sort
trf_draw:
        ld      a, 57h
        call    nr_rd
        ld      (tr_s7), a
        ld      a, (trf_ipg)            ; the traffic index (props at 1A00h)
        NREGA   50h
        xor     a
        ld      (tr_nv), a
        ld      hl, (1FFEh)             ; converted? ("TR")
        ld      de, 'R'*256+'T'
        or      a
        sbc     hl, de
        jr      nz, td_none
        ; flat or uphill pictures: from how high the road's far end is
        ld      hl, (ROAD_Y)
        call    neg_hl
        ld      de, 12h
        call    cmps
        ld      a, 0
        jr      nc, td_inc
        inc     a
td_inc:
        ld      (tr_inc), a
        ld      ix, trf_tab
        ld      b, NTRF
td_l:
        push    bc
        ld      a, (ix+T_EN)
        or      a
        call    nz, td_car
        ld      de, T_LEN
        add     ix, de
        pop     bc
        djnz    td_l
td_none:
        NREG    50h, 0FFh
        NREG    57h, SCN_BUFPG
        ld      a, (tr_nv)
        ld      (TRF_N), a
        or      a
        jr      z, td_x
        ld      l, a                    ; records: n * 22
        ld      h, 0
        ld      e, TV_LEN
        ld      d, a
        MULDE
        ld      b, d
        ld      c, e
        ld      hl, tr_vbuf
        ld      de, TRF_VIS
        ldir
td_x:
        ld      a, (tr_s7)
        NREGA   57h
        ret

; td_car: car IX's picture, size, place; a record in tr_vbuf when it is on screen
td_car:
        ld      l, (ix+T_Z16)
        ld      h, (ix+T_Z16+1)
        ld      a, h
        cp      2
        ret     nc
        ld      (tr_z16), hl
        ld      de, 12
        or      a
        sbc     hl, de
        ret     c                       ; too far to see
        ; x from the centre: road 0's x at this line + (xw1 (+ road width * 2 right)) * z16 >> 9
        ld      hl, (tr_z16)
        ld      (rsel), hl
        xor     a
        ld      (hs_inv), a
        ld      de, (co0)
        call    hscroll
        push    hl
        call    td_xw                   ; HL = xw1 (+ 2w on the right)
        ex      de, hl
        ld      bc, (tr_z16)
        call    smul16                  ; DE:HL = xw * z16
        ld      b, 9
td_s9:
        sra     d
        rr      e
        rr      h
        rr      l
        djnz    td_s9
        pop     de
        add     hl, de
        ld      (ix+T_SX), l
        ld      (ix+T_SX+1), h
        ; angle: where it is from the player (car_x - w (+ 2w) + bend), / 4, + xw1 / 4
        ld      hl, (car_x)
        ld      de, (road_width+2)
        or      a
        sbc     hl, de
        bit     0, (ix+T_RHS)
        jr      z, td_a1
        add     hl, de
        add     hl, de
td_a1:
        push    hl
        ld      hl, (tr_z16)
        add     hl, hl
        ld      de, ROAD_X
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; road_x[z16]
        ld      bc, -17
        add     hl, bc
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a                    ; road_x[z16 - 8]
        ex      de, hl
        or      a
        sbc     hl, de
        pop     de
        add     hl, de
        ld      de, 190h
        call    cmps
        jr      c, td_c1
        ex      de, hl
td_c1:
        ld      de, -190h
        call    cmps
        jr      nc, td_c2
        ex      de, hl
td_c2:
        sra     h
        rr      l
        sra     h
        rr      l
        push    hl
        ld      l, (ix+T_XW1)
        ld      h, (ix+T_XW1+1)
        sra     h
        rr      l
        sra     h
        rr      l
        pop     de
        add     hl, de
        ld      a, h                    ; mirrored when >= 0
        cpl
        rlca
        and     1
        ld      (tr_fl), a
        call    abs_hl
        ld      c, 1
        ld      de, 10h
        call    cmps
        jr      c, td_f
        inc     c
        ld      de, 30h
        call    cmps
        jr      c, td_f
        inc     c
td_f:
        ; props: kind (+7), palette (+4), zoom code (+6)
        ld      a, (ix+T_TYPE)
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 1Ah
        ld      hl, 4
        add     hl, de
        ld      a, (tr_pcy)
        add     a, (hl)
        ld      (tr_pal), a
        inc     hl
        inc     hl
        ld      a, (hl)
        ld      (tr_zc), a
        inc     hl
        ld      a, (hl)                 ; kind: map[kind * 8 + uphill * 4 + angle]
        add     a, a
        add     a, a
        add     a, a
        ld      b, a
        ld      a, (tr_inc)
        add     a, a
        add     a, a
        add     a, b
        add     a, c
        ld      l, a
        ld      h, 18h
        ld      a, (hl)
        cp      0FFh
        ret     z
        ld      (tr_pic), a
        ; zoom = min(z16 / 4 + 4, 7Fh), scaled by the model's code; size = zoom * 2 / 256
        ld      hl, (tr_z16)
        srl     h
        rr      l
        srl     h
        rr      l
        ld      de, 4
        add     hl, de
        ld      de, 7Fh
        call    cmps
        jr      c, td_z1
        ex      de, hl
td_z1:
        ld      d, h
        ld      e, l
        ld      b, 3
        ld      a, (tr_zc)
        cp      7                       ; codes above 6 (8: the wide car): as it is (the
        jr      nc, td_z6               ; arcade's set_zoom_lookup leaves them)
        cp      2
        jr      c, td_zs
        dec     b
        cp      4
        jr      c, td_zs
        dec     b
        cp      6
        jr      c, td_zs
        dec     b
td_zs:
        inc     b
        dec     b
        jr      z, td_za
        jr      td_zl
td_z6:
        ld      de, 0
        jr      td_za
td_zl:
        srl     d
        rr      e
        djnz    td_zl
td_za:
        add     hl, de                  ; zoom
        add     hl, hl                  ; size (/ 256)
        ; scale: x2 over 290 (the trucks' doubled zoom)
        ld      c, 0
        ld      de, 291
        push    hl
        or      a
        sbc     hl, de
        pop     hl
        jr      c, td_sd
        inc     c
        srl     h
        rr      l
td_sd:
        ld      a, c
        ld      (tr_s), a
        ; the stored size nearest: 256, 203, 161, 128, 102, 81, 64, 51, 40, 32, 25, 20
        ld      de, 228
        ld      b, 0
        push    hl
        or      a
        sbc     hl, de
        pop     hl
        jr      nc, td_sg               ; >= 228: 256
        ld      a, l
        ld      hl, tr_sth
        inc     b
td_si:
        cp      (hl)
        jr      nc, td_sg
        inc     hl
        inc     b
        ld      c, a
        ld      a, b
        cp      11
        ld      a, c
        jr      c, td_si
td_sg:
        ; index entry: pic * 96 + size * 8: first, tw, th, w, rows
        ld      a, (tr_pic)
        ld      e, a
        ld      d, 96
        MULDE
        ld      a, b
        add     a, a
        add     a, a
        add     a, a
        ld      l, a
        ld      h, 0
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      a, (hl)
        or      a
        ret     z                       ; not converted
        ld      (tr_tw), a
        inc     hl
        ld      a, (hl)
        ld      (tr_th), a
        inc     hl
        ld      c, (hl)                 ; width
        inc     hl
        ld      b, (hl)                 ; rows
        ld      hl, (trf_gb)
        add     hl, de
        ld      (tr_first), hl
        ; on screen: width, height scaled
        ld      a, (tr_s)
        ld      l, c
        ld      h, 0
        ld      e, b
        ld      d, 0
        or      a
        jr      z, td_d1
td_d2:
        add     hl, hl
        ex      de, hl
        add     hl, hl
        ex      de, hl
        dec     a
        jr      nz, td_d2
td_d1:
        ld      (ix+T_SW), l
        ld      (ix+T_SW+1), h
        ld      (tr_dw), hl
        ld      (tr_dh), de
        ; the record
        ld      a, (tr_nv)
        cp      NTRF
        ret     nc
        ld      e, a
        ld      d, TV_LEN
        MULDE
        ld      iy, tr_vbuf
        add     iy, de
        push    iy
        pop     hl
        ld      d, h
        ld      e, l
        inc     de
        ld      bc, TV_LEN-1
        ld      (hl), 0
        ldir
        ld      hl, (tr_z16)
        ld      (iy+0), l               ; V_Z
        ld      (iy+1), h
        ld      l, (ix+T_SX)            ; left: kmul(x) + 160 - w / 2
        ld      h, (ix+T_SX+1)
        call    kmul
        ld      de, 160
        add     hl, de
        ld      de, (tr_dw)
        srl     d
        rr      e
        or      a
        sbc     hl, de
        ld      (iy+2), l               ; V_X
        ld      (iy+3), h
        push    hl                      ; on screen? x < 320, x + w > 0
        ld      de, 320
        call    cmps
        pop     hl
        ret     nc
        ld      de, (tr_dw)
        add     hl, de
        bit     7, h
        ret     nz
        ld      a, h
        or      l
        ret     z
        ld      hl, (tr_z16)            ; bottom: 223 + 16 - road_y[z16] >> 4
        add     hl, hl
        ld      de, ROAD_Y
        add     hl, de
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        ex      de, hl
        ld      hl, 223+16
        or      a
        sbc     hl, de
        ld      de, (tr_dh)
        or      a
        sbc     hl, de
        ld      (iy+4), l               ; V_Y
        ld      (iy+5), h
        ld      hl, (tr_first)
        ld      (iy+6), l               ; V_FIRST
        ld      (iy+7), h
        ld      a, (tr_tw)
        ld      (iy+8), a
        ld      a, (tr_th)
        ld      (iy+9), a
        ld      a, (tr_s)
        ld      (iy+10), a
        ld      a, (tr_pal)
        ld      (iy+11), a
        ld      a, (tr_fl)
        ld      (iy+12), a
        ld      hl, tr_nv
        inc     (hl)
        ret

td_xw:                                  ; HL = xw1, + road width * 2 on the right
        ld      l, (ix+T_XW1)
        ld      h, (ix+T_XW1+1)
        bit     0, (ix+T_RHS)
        ret     z
        ld      de, (road_width+2)
        add     hl, de
        add     hl, de
        ret

tr_sth      DB  181, 144, 114, 91, 72, 57, 45, 36, 28, 22   ; between the sizes (from 203)

trf_tab     DS  NTRF*T_LEN
tr_ord      DS  NTRF*2
tr_vbuf     DS  NTRF*TV_LEN
tr_seed     DW  0ACE1h
tr_avg      DW  0
tr_first    DW  0
tr_z16      DW  0
tr_dw       DW  0
tr_dh       DW  0
tr_cnt      DB  0
tr_loc      DB  0
tr_spc      DB  0
tr_wc       DB  12
tr_wr       DB  12
tr_pcy      DB  0
tr_i        DB  0
tr_nv       DB  0
tr_inc      DB  0
tr_fl       DB  0
tr_pal      DB  0
tr_zc       DB  0
tr_pic      DB  0
tr_s        DB  0
tr_tw       DB  0
tr_th       DB  0
tr_s7       DB  0
