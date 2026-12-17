; ---------------------------------------------------------------------------
; Next-Run: arcade sound on the Pi Zero accelerator (bank 0, through b0_call).
;
; nrsound (pi/, CannonBall's sound engine) runs on NextPi and plays the arcade's
; FM music, samples and engine note from the player's own sound ROMs, through the
; Pi's I2S audio into the Next's mixer. The Next only sends it short commands down
; the Pi's serial console, so the sound costs the game next to nothing.
;
; First run (or after the Pi was powered off, if NextPi won't keep it): the Next
; sends nrsound (gzipped, in this .nex at NRS_PAGE) and the sound ROMs (from
; NEXTRUN.DAT) over the console, about 25 seconds at 115200 baud, then tries to
; keep a copy on the Pi's card (/opt/nextrun) so later runs just start it.
;
; Commands to nrsound: 01 c (sound command), 02 h l v t1 t2 t3 t4 (engine data),
; 03 (quit), 04 (ping, answers K), 05 v (volume 0-16).
; ---------------------------------------------------------------------------

UART_ST     EQU 133Bh                   ; read: status (bit 0 byte waiting, bit 1 send full); write: send
UART_RX     EQU 143Bh                   ; read: received byte; write: prescaler
UART_SEL    EQU 153Bh                   ; bit 6: the Pi's UART; bit 4: bits 2:0 = prescaler bits 16:14
PI_PAGE     EQU 208                     ; scratch page for the sound ROMs on the way out
SND_PAGES_N EQU 28                      ; sound ROMs in NEXTRUN.DAT (8K pages)
NRS_PAGES   EQU (NRS_LEN + 1FFFh) / 2000h

; snd_init: Pi sound if there is a Pi, else NEXTRUN.AY's music as before
snd_init:
        jp      pi_init                 ; (no Pi: no music; NEXTRUN.AY isn't used any more)

; ---------------------------------------------------------------------------
; pi_init: find NextPi, install nrsound if needed, start it. Carry if no Pi sound.
pi_init:
        ld      a, 0A0h                 ; the Pi's UART on its GPIO pins (if not already)
        call    nr_rd
        bit     5, a
        jr      nz, pi_u
        or      30h
        NREGA   0A0h
pi_u:
        ld      bc, UART_SEL
        ld      a, 50h                  ; the Pi's UART, prescaler bits 16:14 = 0
        out     (c), a
        ld      a, 11h                  ; 115200 baud from the video timing's clock
        call    nr_rd
        and     7
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, pi_presc
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      bc, UART_RX
        ld      a, e
        and     7Fh
        out     (c), a                  ; bits 6:0
        sla     e
        rl      d
        ld      a, d
        and     7Fh
        or      80h
        out     (c), a                  ; bits 13:7
        call    u_flush
        ; quit nrsound if it is still running from last time, then look for the shell
        ld      hl, s_pi_look
        call    message
        ld      a, 3
        call    u_tx
        call    u_delay
        ld      b, 2
pi_hello:
        push    bc
        ld      a, 13
        call    u_tx
        ld      hl, p_sup
        ld      b, 16                   ; about 2 seconds
        call    u_wait
        pop     bc
        jr      nc, pi_found
        djnz    pi_hello
        ld      hl, s_pi_none
        call    message
        scf
        ret
pi_found:
        call    u_delay
        call    u_flush
        ; installed? NRP on the card, NRR on the RAM disk, NRX ends the list
        ld      hl, c_check
        call    u_str
        call    pi_answer
        jp      c, pi_fail
        cp      'P'
        ld      hl, c_run_p
        jr      z, pi_run
        cp      'R'
        ld      hl, c_run_r
        jr      z, pi_run
        call    pi_install
        jp      c, pi_fail
        ld      hl, c_run_r
pi_run:
        push    hl
        call    u_delay
        call    u_flush
        pop     hl
        call    u_str
        ld      hl, p_ok
        ld      b, 50                   ; about 6 seconds
        call    u_wait
        jp      c, pi_fail
        ld      a, 1
        ld      (pi_on), a
        ; the arcade's three radio tunes in the menu's MUSIC option
        ld      a, 2
        ld      (ay_ok), a              ; 2: music from the Pi (the ISR's AY player stays out)
        ld      a, 3
        ld      (ay_n), a
        ld      hl, pi_names
        ld      de, ay_names
        ld      bc, 63
        ldir
        ld      a, (ay_sel)             ; the tune chosen last time
        cp      4
        jr      c, pi_sel
        ld      a, 1
pi_sel:
        ld      (ay_sel), a
        or      a
        jr      z, pi_ok
        ld      (ay_req), a
pi_ok:
        NREG    0A2h, 0D2h              ; the Pi's I2S audio into the mixer: stereo (bits 7:6),
                                        ; data from the Pi (bit 4), bit 1 must be 1 (core 3.1.5+)
        ld      hl, s_pi_on
        call    message
        or      a
        ret
pi_fail:
        ld      hl, s_pi_fail
        call    message
        call    pause
        scf
        ret

; pi_answer: after c_check: A = 'P', 'R' or 'X' (the first "NR?" answer), carry on timeout
pi_answer:
        ld      hl, p_nr
        ld      b, 25
        call    u_wait
        ret     c
        ld      b, 25
        jp      u_byte

; ---------------------------------------------------------------------------
; pi_install: nrsound and the sound ROMs to /ram/nr, then a copy on the card if it can
pi_install:
        xor     a
        ld      (pi_done), a
        call    pi_prog
        ; nrsound.gz
        ld      hl, c_get1
        call    u_str
        ld      hl, NRS_LEN_S
        call    u_str
        ld      hl, c_get2
        call    pi_ready
        ret     c
        ld      a, NRS_PAGE
        ld      (pi_pg), a
        ld      hl, NRS_LEN
pin_g:
        ld      de, 2000h               ; a whole page, or what's left
        or      a
        sbc     hl, de
        jr      nc, pin_g1
        add     hl, de
        ex      de, hl
        ld      hl, 0
pin_g1:
        push    hl
        ld      a, (pi_pg)
        call    u_page
        ld      hl, pi_pg
        inc     (hl)
        call    pi_step
        pop     hl
        ld      a, h
        or      l
        jr      nz, pin_g
        call    pi_dn
        ret     c
        ; the sound ROMs: snd.bin from NEXTRUN.DAT's pages after the counted ones
        ld      hl, c_snd
        call    pi_ready
        ret     c
        xor     a
        ld      (pi_pg), a
pin_s:
        ld      a, (snd_fidx)           ; their first file page
        ld      hl, pi_pg
        add     a, (hl)
        ld      b, 1
        ld      c, PI_PAGE
        call    load_pages
        ld      a, PI_PAGE
        ld      de, 2000h
        call    u_page
        call    pi_step
        ld      hl, pi_pg
        inc     (hl)
        ld      a, (hl)
        cp      SND_PAGES_N
        jr      c, pin_s
        call    pi_dn
        ret     c
        ; unpack, mark installed
        ld      hl, c_fin
        call    u_str
        ld      hl, p_nrok
        ld      b, 50
        call    u_wait
        ret     c
        ; keep a copy on the Pi's card (needs NextPi's admin mode; harmless if refused)
        ld      hl, s_pi_keep
        call    message
        ld      hl, c_keep
        call    u_str
        ld      hl, p_nrdn
        ld      b, 0                    ; up to about 30 seconds
        call    u_wait
        or      a
        ret

; pi_ready: send HL (ends "echo R""DY ..."), wait for RDY: carry on timeout
pi_ready:
        call    u_str
        ld      hl, p_rdy
        ld      b, 25
        jp      u_wait
; pi_dn: wait for DN (the Pi has had all the bytes)
pi_dn:
        ld      hl, p_dn
        ld      b, 50
        jp      u_wait

; progress: "PI SOUND: INSTALLING nn/35"
pi_step:
        ld      hl, pi_done
        inc     (hl)
pi_prog:
        ld      a, (pi_done)
        call    two_dig
        ld      (s_pi_inst+21), de
        ld      hl, s_pi_inst
        jp      message

; ---------------------------------------------------------------------------
; the game's side: one call a tick while racing, and from the pause menu

; pi_tick: music request, then the engine note from speed and gear
pi_tick:
        ld      a, (pi_on)
        or      a
        ret     z
        call    pi_music
        ; CannonBall's engine pitch is 1.5 * rev pitch; revs from 31 (idle) to the
        ; top: rev pitch 823 + speed * 20 in high gear, speed * 31 in low (top at 190)
        ld      hl, (eng_spd)
        ld      d, h
        ld      e, l
        add     hl, hl
        add     hl, hl                  ; * 4
        ld      a, (gear)
        or      a
        jr      z, pt_low
        push    hl
        add     hl, hl
        add     hl, hl                  ; * 16
        pop     de
        add     hl, de                  ; * 20
        jr      pt_add
pt_low:
        add     hl, hl
        add     hl, hl
        add     hl, hl                  ; * 32
        or      a
        sbc     hl, de                  ; * 31
pt_add:
        ld      de, 823
        add     hl, de
        ld      d, h
        ld      e, l
        srl     d
        rr      e
        add     hl, de                  ; * 1.5
        ld      a, (opt_snd)            ; SOUND SE off: the engine silent too
        and     2
        jr      z, pt_send
        ld      a, 3Fh
pt_send:
        push    af
        ld      a, 2
        call    u_tx
        ld      a, h
        call    u_tx
        ld      a, l
        call    u_tx
        pop     af
        call    u_tx                    ; volume
        xor     a
        call    u_tx                    ; no traffic yet
        call    u_tx
        call    u_tx
        jp      u_tx

; pi_menu: in the pause menu: tune changes go now, the engine falls silent
pi_menu:
        ld      a, (pi_on)
        or      a
        ret     z
        call    pi_music
        ld      hl, 0
        xor     a
        jr      pt_send

; pi_music: ay_req (1..3 a tune, FFh stop) as a sound command
pi_music:
        ld      a, (ay_req)
        or      a
        ret     z
        ld      c, a
        xor     a
        ld      (ay_req), a
        ld      a, c
        inc     a
        jr      z, pm_cmd               ; FFh -> 00h: stop the FM music
        ld      b, 0
        ld      hl, pi_tunes-1
        add     hl, bc
        ld      a, (hl)
pm_cmd:
        jp      pi_cmd

; pi_stagec: stage passed: the checkpoint ding and voice, then the new lap time
stats_next:
        ld      a, (pi_on)
        or      a
        jr      z, sn_s
        ld      a, 86h                  ; YM checkpoint
        call    pi_cmd
        ld      a, 9Dh                  ; voice: checkpoint
        call    pi_cmd
sn_s:
        ; checkpoint: time extended by the arcade's amount for this stage (normal
        ; difficulty, OStats::TIME by stage_off), at most 99
        ld      a, (stage_off)
        ld      e, a
        ld      d, 0
        ld      hl, cp_time
        add     hl, de
        ld      a, (st_time)
        add     a, (hl)
        cp      100
        jr      c, sn_t
        ld      a, 99
sn_t:
        ld      (st_time), a
        jp      stats_stage
cp_time     DB  75, 0, 0, 0, 0, 0, 0, 0
            DB  65, 62, 0, 0, 0, 0, 0, 0
            DB  55, 60, 60, 0, 0, 0, 0, 0
            DB  65, 62, 60, 65, 0, 0, 0, 0
            DB  56, 56, 56, 56, 56, 0, 0, 0

; wheel_tick (every tick): which wheels are off the road and whether the car is
; sliding in a bend, with the arcade's sounds (as OFerrari: the slip squeal 8Ah / 8Bh,
; the off-road rumble A0h / A1h). wheel_st: 0 on, 1 left off, 2 right off, 3 both.
wheel_tick:
        ; the road the car is on: car_x - w or car_x + w, the nearer one
        ld      hl, (car_x)
        ld      de, (road_width+2)
        or      a
        sbc     hl, de
        push    hl
        call    abs_hl
        ex      de, hl                  ; DE = |car_x - w|
        ld      hl, (car_x)
        ld      bc, (road_width+2)
        add     hl, bc
        push    hl
        call    abs_hl                  ; HL = |car_x + w|
        or      a
        sbc     hl, de
        pop     hl                      ; car_x + w
        pop     de                      ; car_x - w
        jr      nc, wt_0
        ex      de, hl                  ; the nearer: car_x + w
wt_0:
        ex      de, hl                  ; HL = x on that road
        push    hl
        call    abs_hl
        ld      b, 0
        ld      de, 0D5h
        call    cmps                    ; |x| <= D4h: on
        jr      c, wt_s
        ld      b, 3
        ld      de, 105h
        call    cmps                    ; |x| > 104h: both off
        jr      nc, wt_s
        pop     hl
        push    hl
        ld      b, 1                    ; x > 0 (car_x grows to the left): the left
        bit     7, h                    ; wheels off, else the right
        jr      z, wt_s
        inc     b
wt_s:
        pop     hl
        ld      a, b
        ld      (wheel_st), a
        ; sliding: steering hard (wheel 31h or more from the centre) in a bend, moving
        ; sideways, not stopped
        ld      c, 0
        ld      hl, (speed)
        ld      a, h
        or      l
        jr      z, wt_sl
        ld      a, (wheel_st)
        or      a
        jr      nz, wt_sl               ; (only with the wheels on the road)
        ld      a, (in_steer)
        sub     80h
        jp      p, wt_a
        neg
wt_a:
        cp      31h
        jr      c, wt_sl
        ld      hl, (ROAD_X+2*170)      ; a bend: the road's far end well to one side
        ld      de, (ROAD_X+2*511)
        or      a
        sbc     hl, de
        call    abs_hl
        ld      de, 40h
        call    cmps
        jr      c, wt_sl
        ld      hl, (car_x)
        ld      de, (wt_ox)
        or      a
        sbc     hl, de
        jr      z, wt_sl
        inc     c
wt_sl:
        ld      hl, (car_x)
        ld      (wt_ox), hl
        ld      a, (pi_on)
        or      a
        jr      z, wt_nos
        ld      a, (wt_slip)            ; the squeal on / off as the slide starts / ends
        cp      c
        jr      z, wt_z
        ld      a, 8Ah
        bit     0, c
        jr      nz, wt_c
        inc     a
wt_c:
        call    pi_cmd
wt_z:
        ld      a, (wt_off)             ; the rumble as the wheels leave / rejoin the road
        ld      b, a
        ld      a, (wheel_st)
        or      a
        jr      z, wt_on
        ld      a, b
        or      a
        jr      nz, wt_nos
        ld      a, 0A0h
        call    pi_cmd
        jr      wt_nos
wt_on:
        ld      a, b
        or      a
        jr      z, wt_nos
        ld      a, 0A1h
        call    pi_cmd
wt_nos:
        ld      a, c
        ld      (wt_slip), a
        ld      (car_slip), a
        ld      a, (wheel_st)
        ld      (wt_off), a
        ret
wt_ox       DW  0
wt_slip     DB  0
wt_off      DB  0

; pi_cmd: sound command A
pi_cmd:
        push    af
        ld      a, (opt_snd)            ; SOUND SE off: only the music's commands
        and     2
        jr      nz, pc_go
        pop     af
        push    af
        or      a
        jr      z, pc_go                ; 00h: music off
        cp      81h
        jr      z, pc_go
        cp      82h
        jr      z, pc_go
        cp      85h
        jr      z, pc_go
        cp      0A5h
        jr      z, pc_go
        pop     af
        ret
pc_go:
        ld      a, 1
        call    u_tx
        pop     af
        jp      u_tx

; ---------------------------------------------------------------------------
; UART

; u_tx: send A (waits while the send buffer is full)
u_tx:
        push    bc
        push    af
        ld      bc, UART_ST
ut_w:
        in      a, (c)
        and     2
        jr      nz, ut_w
        pop     af
        out     (c), a
        pop     bc
        ret

; u_str: send the 0-terminated string at HL
u_str:
        ld      a, (hl)
        or      a
        ret     z
        call    u_tx
        inc     hl
        jr      u_str

; u_page: send DE bytes of page A (through slot 7)
u_page:
        push    af
        ld      a, 57h
        call    nr_rd
        ld      (up_s7), a
        pop     af
        NREGA   57h
        ld      hl, 0E000h
up_l:
        ld      a, (hl)
        call    u_tx
        inc     hl
        dec     de
        ld      a, d
        or      e
        jr      nz, up_l
        ld      a, (up_s7)
        NREGA   57h
        ret

; u_flush: drop what's been received
u_flush:
        ld      bc, UART_ST
        in      a, (c)
        rra
        ret     nc
        ld      bc, UART_RX
        in      a, (c)
        jr      u_flush

; u_delay: about a tenth of a second
u_delay:
        ld      bc, 0
ud_l:
        ex      (sp), hl
        ex      (sp), hl
        dec     bc
        ld      a, b
        or      c
        jr      nz, ud_l
        ret

; u_byte: A = the next byte received; B: timeout in units of about 1/8 second; carry on timeout
u_byte:
        ld      de, 0
ub_l:
        push    bc
        ld      bc, UART_ST
        in      a, (c)
        rra
        jr      c, ub_got
        pop     bc
        dec     de
        ld      a, d
        or      e
        jr      nz, ub_l
        djnz    ub_l
        scf
        ret
ub_got:
        ld      bc, UART_RX
        in      a, (c)
        pop     bc
        or      a
        ret

; u_wait: wait for the text at HL (0-terminated) to arrive; B: timeout as u_byte
; (B = 0: 256 units); carry on timeout
u_wait:
        ld      (uw_pat), hl
        ld      (uw_ptr), hl
uw_l:
        push    bc
        call    u_byte
        pop     bc
        ret     c
        ld      hl, (uw_ptr)
        cp      (hl)
        jr      z, uw_adv
        ld      hl, (uw_pat)            ; mismatch: start again (this byte may begin it)
        cp      (hl)
        jr      z, uw_adv
        ld      (uw_ptr), hl
        jr      uw_l
uw_adv:
        inc     hl
        ld      (uw_ptr), hl
        ld      a, (hl)
        or      a
        jr      nz, uw_l
        ret                             ; found (carry clear)

; the video timing's clock / 115200 (NextReg 11h: 28.0, 28.57, 29.46, 30.0, 31.0, 32.0, 33.0, 27.0 MHz)
pi_presc    DW  243, 248, 256, 260, 269, 278, 286, 234
pi_tunes    DB  85h, 81h, 82h           ; Magical Sound Shower, Passing Breeze, Splash Wave
pi_names    DB  "MAGICAL SOUND SHOWER", 0
            DB  "PASSING BREEZE", 0, 0, 0, 0, 0, 0, 0
            DB  "SPLASH WAVE", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
pi_on       DB  0
ay_names    DS  63                      ; the menu's tune names, 21 each
pi_pg       DB  0
pi_done     DB  0
up_s7       DB  0
uw_pat      DW  0
uw_ptr      DW  0

p_sup       DB  "SUP>", 0
p_nr        DB  "NR", 0
p_rdy       DB  "RDY", 0
p_dn        DB  "DN", 0
p_nrok      DB  "NROK", 0
p_nrdn      DB  "NRDN", 0
p_ok        DB  "NRSOUND OK", 0
; shell lines: N""RP and the like print NRP, but their echo doesn't contain it
c_check     DB  "test -f /opt/nextrun/v1 && echo N", 34, 34, "RP; "
            DB  "test -f /ram/nr/v1 && echo N", 34, 34, "RR; echo N", 34, 34, "RX", 13, 0
c_get1      DB  "mkdir -p /ram/nr && cd /ram/nr && stty raw -echo && echo R", 34, 34, "DY && head -c ", 0
c_get2      DB  " > nrsound.gz; stty sane; echo D", 34, 34, "N", 13, 0
c_snd       DB  "stty raw -echo && echo R", 34, 34, "DY && head -c 229376 > snd.bin; stty sane; echo D", 34, 34, "N", 13, 0
c_fin       DB  "gunzip -f nrsound.gz && chmod +x nrsound && echo 1 > v1 && echo N", 34, 34, "ROK", 13, 0
; keep: /opt (RAM on an overlay root), and on the card itself: AlpineNext's root is an
; overlay with the SD partition read-only at /media/root-ro, so it is remounted to write
c_keep      DB  "(nextpi-admin_enable; mkdir -p /opt/nextrun && cp nrsound snd.bin v1 /opt/nextrun/; "
            DB  "R=/media/root-ro; if [ -d $R/opt ] && mount -o remount,rw $R; then "
            DB  "mkdir -p $R/opt/nextrun && cp nrsound snd.bin v1 $R/opt/nextrun/; sync; "
            DB  "mount -o remount,ro $R; fi; sync; "
            DB  "nextpi-admin_disable) >/dev/null 2>&1; echo N", 34, 34, "RDN", 13, 0
c_run_p     DB  "/opt/nextrun/nrsound /opt/nextrun", 13, 0
c_run_r     DB  "/ram/nr/nrsound /ram/nr", 13, 0
s_pi_look   DB  "LOOKING FOR THE PI", 0
s_pi_none   DB  "NO PI - NO ARCADE SOUND", 0
s_pi_fail   DB  "PI SOUND FAILED", 0
s_pi_on     DB  "PI SOUND ON", 0
s_pi_keep   DB  "PI SOUND: SAVING ON THE PI", 0
s_pi_inst   DB  "PI SOUND: INSTALLING 00/35", 0
