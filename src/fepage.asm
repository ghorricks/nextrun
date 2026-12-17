; ---------------------------------------------------------------------------
; Next-Run: the front end. The title (the arcade's logo pictures, drawn into Layer 2 from
; NEXTRUN.SPR, with START and OPTIONS under it), the options screen and the music select.
; Its own 8K page (FE_PAGE) at C000h, called through fe_call; the engine's routines in
; page 0 through fe_b0. Layer 2 shows its second palette while the front end runs.
; ---------------------------------------------------------------------------
        ORG     0C000h
        INCLUDE "macros.inc"
        INCLUDE "scn_shared.inc"
        INCLUDE "fe_syms.inc"

        jp      fe_title

FE_SPAL     EQU 4ED8h                   ; 14ED8h: sprite palettes, 32 bytes each
FE_MOVE     EQU 0800h                   ; 30800h: the logo birds' movement table
LG_UP       EQU 36                      ; arcade rows -> ours (the logo in the top half)
LG_X0       EQU 64                      ; the logo's area (cleared before each picture)
LG_X1       EQU 256
LG_Y0       EQU 26
LG_YN       EQU 102
C_NORM      EQU 16                      ; text colours: normal, highlight
C_HI        EQU 23
OPT_N       EQU 9                       ; options: LEVEL .. GRAPHICS, EXIT
OPT_Y0      EQU 50
OPT_DY      EQU 16
OPT_LX      EQU 40
OPT_VX      EQU 128

; ---------------------------------------------------------------------------
fe_title:
        ld      a, 1                    ; (IM2 is set up: nr_rd may turn interrupts back on)
        ld      (game_on), a
        ld      a, 57h
        call    nr_rd
        ld      (fe_r57), a
        ld      a, 12h
        call    nr_rd
        ld      (fe_r12), a
        ld      a, 15h                  ; sprites off (the ISR leaves them alone too)
        call    nr_rd
        ld      (fe_r15), a
        and     0FEh
        NREGA   15h
        ld      a, 1
        ld      (spr_busy), a
        ld      hl, cop_off             ; plain Layer 2
        call    fe_b0
        xor     a
        ld      (ay_req), a             ; the music starts from the music select
        ld      (dt_bg), a
        ld      a, (frames)
        ld      (fe_lastf), a
        call    md_conv                 ; the player's Mega Drive ROM, if there is one
        call    fe_pal
        ld      a, (fe_r12)             ; draw into the buffer not shown
        cp      L2_BANK_A
        ld      a, L2_BANK_B
        jr      z, $+4
        ld      a, L2_BANK_A
        ld      (fe_back), a
ft_again:
        call    fe_clr2
        ld      a, (logo_ok)
        or      a
        jr      nz, ft_menu
        ld      hl, s_nrun              ; no logo: the name instead
        ld      a, 72
        call    fe_strc
ft_menu:
        call    ft_draw
ft_loop:
        call    fe_anim
        call    fe_key
        or      a
        jr      z, ft_loop
        cp      3
        jr      c, ft_ud
        cp      5
        jr      c, ft_loop
        ld      a, (ft_sel)             ; fire / START
        or      a
        jr      z, ft_go
        call    fe_opts
        jr      ft_again
ft_ud:
        ld      a, (ft_sel)
        xor     1
        ld      (ft_sel), a
        call    ft_draw
        jr      ft_loop
ft_go:
        call    fe_music
        call    md_apply                ; GRAPHICS: the traffic and Ferrari to use
        ; back to the race: the game's screen, palette, copper and sprites
        NREG    43h, 10h
        call    clear_layer2
        call    cop_rows
        ld      a, (back_bank)          ; the shown buffer: the one not being drawn
        cp      L2_BANK_A
        ld      a, L2_BANK_A
        jr      nz, fg_s
        ld      a, L2_BANK_B
fg_s:
        NREGA   12h
        ld      hl, cop_on
        call    fe_b0
        ld      hl, HUD_ENTRY+6         ; the HUD drawn again in both buffers
        call    hd_call
        xor     a
        ld      (spr_busy), a
        ld      a, (fe_r15)
        NREGA   15h
        ld      a, (fe_r57)
        NREGA   57h
        NREG    50h, 0FFh
        NREG    51h, 0FFh
        ld      hl, cfg_save
        call    fe_b0
        xor     a                       ; as the boot left it (the race sets it)
        ld      (game_on), a
        ret

