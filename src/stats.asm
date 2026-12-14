; ---------------------------------------------------------------------------
; Next-Run: time, score and lap time (bank 0, through b0_call), after CannonBall's
; OStats: each 30Hz tick on the road adds a speed-based amount to the score; the
; lap timer counts this stage's time; the time counts down from 75 (no game over yet).
; Drawn in the top band: time left, score middle, lap right.
; ---------------------------------------------------------------------------

ST_TIME     EQU 75

; stats_new: a new game
stats_new:
        xor     a
        ld      (st_score), a
        ld      (st_score+1), a
        ld      (st_score+2), a
        ld      (st_score+3), a
        ld      a, ST_TIME
        ld      (st_time), a
        xor     a
        ld      (st_tsub), a
        ; fall into stats_stage
; stats_stage: a stage starts: its lap time from zero
stats_stage:
        xor     a
        ld      (st_lm), a
        ld      (st_ls), a
        ld      (st_lc), a
        ld      (st_lf), a
        ld      a, 0FFh                 ; both screens: draw it all again
        ld      (st_sig_a), a
        ld      (st_sig_b), a
hud_inval:
        ld      hl, ht_sh_a             ; the top band's last drawn text: none
        ld      de, ht_sh_a+1
        ld      bc, 2*HT_SH-1
        ld      (hl), 0FFh
        ldir
        ret

; stats_tick: one arcade tick (30 a second)
stats_tick:
        call    pi_tick                 ; Pi sound: music requests, engine note
        ; time: one second every 30 ticks, down to 0
        ld      hl, st_tsub
        inc     (hl)
        ld      a, (hl)
        cp      30
        jr      c, sk_lap
        ld      (hl), 0
        ld      a, (st_time)
        or      a
        jr      z, sk_lap
        dec     a
        ld      (st_time), a
sk_lap:
        ; lap: 100/30 hundredths a tick (10 thirds)
        ld      a, (st_lf)
        add     a, 10
sk_th:
        cp      3
        jr      c, sk_thd
        sub     3
        push    af
        call    lap_cs
        pop     af
        jr      sk_th
sk_thd:
        ld      (st_lf), a
        ; score: on the road, CONVERT[speed >> 4] (BCD)
        call    on_road
        ret     nz
        ld      hl, (speed)
        srl     h
        rr      l
        srl     h
        rr      l
        srl     h
        rr      l
        srl     h
        rr      l
        ld      a, l
        cp      21
        jr      c, sk_c
        ld      a, 20
sk_c:
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, st_conv
        add     hl, de
        ld      e, (hl)                 ; BCD word, low byte first
        inc     hl
        ld      d, (hl)
        ld      hl, st_score
        ld      a, (hl)
        add     a, e
        daa
        ld      (hl), a
        inc     hl
        ld      a, (hl)
        adc     a, d
        daa
        ld      (hl), a
        inc     hl
        ld      a, (hl)
        adc     a, 0
        daa
        ld      (hl), a
        inc     hl
        ld      a, (hl)
        adc     a, 0
        daa
        ld      (hl), a
        ret
lap_cs:                                 ; one hundredth more
        ld      hl, st_lc
        inc     (hl)
        ld      a, (hl)
        cp      100
        ret     c
        ld      (hl), 0
        ld      hl, st_ls
        inc     (hl)
        ld      a, (hl)
        cp      60
        ret     c
        ld      (hl), 0
        ld      hl, st_lm
        ld      a, (hl)
        cp      9
        ret     nc
        inc     (hl)
        ret

; hud_top: time, score and lap in the top band: only the characters that changed
hud_top:
        ld      a, 4
        ld      (dt_row), a
        ld      a, (back_bank)          ; this buffer's last drawn top band text
        cp      L2_BANK_A
        ld      ix, ht_sh_a
        jr      z, ht_s
        ld      ix, ht_sh_b
ht_s:
        ; TIME nn
        ld      a, (st_time)
        call    two_dig
        ld      (s_time+5), de
        ld      hl, s_time
        ld      de, 8
        call    dt_diff
        ; SCORE: 8 digits, leading zeros as spaces
        push    ix
        ld      hl, st_score+3
        ld      de, s_score+6
        ld      b, 4
