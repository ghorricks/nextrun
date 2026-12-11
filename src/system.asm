; ---------------------------------------------------------------------------
; Next-Run system: data file loading and online updates (esxDOS / NextZXOS).
;
; NEXTRUN.DAT holds everything converted from the user's own ROMs. It is made on
; a PC by tools/nextrun_convert.py and stays on the SD card. The engine (.nex)
; contains no ROM data, so only it is published and updated online.
;
; Updates follow the 3DSC3 scheme: ".http" fetches "?version" from the worker
; (build,path,size,crc), and "?download=path&part=0" fetches the new .nex.
; ---------------------------------------------------------------------------

F_OPEN      EQU 09Ah
F_CLOSE     EQU 09Bh
F_READ      EQU 09Dh
F_UNLINK    EQU 0ADh
F_RENAME    EQU 0B0h
M_EXECCMD   EQU 08Fh
NETBUF      EQU 7800h                   ; 512-byte buffer for replies (bank 5)

; esxDOS calls need ROM in 0000-3FFF
rom_in:
        NREG    50h, 0FFh
        NREG    51h, 0FFh
        ret

; open file IX for reading: A = handle, carry on error
f_open_r:
        call    rom_in
        ld      b, 1
        ld      a, '*'
        rst     8
        DB      F_OPEN
        ret

f_close:
        rst     8
        DB      F_CLOSE
        ret

; unlink file IX (errors ignored)
f_unlink:
        call    rom_in
        ld      a, '*'
        rst     8
        DB      F_UNLINK
        ret

; rename IX -> DE, carry on error
f_rename:
        call    rom_in
        ld      a, '*'
        rst     8
        DB      F_RENAME
        ret

; run a dot command: HL = command line (no dot, ends 13, 0). Carry on error.
; The OS memory layout goes back first; interrupts stay off afterwards.
dot_exec:
        di
        call    rom_in
        NREG    52h, 10
        NREG    53h, 11
        NREG    56h, 0
        NREG    57h, 1
        push    hl
        pop     ix
        rst     8
        DB      M_EXECCMD
        di
        push    af
        xor     a
        out     (0FEh), a
        pop     af
        ret

; ---------------------------------------------------------------------------
; load_data: NEXTRUN.DAT -> pages DATA_FIRST.. (header "NRDAT", format, first page, count)
load_data:
        ld      hl, s_loading
        call    message
        ld      ix, fn_dat
        call    f_open_r
        jr      c, ld_missing
        ld      (fh), a
        ld      ix, NETBUF
        ld      bc, 16
        rst     8
        DB      F_READ
        jr      c, ld_bad
        ld      hl, NETBUF
        ld      de, s_magic
        ld      b, 5
ld_mag:
        ld      a, (de)
        cp      (hl)
        jr      nz, ld_bad
        inc     hl
        inc     de
        djnz    ld_mag
        ld      a, (hl)                 ; format
        cp      DATA_FMT
        jr      nz, ld_old
        inc     hl
        ld      a, (hl)                 ; first page
        ld      (ld_page), a
        inc     hl
        ld      a, (hl)                 ; page count
        ld      (ld_count), a
ld_loop:
        ld      a, (ld_page)
        NREGA   57h
        ld      a, (fh)
        ld      ix, 0E000h
        ld      bc, 2000h
        rst     8
        DB      F_READ
        jr      c, ld_bad
        ld      a, b
        cp      20h
        jr      nz, ld_bad
        ld      hl, ld_page
        inc     (hl)
        ld      hl, ld_count
        dec     (hl)
        jr      nz, ld_loop
        ld      a, (fh)
        call    f_close
        ld      hl, s_blank
        jp      message
ld_old:
ld_bad:
        ld      a, (fh)
        call    f_close
ld_missing:
        ; (re)build NEXTRUN.DAT from the player's OUTRUN.ZIP, once
        ld      hl, s_datbad
        ld      a, (ld_built)
        or      a
        jr      nz, ld_stop
        inc     a
        ld      (ld_built), a
        ld      (msg_a_only), a         ; screen B's memory is used while building
        call    build_data
        ld      a, 0
        ld      (msg_a_only), a
        jr      c, ld_halt
        call    clear_layer2
        call    draw_build
        jp      load_data
ld_stop:
        call    message
ld_halt:
        jr      ld_halt                 ; nothing to play without the data

ld_built    DB 0
msg_a_only  DB 0
ld_page     DB 0
ld_count    DB 0
fh          DB 0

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
        ld      b, 9
cu_cmp:
        ld      a, (de)
        cp      (hl)
        jr      c, cu_newer             ; ours < theirs
        jr      nz, cu_same             ; ours > theirs
        inc     hl
        inc     de
        djnz    cu_cmp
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
        ld      bc, 9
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

; ---------------------------------------------------------------------------
; message: 0-terminated text HL centred in the bottom band (rows 244..250) of both screens
message:
        ld      (msg_ptr), hl
        ld      a, (back_bank)
        push    af
        ld      a, L2_BANK_A
        call    msg_one
        ld      a, (msg_a_only)
        or      a
        ld      a, L2_BANK_B
        call    z, msg_one
        pop     af
        ld      (back_bank), a
        jp      rom_in
msg_one:
        ld      (back_bank), a
        ld      a, 244
        ld      (dt_row), a
        ld      hl, s_clear             ; wipe the band
        ld      de, 1
        call    draw_text
        ld      hl, (msg_ptr)           ; x = 160 - 3 * length
        ld      bc, 0
msg_len:
        ld      a, (hl)
        or      a
        jr      z, msg_x
        inc     hl
        inc     bc
        jr      msg_len
msg_x:
        ld      h, b
        ld      l, c
        add     hl, bc
        add     hl, bc
        ex      de, hl
        ld      hl, 160
        or      a
        sbc     hl, de
        ex      de, hl
        ld      hl, (msg_ptr)
        call    draw_text
        ld      a, 4
        ld      (dt_row), a
        ret
msg_ptr     DW 0

fn_dat      DB "NEXTRUN.DAT", 0
fn_tmp      DB "NEXTRUN.TMP", 0
fn_new      DB "NEXTRUN.NEW", 0
fn_nex      DB "NEXTRUN.NEX", 0
fn_old      DB "NEXTRUN.OLD", 0
s_magic     DB "NRDAT"
s_nexmagic  DB "Next"
s_http      DB "http -h ", 0
s_qver      DB " -u /?version", 0
s_qdl       DB " -u /?download=", 0
s_part0     DB "&part=0", 0
s_ftmp      DB " -f NEXTRUN.TMP", 0
s_fnew      DB " -f NEXTRUN.NEW", 0
s_loading   DB "LOADING NEXTRUN.DAT", 0
s_datbad    DB "NEXTRUN.DAT COULD NOT BE MADE OR READ", 0
s_checking  DB "CHECKING FOR UPDATES...", 0
s_offline   DB "NO UPDATE CHECK - OFFLINE", 0
s_upd       DB "UPDATE TO "
s_upd_ver   DB "000000.00?  Y = DOWNLOAD   N = PLAY", 0
s_downloading DB "DOWNLOADING THE UPDATE - DO NOT SWITCH OFF", 0
s_updated   DB "UPDATED - PRESS A KEY, THEN LOAD NEXTRUN.NEX", 0
s_savednew  DB "SAVED AS NEXTRUN.NEW - PRESS A KEY", 0
s_updfail   DB "UPDATE FAILED", 0
s_blank     DB " ", 0
s_clear     DB "                                                     ", 0