; ft_draw: START and OPTIONS (the chosen one highlighted), and the hint
ft_draw:
        ld      a, (ft_sel)
        or      a
        ld      a, C_HI
        jr      z, $+4
        ld      a, C_NORM
        ld      (fe_col), a
        ld      hl, s_start
        ld      a, 156
        call    fe_strc
        ld      a, (ft_sel)
        or      a
        ld      a, C_NORM
        jr      z, $+4
        ld      a, C_HI
        ld      (fe_col), a
        ld      hl, s_opts
        ld      a, 172
        call    fe_strc
        ld      a, C_NORM
        ld      (fe_col), a
        ld      hl, s_thint
        ld      a, 212
        jp      fe_strc

; ---------------------------------------------------------------------------
; the options screen
fe_opts:
        call    fe_clr2
        xor     a
        ld      (fo_cur), a
        ld      a, C_HI
        ld      (fe_col), a
        ld      hl, s_opts
        ld      a, 28
        call    fe_strc
        ld      a, C_NORM
        ld      (fe_col), a
        ld      hl, s_ohint1
        ld      a, 212
        call    fe_strc
        ld      hl, s_ohint2
        ld      a, 224
        call    fe_strc
fo_draw:
        call    fo_all
fo_loop:
        halt
        call    fe_key
        or      a
        jr      z, fo_loop
        cp      1
        jr      nz, fo_dn
        ld      a, (fo_cur)
        dec     a
        jp      p, fo_c
        ld      a, OPT_N-1
        jr      fo_c
fo_dn:
        cp      2
        jr      nz, fo_lr
        ld      a, (fo_cur)
        inc     a
        cp      OPT_N
        jr      c, fo_c
        xor     a
fo_c:
        ld      (fo_cur), a
        jr      fo_draw
fo_lr:
        cp      5
        jr      nc, fo_fire
        ld      b, a                    ; 3 left, 4 right
        ld      a, (fo_cur)
        call    fo_change
        jr      fo_draw
fo_fire:
        cp      6
        jr      z, fo_exit              ; BREAK / START: back
        ld      a, (fo_cur)
        cp      OPT_N-1
        jr      z, fo_exit
        call    fo_press
        jr      fo_draw
fo_exit:
        xor     a                       ; any preview stops
        call    fe_cmd
        ld      hl, cfg_save
        jp      fe_b0

; fo_change: item A, B = 3 left / 4 right
fo_change:
        or      a
        jr      nz, fc_1
        ld      hl, traf_max            ; LEVEL 1-3 (no wrap)
        ld      a, b
        cp      3
        ld      a, (hl)
        jr      z, fc_l0
        cp      3
        ret     nc
        inc     (hl)
        ret
fc_l0:
        cp      2
        ret     c
        dec     (hl)
        ret
fc_1:
        ld      hl, fe_voice
        ld      c, 3
        dec     a
        jr      z, fc_wrap
        ld      hl, fe_bgm
        dec     a
        jr      z, fc_wrap
        ld      hl, fe_se
        ld      c, SE_N
        dec     a
        jr      z, fc_wrap
        ld      hl, fe_sub              ; SOUND: BGM or SE
        ld      c, 2
        dec     a
        jr      z, fc_wrap
        ld      hl, opt_mph
        dec     a
        jr      z, fc_wrap
        ld      hl, opt_ctl
        ld      c, 6
        dec     a
        jr      z, fc_wrap
        dec     a
        ret     nz
        ld      a, (md_ok)              ; GRAPHICS: Mega Drive only with OUTRUN.MD
        or      a
        ret     z
        ld      hl, opt_gfx
        ld      c, 2
fc_wrap:                                ; (HL) + / - 1 within 0..C-1
        ld      a, b
        cp      3
        ld      a, (hl)
        jr      z, fw_l
        inc     a
        cp      c
        jr      c, fw_s
        xor     a
        jr      fw_s
fw_l:
        dec     a
        jp      p, fw_s
        ld      a, c
        dec     a
fw_s:
        ld      (hl), a
        ret

; fo_press: fire on item A: VOICE, BGM, SE play; SOUND toggles
fo_press:
        cp      1
        jr      nz, fp_2
        ld      a, (fe_voice)
        ld      hl, voice_cmd
        jr      fp_tab
