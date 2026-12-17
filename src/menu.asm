; ---------------------------------------------------------------------------
; Next-Run: BREAK menu (settings, debug options) and NEXTRUN.CFG.
; Runs from bank 0 at C000h+ (slot 6 = page 0) through b0_call.
;
; NEXTRUN.CFG (512 bytes): "NRCF", version, FPS counter, frame lock, plain double
; road, horizon; 64+ kept for high scores.
; ---------------------------------------------------------------------------

MN_X        EQU 56                      ; labels
MN_VX       EQU 232                     ; values
MN_Y0       EQU 84                      ; first item row (Layer 2 rows)
MN_DY       EQU 11
MN_ITEMS    EQU 7
MN_YELLOW   EQU 17

; menu_main: draw over the shown screen, run until RESUME / BREAK, save if changed
menu_main:
        call    cop_off                 ; plain Layer 2 while the menu shows
        ld      a, (back_bank)          ; the shown screen is the other bank
        cp      L2_BANK_A
        ld      a, L2_BANK_A
        jr      nz, mm_f
        ld      a, L2_BANK_B
mm_f:
        add     a, a
        ld      (dt_base), a
        call    mn_snap                 ; settings before, to see what changed
        ld      de, mn_old
        ld      bc, 5
        ldir
        xor     a
        ld      (mn_cur), a
        ld      (mn_next), a
        ld      a, BAND                 ; blue box, text drawn on blue
        ld      (dt_bgin), a
        call    mn_box
        ld      hl, s_mtitle            ; title, and the build at the right
        ld      de, 56
        ld      a, 68
        call    mn_text
        ld      hl, bld_txt+6
        ld      de, 279-8-10*8
        ld      a, 68
        call    mn_text
        ld      hl, s_mhint1
        ld      de, 68
        ld      a, 176
        call    mn_text
        ld      hl, s_mhint2
        ld      de, 68
        ld      a, 186
        call    mn_text
mm_loop:
        call    mn_draw
        call    mn_key
        cp      1                       ; Q: up
        jr      nz, mm_2
        ld      a, (mn_cur)
        dec     a
        jp      p, mm_c
        ld      a, MN_ITEMS-1
        jr      mm_c
mm_2:
        cp      2                       ; A: down
        jr      nz, mm_3
        ld      a, (mn_cur)
        inc     a
        cp      MN_ITEMS
        jr      c, mm_c
        xor     a
mm_c:
        ld      (mn_cur), a
        jr      mm_loop
mm_3:
        cp      6                       ; BREAK: back to the game
        jr      z, mm_exit
        ld      b, a                    ; 3 O, 4 P, 5 ENTER
        ld      a, (mn_cur)
        or      a
        jr      nz, mm_4
        ld      a, b                    ; RESUME: ENTER
        cp      5
        jr      nz, mm_loop
        jr      mm_exit
mm_4:
        cp      6                       ; NEXT STAGE
        jr      nz, mm_set
        ld      a, b
        cp      5
        jr      nz, mm_loop
        ld      a, 1
        ld      (mn_next), a
        jr      mm_exit
mm_set:
        call    mn_change               ; A = item, B = key
        jr      mm_loop
mm_exit:
        xor     a
        ld      (dt_bgin), a
        call    mn_release
        call    cop_rows                ; the menu drew over road rows: made again
        call    cop_on
        NREG    50h, 0FFh
        ld      a, 4                    ; the HUD's text row
        ld      (dt_row), a
        call    mn_snap                 ; save if anything changed
        ld      de, mn_old
        ld      b, 5
mx_cmp:
        ld      a, (de)
        cp      (hl)
        jr      nz, mx_save
        inc     hl
        inc     de
        djnz    mx_cmp
        ret
mx_save:
        jp      cfg_save

; mn_snap: HL = the 5 settings bytes, copied into mn_now
mn_snap:
        ld      a, (fps_on)
        ld      (mn_now), a
        ld      a, (lock_n)
        ld      (mn_now+1), a
        ld      a, (mark_off)
        ld      (mn_now+2), a
        ld      a, (hz_user)
        ld      (mn_now+3), a
        ld      a, (ay_sel)
        ld      (mn_now+4), a
        ld      hl, mn_now
        ret