ht_sc:
        ld      a, (hl)
        rrca
        rrca
        rrca
        rrca
        and     0Fh
        add     a, '0'
        ld      (de), a
        inc     de
        ld      a, (hl)
        and     0Fh
        add     a, '0'
        ld      (de), a
        inc     de
        dec     hl
        djnz    ht_sc
        ld      hl, s_score+6
        ld      b, 7
ht_lz:
        ld      a, (hl)
        cp      '0'
        jr      nz, ht_lzd
        ld      (hl), ' '
        inc     hl
        djnz    ht_lz
ht_lzd:
        pop     ix
        ld      hl, s_score
        ld      de, 160-14*4-8
        call    dt_diff
        ; LAP m'ss"cc
        ld      a, (st_lm)
        add     a, '0'
        ld      (s_lap+4), a
        ld      a, (st_ls)
        call    two_dig
        ld      (s_lap+6), de
        ld      a, (st_lc)
        call    two_dig
        ld      (s_lap+9), de
        ld      hl, s_lap
        ld      de, 320-8-11*8
        ; fall into dt_diff

; dt_diff: draw string HL at x DE (row dt_row), only the characters that differ from the
; copy at IX (this buffer's last drawn text, updated); IX is left past the string
dt_diff:
        ld      a, (hl)
        or      a
        ret     z
        cp      (ix+0)
        jr      z, dd_same
        ld      (ix+0), a
        ld      (dd_ch), a
        push    hl
        push    de
        push    ix
        ld      hl, dd_ch
        call    draw_text
        pop     ix
        pop     de
        pop     hl
dd_same:
        inc     hl
        inc     ix
        ex      de, hl
        ld      bc, 8
        add     hl, bc
        ex      de, hl
        jr      dt_diff
dd_ch       DB  0, 0

; two_dig: A (0-99) -> E, D = its two digits (ASCII)
two_dig:
        ld      e, '0'
td_l:
        cp      10
        jr      c, td_d
        sub     10
        inc     e
        jr      td_l
td_d:
        add     a, '0'
        ld      d, a
        ret

; CannonBall OStats::convert_speed_score (BCD), by speed / 16
st_conv     DW  0000h, 0010h, 0020h, 0030h, 0040h, 0050h, 0060h, 0080h, 0110h, 0150h
            DW  0200h, 0260h, 0330h, 0410h, 0500h, 0600h, 0710h, 0830h, 0960h, 1100h
            DW  1250h
s_time      DB  "TIME 75", 0
s_score     DB  "SCORE 00000000", 0
s_lap       DB  "LAP 0'00", 34, "00", 0
st_sig_a    DB  0FFh
st_sig_b    DB  0FFh
HT_SH       EQU 7+14+11                 ; TIME nn, SCORE ..., LAP m'ss"cc
ht_sh_a     DS  HT_SH, 0FFh             ; the top band's text last drawn in each buffer
ht_sh_b     DS  HT_SH, 0FFh

; fps_draw: "nn FPS" in the sky, top middle (F)
fps_draw:
        call    dbg_draw
        ld      a, (fps_on)
        or      a
        ret     z
        ld      a, (fps_disp)
        ld      l, a
        ld      h, 0
        ld      ix, fps_txt
        ld      bc, 10
        call    hud_digit
        ld      a, l
        add     a, '0'
        ld      (ix+0), a
        ld      a, (fps_txt)
        cp      '0'
        jr      nz, fd_1
        ld      a, ' '
        ld      (fps_txt), a
fd_1:
        ld      a, 1
        ld      (dt_trans), a
        ld      a, 16+4
        ld      (dt_row), a
        ld      hl, fps_txt
        ld      de, 160-6*4
        call    draw_text
        xor     a
        ld      (dt_trans), a
        ld      a, 4
        ld      (dt_row), a
        NREG    50h, 0FFh
        ld      hl, (lstate)            ; arcade lines 4-11: sky again next time
        ld      de, 4
        add     hl, de
        ld      b, 8
fd_l:
        ld      (hl), 0
        inc     hl
        djnz    fd_l
        ret
fps_txt DB      "00 FPS", 0

; dbg_draw: the D key's debug lines (made by the scenery code), screen rows 32-79
dbg_draw:
        ld      a, (DBG_ON)
        or      a
        ret     z
        ld      hl, DBG_TXT
        ld      a, 32
        ld      b, DBG_LINES
dbd_l:
        push    bc
        push    hl
        ld      (dt_row), a
        push    af
        ld      de, 0
        call    draw_text
        pop     af
        add     a, 8
        pop     hl
        ld      de, DBG_W
        add     hl, de
        pop     bc
        djnz    dbd_l
        NREG    50h, 0FFh
        ld      hl, (lstate)            ; arcade lines 16-63: sky again next time
        ld      de, 16
        add     hl, de
        ld      b, DBG_LINES*8
dbd_c:
        ld      (hl), 0
        inc     hl
        djnz    dbd_c
        ret

; draw_hud: speed (bottom left), gear (bottom middle), FPS bookkeeping (bank 0)
draw_hud:
        call    hud_top                 ; time, score, lap (top band)
        ; frames per second, measured over each second of vblanks
        ld      a, (fps_mark)
        ld      b, a
        ld      a, (frames)
        sub     b
        ld      hl, vb_rate
        cp      (hl)
        jr      c, dh_same
        ld      a, (frames)
        ld      (fps_mark), a
        ld      a, (fps_cnt)
        ld      (fps_disp), a
        xor     a
        ld      (fps_cnt), a
dh_same:
        ; redraw only if speed, gear, fps or lock changed since this buffer was drawn
        ld      a, (back_bank)
        cp      L2_BANK_A
        ld      de, hud_sig_a
        jr      z, dh_sa
        ld      de, hud_sig_b
dh_sa:
        ld      hl, speed
        ld      a, (de)
        cp      (hl)
        jr      nz, dh_new
        inc     de
        inc     hl
        ld      a, (de)
        cp      (hl)
        jr      nz, dh_new
        inc     de
        ld      a, (gear)
        ex      de, hl
        cp      (hl)
        ex      de, hl
        jr      nz, dh_new
        inc     de
        ld      a, (fps_disp)
        ex      de, hl
        cp      (hl)
        ex      de, hl
        jr      nz, dh_new
        inc     de
        ld      a, (lock_n)
        ex      de, hl
        cp      (hl)
        ex      de, hl
        ret     z                       ; nothing to redraw
dh_new:
        ld      a, (back_bank)
        cp      L2_BANK_A
        ld      de, hud_sig_a
        jr      z, dh_sb
        ld      de, hud_sig_b
dh_sb:
        ld      hl, (speed)
        ex      de, hl
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      a, (gear)
        ld      (hl), a
        inc     hl
        ld      a, (fps_disp)
        ld      (hl), a
        inc     hl
        ld      a, (lock_n)
        ld      (hl), a
        ; "nnn KM/H"
        ld      hl, (speed)
        ld      ix, hud_buf
        ld      bc, 100
        call    hud_digit
        ld      bc, 10
        call    hud_digit
        ld      a, l
        add     a, '0'
        ld      (ix+0), a
        ld      a, (hud_buf)            ; blank leading zeros
        cp      '0'
        jr      nz, dh_lz
        ld      a, ' '
        ld      (hud_buf), a
        ld      a, (hud_buf+1)
        cp      '0'
        jr      nz, dh_lz
        ld      a, ' '
        ld      (hud_buf+1), a
dh_lz:
        ld      hl, hud_kmh
        ld      de, hud_buf+3
        ld      bc, 5
        ldir
        ld      a, 244                  ; speed: bottom left
        ld      (dt_row), a
        ld      hl, hud_buf
        ld      de, 8
        call    draw_text
        ld      a, 4
        ld      (dt_row), a
        ld      hl, hud_low
        ld      a, (gear)
        or      a
        jr      z, dh_g
        ld      hl, hud_high
dh_g:
        ld      a, 244                  ; gear: bottom middle
        ld      (dt_row), a
        ld      de, 160-9*4
        call    draw_text
        ld      a, 4
        ld      (dt_row), a
        NREG    50h, 0FFh
        ld      a, 0FFh
        ld      (win_cur), a
        ret

