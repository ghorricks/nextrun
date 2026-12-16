; ---------------------------------------------------------------------------
; Next-Run: build NEXTRUN.DAT on the Next from OUTRUN.ZIP (the player's own ROMs).
; Same steps and integers as tools/pack.py + tools/sprites.py, so the file is
; byte-for-byte what the PC converter makes.
;
; Memory while building (8K pages): ROM1 image 40-71, ROM0 image (first 128K)
; 72-87, road ROM 88-91, sprite ROM ranges 92-95, inflate window 28-31,
; input buffer 32, output page 33. Screen A (pages 18-27) shows progress.
; ---------------------------------------------------------------------------

PG_ROM1     EQU 40
PG_ROM0     EQU 72
PG_ROAD     EQU 88
PG_SPR      EQU 92
PG_OUT      EQU 33
SP_FILE0    EQU 40                      ; scenery graphics: a sprite ROM half's 4 files, 16 pages each
SP_OUT      EQU 104                     ; their patterns (35 pages)
SP_OUTN     EQU 35
SP_IDX      EQU 139                     ; their index page
PG_SCN      EQU 140                     ; CPU 0's 256K again, for the scenery (32 pages)
SCN_FIRST   EQU 7                       ; its pages 7-30 (E000h-3DFFFh) go to NEXTRUN.DAT
SCN_PAGES   EQU 24
PG_SND      EQU 172                     ; sound ROMs while building (28 pages, 2MB)
SND_PAGES   EQU 28
DAT_PAGES   EQU 59                      ; written first (header count fixed by hz_build)
DAT_TOTAL   EQU 168                     ; pages written in all (progress only): NEXTRUN.DAT
                                        ; with the horizon blocks (125), NEXTRUN.SPR (43)
PG_PATS     EQU 36                      ; car patterns built here (3 pages: 36-38)

; tables live in the input-buffer page (slot 7) while inflating
lencode     EQU 0F000h                  ; 16 counts + 288 symbols (words)
distcode    EQU 0F280h                  ; 16 counts + 30 symbols
lengths     EQU 0F300h                  ; 320 bytes

; ---------------------------------------------------------------------------
; build_data: carry set on failure (message already shown)
build_data:
        ld      (bd_sp), sp
        call    map_std
        ld      hl, s_prep
        call    message
        ld      ix, fn_zip
        call    f_open_r
        ld      hl, s_nozip
        jp      c, bdat_fail
        ld      (zfh), a
        ; pass 1: program, sound and road ROMs
        xor     a
        ld      (zp_found), a
        ld      (zp_found+1), a
        ld      a, 1
        ld      (zp_pass), a
        call    zip_pass
        ld      a, (zp_found)
        cp      7Fh                     ; 7 files
        ld      hl, s_badzip
        jp      nz, bdat_failc
        ; sprite ranges from the car / passenger frame headers
        call    sprite_ranges
        ld      hl, s_badzip
        jp      c, bdat_failc
        ld      a, 2
        ld      (zp_pass), a
        xor     a
        ld      (zp_found), a
        call    zip_pass
        ld      a, (zp_found)
        cp      0FFh                    ; 8 sprite files
        ld      hl, s_badzip
        jp      nz, bdat_failc
        call    map_std
        ; write NEXTRUN.DAT, then the horizon blocks (zip pass 3)
        call    write_dat
        ld      hl, s_writefail
        jp      c, bdat_failc
        call    hz_pass
        ret     nc
        ld      hl, s_writefail
        jr      bdat_fail
bdat_failc:
        push    hl
        call    map_std
        ld      a, (zfh)
        call    f_close
        pop     hl
bdat_fail:
        ld      sp, (bd_sp)
        call    map_std
        call    message
        scf
        ret
bd_sp   DW      0

; zip_pass: walk the local headers; inflate members whose CRC is wanted in this pass
zip_pass:
        ld      hl, 0
        ld      (zp_pos), hl
        ld      (zp_pos+2), hl
zp_loop:
        call    map_std
        ld      hl, (zp_pos)
        ld      de, (zp_pos+2)
        call    zseek
        ret     c
        ld      a, (zfh)
        ld      ix, zhdr
        ld      bc, 30
        rst     8
        DB      F_READ
        ret     c
        ld      a, c
        cp      30
        ret     nz
        ld      hl, (zhdr)
        ld      de, 4B50h               ; "PK"
        or      a
        sbc     hl, de
        ret     nz
        ld      hl, (zhdr+2)
        ld      de, 0403h
        or      a
        sbc     hl, de
        ret     nz                      ; central directory: done
        ; data = pos + 30 + nlen + elen; next = data + csize
        ld      hl, (zhdr+26)
        ld      de, (zhdr+28)
        add     hl, de
        ld      de, 30
        add     hl, de
        ld      de, (zp_pos)
        add     hl, de
        ld      (zp_data), hl
        ld      hl, (zp_pos+2)
        ld      de, 0
        adc     hl, de
        ld      (zp_data+2), hl
        ld      hl, (zp_data)
        ld      de, (zhdr+18)
        add     hl, de
        ld      (zp_pos), hl
        ld      hl, (zp_data+2)
        ld      de, (zhdr+20)
        adc     hl, de
        ld      (zp_pos+2), hl
        ; look the CRC up
        call    zp_find                 ; IY = entry, A = bit, carry if not wanted
        jr      c, zp_loop
        ld      (zp_bit), a
        ld      hl, zp_found
        and     (hl)
        jr      nz, zp_loop             ; already have it (the two road ROMs are identical)
        ld      a, (zhdr+6)
        and     08h
        ret     nz                      ; sizes in a trailing descriptor: not supported
        call    zp_sink
        jr      c, zp_mark              ; nothing wanted from this file
        ld      hl, (zp_data)
        ld      de, (zp_data+2)
        call    zseek
        ret     c
        ld      hl, (zhdr+18)
        ld      (comp_left), hl
        ld      a, (zhdr+20)
        ld      (comp_left+2), a
        ld      a, (zhdr+8)
        ld      (zmethod), a
        ld      hl, s_reading
        call    message
        call    inflate_file
        jp      c, zp_ierr
zp_mark:
        ld      a, (zp_bit)
        ld      hl, zp_found
        or      (hl)
        ld      (hl), a
        jp      zp_loop
zp_ierr:
        call    map_std
        ld      hl, s_badzip
        jp      bdat_failc

; seek the zip to DE:HL
zseek:
        ld      a, e
        ld      c, a
        ld      b, d
        ex      de, hl                  ; DE = low word
        ld      a, (zfh)
        ld      l, 0
        ld      ix, 0
        rst     8
        DB      F_SEEK
        ret

; zp_find: IY -> table entry for zhdr's CRC in this pass. A = found bit. Carry if none.
zp_find:
        ld      iy, zp_table1
        ld      a, (zp_pass)
        cp      1
        jr      z, zf_go
        ld      iy, zp_table2
        cp      2
        jr      z, zf_go
        ld      iy, zp_table3
        cp      3
        jr      z, zf_go
        ld      iy, zp_table5           ; passes 5, 6: a sprite ROM half (scenery)
        cp      5
        jr      z, zf_go
        ld      iy, zp_table6
        cp      6
        jr      z, zf_go
        ld      iy, zp_table4           ; pass 4: the sound ROMs
zf_go:
        ld      a, 1
zf_l:
        ld      (zf_bit), a
        ld      a, (iy+0)
        or      (iy+1)
        or      (iy+2)
        or      (iy+3)
        scf
        ret     z                       ; end of table
        ld      hl, zhdr+14
        ld      a, (iy+0)
        cp      (hl)
        jr      nz, zf_n
        inc     hl
        ld      a, (iy+1)
        cp      (hl)
        jr      nz, zf_n
        inc     hl
        ld      a, (iy+2)
        cp      (hl)
        jr      nz, zf_n
        inc     hl
        ld      a, (iy+3)
        cp      (hl)
        jr      nz, zf_n
        ld      a, (zf_bit)
        or      a
        ret
zf_n:
        ld      de, 8
        add     iy, de
        ld      a, (zf_bit)
        add     a, a
        jr      zf_l
zf_bit  DB      0

; zp_sink: set the sink from entry IY. Carry if nothing to store.
; pass 1 entry: crc(4), page, offset, stride, size/32K
; pass 2 entry: crc(4), file index 0-7
; pass 3 entry: crc(4), page, offset, stride, 0 = 32K tile ROM / 1 = CPU 0 bytes 30000h-3BFFFh
zp_sink:
        ld      a, (zp_pass)
        cp      3
        jr      nc, zs_hz               ; passes 3 and 4
        cp      1
        jr      nz, zs_spr
        ld      hl, 0
        ld      (sk_skip), hl
        xor     a
        ld      (sk_skip+2), a
        ld      a, (iy+4)
        ld      (sk_page), a
        ld      l, (iy+5)
        ld      h, 0C0h
        ld      (sk_ptr), hl
        ld      l, (iy+6)
        ld      h, 0
        ld      (sk_stride), hl
        ld      a, (iy+7)               ; size in 32K units
        rrca
        and     7Fh
        ld      (sk_left+2), a          ; 64K units
        ld      a, (iy+7)
        and     1
        rrca
        ld      h, a                    ; 32K -> 8000h
        ld      l, 0
        ld      (sk_left), hl
        or      a
        ret
zs_hz:
        ld      a, (iy+4)
        ld      (sk_page), a
        ld      l, (iy+5)
        ld      h, 0C0h
        ld      (sk_ptr), hl
        ld      l, (iy+6)
        ld      h, 0
        ld      (sk_stride), hl
        xor     a
        ld      (sk_skip), a
        ld      (sk_skip+2), a
        ld      (sk_left), a
        ld      (sk_left+2), a
        ld      a, (iy+7)
        cp      2
        jr      c, zs_h1
        sub     1                       ; mode 2: the whole 64K file, mode 3: 128K
        ld      (sk_left+2), a
        xor     a
        ld      b, a
        jr      zs_h3
zs_h1:
        or      a
        ld      a, 80h                  ; tile ROM: all 8000h bytes
        ld      b, 0
        jr      z, zs_h3
        ld      a, 60h                  ; CPU 0 file: 6000h bytes from 8000h
        ld      b, 80h
zs_h3:
        ld      (sk_left+1), a
        ld      a, b
        ld      (sk_skip+1), a
        or      a
        ret
zs_spr:
        ld      a, (iy+4)               ; file 0-7
        ld      b, a
        srl     a
        add     a, PG_SPR
        ld      (sk_page), a
        ld      a, b
        and     1
        rlca
        rlca
        rlca
        rlca
        add     a, 0C0h
        ld      h, a
        ld      l, 0
        ld      (sk_ptr), hl
        ld      hl, 1
        ld      (sk_stride), hl
        ld      hl, spr_lo
        bit     2, b
        jr      z, zs_h
        ld      hl, spr_lo+2
zs_h:
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      (sk_skip), de
        xor     a
        ld      (sk_skip+2), a
        inc     hl
        inc     hl
        inc     hl
        inc     hl                      ; spr_hi + 1 for this half
        ld      a, (hl)
        dec     hl
        ld      l, (hl)
        ld      h, a
        or      a
        sbc     hl, de
        ld      (sk_left), hl
        xor     a
        ld      (sk_left+2), a
        ld      a, h
        or      l
        scf
        ret     z
        ccf
        ret

; sprite_ranges: byte ranges needed in each half of the sprite ROMs (+32 margin)
sprite_ranges:
        ld      hl, 0FFFFh
        ld      (spr_lo), hl
        ld      (spr_lo+2), hl
        ld      hl, 0
        ld      (spr_hi), hl
        ld      (spr_hi+2), hl
        ld      ix, frame_list
        ld      b, 13
sr_l:
        push    bc
        ld      l, (ix+0)
        ld      h, (ix+1)
        ld      e, 0
        call    r0_32                   ; frame address (from the table entry)
        call    frame_hdr               ; fr_* from the header
        ; start = word & 1FFFFh, half = bit 17
        ld      hl, (fr_word)
        ld      a, (fr_word+2)
        ld      c, a
        srl     a
        and     1
        ld      (fr_half), a
        ; end = start + h * pitch + 32
        push    hl
        ld      a, (fr_h)
        ld      e, a
        ld      a, (fr_pitch)
        ld      d, a
        MULDE
        ld      hl, 32
        add     hl, de
        ex      de, hl
        pop     hl
        bit     0, c
        jr      z, sr_lo16
        ld      a, 1                    ; offsets >= 10000h within the half: too far
        jr      sr_bad
sr_lo16:
        push    hl
        add     hl, de
        ex      de, hl                  ; DE = end
        pop     hl                      ; HL = start
        jr      c, sr_bad
        ; spr_lo[half] = min, spr_hi[half] = max
        push    de
        ld      a, (fr_half)
        add     a, a
        ld      e, a
        ld      d, 0
        ld      iy, spr_lo
        add     iy, de
        pop     de
        ld      c, (iy+0)
        ld      b, (iy+1)
        push    hl
        or      a
        sbc     hl, bc
        pop     hl
        jr      nc, sr_nlo
        ld      (iy+0), l
        ld      (iy+1), h
sr_nlo:
        ld      c, (iy+4)
        ld      b, (iy+5)
        ex      de, hl
        push    hl
        or      a
        sbc     hl, bc
        pop     hl
        jr      c, sr_nhi
        ld      (iy+4), l
        ld      (iy+5), h
sr_nhi:
        inc     ix
        inc     ix
        pop     bc
        djnz    sr_l
        ; unused halves: empty; each range must fit its 4K buffer
        ld      ix, spr_lo
        call    sr_fix
        ld      ix, spr_lo+2
        call    sr_fix
        or      a
        ret
sr_bad:
        pop     bc
        scf
        ret
sr_fix:
        ld      l, (ix+0)
        ld      h, (ix+1)
        ld      a, h
        and     l
        inc     a
        jr      nz, sf_used
        ld      (ix+0), 0
        ld      (ix+1), 0
        ld      (ix+4), 0
        ld      (ix+5), 0
        ret
sf_used:
        ld      e, (ix+4)
        ld      d, (ix+5)
        ex      de, hl
        or      a
        sbc     hl, de
        ld      de, 1001h
        or      a
        sbc     hl, de
        ret     c
        pop     hl                      ; too big: fail from sprite_ranges
        scf
        ret

frame_list  DW 9ECCh, 9ED4h, 9EDCh, 9EE4h, 9EECh, 9EF4h, 9EFCh, 9F04h, 9F0Ch
            DW 0A6ECh, 0A6F0h, 0A6F4h, 0A6F8h

; frame_hdr: DE:HL = frame address in ROM0 -> fr_h, fr_pitch, fr_word (24-bit)
frame_hdr:
        ld      (fr_addr), hl
        ld      a, e
        ld      (fr_addr+2), a
        ld      bc, 3
        call    fr_rd8
        ld      (fr_h), a
        ld      bc, 5
        call    fr_rd8
        ld      (fr_pitch), a
        ld      bc, 7
        call    fr_rd8
        ld      (fr_word+2), a          ; bank (x 10000h)
        ld      bc, 8
        call    fr_rd8
        ld      (fr_word+1), a
        ld      bc, 9
        call    fr_rd8
        ld      (fr_word), a
        ret
fr_rd8:
        ld      hl, (fr_addr)
        ld      a, (fr_addr+2)
        ld      e, a
        add     hl, bc
        jr      nc, fr8
        inc     e
fr8:
        jp      r0_8

fr_addr     DS 3
fr_h        DB 0
fr_pitch    DB 0
fr_word     DS 3
fr_half     DB 0
spr_lo      DW 0, 0
spr_hi      DW 0, 0

zp_table1   EQU ZP_TABLE1
zp_table2   EQU ZP_TABLE2
zp_table3   EQU ZP_TABLE3
zp_table4   EQU ZP_TABLE4
zp_table5   EQU ZP_TABLE5
zp_table6   EQU ZP_TABLE6

zp_pass     DB 0
zp_found    DB 0, 0
zp_bit      DB 0
zp_pos      DS 4
zp_data     DS 4
zhdr        DS 30
fn_zip      DB "OUTRUN.ZIP", 0

; ---------------------------------------------------------------------------
; ROM image reads through MMU slot 6 (cached page). Address E:HL (24-bit).
r0_8:
        ld      a, PG_ROM0
        jr      img_rd8
r1_8:
        ld      a, PG_ROM1
img_rd8:
        push    hl
        push    bc
        ld      b, a
        ld      a, h
        rlca
        rlca
        rlca
        and     7
        ld      c, a
        ld      a, e
        add     a, a
        add     a, a
        add     a, a
        add     a, c
        add     a, b                    ; page
        ld      c, a
        ld      a, (img_cache)
        cp      c
        jr      z, ir_m
        ld      a, c
        ld      (img_cache), a
        NREGA   56h
ir_m:
        ld      a, h
        and     1Fh
        or      0C0h
        ld      h, a
        ld      a, (hl)
        pop     bc
        pop     hl
        ret
img_cache   DB 0FFh

; 16/32-bit big-endian reads: E:HL address, result HL / DE:HL. ROM select in rd_sel (0/1).
rx_8:
        ld      a, (rd_sel)
        or      a
        jr      z, r0_8
        jr      r1_8
rx_inc:                                 ; E:HL += 1
        inc     l
        ret     nz
        inc     h
        ret     nz
        inc     e
        ret
rx_16:
        call    rx_8
        ld      d, a
        call    rx_inc
        call    rx_8
        ld      l, a
        ld      h, d
        ret
r0_16:
        xor     a
        ld      (rd_sel), a
        jr      rx_16
r1_16:
        ld      a, 1
        ld      (rd_sel), a
        jr      rx_16
rx_32:
        call    rx_8
        ld      (rx_t+3), a
        call    rx_inc
        call    rx_8
        ld      (rx_t+2), a
        call    rx_inc
        call    rx_8
        ld      (rx_t+1), a
        call    rx_inc
        call    rx_8
        ld      (rx_t), a
        ld      hl, (rx_t)
        ld      de, (rx_t+2)
        ret
r0_32:
        xor     a
        ld      (rd_sel), a
        jr      rx_32
r1_32:
        ld      a, 1
        ld      (rd_sel), a
        jr      rx_32
rd_sel      DB 0
rx_t        DS 4

; ---------------------------------------------------------------------------
; write_dat: header then pages 40..93. Carry on failure.
write_dat:
        call    map_std
        ld      ix, fn_dat
        ld      a, '*'
        ld      b, 0Eh                  ; write, create or truncate
        rst     8
        DB      F_OPEN
        ret     c
        ld      (dfh), a
        ld      ix, dat_hdr
        ld      bc, 16
        rst     8
        DB      F_WRITE
        ret     c
        xor     a
        ld      (wd_n), a
        ; height window (2 pages)
        call    out_clear
        call    b_height0
        call    out_write
        ret     c
        call    out_clear
        call    b_height1
        call    out_write
        ret     c
        ; colour tables (2 pages)
        xor     a
        call    b_colour
        call    out_write
        ret     c
        ld      a, 1
        call    b_colour
        call    out_write
        ret     c
        ; road line shapes (2 pages)
        xor     a
        call    b_runs
        call    out_write
        ret     c
        ld      a, 1
        call    b_runs
        call    out_write
        ret     c
        ; 15 stages: info + 2 path pages
        xor     a
        ld      (wd_stage), a
wd_st:
        call    b_stage_info
        call    out_write
        ret     c
        xor     a
        call    b_stage_path
        call    out_write
        ret     c
        ld      a, 1
        call    b_stage_path
        call    out_write
        ret     c
        ld      a, (wd_stage)
        inc     a
        ld      (wd_stage), a
        cp      15
        jr      nz, wd_st
        ; car: 3 pattern pages, then the info page
        call    b_car
        ld      a, PG_PATS
        call    out_write_p
        ret     c
        ld      a, PG_PATS+1
        call    out_write_p
        ret     c
        ld      a, PG_PATS+2
        call    out_write_p
        ret     c
        call    out_clear
        ld      hl, car_info
        ld      de, 0E000h
        ld      bc, 0300h
        ldir
        call    out_write
        ret     c
        ; the stage-end split section: info page, 2 path pages
        call    b_split_info
        call    out_write
        ret     c
        xor     a
        call    b_split_path
        call    out_write
        ret     c
        ld      a, 1
        call    b_split_path
        call    out_write
        ret     c
        ; horizon directory: written again by hz_build (the file stays open)
        call    out_clear
        jp      out_write

; hz_pass: tile ROMs and the tilemaps' part of CPU 0 (zip pass 3), then hz_build
hz_pass:
        ld      a, 3
        ld      (zp_pass), a
        xor     a
        ld      (zp_found), a
        call    zip_pass
        ld      a, (zp_found)
        cp      0FFh                    ; 8 files
        ld      hl, s_badzip
        jp      nz, bdat_failc
        ld      a, 4                    ; pass 4: CPU 0's first half again, the 7 sound ROMs
        ld      (zp_pass), a
        xor     a
        ld      (zp_found), a
        call    zip_pass
        ld      a, (zp_found)
        cp      0FFh                    ; (the 9th file isn't counted: 8 bits)
        ld      hl, s_badzip
        jp      nz, bdat_failc
        call    map_std
        ld      a, (zfh)
        call    f_close
        NREG    56h, HZCV_PG            ; the builder: its .nex bank -> 6000h
        NREG    57h, HZCV_PG+1
        ld      hl, HZCV_STORE
        ld      de, hzcv_lo
        ld      bc, hzcv_hi - hzcv_lo
        ldir
        jp      hz_build

out_clear:
        NREG    57h, PG_OUT
        ld      hl, 0E000h
        ld      de, 0E001h
        ld      bc, 1FFFh
        ld      (hl), 0
        ldir
        ret

; out_write_p: write page A instead of the output page
out_write_p:
        ld      (ow_pg+1), a
        jr      ow_go
; out_write: write the output page, show progress
out_write:
        ld      a, PG_OUT
        ld      (ow_pg+1), a
ow_go:
        call    map_std
ow_pg:
        ld      a, PG_OUT
        NREGA   57h
        ld      a, (dfh)
        ld      ix, 0E000h
        ld      bc, 2000h
        rst     8
        DB      F_WRITE
        ret     c
        ld      a, b
        cp      20h
        scf
        ret     nz
        ld      a, 0FFh
        ld      (img_cache), a
        ; "PREPARING GAME DATA nn%"
        ld      a, (wd_n)
        inc     a
        ld      (wd_n), a
        ld      e, a
        ld      d, 100
        MULDE
        ex      de, hl
        ld      c, DAT_TOTAL
        call    div16_8                 ; HL = percent
        ld      a, l
        cp      100
        jr      c, wp_c
        ld      a, 99                   ; (at most 99%)
wp_c:
        ld      b, '0'-1
wp_t:
        inc     b
        sub     10
        jr      nc, wp_t
        add     a, '0'+10
        ld      (s_pct+1), a
        ld      a, b
        ld      (s_pct), a
        ld      hl, s_making
        call    message
        or      a
        ret

div16_8:                                ; HL = HL / C
        xor     a
        ld      b, 16
d8_l:
        add     hl, hl
        rla
        cp      c
        jr      c, d8_n
        sub     c
        inc     l
d8_n:
        djnz    d8_l
        ret

; ---------------------------------------------------------------------------
; page builders (output page at E000, ROM images through slot 6)

; height window page 0: block table, then ROM1 2000h-0200h bytes from 258Eh
b_height0:
        ld      ix, 0E000h
        ld      hl, 220Ah
        ld      b, 218
bh_t:
        push    bc
        push    hl
        ld      e, 0
        call    r1_32                   ; block address (DE:HL)
        ld      a, d
        or      e
        jr      nz, bh_zero
        ld      de, 258Eh
        or      a
        sbc     hl, de
        jr      c, bh_zero
        push    hl
        ld      de, 4530h-258Eh
        or      a
        sbc     hl, de
        pop     hl
        jr      nc, bh_zero
        ld      de, 0C200h
        add     hl, de
        jr      bh_put
bh_zero:
        ld      hl, 0
bh_put:
        ld      (ix+0), l
        ld      (ix+1), h
        inc     ix
        inc     ix
        pop     hl
        ld      de, 4
        add     hl, de
        pop     bc
        djnz    bh_t
        ld      hl, 258Eh
        ld      de, 0E200h
        ld      bc, 1E00h
        jp      copy_r1
b_height1:
        ld      hl, 258Eh+1E00h
        ld      de, 0E000h
        ld      bc, 4530h-258Eh-1E00h
        ; fall into copy_r1
; copy BC bytes of ROM1 from HL (below 10000h) to DE
copy_r1:
        push    bc
        push    de
        ld      e, 0
        call    r1_8
        pop     de
        ld      (de), a
        inc     de
        inc     hl
        pop     bc
        dec     bc
        ld      a, b
        or      c
        jr      nz, copy_r1
        ret

; colour tables: A = 0/1 -> frames 0-15 / 16-31
b_colour:
        NREG    57h, PG_OUT
        ld      hl, 09EEh
        ld      e, 1                    ; 109EEh
        or      a
        jr      z, bc_go
        ld      hl, 09EEh+4000h
bc_go:
        ld      ix, 0E000h
        ld      bc, 2000h
bc_l:
        push    bc
        call    r1_8                    ; high byte
        and     0Fh
        rlca
        rlca
        rlca
        rlca
        ld      d, a
        call    rx_inc1
        call    r1_8                    ; low byte
        and     0Fh
        or      d
        ld      (ix+0), a
        inc     ix
        call    rx_inc1
        pop     bc
        dec     bc
        ld      a, b
        or      c
        jr      nz, bc_l
        ret
rx_inc1:
        inc     l
        ret     nz
        inc     h
        ret     nz
        inc     e
        ret

; road line shapes: A = 0/1 -> ROM lines 0-127 / 128-255, 64 bytes each
b_runs:
        push    af
        call    out_clear
        pop     af
        ld      b, 0
        or      a
        jr      z, br_s
        ld      b, 128
br_s:
        ld      a, b
        ld      (br_line), a
        ld      ix, 0E000h
        ld      b, 128
br_l:
        push    bc
        call    br_row                  ; row values into row_buf (512 bytes)
        call    br_record               ; 64-byte record at IX
        ld      de, 64
        add     ix, de
        ld      hl, br_line
        inc     (hl)
        pop     bc
        djnz    br_l
        ret

; decode road ROM line br_line into row_buf: bit 0 at line*64 + x/8, bit 1 at +4000h
br_row:
        ld      a, (br_line)
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl                  ; * 64
        ld      (br_src), hl
        ld      iy, row_buf
        ld      c, 0                    ; byte 0..63
br_b:
        ld      hl, (br_src)
        ld      a, l
        add     a, c
        ld      l, a
        call    road_rd                 ; plane 0
        ld      d, a
        ld      a, h
        add     a, 40h
        ld      h, a
        call    road_rd                 ; plane 1
        ld      e, a
        ld      b, 8
br_px:
        xor     a
        sla     e
        rla
        sla     d
        rla                             ; value = plane1 * 2 + plane0
        ld      (iy+0), a
        inc     iy
        djnz    br_px
        inc     c
        ld      a, c
        cp      64
        jr      nz, br_b
        ; centre stripe: x 248..255 with value 3 -> 7
        ld      hl, row_buf+248
        ld      b, 8
br_c:
        ld      a, (hl)
        cp      3
        jr      nz, br_cn
        ld      (hl), 7
br_cn:
        inc     hl
        djnz    br_c
        ret
road_rd:                                ; A = road ROM byte HL (0..7FFF)
        push    hl
        push    bc
        ld      a, h
        rlca
        rlca
        rlca
        and     3
        add     a, PG_ROAD
        ld      c, a
        ld      a, (img_cache)
        cp      c
        jr      z, rr_m
        ld      a, c
        ld      (img_cache), a
        NREGA   56h
rr_m:
        ld      a, h
        and     1Fh
        or      0C0h
        ld      h, a
        ld      a, (hl)
        pop     bc
        pop     hl
        ret

; record: lo (word), hi (word), n, values at +5, run starts (words) at +20
br_record:
        ; lo = first x with value != 3, hi = last + 1
        ld      hl, row_buf
        ld      de, 0
br_f:
        ld      a, (hl)
        cp      3
        jr      nz, br_lo
        inc     hl
        inc     de
        ld      a, d
        cp      2
        jr      nz, br_f
        ret                             ; no road on this line: record stays zero
br_lo:
        ld      (br_lov), de
        ld      hl, row_buf+511
        ld      de, 512
br_h:
        ld      a, (hl)
        cp      3
        jr      nz, br_hi
        dec     hl
        dec     de
        jr      br_h
br_hi:
        ld      (br_hiv), de
        ld      (ix+2), e
        ld      (ix+3), d
        ld      de, (br_lov)
        ld      (ix+0), e
        ld      (ix+1), d
        ; runs
        ld      hl, row_buf
        add     hl, de
        ld      a, (hl)
        ld      (ix+5), a
        ld      (ix+20), e
        ld      (ix+21), d
        ld      c, 1                    ; run count
br_r:
        inc     de
        ld      a, e
        ld      hl, (br_hiv)
        or      a
        push    de
        ex      de, hl
        sbc     hl, de
        pop     de
        jr      nc, br_rend             ; x >= hi
        ld      hl, row_buf
        add     hl, de
        ld      a, (hl)
        dec     hl
        cp      (hl)
        jr      z, br_r
        ; new run at x = DE with value A
        ld      b, a
        ld      a, c
        cp      14
        jr      nc, br_rend             ; (never more than 14 in the road ROM)
        push    ix
        pop     hl
        ld      a, c
        add     a, 5
        add     a, l
        ld      l, a
        jr      nc, br_r1
        inc     h
br_r1:
        ld      (hl), b
        push    ix
        pop     hl
        ld      a, c
        add     a, a
        add     a, 20
        add     a, l
        ld      l, a
        jr      nc, br_r2
        inc     h
br_r2:
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     c
        jr      br_r
br_rend:
        ld      (ix+4), c
        ret

br_line     DB 0
br_src      DW 0
br_lov      DW 0
br_hiv      DW 0

; ---------------------------------------------------------------------------
; stage pages
stage_ids   DB 3Ch, 1Eh, 3Bh, 20h, 2Fh, 2Ah, 2Dh, 35h, 33h, 21h, 32h, 23h, 38h, 22h, 26h

; st_off: HL = stage id << 2 for wd_stage
st_off:
        ld      a, (wd_stage)
        ld      e, a
        ld      d, 0
        ld      hl, stage_ids
        add     hl, de
        ld      l, (hl)
        ld      h, 0
        add     hl, hl
        add     hl, hl
        ret

b_stage_info:
        call    out_clear
        ld      a, 'N'
        ld      (0E000h), a
        ld      a, 'R'
        ld      (0E001h), a
        ld      a, 'S'
        ld      (0E002h), a
        ld      a, '2'
        ld      (0E003h), a
        call    st_off
        ld      de, 0E528h
        add     hl, de
        ld      e, 0
        call    r0_32                   ; st (DE:HL)
        ld      (si_st), hl
        ld      a, e
        ld      (si_st+2), a
        ; road palette: road (+16), stripe (+8), side (+12), centre (+4), A then B each
        ld      ix, 0E010h
        ld      a, 16
        call    si_pair
        ld      a, 8
        call    si_pair
        ld      a, 12
        call    si_pair
        ld      a, 4
        call    si_pair
        ld      hl, 0E010h
        ld      de, 0E020h
        ld      bc, 16
        ldir
        ; ground: 8 longs from PAL_GND_TABLE[index]
        ld      a, 20
        call    si_field                ; DE:HL = address of the index word
        call    r0_16
        ld      de, 7350h               ; 17350h + index * 4
        ld      a, 1
        call    si_table
        ld      ix, 0E030h
        ld      b, 8
        call    si_longs
        ; sky: 32 longs from PAL_SKY_TABLE[index]
        ld      a, 0
        call    si_field
        call    r0_16
        ld      de, 7590h
        ld      a, 1
        call    si_table
        ld      ix, 0E050h
        ld      b, 32
        call    si_longs
        ; start width
        ld      a, (wd_stage)
        or      a
        jr      nz, si_w0
        ld      hl, 01C2h
        ld      (0E0D0h), hl
si_w0:
si_whc:
        ; width/height list
        ld      a, 28
        call    si_field                ; DE:HL = list address
        ld      (si_a), hl
        ld      a, e
        ld      (si_a+2), a
        ld      ix, 0E100h
        ld      b, 0
si_wh:
        push    bc
        call    si_rdw                  ; p
        ld      (si_p), hl
        ld      a, h
        and     l
        inc     a
        jr      z, si_whend             ; -1
        pop     bc
        push    bc
        ld      a, b
        or      a
        jr      z, si_wh1
        ld      de, (si_prev)
        call    cmps                    ; p < previous ?
        jr      c, si_whend
si_wh1:
        ld      (si_prev), hl
        ld      a, b
        cp      200
        jr      nc, si_whend
        ld      hl, (si_p)
        ld      (ix+0), l
        ld      (ix+1), h
        call    si_rdw
        ld      (ix+2), l
        ld      (ix+3), h
        call    si_rdw
        ld      (ix+4), l
        ld      (ix+5), h
        call    si_rdw
        ld      (ix+6), l
        ld      (ix+7), h
        ld      de, 8
        add     ix, de
        pop     bc
        inc     b
        jr      si_wh
si_whend:
        pop     bc
        ld      a, b
        ld      (0E0D2h), a
        ; curvature from the curve list
        ld      a, 24
        call    si_field                ; DE:HL = list address
        ld      (si_a), hl
        ld      a, e
        ld      (si_a+2), a
        call    si_nextcurve
        ld      ix, 0E400h
        ld      hl, 0
        ld      (si_pos), hl
        xor     a
        ld      (si_cur), a
si_cv:
        ; apply curves whose position <= pos
si_cv1:
        ld      a, (si_more)
        or      a
        jr      z, si_cvw
        ld      hl, (si_cp)
        ld      de, (si_pos)
        ex      de, hl
        call    cmps                    ; pos < cp ?
        jr      c, si_cvw
        ; cur = type 1 or curve <= 0 ? 0 : min(127, 2070 / curve) * (type 2 ? 1 : -1)
        xor     a
        ld      (si_cur), a
        ld      hl, (si_ct)
        dec     hl
        ld      a, h
        or      l
        jr      z, si_cvn
        ld      hl, (si_cc)
        bit     7, h
        jr      nz, si_cvn
        ld      a, h
        or      l
        jr      z, si_cvn
        ld      b, h
        ld      c, l
        ld      hl, 2070
        call    udiv16
        ld      a, h
        or      a
        jr      nz, si_127
        ld      a, l
        cp      128
        jr      c, si_cvs
si_127:
        ld      a, 127
si_cvs:
        ld      b, a
        ld      a, (si_ct)
        cp      2
        ld      a, b
        jr      z, si_cvp
        neg
si_cvp:
        ld      (si_cur), a
si_cvn:
        call    si_nextcurve
        jr      si_cv1
si_cvw:
        ld      a, (si_cur)
        ld      (ix+0), a
        inc     ix
        ld      hl, (si_pos)
        inc     hl
        ld      (si_pos), hl
        ld      de, 079Ch+320
        or      a
        sbc     hl, de
        jr      nz, si_cv
        ret

si_nextcurve:                           ; next (p, curve, type) or si_more = 0
        xor     a
        ld      (si_more), a
        call    si_rdw
        ld      (si_cp), hl
        ld      a, h
        and     l
        inc     a
        ret     z
        call    si_rdw
        ld      (si_cc), hl
        call    si_rdw
        ld      (si_ct), hl
        ld      a, 1
        ld      (si_more), a
        ret

; si_rdw: HL = big-endian word at si_a (ROM0); si_a += 2
si_rdw:
        ld      hl, (si_a)
        ld      a, (si_a+2)
        ld      e, a
        call    r0_16
        push    hl
        ld      hl, (si_a)
        ld      de, 2
        add     hl, de
        ld      (si_a), hl
        jr      nc, si_rw
        ld      hl, si_a+2
        inc     (hl)
si_rw:
        pop     hl
        ret

; si_field: DE:HL = ROM0 long at st + A
si_field:
        ld      hl, (si_st)
        ld      e, a
        ld      d, 0
        add     hl, de
        ld      a, (si_st+2)
        ld      e, a
        jr      nc, si_f1
        inc     e
si_f1:
        jp      r0_32

; si_table: DE:HL = ROM0 long at (A:DE) + HL * 4
si_table:
        add     hl, hl
        add     hl, hl
        add     hl, de
        ld      e, a
        jr      nc, si_t1
        inc     e
si_t1:
        jp      r0_32

; si_pair: road palette pair at long[long[st + A]] -> 2 colours at IX
si_pair:
        call    si_field
        call    r0_32                   ; the pair
        push    hl
        ex      de, hl
        call    nreg9_ix                ; high word: shade A
        pop     hl
        jp      nreg9_ix                ; low word: shade B

; si_longs: B longs from ROM0 at DE:HL -> 2 colours each at IX
si_longs:
        ld      (si_a), hl
        ld      a, e
        ld      (si_a+2), a
sl_l:
        push    bc
        call    si_rdw
        call    nreg9_ix
        call    si_rdw
        call    nreg9_ix
        pop     bc
        djnz    sl_l
        ret

; nreg9_ix: Sega colour word HL -> 2 bytes at IX (NextReg 44h format), IX += 2
nreg9_ix:
        ; r5 = (w & 0F) << 1 | w >> 12 & 1 ; g5 from bits 4-7 and 13 ; b5 from bits 8-11 and 14
        ld      a, l
        and     0Fh
        add     a, a
        bit     4, h
        jr      z, nr_r
        inc     a
nr_r:
        call    q53
        ld      c, a                    ; r3
        ld      a, l
        rrca
        rrca
        rrca
        and     1Eh
        bit     5, h
        jr      z, nr_g
        inc     a
nr_g:
        call    q53
        ld      b, a                    ; g3
        ld      a, h
        and     0Fh
        add     a, a
        bit     6, h
        jr      z, nr_b
        inc     a
nr_b:
        call    q53                     ; b3
        ld      d, a
        ld      a, c
        rrca
        rrca
        rrca                            ; r3 << 5
        and     0E0h
        ld      e, a
        ld      a, b
        add     a, a
        add     a, a
        or      e
        ld      e, a
        ld      a, d
        srl     a
        or      e
        ld      (ix+0), a
        ld      a, d
        and     1
        ld      (ix+1), a
        inc     ix
        inc     ix
        ret
q53:                                    ; A = 5-bit -> 3-bit (Q53_TAB)
        push    hl
        ld      hl, Q53_TAB
        add     a, l
        ld      l, a
        jr      nc, q5
        inc     h
q5:
        ld      a, (hl)
        pop     hl
        ret

; stage path pages: A = 0/1 -> bytes 0-1FFFh / 2000h-241Fh of the path
b_stage_path:
        push    af
        call    out_clear
        call    st_off
        ld      de, 1224h
        add     hl, de
        ld      e, 0
        call    r1_32                   ; path address DE:HL
        pop     af
bp_from:
        ld      bc, 2000h
        or      a
        jr      z, bp_go
        ld      bc, 2000h
        add     hl, bc
        jr      nc, bp_n
        inc     e
bp_n:
        ld      bc, 0420h
bp_go:
        ld      ix, 0E000h
bp_l:
        push    bc
        call    r1_8
        ld      (ix+0), a
        inc     ix
        call    rx_inc1
        ; stop at the end of the ROM (slices past it are short in the PC converter too)
        ld      a, e
        cp      4
        pop     bc
        ret     z
        dec     bc
        ld      a, b
        or      c
        jr      nz, bp_l
        ret

; b_split_info: the split section's info page ("NRSP": width/height list and
; curvature). Its table (1DFA4h) has curves at +0 and width/height at +4, i.e. a
; stage table's +24 / +28: point si_st 24 bytes before it and share the code.
b_split_info:
        call    out_clear
        ld      a, 'N'
        ld      (0E000h), a
        ld      a, 'R'
        ld      (0E001h), a
        ld      a, 'S'
        ld      (0E002h), a
        ld      a, 'P'
        ld      (0E003h), a
        ld      hl, 0DFA4h - 24
        ld      (si_st), hl
        ld      a, 1
        ld      (si_st+2), a
        jp      si_whc

; b_split_path: A = 0/1, path pages from ROAD_DATA_SPLIT (rom1 3A33Eh)
b_split_path:
        push    af
        call    out_clear
        ld      hl, 0A33Eh
        ld      e, 3
        pop     af
        jp      bp_from

si_st       DS 3
si_a        DS 3
si_p        DW 0
si_prev     DW 0
si_pos      DW 0
si_cur      DB 0
si_more     DB 0
si_cp       DW 0
si_cc       DW 0
si_ct       DW 0
wd_n        DB 0
wd_stage    DB 0
dfh         DB 0

dat_hdr     DB "NRDAT", DATA_FMT, 40, DAT_PAGES, 0,0,0,0,0,0,0,0
s_prep      DB "PREPARING GAME DATA FROM OUTRUN.ZIP", 0
s_reading   DB "READING OUTRUN.ZIP...", 0
s_making    DB "PREPARING GAME DATA "
s_pct       DB "00%", 0
s_nozip     DB "NO GAME DATA: COPY YOUR OUTRUN.ZIP INTO THIS FOLDER", 0
s_badzip    DB "OUTRUN.ZIP IS NOT A COMPLETE OUTRUN REV B SET", 0
s_writefail DB "COULD NOT WRITE NEXTRUN.DAT", 0

; ---------------------------------------------------------------------------
; car and passenger sprites: patterns into the output page, info into car_info
PG_PIX      EQU 34                      ; 16K pixel buffer (row << 8 | x) in slots 0-1

car_pals    DB 2, 3, 4, 5, 2Dh, 2Eh

b_car:
        ld      b, 3                    ; clear the 3 pattern pages
        ld      a, PG_PATS
bk_clr:
        push    bc
        push    af
        NREGA   57h
        ld      hl, 0E000h
        ld      de, 0E001h
        ld      bc, 1FFFh
        ld      (hl), 0
        ldir
        pop     af
        pop     bc
        inc     a
        djnz    bk_clr
        ld      hl, car_info
        ld      de, car_info+1
        ld      bc, 02FFh
        ld      (hl), 0
        ldir
        ; palettes
        ld      ix, car_info
        ld      iy, car_pals
        ld      b, 6
bk_pal:
        push    bc
        ld      l, (iy+0)
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl                  ; pal * 32
        ld      de, 4ED8h
        add     hl, de
        ld      e, 1                    ; 14ED8h + pal * 32
        ld      b, 16
        call    si_wordsix
        inc     iy
        pop     bc
        djnz    bk_pal
        xor     a
        ld      (pat_n), a
        ; car: all 9 table entries (steering level * 3 + slope)
        ld      b, 0
bk_car:
        push    bc
        ld      a, b
        add     a, a
        add     a, a
        add     a, a                    ; k * 8
        ld      (bk_slot), a
        ld      l, a
        ld      h, 0
        ld      de, 9ECCh
        add     hl, de
        ld      (bk_ent), hl
        ld      e, 0
        call    r0_32
        call    dec_frame               ; DE:HL frame -> patterns
        ld      a, (bk_slot)
        ld      l, a
        ld      h, 0
        ld      de, car_info+100h
        add     hl, de
        push    hl
        pop     ix
        ld      a, (fr_first)
        ld      (ix+0), a
        ld      a, (fr_tw)
        ld      (ix+1), a
        ld      a, (fr_th)
        ld      (ix+2), a
        ld      a, (fr_h)
        ld      (ix+3), a
        ld      a, (fr_wd)
        ld      (ix+7), a
        ld      hl, (bk_ent)
        ld      de, 6
        add     hl, de
        ld      e, 0
        call    r0_16
        ld      (ix+4), l
        ld      (ix+5), h
        ld      hl, (bk_ent)
        ld      de, 4
        add     hl, de
        ld      e, 0
        call    r0_16
        ld      (ix+6), l
        pop     bc
        inc     b
        ld      a, b
        cp      9
        jr      nz, bk_car
        ; passengers
        ld      b, 0
bk_pass:
        push    bc
        ld      a, b
        add     a, a
        add     a, a
        ld      (bk_slot), a
        ld      l, a
        ld      h, 0
        ld      de, 0A6ECh
        add     hl, de
        ld      e, 0
        call    r0_32
        call    dec_frame
        ld      a, (bk_slot)
        ld      l, a
        ld      h, 0
        ld      de, car_info+150h
        add     hl, de
        ld      a, (fr_first)
        ld      (hl), a
        inc     hl
        ld      a, (fr_tw)
        ld      (hl), a
        inc     hl
        ld      a, (fr_th)
        ld      (hl), a
        inc     hl
        ld      a, (fr_h)
        ld      (hl), a
        pop     bc
        inc     b
        ld      a, b
        cp      4
        jr      nz, bk_pass
        ; passenger offsets: 2 tables x 24 (x, y)
        ld      ix, car_info+180h
        ld      hl, 0A6FCh
        ld      e, 0
        ld      b, 48
        call    si_wordsle
        ld      ix, car_info+180h+96
        ld      hl, 0A75Ch
        ld      e, 0
        ld      b, 48
        call    si_wordsle
        ld      a, (pat_n)
        ld      (car_info+2F0h), a
        ret

; si_wordsix: B colour words from ROM0 E:HL -> NextReg colours at IX
si_wordsix:
        ld      (si_a), hl
        ld      a, e
        ld      (si_a+2), a
swx:
        push    bc
        call    si_rdw
        call    nreg9_ix
        pop     bc
        djnz    swx
        ret
; si_wordsle: B big-endian words from ROM0 E:HL -> little-endian at IX
si_wordsle:
        ld      (si_a), hl
        ld      a, e
        ld      (si_a+2), a
swl:
        push    bc
        call    si_rdw
        ld      (ix+0), l
        ld      (ix+1), h
        inc     ix
        inc     ix
        pop     bc
        djnz    swl
        ret

; dec_frame: decode the frame at ROM0 DE:HL into the pixel buffer, then cut it into
; 16x16 4-bit patterns appended at E000 + pat_n * 128
dec_frame:
        ld      a, e
        call    frame_hdr
        ld      a, (pat_n)
        ld      (fr_first), a
        NREG    50h, PG_PIX
        NREG    51h, PG_PIX+1
        ld      hl, 0
        ld      de, 1
        ld      bc, 3FFFh
        ld      (hl), 0
        ldir
        ; j0 = offset - spr_lo[half]; file base = (half * 4)
        ld      a, (fr_word+2)
        and     2
        ld      e, a
        ld      d, 0
        ld      hl, spr_lo
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      hl, (fr_word)
        or      a
        sbc     hl, de
        ld      (fr_j), hl
        ld      a, (fr_word+2)
        and     2
        add     a, a                    ; half * 4
        ld      (fr_fb), a
        xor     a
        ld      (fr_wd), a
        ld      (fr_row), a
df_row:
        ld      a, (fr_h)
        ld      b, a
        ld      a, (fr_row)
        cp      b
        jr      z, df_last              ; the hardware draws height + 1 rows
        jr      nc, df_tiles
df_last:
        ; j = j0 + row * pitch
        ld      e, a
        ld      a, (fr_pitch)
        ld      d, a
        MULDE
        ld      hl, (fr_j)
        add     hl, de
        ld      (fr_jj), hl
        ld      a, (fr_row)
        ld      d, a
        ld      e, 0                    ; DE = pixel address (row, x)
df_word:
        ld      c, 3
df_byte:
        push    de
        ld      hl, (fr_jj)
        call    spr_byte                ; A = byte of file c at j
        pop     de
        ld      b, a
        rrca
        rrca
        rrca
        rrca
        call    df_px
        ld      a, b
        call    df_px
        dec     c
        jp      p, df_byte
        ; b = byte 0: end of line when its high nibble is F
        ld      hl, (fr_jj)
        inc     hl
        ld      (fr_jj), hl
        ld      a, b
        and     0F0h
        cp      0F0h
        jr      z, df_eol
        ld      a, e
        or      a
        jr      nz, df_word             ; stop at 256 pixels
df_eol:
        ld      a, e
        or      a
        jr      nz, df_w
        ld      a, 0FFh                 ; (a full 256-pixel row)
df_w:
        ld      hl, fr_wd
        cp      (hl)
        jr      c, df_nw
        ld      (hl), a
df_nw:
        ld      hl, fr_row
        inc     (hl)
        jr      df_row
df_px:                                  ; store nibble A at DE (0, 10, 15 -> 0), E++
        and     0Fh
        cp      15
        jr      nz, dp_z
        xor     a
dp_z:
        ld      (de), a
        inc     e
        ret
df_tiles:
        ; tw = (w + 15) / 16, th = (h + 15) / 16
        ld      a, (fr_wd)
        add     a, 15
        rra
        srl     a
        srl     a
        srl     a
        ld      (fr_tw), a
        ld      a, (fr_h)
        add     a, 16                   ; (h + 1 + 15) / 16
        rra
        srl     a
        srl     a
        srl     a
        ld      (fr_th), a
        xor     a
        ld      (fr_ty), a
dt_ty:
        xor     a
        ld      (fr_tx), a
dt_tx:
        ; one pattern: rows ty*16..+15, columns tx*16..+15
        ld      a, (fr_ty)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      d, a
        ld      a, (fr_tx)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      (fr_x0), a
        ld      a, (pat_n)              ; output: page 36 + n / 64, E000h + (n & 63) * 128
        rlca
        rlca
        and     3
        add     a, PG_PATS
        NREGA   57h
        ld      a, (pat_n)
        and     3Fh
        ld      l, 0
        srl     a
        rr      l
        add     a, 0E0h
        ld      h, a
        ld      b, 16
dt_y:
        ld      a, (fr_x0)
        ld      e, a
        push    bc
        ld      b, 8
dt_x:
        ld      a, (de)
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        ld      c, a
        inc     e
        ld      a, (de)
        or      c
        ld      (hl), a
        inc     e
        inc     hl
        djnz    dt_x
        pop     bc
        inc     d
        djnz    dt_y
        ld      hl, pat_n
        inc     (hl)
        ld      a, (fr_tx)
        inc     a
        ld      (fr_tx), a
        ld      hl, fr_tw
        cp      (hl)
        jr      c, dt_tx
        ld      a, (fr_ty)
        inc     a
        ld      (fr_ty), a
        ld      hl, fr_th
        cp      (hl)
        jr      c, dt_ty
        NREG    50h, 0FFh
        NREG    51h, 0FFh
        ret

; spr_byte: A = byte j (HL) of sprite file fr_fb + C, from its 4K buffer
spr_byte:
        push    bc
        ld      a, (fr_fb)
        add     a, c                    ; file 0-7
        ld      b, a
        srl     a
        add     a, PG_SPR
        ld      c, a
        ld      a, (img_cache)
        cp      c
        jr      z, sb_m
        ld      a, c
        ld      (img_cache), a
        NREGA   56h
sb_m:
        ld      a, h
        and     0Fh
        bit     0, b
        jr      z, sb_l
        or      10h
sb_l:
        or      0C0h
        ld      h, a
        ld      a, (hl)
        pop     bc
        ret

pat_n       DB 0
bk_slot     DB 0
bk_ent      DW 0
fr_first    DB 0
fr_tw       DB 0
fr_th       DB 0
fr_wd       DB 0
fr_row      DB 0
fr_j        DW 0
fr_jj       DW 0
fr_fb       DB 0
fr_out      DW 0
fr_tx       DB 0
fr_ty       DB 0
fr_x0       DB 0
row_buf     DS 512
car_info    DS 300h