; mn_change: item A changed by key B (3 = O back, 4 = P / 5 = ENTER forward)
mn_change:
        cp      1
        jr      nz, mc_2
        ld      hl, fps_on              ; FPS counter
        jr      mc_flip
mc_2:
        cp      2
        jr      nz, mc_3
        ld      a, (lock_n)             ; frame lock: off, 2, 3
        ld      c, a
        ld      a, b
        cp      3
        ld      a, c
        jr      z, mc_back
        inc     a
        cp      1
        jr      nz, mc_l1
        inc     a
mc_l1:
        cp      4
        jr      c, mc_ls
        xor     a
        jr      mc_ls
mc_back:
        dec     a
        cp      1
        jr      nz, mc_l2
        xor     a
        jr      mc_ls
mc_l2:
        cp      0FFh
        jr      nz, mc_ls
        ld      a, 3
mc_ls:
        ld      (lock_n), a
        ret
mc_3:
        cp      3
        jr      nz, mc_4
        ld      hl, mark_off            ; double road markings
        jr      mc_flip
mc_4:
        cp      4
        jr      nz, mc_5
        ld      a, (hz_ok)              ; horizon (only where the machine can)
        or      a
        ret     z
        ld      hl, hz_user
        jr      mc_flip
mc_5:
        ld      a, (ay_ok)              ; music: off, tune 1, tune 2 (NEXTRUN.AY)
        or      a
        ret     z
        ld      a, (ay_sel)
        ld      c, a
        ld      a, b
        cp      3
        ld      a, c
        jr      z, mu_b
        inc     a
        ld      hl, ay_n
        cp      (hl)
        jr      c, mu_s
        jr      z, mu_s
        xor     a
        jr      mu_s
mu_b:
        dec     a
        jp      p, mu_s
        ld      a, (ay_n)
mu_s:
        ld      (ay_sel), a
        or      a
        jr      nz, mu_r
        dec     a                       ; FFh: stop
mu_r:
        ld      (ay_req), a
        ret
mc_flip:
        ld      a, (hl)
        xor     1
        ld      (hl), a
        ret

; mn_draw: cursor and every item's label and value
mn_draw:
        ld      c, 0
md_i:
        push    bc
        ld      a, c                    ; row = MN_Y0 + item * MN_DY
        add     a, a
        add     a, c
        add     a, a
        add     a, a
        add     a, MN_Y0
        ld      (mn_row), a
        ld      a, 16                   ; normal colours, or the highlight for the current item
        ld      hl, mn_cur
        ld      b, a
        ld      a, (hl)
        cp      c
        ld      a, b
        jr      nz, md_c
        ld      a, 23
md_c:
        ld      (dt_cbase), a
        ld      a, c                    ; label
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, mn_labels
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ex      de, hl
        ld      de, MN_X
        ld      a, (mn_row)
        call    mn_text
        pop     bc
        push    bc
        ld      a, c
        call    mn_value                ; HL = value text
        ld      de, MN_VX
        ld      a, (mn_row)
        call    mn_text
        pop     bc
        inc     c
        ld      a, c
        cp      MN_ITEMS
        jr      nz, md_i
        ld      a, 16
        ld      (dt_cbase), a
        ; the chosen tune's name under the items
        ld      hl, s_blank20
        ld      de, MN_X
        ld      a, MN_Y0+MN_ITEMS*MN_DY+2
        call    mn_text
        ld      a, (ay_ok)
        or      a
        ret     z
        ld      a, (ay_sel)
        or      a
        ret     z
        ld      hl, ay_names-21
        ld      de, 21
mn_tn1:
        add     hl, de
        dec     a
        jr      nz, mn_tn1
        ld      de, MN_X
        ld      a, MN_Y0+MN_ITEMS*MN_DY+2
        jp      mn_text

mn_value:
        ld      hl, s_blank3
        cp      1
        jr      nz, mv_2
        ld      a, (fps_on)
        jr      mv_onoff
mv_2:
        cp      2
        jr      nz, mv_3
        ld      a, (lock_n)
        ld      hl, s_off
        or      a
        ret     z
        ld      hl, s_l2
        cp      2
        ret     z
        ld      hl, s_l3
        ret
mv_3:
        cp      3
        jr      nz, mv_4
        ld      a, (mark_off)
        xor     1
        jr      mv_onoff