fp_2:
        cp      2
        jr      nz, fp_3
        ld      a, (opt_snd)
        rra
        ret     nc                      ; BGM off
        ld      a, (fe_bgm)
        ld      hl, bgm_cmd
        jr      fp_tab
fp_3:
        cp      3
        jr      nz, fp_4
        ld      a, (fe_se)
        ld      hl, se_cmd
fp_tab:
        ld      e, a
        ld      d, 0
        add     hl, de
        ld      a, (hl)
        jp      fe_cmd
fp_4:
        cp      4
        ret     nz
        ld      a, (fe_sub)
        or      a
        ld      a, 1
        jr      z, $+4
        ld      a, 2
        ld      hl, opt_snd
        xor     (hl)
        ld      (hl), a
        rra
        ret     c
        xor     a                       ; BGM now off: the music stops
        jp      fe_cmd

; fo_all: every item's label and value (the chosen one highlighted)
fo_all:
        xor     a
        ld      (fo_i), a
fa_i:
        ld      a, (fo_cur)
        ld      b, a
        ld      a, (fo_i)
        cp      b
        ld      a, C_HI
        jr      z, $+4
        ld      a, C_NORM
        ld      (fe_col), a
        ld      a, (fo_i)               ; row
        add     a, a
        add     a, a
        add     a, a
        add     a, a                    ; * 16
        add     a, OPT_Y0
        ld      (fo_row), a
        ld      a, (fo_i)
        add     a, a
        ld      l, a
        ld      h, 0
        ld      de, opt_labels
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ex      de, hl
        ld      de, OPT_LX
        ld      a, (fo_row)
        call    fe_str
        ld      a, (fo_i)
        call    fo_value                ; HL = text, padded
        ld      de, OPT_VX
        ld      a, (fo_row)
        call    fe_strp
        ld      hl, fo_i
        inc     (hl)
        ld      a, (hl)
        cp      OPT_N-1
        jr      c, fa_i
        ld      a, (fo_cur)             ; EXIT: centred
        cp      OPT_N-1
        ld      a, C_HI
        jr      z, $+4
        ld      a, C_NORM
        ld      (fe_col), a
        ld      hl, s_exit
        ld      a, OPT_Y0+(OPT_N-1)*OPT_DY
        call    fe_strc
        ld      a, C_NORM               ; the 6-button pad's buttons under the items
        ld      (fe_col), a
        ld      hl, s_pad
        ld      a, (opt_ctl)
        cp      5
        jr      z, $+5
        ld      hl, s_nopad
        ld      a, OPT_Y0+OPT_N*OPT_DY+4
        jp      fe_strc

; fo_value: HL = item A's value text
fo_value:
        or      a
        jr      nz, fv_1
        ld      a, (traf_max)
        dec     a
        ld      hl, lvl_txt
        jp      fv_tab
fv_1:
        dec     a
        jr      nz, fv_2
        ld      a, (fe_voice)
        ld      hl, voice_txt
        jp      fv_tab
fv_2:
        dec     a
        jr      nz, fv_3
        ld      a, (fe_bgm)
        ld      hl, bgm_txt
        jr      fv_tab
fv_3:
        dec     a
        jr      nz, fv_4
        ld      a, (fe_se)              ; SE: its number, 01..
        inc     a
        ld      hl, fe_num+1
        ld      b, '0'-1
fv_t:
        inc     b
        sub     10
        jr      nc, fv_t
        add     a, '0'+10
        ld      (hl), a
        dec     hl
        ld      (hl), b
        ret
fv_4:
        dec     a
        jr      nz, fv_5
        ld      hl, s_sound             ; "BGM/ON  SE/ON": ON / OFF, the chosen one marked
        ld      de, fe_snd
        ld      bc, 16
        ldir
        ld      a, (opt_snd)
        rra
        jr      c, fv_b
        ld      hl, fe_snd+5
        ld      (hl), 'O'
        inc     hl
        ld      (hl), 'F'
        inc     hl
        ld      (hl), 'F'
fv_b:
        ld      a, (opt_snd)
        and     2
        jr      nz, fv_s
        ld      hl, fe_snd+13
        ld      (hl), 'O'
        inc     hl
        ld      (hl), 'F'
        inc     hl
        ld      (hl), 'F'
fv_s:
        ld      a, (fe_sub)             ; > before the part fire changes
        or      a
        ld      hl, fe_snd
        jr      z, $+5
        ld      hl, fe_snd+9
        ld      (hl), '>'
        ld      hl, fe_snd
        ret
