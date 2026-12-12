; Next-Run: online update check (start-up only; runs from bank 0 at C000h+,
; which stays in slot 6 for all of it)
; ---------------------------------------------------------------------------
; check_update: ask the worker for the newest build; offer it if newer
check_update:
        ld      hl, s_checking
        call    message
        ld      de, NETBUF+256          ; command line
        ld      hl, s_http
        call    str_put
        ld      hl, NET_HOST
        call    str_put
        ld      hl, s_qver
        call    str_put
        ld      hl, s_ftmp
        call    str_put
        call    cmd_end
        ld      hl, NETBUF+256
        call    dot_exec
        jp      c, cu_offline
        call    read_tmp                ; reply into NETBUF
        jp      c, cu_offline
        ; reply starts with the build id: 9 characters "yymmdd.xx"
        ld      hl, NETBUF
        ld      de, BUILD_ID+8          ; after "NRBUILD:"
        ld      b, 7                    ; "yymmdd." first
cu_cmp:
        ld      a, (de)
        cp      (hl)
        jr      c, cu_newer             ; ours < theirs
        jr      nz, cu_same             ; ours > theirs
        inc     hl
        inc     de
        djnz    cu_cmp
        ; that day's build: more digits is newer, then digit by digit
        push    hl
        call    cu_len
        ld      b, c                    ; B = theirs
        ex      de, hl
        call    cu_len                  ; C = ours
        ex      de, hl
        pop     hl
        ld      a, b
        or      a
        jr      z, cu_same
        cp      c
        jr      c, cu_same
        jr      nz, cu_newer
cu_c2:
        ld      a, (de)
        cp      (hl)
        jr      c, cu_newer
        jr      nz, cu_same
        inc     hl
        inc     de
        djnz    cu_c2
cu_same:
        ld      hl, s_blank
        jp      message
cu_offline:
        ld      hl, s_offline
        call    message
        call    pause
        ld      hl, s_blank
        jp      message
cu_newer:
        ; "UPDATE TO yymmdd.xx?  Y = DOWNLOAD  N = PLAY"
        ld      hl, NETBUF
        ld      de, s_upd_ver
cn_l:
        ld      a, (hl)                 ; the id: digits and '.'
        cp      '.'
        jr      z, cn_c
        sub     '0'
        cp      10
        jr      nc, cn_d
        ld      a, (hl)
cn_c:
        ld      (de), a
        inc     hl
        inc     de
        jr      cn_l
cn_d:
        ld      hl, s_upd_end
        ld      bc, s_upd_z-s_upd_end
        ldir
        ld      hl, s_upd
        call    message
cu_key:
        ld      a, 0DFh                 ; Y is bit 4 of row DF
        in      a, (0FEh)
        bit     4, a
        jr      z, do_update
        ld      a, 7Fh                  ; N is bit 3 of row 7F
        in      a, (0FEh)
        bit     3, a
        jr      nz, cu_key
        ld      hl, s_blank
        jp      message

; download the new engine, check it, swap it in, restart
do_update:
        ld      hl, s_downloading
        call    message
        ; path = second field, size = third field of the reply
        ld      hl, NETBUF
du_c1:
        ld      a, (hl)
        inc     hl
        or      a
        jp      z, du_fail
        cp      ','
        jr      nz, du_c1
        ld      de, NETBUF+256
        push    hl
        ld      hl, s_http
        call    str_put
        ld      hl, NET_HOST
        call    str_put
        ld      hl, s_qdl
        call    str_put
        pop     hl
du_path:
        ld      a, (hl)
        or      a
        jp      z, du_fail
        cp      ','
        jr      z, du_pend
        ld      (de), a
        inc     hl
        inc     de
        jr      du_path
du_pend:
        inc     hl
        push    hl
        ld      hl, s_part0
        call    str_put
        ld      hl, s_fnew
        call    str_put
        call    cmd_end
        pop     hl
        ; size (decimal, < 60928: one part)
        ld      de, 0
du_sz:
        ld      a, (hl)
        sub     '0'
        cp      10
        jr      nc, du_szd
        push    hl
        ld      h, d
        ld      l, e
        add     hl, hl
        add     hl, hl
        add     hl, de
        add     hl, hl                  ; *10
        ld      e, a
        ld      d, 0
        add     hl, de
        ex      de, hl
        pop     hl
        inc     hl
        jr      du_sz
