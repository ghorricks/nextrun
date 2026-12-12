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
        jp      c, ld_missing
        ld      (fh), a
        ld      ix, NETBUF
        ld      bc, 16
        rst     8
        DB      F_READ
        jp      c, ld_bad
        ld      hl, NETBUF
        ld      de, s_magic
        ld      b, 5
ld_mag:
        ld      a, (de)
        cp      (hl)
        jp      nz, ld_bad
        inc     hl
        inc     de
        djnz    ld_mag
        ld      a, (hl)                 ; format
        cp      DATA_FMT
        jp      nz, ld_old
        inc     hl
        ld      a, (hl)                 ; first page
        ld      (ld_page), a
        inc     hl
        ld      a, (hl)                 ; page count
        ld      (ld_count), a
ld_loop:
        ld      a, (ld_page)
        cp      HZ_DIR_PAGE             ; horizon directory: keep it, the blocks load on demand
        jr      z, ld_hz
        ld      a, (ld_page)            ; stage pages (46-90) all pass through page 46:
        cp      STAGE_PAGE0             ; start_stage loads the one it needs
        jr      c, ld_pg
        cp      CAR_PAGE0
        jr      c, ld_st
        cp      SPLIT_PAGE              ; the split section: also loaded on demand
        jr      c, ld_pg
ld_st:
        ld      a, STAGE_PAGE0
ld_pg:
        NREGA   57h
        ld      a, (fh)
        ld      ix, 0E000h
        ld      bc, 2000h
        rst     8
        DB      F_READ
        jp      c, ld_bad
        ld      a, b
        cp      20h
        jp      nz, ld_bad
        ld      hl, ld_page
        inc     (hl)
        ld      hl, ld_count
        dec     (hl)
        jr      nz, ld_loop
        ld      a, (fh)
        call    f_close
        ld      hl, s_blank
        jp      message
ld_hz:
        NREG    57h, STAGE_PAGE0
        ld      a, (fh)
        ld      ix, 0E000h
        ld      bc, 2000h
        rst     8
        DB      F_READ
        jp      c, ld_bad
        ld      hl, 0E000h+16
        ld      de, hz_dir
        ld      bc, 30
        ldir
        NREG    56h, 0                  ; the arcade's font over the stand-in (bank 0)
        ld      hl, 0E080h
        ld      de, FONT_TAB
        ld      c, 64
ld_fg:
        ld      a, (hl)
        or      a
        jr      z, ld_fn
        push    hl
        push    bc
        ld      a, l                    ; glyph at E100h + k * 8
        sub     80h
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      bc, 0E100h
        add     hl, bc
        push    de
        ld      bc, 8
        ldir
        pop     de
        pop     bc
        pop     hl
ld_fn:
        inc     hl
        ex      de, hl
        ld      a, c
        ld      bc, 8
        add     hl, bc
        ld      c, a
        ex      de, hl
        dec     c
        jr      nz, ld_fg
        NREG    56h, PG_FONT            ; glyph pixels, flags and the two text palettes
        ld      hl, 0F000h
        ld      de, 0C000h
        ld      bc, 4096
        ldir
        ld      hl, 0E080h
        ld      de, font_flags
        ld      bc, 64
        ldir
        NREG    43h, 10h
        NREG    40h, 17
        ld      hl, 0E0C0h
        ld      b, 28
ld_fp:
        ld      a, (hl)
        inc     hl
        NREGA   44h
        djnz    ld_fp
        NREG    40h, 23                 ; the glyphs' black outline (colour 7): a dark
        NREG    44h, 1                  ; blue (0, 0, 3), so it stands out from the black
        NREG    44h, 1
        NREG    40h, 30
        NREG    44h, 1
        NREG    44h, 1
        ld      a, 1
        ld      (font_ok), a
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
        ld      hl, 6000h               ; the builder ran from bank 5's tables at 6000h:
        ld      de, 6001h               ; leave them as a normal start finds them
        ld      bc, 7500h-6000h-1
        ld      (hl), 0
        ldir
        call    clear_layer2
        ld      hl, draw_build
        call    b0_call
        call    hud_reset
        jp      load_data
ld_stop:
        call    message
ld_halt:
        jr      ld_halt                 ; nothing to play without the data

; load_stage: the 3 pages of stage (stage) from NEXTRUN.DAT into pages 46-48
; (file offset 16 + (6 + stage * 3) * 8K). Interrupts off while the OS works.
load_stage:
        ld      a, (stage)
        ld      b, a
        add     a, a
        add     a, b
        add     a, 6                    ; the stage's first page in the file
; load_block: 3 pages of NEXTRUN.DAT from file page A (0 = page 40) into 46-48
load_block:
        ld      bc, 3*256+STAGE_PAGE0
; load_pages: B pages from file page A into pages C..
load_pages:
        ld      (lb_index), a
        ld      a, b
        ld      (lb_count), a
        ld      a, c
        ld      (lb_dest), a
        di
        ld      ix, fn_dat
        call    f_open_r
        jr      c, ls_fail
        ld      (fh), a
        ld      a, (lb_index)
        ld      l, a
        ld      h, 0                    ; page index (< 256)
        ld      a, l                    ; offset = index * 2000h + 16 = (index >> 3) : (index & 7) << 5 : 0 : 16
        rrca
        rrca
        rrca
        and     1Fh
        ld      c, a
        ld      b, 0                    ; BC = bits 31:16
        ld      a, l
        and     7
        rrca
        rrca
        rrca                            ; (index & 7) << 5
        ld      d, a
        ld      e, 16                   ; DE = bits 15:0
        ld      a, (fh)
        ld      ix, 0                   ; IXL = 0: seek from the start of the file
        ld      l, 0
        rst     8
        DB      F_SEEK
        jr      c, ls_close
        ld      a, (lb_dest)
ls_page:
        push    af
        NREGA   57h
        ld      a, (fh)
        ld      ix, 0E000h
        ld      bc, 2000h
        rst     8
        DB      F_READ
        pop     bc
        jr      c, ls_close
        ld      a, b
        inc     a
        ld      hl, lb_count
        dec     (hl)
        jr      nz, ls_page
ls_close:
        ld      a, (fh)
        call    f_close
ls_fail:
        jp      ints_back

lb_index    DB 0
lb_count    DB 0
lb_dest     DB 0
ld_built    DB 0
msg_a_only  DB 0
ld_page     DB 0
ld_count    DB 0
fh          DB 0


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
        ld      h, b                    ; x = 160 - 4 * length
        ld      l, c
        add     hl, hl
        add     hl, hl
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