fv_5:
        dec     a
        jr      nz, fv_6
        ld      a, (opt_mph)
        ld      hl, meter_txt
        jr      fv_tab
fv_6:
        dec     a
        jr      nz, fv_7
        ld      a, (opt_ctl)
        ld      hl, ctl_txt
        jr      fv_tab
fv_7:
        ld      a, (md_ok)
        or      a
        ld      hl, s_nomd
        ret     z
        ld      a, (opt_gfx)
        ld      hl, gfx_txt
fv_tab:                                 ; HL = the A-th of the 0-terminated texts at HL
        or      a
        ret     z
        ld      b, a
fvt_n:
        ld      a, (hl)
        inc     hl
        or      a
        jr      nz, fvt_n
        djnz    fvt_n
        ret

; ---------------------------------------------------------------------------
; the music select: the three tunes, the chosen one playing; fire starts the race
fe_music:
        call    fe_clr2
        ld      a, C_HI
        ld      (fe_col), a
        ld      hl, s_msel
        ld      a, 48
        call    fe_strc
        ld      a, C_NORM
        ld      (fe_col), a
        ld      hl, s_mhint
        ld      a, 200
        call    fe_strc
fm_play:
        ld      a, (opt_snd)
        rra
        jr      nc, fm_draw
        ld      a, (fe_bgm)
        ld      e, a
        ld      d, 0
        ld      hl, bgm_cmd
        add     hl, de
        ld      a, (hl)
        call    fe_cmd
fm_draw:
        xor     a
        ld      (fo_i), a
fm_i:
        ld      a, (fe_bgm)
        ld      b, a
        ld      a, (fo_i)
        cp      b
        ld      a, C_HI
        jr      z, $+4
        ld      a, C_NORM
        ld      (fe_col), a
        ld      a, (fo_i)
        ld      hl, bgm_txt
        call    fv_tab
        ld      a, (fo_i)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        add     a, 96
        call    fe_strc
        ld      hl, fo_i
        inc     (hl)
        ld      a, (hl)
        cp      3
        jr      c, fm_i
fm_loop:
        halt
        call    fe_key
        or      a
        jr      z, fm_loop
        cp      5
        jr      nc, fm_go
        ld      b, 4                    ; up / left: back, down / right: on
        cp      2
        jr      z, fm_ch
        cp      4
        jr      z, fm_ch
        ld      b, 3
fm_ch:
        ld      hl, fe_bgm
        ld      c, 3
        call    fc_wrap
        jr      fm_play
fm_go:
        ld      a, (opt_snd)            ; the race's tune (the BREAK menu's MUSIC)
        rra
        ld      a, 0
        jr      nc, fm_s
        ld      a, (fe_bgm)
        inc     a
fm_s:
        ld      (ay_sel), a
        ret

; ---------------------------------------------------------------------------
; the logo: drawn whole into the back buffer each picture, then shown
fe_anim:
        ld      a, (logo_ok)
        or      a
        jr      nz, an_go
        halt
        ret
an_go:
        ; arcade ticks (30 a second) from the 50 Hz frames: 3 every 5
        ld      a, (fe_lastf)
        ld      b, a
        ld      a, (frames)
        ld      (fe_lastf), a
        sub     b
        ld      b, a
        add     a, a
        add     a, b                    ; elapsed * 3
        ld      hl, fe_acc
        add     a, (hl)
an_t:
        cp      5
        jr      c, an_td
        sub     5
        push    af
        call    an_tick
        pop     af
        jr      an_t
an_td:
        ld      (fe_acc), a
        ; clear the logo's area in the back buffer
        ld      de, LG_X0
an_cc:
        call    fe_col_map              ; HL = column DE's row 0
        ld      l, LG_Y0
        ld      b, LG_YN
an_cr:
        ld      (hl), 0
        inc     l
        djnz    an_cr
        inc     de
        ld      a, e
        cp      LG_X1-256
        jr      nz, an_cc
        ld      a, d
        or      a
        jr      z, an_cc
        ; the pictures, back to front
        ld      ix, lg_bg
        call    lg_draw
        ld      ix, lg_car
        call    lg_draw
        ld      ix, lg_base
        call    lg_draw
        ld      ix, lg_bird1
        call    lg_draw
        ld      ix, lg_bird2
        call    lg_draw
        ld      ix, lg_palm
        call    lg_draw
        ld      ix, lg_text
        call    lg_draw
        NREG    50h, 0FFh
        halt
        ld      a, (fe_back)            ; show it; draw into the other next
        NREGA   12h
        cp      L2_BANK_A
        ld      a, L2_BANK_A
        jr      nz, an_b
        ld      a, L2_BANK_B