du_szd:
        ld      (du_size), de
        ld      a, d
        or      e
        jp      z, du_fail
        ld      hl, NETBUF+256
        call    dot_exec
        jp      c, du_fail
        ; check: starts with "Next" and is exactly du_size bytes
        ld      ix, fn_new
        call    f_open_r
        jp      c, du_fail
        ld      (fh), a
        ld      ix, NETBUF
        ld      bc, 4
        rst     8
        DB      F_READ
        jr      c, du_badc
        ld      hl, NETBUF
        ld      de, s_nexmagic
        ld      b, 4
du_mag:
        ld      a, (de)
        cp      (hl)
        jr      nz, du_badc
        inc     hl
        inc     de
        djnz    du_mag
        ld      hl, 4
        ld      (du_count), hl
du_rd:
        ld      a, (fh)
        ld      ix, NETBUF
        ld      bc, 512
        rst     8
        DB      F_READ
        jr      c, du_badc
        ld      a, b
        or      c
        jr      z, du_eof
        ld      hl, (du_count)
        add     hl, bc
        ld      (du_count), hl
        jr      du_rd
du_eof:
        ld      a, (fh)
        call    f_close
        ld      hl, (du_count)
        ld      de, (du_size)
        or      a
        sbc     hl, de
        jr      nz, du_bad
        ; swap: NEXTRUN.NEX -> NEXTRUN.OLD, NEXTRUN.NEW -> NEXTRUN.NEX
        ld      ix, fn_old
        call    f_unlink
        ld      ix, fn_nex
        ld      de, fn_old
        call    f_rename
        ld      ix, fn_new
        ld      de, fn_nex
        call    f_rename
        ld      hl, s_updated
        jr      nc, du_done
        ld      hl, s_savednew          ; could not rename: it stays as NEXTRUN.NEW
du_done:
        call    message
du_k0:
        xor     a
        in      a, (0FEh)
        cpl
        and     1Fh
        jr      nz, du_k0               ; all keys up
du_k1:
        xor     a
        in      a, (0FEh)
        cpl
        and     1Fh
        jr      z, du_k1
        NREG    02h, 1                  ; soft reset
du_hang:
        jr      du_hang
du_badc:
        ld      a, (fh)
        call    f_close
du_bad:
        ld      ix, fn_new
        call    f_unlink
du_fail:
        ld      hl, s_updfail
        call    message
        call    pause
        call    pause
        ld      hl, s_blank
        jp      message

du_size     DW 0
du_count    DW 0

; pause: about a second at 28MHz (interrupts are off during start-up, so no HALT)
pause:
        ld      b, 0
        ld      c, 110
pa_l:
        ex      (sp), hl
        ex      (sp), hl
        ex      (sp), hl
        ex      (sp), hl
        djnz    pa_l
        dec     c
        jr      nz, pa_l
        ret

; read NEXTRUN.TMP into NETBUF (up to 255 bytes, 0-terminated), then delete it
read_tmp:
        ld      ix, fn_tmp
        call    f_open_r
        ret     c
        ld      (fh), a
        ld      ix, NETBUF
        ld      bc, 255
        rst     8
        DB      F_READ
        push    af
        ld      hl, NETBUF
        add     hl, bc
        ld      (hl), 0
        ld      a, (fh)
        call    f_close
        ld      ix, fn_tmp
        call    f_unlink
        pop     af
        ret     c
        ld      a, (NETBUF)
        cp      '0'
        ret                             ; carry if the reply doesn't start with a digit

; copy 0-terminated string HL to DE (DE ends on the terminator position)
str_put:
        ld      a, (hl)
        or      a
        ret     z
        ld      (de), a
        inc     hl
        inc     de
        jr      str_put

cmd_end:
        ld      a, 13
        ld      (de), a
        inc     de
        xor     a
        ld      (de), a
        ret

; cu_len: C = how many digits at HL
cu_len:
        push    hl
        ld      c, 0
cul_l:
        ld      a, (hl)
        sub     '0'
        cp      10
        jr      nc, cul_d
        inc     c
        inc     hl
        jr      cul_l
cul_d:
        pop     hl
        ret
s_upd       DB "UPDATE TO "
s_upd_ver   DB "000000.00?  Y = DOWNLOAD   N = PLAY", 0, 0, 0, 0, 0, 0
s_upd_end   DB "?  Y = DOWNLOAD   N = PLAY", 0
s_upd_z:
