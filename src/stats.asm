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
        ld      hl, HUD_ENTRY+6         ; (the HUD: every cell again in both buffers)
        jp      hd_call

; stats_tick: one arcade tick (30 a second)
stats_tick:
        call    start_tick              ; the start's countdown: lights, signals, voice
        call    pi_tick                 ; Pi sound: music requests, engine note
        call    wheel_tick              ; wheels off the road, sliding: their sounds
        ld      hl, HUD_ENTRY+9         ; the goal's bonus, the traffic, the smoke
        call    hd_call
        ld      a, (trf_snd)            ; a traffic sound
        or      a
        jr      z, sk_ts
        call    pi_cmd
        xor     a
        ld      (trf_snd), a
sk_ts:
        ld      a, (start_st)           ; (the time and the lap time wait for the go)
        or      a
        ret     nz
        ld      a, (bon_st)             ; (the time stops at the goal)
        or      a
        jr      nz, sk_lap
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

; fps_draw: "nn FPS" in the sky, top middle (F)
fps_draw:
        jp      dbg_draw                ; (the frame rate is in the bottom band now)

; fps_shown: A = the frame rate as shown in the bottom band, 0FEh when F is off
fps_shown:
        ld      a, (fps_on)
        or      a
        ld      a, 0FEh
        ret     z
        ld      a, (fps_disp)
        ret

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
        ld      hl, HUD_ENTRY+3         ; the arcade's HUD (hudpage.asm)
        jp      hd_call




; start_tick: the arcade's GS_INIT_GAME .. GS_START3: "get ready" and the crowd, then
; signal 1 after 80 ticks and again after 30, signal 2 after 30 more: go (OOutrun::main)
start_tick:
        ld      a, (start_snd)
        or      a
        jr      z, sti_n
        xor     a
        ld      (start_snd), a
        ld      a, 8Eh                  ; STOP_CHEERS, VOICE_GETREADY, INIT_CHEERS
        call    pi_cmd
        ld      a, 9Fh
        call    pi_cmd
        ld      a, 8Dh
        call    pi_cmd
sti_n:
        ld      a, (start_st)
        or      a
        ld      hl, (speed)
        jr      nz, sti_r
        ld      (eng_spd), hl           ; racing: the car's speed
        ret
sti_r:
        xor     a                       ; revs in low gear: up while the accelerator is
        ld      (gear), a               ; held, down when not
        ld      hl, (eng_spd)
        ld      a, (start_acc)
        or      a
        ld      de, 12
        jr      nz, sti_u
        ld      de, -8
sti_u:
        add     hl, de
        bit     7, h
        jr      z, sti_p
        ld      hl, 0
sti_p:
        ld      de, 190
        call    cmps
        jr      c, sti_s
        ex      de, hl
sti_s:
        ld      (eng_spd), hl
        ld      hl, start_cnt
        dec     (hl)
        ret     p
        ld      (hl), 30
        ld      hl, start_st
        ld      a, (hl)
        inc     (hl)
        ld      (lights_k), a           ; the lights: the next step
        cp      3
        ld      a, 94h                  ; SIGNAL1
        jp      nz, pi_cmd
        xor     a
        ld      (start_st), a
        ld      a, 95h                  ; SIGNAL2, STOP_CHEERS: go
        call    pi_cmd
        ld      a, 8Eh
        jp      pi_cmd