an_b:
        ld      (fe_back), a
        ret

; an_tick: one arcade tick: the palm's frame, the birds, the palettes
an_tick:
        ld      hl, (fe_tick)
        inc     hl
        ld      (fe_tick), hl
        ld      a, l                    ; palm: 1 2 3 2 1 2 3 2 over 16 ticks
        and     0Eh
        rrca
        ld      e, a
        ld      d, 0
        ld      hl, palm_seq
        add     hl, de
        ld      a, (hl)
        ld      (lg_palm+0), a
        ld      a, (fe_tick)            ; birds' frame: (tick & 4) -> second picture
        and     4
        rrca
        rrca
        add     a, 2
        ld      (lg_bird1+0), a
        ld      (lg_bird2+0), a
        ld      a, (fe_tick)            ; bird 1: counter = tick, bird 2: tick + 20h
        ld      ix, lg_bird1
        ld      bc, 8
        ld      de, 4Eh
        call    an_bird
        ld      a, (fe_tick)
        add     a, 20h
        ld      ix, lg_bird2
        ld      bc, -2
        ld      de, 52h
        call    an_bird
        ld      a, (fe_tick)            ; the car's palette flickers (tick & 2)
        and     2
        ld      c, 6Eh
        jr      z, $+4
        ld      c, 8Ah
        ld      b, 1
        call    fe_lpal
        ld      hl, (fe_tick)           ; the background: a new palette every 8 ticks
        ld      a, l
        and     7
        ret     nz
        ld      a, r
        ld      hl, frames
        xor     (hl)
        and     7
        ld      e, a
        ld      d, 0
        ld      hl, bg_pal
        add     hl, de
        ld      c, (hl)
        ld      b, 0
        jp      fe_lpal

; an_bird: counter A: x = (move[c * 2 & FFh] >> 3) + BC, y = (move[c * 4 & FFh] >> 5) + DE
an_bird:
        add     a, a
        ld      (ab_i), a
        push    de
        push    bc
        call    ab_rd
        sra     a
        sra     a
        sra     a
        ld      l, a
        add     a, a
        sbc     a, a
        ld      h, a
        pop     bc
        add     hl, bc
        ld      (ix+1), l
        ld      (ix+2), h
        ld      a, (ab_i)
        add     a, a
        ld      (ab_i), a
        call    ab_rd
        sra     a
        sra     a
        sra     a
        sra     a
        sra     a
        ld      l, a
        add     a, a
        sbc     a, a
        ld      h, a
        pop     de
        add     hl, de
        ld      (ix+3), l
        ret
ab_rd:
        ld      a, (ab_i)
        ld      l, a
        ld      h, FE_MOVE >> 8
        ld      a, 3
        jp      fe_rd8

; lg_draw: picture IX: +0 u, +1-2 x from the centre, +3 arcade y (its centre), +4 palette slot
lg_draw:
        NREG    57h, SPR_IDX_PG         ; its index entry: (0D0h + u) * 32
        ld      a, (ix+0)
        add     a, 0D0h
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      a, h
        or      0E0h
        ld      h, a
        ld      e, (hl)                 ; first pattern
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      a, (hl)                 ; tiles across
        or      a
        ret     z                       ; (not in the file)
        ld      (lg_tw), a
        inc     hl
        ld      a, (hl)
        ld      (lg_th), a
        inc     hl
        ld      c, (hl)                 ; width
        inc     hl
        ld      b, (hl)                 ; rows
        ex      de, hl
        ld      de, -LOGO_PAT0
        add     hl, de
        ld      (lg_q), hl
        ; left = 160 + x - width / 2, top = y + LG_DY - rows / 2
        ld      l, (ix+1)
        ld      h, (ix+2)
        ld      de, 160
        add     hl, de
        srl     c
        ld      e, c
        ld      d, 0
        or      a
        sbc     hl, de
        ld      (lg_x), hl
        ld      a, (ix+3)
        sub     LG_UP
        srl     b
        sub     b
        ld      (lg_y), a
        ld      a, (ix+4)               ; palette entries 32 + 16 * slot
        add     a, 2
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      (lg_pb), a
        xor     a
        ld      (lg_ty), a
