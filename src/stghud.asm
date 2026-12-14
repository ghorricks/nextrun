; ---------------------------------------------------------------------------
; Next-Run: stage number, bottom right (bank 0, through b0_call).
; Drawn into both screens when a stage starts. The route map is the 5 x 5 stage
; pyramid (MAP_NODES / MAP_EDGES from build_engine.py): the way taken in red.
; ---------------------------------------------------------------------------

SH_GREY     EQU 20                      ; map lines (a text colour)
SH_RED      EQU 31                      ; the route taken

; route_set: the route so far after a stage start (row, column from stage_off)
route_set:
        ld      a, (stage_off)
        ld      c, a
        and     7
        ld      e, a                    ; column
        ld      a, c
        rrca
        rrca
        rrca
        and     7
        ld      d, a                    ; row
        ld      hl, route_hist          ; earlier rows: a way that reaches this column
        ld      b, 0
rs_l:
        ld      a, b
        cp      d
        jr      z, rs_cur
        jr      nc, rs_none
        ld      a, e                    ; min(column, row b)
        cp      b
        jr      c, rs_c
        ld      a, b
rs_c:
        ld      (hl), a
        jr      rs_n
rs_cur:
        ld      (hl), e
        jr      rs_n
rs_none:
        ld      (hl), 0FFh
rs_n:
        inc     hl
        inc     b
        ld      a, b
        cp      5
        jr      nz, rs_l
        ret

; route_next: the stage that follows a split (keeps the earlier route)
route_next:
        ld      a, (stage_off)
        ld      c, a
        rrca
        rrca
        rrca
        and     7
        ld      e, a
        ld      d, 0
        ld      hl, route_hist
        add     hl, de
        ld      a, c
        and     7
        ld      (hl), a
        ret

; stage_hud: the stage number is in the arcade's HUD now (hud.asm)
stage_hud:
        ret

; sh_plot: pixel colour C at x = DE (< 256), row A
sh_plot:
        push    af
        call    sh_col
        pop     af
        ld      l, a
        ld      (hl), c
        ret
; sh_col: map column DE of the screen being drawn into slot 0: HL = its address (row 0)
sh_col:
        ld      a, e
        and     0E0h
        or      d
        rlca
        rlca
        rlca
        ld      h, a
        ld      a, (sh_base)
        add     a, h
        NREGA   50h
        ld      a, e
        and     1Fh
        ld      h, a
        ld      l, 0
        ret

s_stg       DB  "STAGE 1", 0
sh_base     DB  0

; draw_build: build label centred in the bottom letterbox (rows 245..251) of both screens
draw_build:
        ld      a, 18                   ; screen A first 8K page
        call    db_screen
        ld      a, 28                   ; screen B
db_screen:
        ld      (db_page), a
        ld      hl, BUILD_BMP
        ld      de, 160-BUILD_W/2       ; x
        ld      b, BUILD_W
db_col:
        push    bc
        push    hl
        ; page = base + x >> 5, address = (x & 31) << 8 + 245
        ld      a, e
        and     0E0h
        or      d
        rlca
        rlca
        rlca
        ld      c, a
        ld      a, (db_page)
        add     a, c
        NREGA   50h
        ld      a, e
        and     1Fh
        ld      h, a
        ld      l, 245
        pop     bc                      ; BC = bitmap pointer
        push    bc
        ld      a, (bc)
        ld      c, 7
db_row:
        rrca
        jr      nc, db_off
        ld      (hl), 0FFh
db_off:
        inc     l
        dec     c
        jr      nz, db_row
        pop     hl
        inc     hl
        inc     de
        pop     bc
        djnz    db_col
        NREG    50h, 0FFh
        ret
db_page DB      0

; build_top: "BUILD yymmdd.xx" (bld_txt) at the top right of both screens
build_top:
        ld      a, (back_bank)
        push    af
        ld      a, L2_BANK_A
        call    bt_one
        ld      a, L2_BANK_B
        call    bt_one
        pop     af
        ld      (back_bank), a
        NREG    50h, 0FFh
        ret
bt_one:
        ld      (back_bank), a
        ld      a, 4
        ld      (dt_row), a
        ld      hl, bld_txt
        ld      de, 320-8-15*8
        jp      draw_text
