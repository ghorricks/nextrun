; ---------------------------------------------------------------------------
; Next-Run copper road: start-up and on/off (bank 0, through b0_call). See copper.asm.
; ---------------------------------------------------------------------------

; cop_init: the frame's line count, the copper cleared and started, the road rows
cop_init:
        ld      hl, 4500h               ; (the horizon still marks sky lines: a spare area)
        ld      (lstate), hl
        ld      hl, 0
        ld      (cl_max), hl
        ld      hl, 0
        ld      (ci_n), hl
ci_ln:
        call    cur_line                ; HL = the line now
        ex      de, hl
        ld      hl, (cl_max)
        or      a
        sbc     hl, de                  ; max - now
        jr      nc, ci_le
        ld      (cl_max), de            ; a new maximum
        jr      ci_nx
ci_le:
        ld      bc, 100
        sbc     hl, bc
        jr      nc, ci_wr               ; dropped by more than 100: a new frame
ci_nx:
        ld      hl, (ci_n)
        dec     hl
        ld      (ci_n), hl
        ld      a, h
        or      l
        jr      nz, ci_ln
        ld      hl, 311                 ; (not seen: 50Hz)
        ld      (cl_max), hl
ci_wr:
        ld      hl, (cl_max)
        inc     hl
        ld      de, 260                 ; (a frame has 261-320 lines: else 50Hz's 312)
        call    cmps
        jr      nc, ci_ok
        ld      hl, 312
ci_ok:
        ld      (cop_tot), hl
        ; copper memory: all NOOPs, then run (mode 3: restart at each frame)
        NREG    62h, 0
        NREG    61h, 0
        ld      bc, 2048
ci_z:
        NREG    60h, 0
        dec     bc
        ld      a, b
        or      c
        jr      nz, ci_z
        call    cop_on
        jp      cop_rows

; cur_line: HL = the video line now (NextReg 1Eh-1Fh): the high bit read again after
; the low byte, and all read again if it changed meanwhile (line 255 -> 256)
cur_line:
        ld      bc, 243Bh
        ld      a, 1Eh
        out     (c), a
        inc     b
        in      a, (c)
        and     1
        ld      h, a
        dec     b
        ld      a, 1Fh
        out     (c), a
        inc     b
        in      l, (c)
        dec     b
        ld      a, 1Eh
        out     (c), a
        inc     b
        in      a, (c)
        and     1
        cp      h
        jr      nz, cur_line
        ret

; cop_on / cop_off: the copper running (the game) or stopped with plain Layer 2 (menus)
cop_on:
        NREG    61h, 0
        NREG    62h, 0C0h               ; mode 3 from instruction 0
        ret
cop_off:
        NREG    62h, 0
        NREG    6Bh, 0
        NREG    16h, 0
        NREG    71h, 0
        NREG    17h, 0
        NREG    70h, 10h
        NREG    1Ch, 1
        NREG    18h, 0
        NREG    18h, 159
        NREG    4Ah, 0
        ret