ld_ty:
        xor     a
        ld      (lg_tx), a
ld_tx:
        ; this tile's pattern: page LOGO_PG + q / 64, at (q & 63) * 128
        ld      hl, (lg_q)
        ld      a, l
        and     3Fh
        rra                             ; (q & 63) * 128: high byte q / 2, low (q & 1) * 80h
        ld      d, a
        ld      a, 0
        rra
        ld      e, a
        ld      a, d
        or      0E0h
        ld      d, a
        ld      (lg_pat), de
        add     hl, hl
        add     hl, hl                  ; q / 64 in H
        ld      a, h
        add     a, LOGO_PG
        NREGA   57h
        ; its 16 columns
        ld      a, (lg_tx)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, (lg_x)
        add     hl, de
        ex      de, hl                  ; DE = column x
        ld      a, (lg_ty)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      hl, lg_y
        add     a, (hl)
        ld      (lg_r0), a
        xor     a
        ld      (lg_cx), a
ld_cx:
        push    de
        call    fe_col_map              ; HL = column DE, row 0 (slot 0)
        ld      a, (lg_r0)
        ld      l, a
        ex      de, hl                  ; DE = screen
        ld      a, (lg_cx)
        ld      b, a
        srl     a
        ld      hl, (lg_pat)
        add     a, l
        ld      l, a                    ; HL = pattern row 0, this column's byte
        ld      a, (lg_pb)
        ld      c, a
        bit     0, b
        ld      b, 16
        jr      nz, ld_lo
ld_hi:
        ld      a, (hl)
        rrca
        rrca
        rrca
        rrca
        and     0Fh
        jr      z, ld_h0
        add     a, c
        ld      (de), a
ld_h0:
        inc     e
        ld      a, l
        add     a, 8
        ld      l, a
        djnz    ld_hi
        jr      ld_cn
ld_lo:
        ld      a, (hl)
        and     0Fh
        jr      z, ld_l0
        add     a, c
        ld      (de), a
ld_l0:
        inc     e
        ld      a, l
        add     a, 8
        ld      l, a
        djnz    ld_lo
ld_cn:
        pop     de
        inc     de
        ld      hl, lg_cx
        inc     (hl)
        ld      a, (hl)
        cp      16
        jr      c, ld_cx
        ld      hl, (lg_q)
        inc     hl
        ld      (lg_q), hl
        ld      hl, lg_tx
        inc     (hl)
        ld      a, (lg_tw)
        cp      (hl)
        jp      nz, ld_tx
        ld      hl, lg_ty
        inc     (hl)
        ld      a, (lg_th)
        cp      (hl)
        jp      nz, ld_ty
        ret

; fe_col_map: column DE of the back buffer into slot 0; HL = its row 0 (keeps DE)
fe_col_map:
        ld      a, e
        and     0E0h
        or      d
        rlca
        rlca
        rlca
        ld      b, a
        ld      a, (fe_back)
        add     a, a
        add     a, b
        NREGA   50h
        ld      a, e
        and     1Fh
        ld      h, a
        ld      l, 0
        ret

; ---------------------------------------------------------------------------
; fe_pal: Layer 2's second palette: entries 0-31 as the first (the font's colours), the
; logo's six palettes at 32 + 16 * slot; then shown
fe_pal:
        ld      b, 0
fpl_c:
        push    bc
        NREG    43h, 10h
        ld      a, b
        NREGA   40h
        ld      a, 41h
        call    nr_rd
        ld      d, a
        ld      a, 44h
        call    nr_rd
        and     1
        ld      e, a
        NREG    43h, 54h
        pop     bc
        ld      a, b
        NREGA   40h
        ld      a, d
        NREGA   44h
        ld      a, e
        NREGA   44h
        inc     b
        ld      a, b
        cp      32
        jr      c, fpl_c
        ld      b, 0
fpl_s:
        push    bc
        ld      e, b
        ld      d, 0
        ld      hl, lg_pals
        add     hl, de
        ld      c, (hl)
        call    fe_lpal
        pop     bc
        inc     b
        ld      a, b
        cp      6
        jr      c, fpl_s
        ret

; fe_lpal: arcade sprite palette C into the second palette's slot B (entries 32 + 16 B)
fe_lpal:
        push    bc
        ld      l, c
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, FE_SPAL
        add     hl, de
        ld      (fl_a), hl
        ld      ix, fl_buf
        ld      b, 16
