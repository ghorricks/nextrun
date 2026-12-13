; ---------------------------------------------------------------------------
; Next-Run: NEXTRUN.AY, the player's own rip of the 128K version's music (ZXAYEMUL
; format), loaded at start-up (bank 0, through b0_call). Its one memory block must sit
; in C000h-DFFFh: it goes into page PG_AY, which the interrupt maps into slot 6 to
; play it (engine.asm: ay_isr).
; ---------------------------------------------------------------------------

ay_load:
        NREG    0CCh, 1                 ; the screen interrupt may break into a DMA transfer
        xor     a
        ld      (ay_ok), a
        ld      ix, fn_ay
        call    f_open_r
        ret     c
        ld      (ay_fh), a
        NREG    57h, PG_AYF
        ld      ix, 0E000h
        ld      bc, 2000h
        rst     8
        DB      F_READ
        push    af
        ld      a, (ay_fh)
        call    f_close
        pop     af
        ret     c
        ld      hl, 0E000h              ; "ZXAYEMUL"
        ld      de, s_aymag
        ld      b, 8
al_m:
        ld      a, (de)
        cp      (hl)
        ret     nz
        inc     hl
        inc     de
        djnz    al_m
        ld      a, (0E010h)             ; tunes - 1
        inc     a
        cp      3
        jr      c, al_n
        ld      a, 2
al_n:
        ld      (ay_n), a
        ld      hl, 0E012h
        call    ay_rel
        ld      (al_ss), hl             ; song structures
        xor     a
        ld      (al_i), a
al_song:
        ld      hl, (al_ss)
        ld      a, (al_i)
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        add     hl, de
        push    hl
        call    ay_rel                  ; its name
        ex      de, hl
        ld      a, (al_i)               ; into ay_names + 21 * i, in capitals
        ld      hl, ay_names
        or      a
        jr      z, al_nb
        ld      bc, 21
        add     hl, bc
al_nb:
        ld      b, 20
al_c:
        ld      a, (de)
        or      a
        jr      z, al_ce
        cp      'a'
        jr      c, al_u
        cp      'z'+1
        jr      nc, al_u
        sub     32
al_u:
        cp      32
        jr      c, al_sp
        cp      96
        jr      c, al_ok
al_sp:
        ld      a, ' '
al_ok:
        ld      (hl), a
        inc     hl
        inc     de
        djnz    al_c
al_ce:
        ld      (hl), 0
        pop     hl
        inc     hl
        inc     hl
        call    ay_rel                  ; its data
        push    hl
        ld      de, 8                   ; HiReg: the registers' value (the tune number)
        add     hl, de
        ld      a, (hl)
        ld      hl, ay_regs
        ld      de, (al_i)
        ld      d, 0
        add     hl, de
        ld      (hl), a
        pop     hl
        ld      a, (al_i)
        or      a
        jp      nz, al_next
        ; the first tune's entry points and memory block (the others share them)
        push    hl
        ld      de, 10
        add     hl, de
        call    ay_rel                  ; points: stack, init, interrupt (big-endian)
        inc     hl
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      e, (hl)
        inc     hl
        ld      (ay_init), de
        ld      d, (hl)
        inc     hl
        ld      e, (hl)
        ld      (ay_int), de
        pop     hl
        ld      de, 12
        add     hl, de
        call    ay_rel                  ; addresses: address, length, offset
        ld      d, (hl)
        inc     hl
        ld      e, (hl)
        inc     hl
        ld      (al_addr), de
        ld      b, (hl)
        inc     hl
        ld      c, (hl)
        inc     hl
        ld      (al_len), bc
        call    ay_rel                  ; the block in the file
        ld      (al_src), hl
        ld      hl, (al_addr)           ; it must fit in C000h-DFFFh
        ld      a, h
        cp      0C0h
        ret     c
        ld      bc, (al_len)
        add     hl, bc
        jp      c, al_bad
        ld      a, h
        cp      0E0h
        jr      c, al_fit
        jp      nz, al_bad
        ld      a, l
        or      a
        jp      nz, al_bad
al_fit:
        NREG    50h, PG_AY              ; copy it to page PG_AY (slot 0 meanwhile)
        ld      hl, 0
        ld      de, 1
        ld      bc, 1FFFh
        ld      (hl), 0
        ldir
        ld      hl, (al_addr)
        ld      a, h
        sub     0C0h
        ld      d, a
        ld      e, l
        ld      hl, (al_src)
        ld      bc, (al_len)
        ldir
        ; its Fuller Box writes: port 5Fh is the Next's right DAC (a buzz), so they go
        ld      hl, 0
al_fp:
        ld      a, (hl)
        cp      0D3h                    ; out (5Fh), a
        jr      nz, al_f2
        inc     hl
        ld      a, (hl)
        dec     hl
        cp      5Fh
        jr      nz, al_f2
        ld      (hl), 0
        inc     hl
        ld      (hl), 0
        dec     hl
al_f2:
        ld      a, (hl)                 ; ld bc, FF3Fh / out (c), d
        cp      01h
        jr      nz, al_f3
        inc     hl
        ld      a, (hl)
        dec     hl
        cp      3Fh
        jr      nz, al_f3
        push    hl
        inc     hl
        inc     hl
        inc     hl
        ld      a, (hl)
        cp      0EDh
        jr      nz, al_f4
        inc     hl
        ld      a, (hl)
        and     0C7h
        cp      41h                     ; out (c), r
        jr      nz, al_f4
        ld      (hl), 0
        dec     hl
        ld      (hl), 0
al_f4:
        pop     hl
al_f3:
        inc     hl
        ld      a, h
        cp      20h
        jr      c, al_fp
        NREG    50h, 0FFh
al_next:
        ld      a, (al_i)
        inc     a
        ld      (al_i), a
        ld      hl, ay_n
        cp      (hl)
        jp      nz, al_song
        ld      a, 1
        ld      (ay_ok), a
        ld      a, (ay_sel)             ; the tune chosen last time
        or      a
        ret     z
        ld      hl, ay_n
        cp      (hl)
        jr      c, al_go
        jr      z, al_go
        xor     a
        ld      (ay_sel), a
        ret
al_go:
        ld      (ay_req), a
        ret
al_bad:
        ret

; ay_rel: HL = HL + the big-endian signed word at HL (an AY file pointer)
ay_rel:
        ld      d, (hl)
        inc     hl
        ld      e, (hl)
        dec     hl
        add     hl, de
        ret

fn_ay       DB  "NEXTRUN.AY", 0
s_aymag     DB  "ZXAYEMUL"
ay_fh       DB  0
al_ss       DW  0
al_i        DB  0
al_addr     DW  0
al_len      DW  0
al_src      DW  0
ay_names    DS  63                      ; 21 each (3 for the Pi's tunes)