mv_4:
        cp      5
        jr      nz, mv_4h
        ld      hl, s_na                ; music
        ld      a, (ay_ok)
        or      a
        ret     z
        ld      a, (ay_sel)
        ld      hl, s_off
        or      a
        ret     z
        ld      hl, s_t1
        dec     a
        ret     z
        ld      hl, s_t2
        ret
mv_4h:
        cp      4
        ret     nz
        ld      hl, s_na
        ld      a, (hz_ok)
        or      a
        ret     z
        ld      a, (hz_user)
mv_onoff:
        ld      hl, s_off
        or      a
        ret     z
        ld      hl, s_on
        ret

; mn_text: HL = text at x DE, row A of the shown screen
mn_text:
        ld      (dt_row), a
        jp      dt_char

; mn_box: blue box over the shown screen, x 40..279, rows 62..190
mn_box:
        ld      de, 40
mb_col:
        ld      a, e                    ; page for column x
        and     0E0h
        or      d
        rlca
        rlca
        rlca
        ld      b, a
        ld      a, (dt_base)
        add     a, b
        NREGA   50h
        ld      a, e
        and     1Fh
        ld      h, a
        ld      l, 62
        ld      b, 136
mb_row:
        ld      (hl), BAND
        inc     l
        djnz    mb_row
        inc     de
        ld      a, d
        or      a
        jr      z, mb_col
        ld      a, e
        cp      280-256
        jr      nz, mb_col
        ret

; mn_key: wait for all keys up, then a new press: 1 Q, 2 A, 3 O, 4 P, 5 ENTER, 6 BREAK
mn_key:
        call    mn_release
mk_w:
        halt
        call    pi_menu                 ; Pi sound: tune changes, engine quiet
        call    mn_scan
        or      a
        jr      z, mk_w
        ret
mn_release:
        halt
        call    pi_menu
        call    mn_scan
        or      a
        jr      nz, mn_release
        ret
mn_scan:
        ld      a, 0FEh                 ; BREAK = CAPS SHIFT + SPACE
        in      a, (0FEh)
        rra
        jr      c, ms_q
        ld      a, 7Fh
        in      a, (0FEh)
        rra
        ld      a, 6
        ret     nc
ms_q:
        ld      a, 0FBh
        in      a, (0FEh)
        rra
        ld      a, 1
        ret     nc
        ld      a, 0FDh
        in      a, (0FEh)
        rra
        ld      a, 2
        ret     nc
        ld      a, 0DFh
        in      a, (0FEh)
        bit     1, a
        ld      a, 3
        ret     z
        ld      a, 0DFh
        in      a, (0FEh)
        rra
        ld      a, 4
        ret     nc
        ld      a, 0BFh
        in      a, (0FEh)
        rra
        ld      a, 5
        ret     nc
        in      a, (1Fh)                ; joystick (Mega Drive pad: bit 7 START)
        cp      0FFh
        jr      z, ms_none
        ld      c, a
        ld      a, 1
        bit     3, c                    ; up
        ret     nz
        inc     a
        bit     2, c                    ; down
        ret     nz
        inc     a
        bit     1, c                    ; left
        ret     nz
        inc     a
        bit     0, c                    ; right
        ret     nz
        inc     a
        ld      b, a
        ld      a, c
        and     70h                     ; fire buttons
        ld      a, b
        ret     nz
        inc     a
        bit     7, c                    ; START: close
        ret     nz
ms_none:
        xor     a
        ret

; ---------------------------------------------------------------------------
; cfg_load: settings from NEXTRUN.CFG, if there is one
cfg_load:
        ld      ix, fn_cfg
        call    f_open_r
        ret     c
        ld      (cf_fh), a
        ld      ix, NETBUF
        ld      bc, 512
        rst     8
        DB      F_READ
        push    af
        ld      a, (cf_fh)
        call    f_close
        pop     af
        ret     c
        ld      hl, NETBUF              ; "NRCF", version 1
        ld      de, s_cfmagic
        ld      b, 5
cl_m:
        ld      a, (de)
        cp      (hl)
        ret     nz
        inc     hl
        inc     de
        djnz    cl_m
        ld      a, (hl)
        and     1
        ld      (fps_on), a
        inc     hl
        ld      a, (hl)
        cp      4
        jr      c, cl_l
        xor     a
cl_l:
        cp      1
        jr      nz, cl_l2
        xor     a