fl_l:
        push    bc
        ld      hl, (fl_a)
        ld      a, 1
        call    fe_rd8
        ld      d, a
        ld      hl, (fl_a)
        inc     hl
        ld      (fl_a), hl
        ld      a, 1
        call    fe_rd8
        ld      e, a
        ld      hl, (fl_a)
        inc     hl
        ld      (fl_a), hl
        ex      de, hl
        call    nreg9_ix
        pop     bc
        djnz    fl_l
        pop     bc
        NREG    43h, 54h
        ld      a, b
        add     a, 2
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        NREGA   40h
        ld      hl, fl_buf
        ld      b, 32
fl_w:
        ld      a, (hl)
        NREGA   44h
        inc     hl
        djnz    fl_w
        ret

; fe_rd8: A = CPU 0's byte at A:HL (E000h-3DFFFh: pages SCN_PG + 1..), slot 7
fe_rd8:
        add     a, a
        add     a, a
        add     a, a
        ld      c, a
        ld      a, h
        rlca
        rlca
        rlca
        and     7
        add     a, c
        add     a, SCN_PG+1-7
        NREGA   57h
        ld      a, h
        or      0E0h
        ld      h, a
        ld      a, (hl)
        ret

; ---------------------------------------------------------------------------
; fe_key: A = a key newly pressed (1 up, 2 down, 3 left, 4 right, 5 fire, 6 BREAK / START)
fe_key:
        ld      hl, mn_scan
        call    fe_b0
        ld      hl, fe_last
        ld      b, (hl)
        ld      (hl), a
        ld      c, a
        ld      a, b
        or      a
        ld      a, 0
        ret     nz
        ld      a, c
        ret

; fe_cmd: sound command A to the Pi (if there is one)
fe_cmd:
        ld      c, a
        ld      a, (pi_on)
        or      a
        ret     z
        ld      a, c
        ld      hl, pi_cmd
        jp      fe_b0

; fe_clr2: both buffers black
fe_clr2:
        ld      a, 2*L2_BANK_A
        call    fc_bank
        ld      a, 2*L2_BANK_B
fc_bank:
        ld      b, 10
fcb_p:
        push    bc
        push    af
        NREGA   50h
        ld      hl, 0
        ld      de, 1
        ld      bc, 1FFFh
        ld      (hl), 0
        ldir
        pop     af
        pop     bc
        inc     a
        djnz    fcb_p
        NREG    50h, 0FFh
        ret

; fe_strc: text HL centred, row A, both buffers
fe_strc:
        push    af
        push    hl
        ld      b, 0
fs_n:
        ld      a, (hl)
        or      a
        jr      z, fs_c
        inc     hl
        inc     b
        jr      fs_n
fs_c:
        ld      hl, 160
        ld      a, b
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        or      a
        sbc     hl, de
        ex      de, hl
        pop     hl
        pop     af
; fe_str: text HL at x DE, row A, both buffers, colour fe_col
fe_str:
        push    de
        push    af
        ld      de, fe_buf
        ld      bc, 32
fs_cp:
        ld      a, (hl)
        ld      (de), a
        inc     hl
        inc     de
        or      a
        jr      z, fs_d
        dec     c
        jr      nz, fs_cp
fs_d:
        pop     af
        pop     de
fs_draw:
        ld      (fs_row), a
        ld      (fs_x), de
        ld      a, (fe_col)
        ld      (dt_cbase), a
        xor     a
        ld      (dt_bg), a
        ld      a, 2*L2_BANK_A
        ld      (dt_base), a
        ld      a, (fs_row)
        call    fe_txt
        ld      a, 2*L2_BANK_B
        ld      (dt_base), a
        ld      de, (fs_x)
        ld      a, (fs_row)
        jp      fe_txt
; fe_strp: as fe_str, padded with spaces to 22 characters (over an older value)
fe_strp:
        push    de
        push    af
        ld      de, fe_buf
        ld      b, 22
fp_cp:
        ld      a, (hl)
        or      a
        jr      z, fp_sp
        ld      (de), a
        inc     hl
        inc     de
        djnz    fp_cp
        jr      fp_e
fp_sp:
        ld      a, ' '
        ld      (de), a
        inc     de
        djnz    fp_sp
fp_e:
        xor     a
        ld      (de), a
        pop     af
        pop     de
        jr      fs_draw

        INCLUDE "mdcv.asm"

; ---------------------------------------------------------------------------
; texts and tables
s_nrun      DB  "NEXT-RUN", 0
s_start     DB  "START", 0
s_opts      DB  "OPTIONS", 0
s_thint     DB  "UP/DOWN AND FIRE", 0
s_ohint1    DB  "UP/DOWN CHOOSE  LEFT/RIGHT CHANGE", 0
s_ohint2    DB  "FIRE PLAYS / SWITCHES", 0
s_exit      DB  "EXIT", 0
s_msel      DB  "SELECT MUSIC", 0
s_mhint     DB  "LEFT/RIGHT TO TUNE  FIRE TO START", 0
s_pad       DB  "A ACCEL  B BRAKE  C GEAR", 0
s_nopad     DB  "                        ", 0
s_sound     DB  " BGM/ON   SE/ON ", 0
opt_labels  DW  s_o0, s_o1, s_o2, s_o3, s_o4, s_o5, s_o6, s_o7
s_o0        DB  "LEVEL", 0
s_o1        DB  "VOICE", 0
s_o2        DB  "BGM", 0
s_o3        DB  "SE", 0
s_o4        DB  "SOUND", 0
s_o5        DB  "METER", 0
s_o6        DB  "CONTROLS", 0
s_o7        DB  "GRAPHICS", 0
gfx_txt     DB  "ARCADE", 0, "MEGA DRIVE", 0
s_nomd      DB  "ARCADE (NO OUTRUN.MD)", 0
lvl_txt     DB  "EASY", 0, "NORMAL", 0, "HARD", 0
voice_txt   DB  "GET READY", 0, "CHECKPOINT", 0, "CONGRATULATIONS", 0
bgm_txt     DB  "MAGICAL SOUND SHOWER", 0, "PASSING BREEZE", 0, "SPLASH WAVE", 0
meter_txt   DB  "KM/H", 0, "MPH", 0
ctl_txt     DB  "KEMPSTON", 0, "SINCLAIR 1", 0, "SINCLAIR 2", 0, "CURSOR", 0
            DB  "DEFINE KEYS", 0, "6 BUTTON PAD", 0
voice_cmd   DB  9Fh, 9Dh, 9Eh
bgm_cmd     DB  85h, 81h, 82h
se_cmd      DB  84h, 86h, 99h, 9Bh, 94h, 95h, 8Fh, 92h, 90h
SE_N        EQU 9
bg_pal      DB  9Ah, 9Bh, 9Ch, 9Dh, 9Eh, 9Ah, 9Bh, 9Ch
lg_pals     DB  99h, 6Eh, 6Eh, 8Bh, 8Ch, 65h   ; slots: bg, car, base, bird 1, bird 2, text and palm
palm_seq    DB  6, 7, 8, 7, 6, 7, 8, 7
; pictures: u, x from the centre (word), arcade y, palette slot
lg_bg       DB  0
            DW  0
            DB  70h, 0
lg_car      DB  1
            DW  -3
            DB  88h, 1
lg_base     DB  4
            DW  -20h
            DB  8Fh, 2
lg_bird1    DB  2
            DW  8
            DB  4Eh, 3
lg_bird2    DB  2
            DW  -2
            DB  52h, 4
lg_palm     DB  6
            DW  -40h
            DB  6Dh, 5
lg_text     DB  5
            DW  11h
            DB  65h, 5

; variables
fe_r57      DB  0
fe_r12      DB  0
fe_r15      DB  0
fe_back     DB  0
fe_lastf    DB  0
fe_acc      DB  0
fe_tick     DW  0
fe_last     DB  0FFh
fe_col      DB  C_NORM
ft_sel      DB  0
fo_cur      DB  0
fo_i        DB  0
fo_row      DB  0
fe_voice    DB  0
fe_bgm      DB  0
fe_se       DB  0
fe_sub      DB  0
fe_num      DB  "00", 0
fe_snd      DS  17
fs_row      DB  0
fs_x        DW  0
ab_i        DB  0
lg_tw       DB  0
lg_th       DB  0
lg_tx       DB  0
lg_ty       DB  0
lg_cx       DB  0
lg_q        DW  0
lg_x        DW  0
lg_y        DB  0
lg_r0       DB  0
lg_pb       DB  0
lg_pat      DW  0
fl_a        DW  0
fl_buf      DS  32