cl_l2:
        ld      (lock_n), a
        inc     hl
        ld      a, (hl)
        and     1
        ld      (mark_off), a
        inc     hl
        ld      a, (hl)
        and     1
        ld      (hz_user), a
        inc     hl
        ld      a, (hl)
        and     3
        ld      (ay_sel), a
        inc     hl                      ; the front end's options (10-20; 0: defaults)
        ld      a, (hl)
        dec     a
        cp      3
        jr      nc, cl_tm
        inc     a
        ld      (traf_max), a
cl_tm:
        inc     hl
        ld      a, (hl)
        and     1
        ld      (opt_mph), a
        inc     hl
        ld      a, (hl)
        cp      6
        jr      nc, cl_c
        ld      (opt_ctl), a
cl_c:
        inc     hl
        ld      a, (hl)
        or      a
        jr      z, cl_s
        dec     a
        and     3
        ld      (opt_snd), a
cl_s:
        inc     hl
        ld      de, opt_keys
        ld      bc, 6
        ldir
        ld      a, (hl)
        and     1
        ld      (opt_gfx), a
        ld      hl, NETBUF+64           ; keep the rest (high scores later)
        ld      de, cf_keep
        ld      bc, 448
        ldir
        ret

; cfg_save: NEXTRUN.CFG from the current settings
cfg_save:
        ld      hl, s_cfmagic
        ld      de, NETBUF
        ld      bc, 5
        ldir
        ld      a, (fps_on)
        ld      (de), a
        inc     de
        ld      a, (lock_n)
        ld      (de), a
        inc     de
        ld      a, (mark_off)
        ld      (de), a
        inc     de
        ld      a, (hz_user)
        ld      (de), a
        inc     de
        ld      a, (ay_sel)
        ld      (de), a
        inc     de
        ld      a, (traf_max)
        ld      (de), a
        inc     de
        ld      a, (opt_mph)
        ld      (de), a
        inc     de
        ld      a, (opt_ctl)
        ld      (de), a
        inc     de
        ld      a, (opt_snd)            ; + 1: 0 in older files means the default
        inc     a
        ld      (de), a
        inc     de
        ld      hl, opt_keys
        ld      bc, 6
        ldir
        ld      a, (opt_gfx)
        ld      (de), a
        inc     de
        ld      h, d
        ld      l, e
        inc     de
        ld      (hl), 0
        ld      bc, 64-22
        ldir
        ld      hl, cf_keep
        ld      de, NETBUF+64
        ld      bc, 448
        ldir
        call    rom_in
        ld      ix, fn_cfg
        ld      a, '*'
        ld      b, 0Eh                  ; write, create or truncate
        rst     8
        DB      F_OPEN
        ret     c
        ld      (cf_fh), a
        ld      ix, NETBUF
        ld      bc, 512
        rst     8
        DB      F_WRITE
        ld      a, (cf_fh)
        jp      f_close

fn_cfg      DB  "NEXTRUN.CFG", 0
s_cfmagic   DB  "NRCF", 1
s_mtitle    DB  "NEXT-RUN", 0
s_mhint1    DB  "UP/DOWN Q/A  CHANGE O/P", 0
s_mhint2    DB  "FIRE/ENTER  START/BREAK", 0
s_cur       DB  ">", 0
s_nocur     DB  " ", 0
s_on        DB  "ON ", 0
s_off       DB  "OFF", 0
s_l2        DB  "2  ", 0
s_l3        DB  "3  ", 0
s_na        DB  "N/A", 0
s_blank3    DB  "   ", 0
mn_labels   DW  s_m0, s_m1, s_m2, s_m3, s_m4, s_m5, s_m6
s_m0        DB  "RESUME", 0
s_m1        DB  "FPS (F)", 0
s_m2        DB  "FRAME LOCK", 0
s_m3        DB  "ROAD MARKINGS", 0
s_m4        DB  "HORIZON", 0
s_m5        DB  "MUSIC", 0
s_m6        DB  "NEXT STAGE", 0
s_t1        DB  "1  ", 0
s_t2        DB  "2  ", 0
s_blank20   DB  "                    ", 0
mn_cur      DB  0
mn_row      DB  0
mn_now      DS  5
mn_old      DS  5
cf_fh       DB  0
cf_keep     DS  448
