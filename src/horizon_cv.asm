; ---------------------------------------------------------------------------
; Next-Run: horizon blocks for NEXTRUN.DAT, built on the Next from the player's ROMs.
; Same steps as tools/horizon.py (stage_block), so the bytes match the PC converter.
; Assembled for 6000h (bank 5 tables that the game fills only later), carried in
; bank 0 at HZCV_STORE and copied in by hz_pass once the zip pass 3 is done.
;
; Pages while building: tile ROM planes 40-63 (plane p at 40+8p), CPU 0 bytes
; 30000h-3BFFFh at 64-69, code -> tile table 70-71, the block 72-87,
; tile list 88 (slot 1), workspace 89 (slot 0), directory 90.
; ---------------------------------------------------------------------------

PG_PLANE    EQU 40
PG_HZMAP    EQU 64
PG_CODES    EQU 70
PG_BLK      EQU 72
PG_TL       EQU 88
PG_WS       EQU 89
PG_DIR      EQU 90

WS_BASE     EQU 0000h               ; palette RAM after the boot copy (1024 words, LE)
WS_PATCH    EQU 0800h               ; the stage palette patches' source (150h bytes, BE)
WS_COLT     EQU 0A00h               ; 512: colour index + 1 of each 9-bit colour
WS_CMAP     EQU 0C00h               ; 1024: Layer 2 index of each palette entry (0 = not yet)
WS_SPAL     EQU 1000h               ; this stage's palette RAM (1024 words, LE)
WS_PALOUT   EQU 1800h               ; the block's palette (254 bytes)
WS_HUDPAL   EQU 1900h               ; text palettes 2 and 3, colours 1-7 (raw words)
TL_BASE     EQU 2000h               ; tile list (slot 1): code (2), palette, next (2)
HZ_DSEEK_HI EQU (HZ_FIRST - 1) SHR 3     ; directory page's file offset
HZ_DSEEK_LO EQU ((HZ_FIRST - 1) AND 7) SHL 13 + 16

hz_build:
        ld      a, i
        push    af
        di
        call    hz_prep
        xor     a
        ld      (hz_stage), a
        ld      a, HZ_FIRST
        ld      (hz_fidx), a
        ld      a, PG_DIR
        call    hz_clr
        ld      hl, hz_magic
        ld      de, 0E000h
        ld      bc, 4
        ldir
hb_stage:
        call    hz_block
        ; write the block's pages
        ld      a, (hz_np)
        ld      (hb_left), a
        ld      a, PG_BLK
hb_w:
        ld      (hb_pg), a
        call    out_write_p
        jp      c, hb_fail
        ld      a, (hb_pg)
        inc     a
        ld      hl, hb_left
        dec     (hl)
        jr      nz, hb_w
        ; directory entry: file page index, page count
        NREG    57h, PG_DIR
        ld      a, (hz_stage)
        add     a, a
        add     a, 16
        ld      l, a
        ld      h, 0E0h
        ld      a, (hz_fidx)
        ld      (hl), a
        inc     hl
        ld      b, a
        ld      a, (hz_np)
        ld      (hl), a
        add     a, b
        ld      (hz_fidx), a
        ld      a, (hz_stage)
        inc     a
        ld      (hz_stage), a
        cp      15
        jr      nz, hb_stage
        call    hz_font                 ; the arcade's font into the directory page
        ; the sound ROMs after the blocks (outside the header's count: not loaded
        ; at start); directory 60h: their file page index and page count
        ; then CPU 0's E000h-1FFFFh (stage, scenery and sprite tables) for the scenery;
        ; directory 62h: their file page index and count
        NREG    57h, PG_DIR
        ld      a, (hz_fidx)
        ld      (0E062h), a
        add     a, SCN_PAGES
        ld      (0E060h), a
        ld      a, SND_PAGES
        ld      (0E061h), a
        ld      a, SCN_PAGES
        ld      (0E063h), a
        ld      a, PG_SCN+SCN_FIRST
hb_scn:
        ld      (hb_pg), a
        call    out_write_p
        jp      c, hb_fail
        ld      a, (hb_pg)
        inc     a
        cp      PG_SCN+SCN_FIRST+SCN_PAGES
        jr      nz, hb_scn
        ld      a, PG_SND
hb_snd:
        ld      (hb_pg), a
        call    out_write_p
        jr      c, hb_fail
        ld      a, (hb_pg)
        inc     a
        cp      PG_SND+SND_PAGES
        jr      nz, hb_snd
        ; the directory into its page (file page index HZ_FIRST - 1)
        call    map_std
        ld      bc, HZ_DSEEK_HI
        ld      de, HZ_DSEEK_LO
        call    hz_seek
        jr      c, hb_fail
        ld      a, PG_DIR
        call    out_write_p
        jr      c, hb_fail
        ; the page count in the header
        ld      bc, 0
        ld      de, 7
        call    hz_seek
        jr      c, hb_fail
        ld      a, (dfh)
        ld      ix, hz_fidx
        ld      bc, 1
        rst     8
        DB      F_WRITE
        jr      c, hb_fail
        ld      a, (dfh)
        call    f_close
        pop     af
        jp      po, hb_di
        ei
hb_di:
        or      a
        ret
hb_fail:
        call    map_std
        pop     af
        scf
        ret

hz_seek:                                ; dfh to BC:DE from the start
        ld      a, (dfh)
        ld      ix, 0
        ld      l, 0
        rst     8
        DB      F_SEEK
        ret

hz_clr:                                 ; zero page A (slot 7)
        NREGA   57h
        ld      hl, 0E000h
        ld      de, 0E001h
        ld      bc, 1FFFh
        ld      (hl), 0
        ldir
        ret

; ---------------------------------------------------------------------------
; hz_prep: everything needed from CPU 0's first 128K (pages 72-87, reused for blocks)
hz_prep:
        call    map_std
        ld      a, 0FFh
        ld      (img_cache), a
        NREG    50h, PG_WS
        ld      hl, 0
        ld      de, 1
        ld      bc, 1FFFh
        ld      (hl), 0
        ldir
        ; stage table entries: fh, bh, front map address, back map address
        ld      ix, hz_par
        ld      iy, HZ_SID
        ld      b, 15
hp_st:
        push    bc
        ld      a, (iy+0)
        ld      l, a
        ld      h, 0
        ld      de, 7E84h               ; TILES_DEF_LOOKUP
        add     hl, de
        ld      e, 1
        call    r0_8
        ld      l, a                    ; * 12
        ld      h, 0
        add     hl, hl
        add     hl, hl
        ld      d, h
        ld      e, l
        add     hl, hl
        add     hl, de
        ld      de, 7EACh               ; TILES_TABLE
        add     hl, de
        ld      (hp_a), hl
        ld      e, 1
        call    r0_8
        ld      (ix+0), a
        ld      hl, (hp_a)
        inc     hl
        ld      e, 1
        call    r0_8
        ld      (ix+1), a
        ld      hl, (hp_a)
        inc     hl
        inc     hl
        ld      e, 1
        call    r0_32
        ld      (ix+2), l
        ld      (ix+3), h
        ld      (ix+4), e
        ld      (ix+5), d
        ld      hl, (hp_a)
        ld      de, 6
        add     hl, de
        ld      e, 1
        call    r0_32
        ld      (ix+6), l
        ld      (ix+7), h
        ld      (ix+8), e
        ld      (ix+9), d
        ld      de, 10
        add     ix, de
        inc     iy
        pop     bc
        djnz    hp_st
        ; boot palette: palette 8 + i = 8 words at 17050h + (16FD8h[i] << 4)
        xor     a
        ld      (hp_i), a
hp_pal:
        ld      a, (hp_i)
        ld      l, a
        ld      h, 0
        ld      de, 6FD8h
        add     hl, de
        ld      e, 1
        call    r0_8
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, 7050h
        add     hl, de
        ld      (hp_a), hl
        ld      a, (hp_i)               ; destination (8 + i) * 16
        add     a, 8
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      (hp_d), hl
        ld      b, 8
hp_w:
        push    bc
        ld      hl, (hp_a)
        ld      e, 1
        call    r0_8                    ; high byte first
        ld      c, a
        inc     hl
        ld      (hp_a), hl
        call    r0_8
        ld      hl, (hp_d)
        ld      (hl), a
        inc     hl
        ld      (hl), c
        inc     hl
        ld      (hp_d), hl
        ld      hl, (hp_a)
        inc     hl
        ld      (hp_a), hl
        pop     bc
        djnz    hp_w
        ld      a, (hp_i)
        inc     a
        ld      (hp_i), a
        cp      120
        jr      nz, hp_pal
        ; the text palettes 2 and 3, colours 1-7 (HUD_PAL 16ED8h)
        ld      de, WS_HUDPAL
        ld      hl, 6ED8h+2*16+2
        call    hp_hud
        ld      hl, 6ED8h+3*16+2
        call    hp_hud
        ; the patch source block (TILEMAP_PALS, 150h bytes)
        ld      hl, 0DF9Ch
        ld      de, WS_PATCH
        ld      bc, 150h
hp_p:
        push    bc
        push    de
        ld      e, 0
        call    r0_8
        pop     de
        ld      (de), a
        inc     de
        inc     hl
        pop     bc
        dec     bc
        ld      a, b
        or      c
        jr      nz, hp_p
        ret

hp_hud:                                 ; 14 bytes from CPU 0 address 1:HL to DE
        ld      b, 14
hh_l:
        push    bc
        push    de
        ld      e, 1
        call    r0_8
        pop     de
        ld      (de), a
        inc     de
        inc     hl
        pop     bc
        djnz    hh_l
        ret

; ---------------------------------------------------------------------------
; hz_block: build stage (hz_stage)'s block in pages 72-87; hz_np = its pages
hz_block:
        call    map_std
        NREG    50h, PG_WS
        NREG    51h, PG_TL
        ld      a, PG_CODES
        call    hz_clr
        ld      a, PG_CODES+1
        call    hz_clr
        ld      a, PG_BLK
hk_c:
        push    af
        call    hz_clr
        pop     af
        inc     a
        cp      PG_BLK+16
        jr      nz, hk_c
        ld      hl, WS_COLT             ; colour table, entry map
        ld      de, WS_COLT+1
        ld      bc, 0600h-1
        ld      (hl), 0
        ldir
        ld      hl, WS_PALOUT
        ld      de, WS_PALOUT+1
        ld      bc, 0FFh
        ld      (hl), 0
        ldir
        ld      hl, 0
        ld      (hz_nt), hl
        xor     a
        ld      (hz_nc), a
        call    hz_stage_pal
        ; this stage's table entry
        ld      a, (hz_stage)
        ld      l, a
        ld      h, 0
        add     hl, hl
        ld      d, h
        ld      e, l
        add     hl, hl
        add     hl, hl
        add     hl, de
        ld      de, hz_par
        add     hl, de
        push    hl
        pop     ix
        NREG    57h, PG_BLK
        ld      a, (ix+0)
        ld      (0E000h), a
        ld      a, (ix+1)
        ld      (0E001h), a
        ; front layer: 4 name tables of fh rows into 256 columns at 288
        ld      a, (ix+0)
        ld      (md_h), a
        ld      a, 4
        ld      (md_np), a
        ld      hl, 288
        ld      (md_base), hl
        ld      l, (ix+2)
        ld      h, (ix+3)
        call    map_decode
        ; back layer: 3 name tables of bh rows into 192 columns after it
        ld      a, (ix+1)
        ld      (md_h), a
        ld      a, 3
        ld      (md_np), a
        ld      a, (ix+0)               ; 288 + 512 * fh
        add     a, a
        add     a, 1
        ld      h, a
        ld      l, 20h
        ld      (md_base), hl
        ld      l, (ix+6)
        ld      h, (ix+7)
        call    map_decode
        ; map end = back base + 384 * bh
        ld      a, (ix+1)
        ld      e, a
        ld      d, 0
        ld      hl, (md_base)
        ld      b, 192
hk_e:
        add     hl, de
        add     hl, de
        djnz    hk_e
        ld      (hz_mend), hl
        ; tile numbers, in map order (front then back, column-major)
        ld      hl, 288
hk_t:
        ld      (hk_o), hl
        ld      de, (hz_mend)
        or      a
        sbc     hl, de
        jr      z, hk_tiles
        ld      hl, (hk_o)
        call    blk_addr
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ex      de, hl
        call    tile_no
        ex      de, hl
        ld      hl, (hk_o)
        call    blk_addr
        ld      (hl), e
        inc     hl
        ld      (hl), d
        ld      hl, (hk_o)
        inc     hl
        inc     hl
        jr      hk_t
hk_tiles:
        ; tiles from (map end + 63) & ~63
        ld      hl, (hz_mend)
        ld      de, 63
        add     hl, de
        ld      a, l
        and     0C0h
        ld      l, a
        ld      (cv_toff), hl
        ld      a, h
        rlca
        rlca
        rlca
        and     7
        add     a, PG_BLK
        ld      (hz_wp), a
        NREGA   57h
        ld      a, h
        and     1Fh
        or      0E0h
        ld      h, a
        ld      (hz_wa), hl
        ld      de, 1
hk_tl:
        ld      hl, (hz_nt)
        or      a
        sbc     hl, de
        jr      c, hk_done
        push    de
        call    tile_out
        pop     de
        inc     de
        jr      hk_tl
hk_done:
        ; pages used
        ld      a, (hz_wp)
        sub     PG_BLK
        ld      b, a
        ld      hl, (hz_wa)
        ld      a, h
        cp      0E0h
        jr      nz, hk_p1
        ld      a, l
        or      a
        jr      z, hk_p2
hk_p1:
        inc     b
hk_p2:
        ld      a, b
        ld      (hz_np), a
        ; header: ntiles, colours, tiles offset, palette
        NREG    57h, PG_BLK
        ld      hl, (hz_nt)
        ld      (0E002h), hl
        ld      a, (hz_nc)
        cp      128
        jr      c, hk_nc
        ld      a, 127
hk_nc:
        ld      (0E004h), a
        ld      hl, (cv_toff)
        ld      (0E006h), hl
        ld      hl, WS_PALOUT
        ld      de, 0E020h
        ld      bc, 254
        ldir
        ret

; blk_addr: HL = block offset (< 10000h) -> HL = address in slot 7 (mapped)
blk_addr:
        ld      a, h
        rlca
        rlca
        rlca
        and     7
        add     a, PG_BLK
        NREGA   57h
        ld      a, h
        and     1Fh
        or      0E0h
        ld      h, a
        ret

; hz_stage_pal: WS_SPAL = boot palette + the stage's patches (HZ_PATCH)
hz_stage_pal:
        ld      hl, WS_BASE
        ld      de, WS_SPAL
        ld      bc, 0800h
        ldir
        ld      hl, HZ_PATCH
        ld      a, (hz_stage)
        or      a
        jr      z, sp_here
        ld      b, a
sp_skip:
        ld      a, (hl)                 ; 1 + 5 * count
        ld      c, a
        add     a, a
        add     a, a
        add     a, c
        inc     a
        ld      e, a
        ld      d, 0
        add     hl, de
        djnz    sp_skip
sp_here:
        ld      a, (hl)
        inc     hl
        or      a
        ret     z
        ld      b, a
sp_p:
        push    bc
        ld      a, (hl)                 ; blocks - 1
        inc     a
        ld      (sp_blk), a
        inc     hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        push    hl
        ld      hl, WS_PATCH
        add     hl, de
        ld      (sp_src), hl
        pop     hl
        ld      e, (hl)                 ; entry
        inc     hl
        ld      d, (hl)
        inc     hl
        push    hl
        ex      de, hl
        add     hl, hl
        ld      de, WS_SPAL
        add     hl, de
        ex      de, hl                  ; DE = destination
sp_b:
        ld      hl, (sp_src)
        ld      b, 8
sp_w:
        ld      c, (hl)                 ; big-endian source
        inc     hl
        ld      a, (hl)
        inc     hl
        ld      (de), a
        inc     de
        ld      a, c
        ld      (de), a
        inc     de
        djnz    sp_w
        ld      hl, sp_blk
        dec     (hl)
        jr      nz, sp_b
        pop     hl
        pop     bc
        djnz    sp_p
        ret

; ---------------------------------------------------------------------------
; map_decode: name tables from CPU 0 address 3:HL (md_np tables of md_h rows,
; bottom row first, 64 words a row; 0 = run: value, count) into the block at
; md_base as column-major words: offset = base + (column * h + row) * 2
map_decode:
        ld      a, (md_h)
        or      a
        ret     z
        ld      (md_src), hl
        xor     a
        ld      (md_pg), a
md_page:
        xor     a
        ld      (md_j), a
md_row:
        xor     a
        ld      (md_x), a
md_w:
        call    md_rd16
        ld      a, h
        or      l
        jr      nz, md_one
        call    md_rd16                 ; value
        ld      (md_v), hl
        call    md_rd16                 ; count: count + 1 copies, to the row's end
        inc     hl
        ld      (md_n), hl
md_rep:
        ld      hl, (md_v)
        call    md_put
        ld      a, (md_x)
        cp      64
        jr      z, md_eor
        ld      hl, (md_n)
        dec     hl
        ld      (md_n), hl
        ld      a, h
        or      l
        jr      nz, md_rep
        jr      md_w
md_one:
        call    md_put
        ld      a, (md_x)
        cp      64
        jr      nz, md_w
md_eor:
        ld      a, (md_j)
        inc     a
        ld      (md_j), a
        ld      hl, md_h
        cp      (hl)
        jr      nz, md_row
        ld      a, (md_pg)
        inc     a
        ld      (md_pg), a
        ld      hl, md_np
        cp      (hl)
        jr      nz, md_page
        ret

; md_put: word HL at column md_pg * 64 + md_x, row h - 1 - md_j; md_x += 1
md_put:
        push    hl
        ld      a, (md_pg)
        rrca
        rrca                            ; * 64
        ld      e, a
        ld      a, (md_x)
        or      e
        ld      d, a                    ; column
        ld      a, (md_h)
        ld      e, a
        MULDE                           ; DE = column * h
        ld      a, (md_h)
        dec     a
        ld      hl, md_j
        sub     (hl)                    ; row
        ld      l, a
        ld      h, 0
        add     hl, de
        add     hl, hl
        ld      de, (md_base)
        add     hl, de
        call    blk_addr
        pop     de
        ld      (hl), e
        inc     hl
        ld      (hl), d
        ld      hl, md_x
        inc     (hl)
        ret

; md_rd16: HL = big-endian word at CPU 0 address 3:(md_src), md_src += 2
md_rd16:
        ld      hl, (md_src)
        call    md_rd8
        ld      d, a
        call    md_rd8
        ld      (md_src), hl
        ld      l, a
        ld      h, d
        ret
md_rd8:
        ld      a, h
        rlca
        rlca
        rlca
        and     7
        add     a, PG_HZMAP
        NREGA   56h
        push    hl
        ld      a, h
        and     1Fh
        or      0C0h
        ld      h, a
        ld      a, (hl)
        pop     hl
        inc     hl
        ret

; ---------------------------------------------------------------------------
; tile_no: HL = map word -> HL = tile number (0 = empty), adding new (code, palette)
tile_no:
        ld      a, h
        and     1Fh
        or      l
        jr      nz, tn_1
        ld      hl, 0
        ret
tn_1:
        ld      a, l                    ; palette = (w >> 6) & 7Fh
        rlca
        rlca
        and     3
        ld      c, a
        ld      a, h
        add     a, a
        add     a, a
        or      c
        and     7Fh
        ld      (tn_pal), a
        ld      a, h
        and     1Fh
        ld      h, a
        ld      (tn_code), hl
        rrca
        rrca
        rrca
        rrca
        and     1
        add     a, PG_CODES
        NREGA   56h
        ld      a, h
        and     0Fh
        ld      h, a
        add     hl, hl
        ld      a, h
        or      0C0h
        ld      h, a
        ld      (tn_ct), hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
tn_l:
        ld      a, d
        or      e
        jr      z, tn_new
        call    tl_addr
        inc     hl
        inc     hl
        ld      a, (tn_pal)
        cp      (hl)
        jr      z, tn_found
        inc     hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        jr      tn_l
tn_found:
        ex      de, hl
        ret
tn_new:
        ld      hl, (hz_nt)
        inc     hl
        ld      (hz_nt), hl
        ex      de, hl                  ; DE = new tile
        call    tl_addr
        ld      bc, (tn_code)
        ld      (hl), c
        inc     hl
        ld      (hl), b
        inc     hl
        ld      a, (tn_pal)
        ld      (hl), a
        inc     hl
        push    de
        push    hl
        ld      hl, (tn_ct)
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        pop     hl
        ld      (hl), e                 ; next = old head
        inc     hl
        ld      (hl), d
        pop     de
        ld      hl, (tn_ct)
        ld      (hl), e
        inc     hl
        ld      (hl), d
        ex      de, hl
        ret
tl_addr:                                ; HL = TL_BASE + DE * 5 (DE kept)
        ld      h, d
        ld      l, e
        add     hl, hl
        add     hl, hl
        add     hl, de
        ld      a, h
        add     a, TL_BASE SHR 8
        ld      h, a
        ret

; ---------------------------------------------------------------------------
; tile_out: tile DE's 64 pixels (column-major) to the block at hz_wp:hz_wa
tile_out:
        call    tl_addr
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      a, (hl)
        ld      (to_pal), a
        ex      de, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl                  ; code * 8
        ld      a, h
        rlca
        rlca
        rlca
        and     7
        ld      c, a                    ; page within a plane
        ld      a, h
        and     1Fh
        or      0C0h
        ld      h, a
        ld      de, to_tb
        ld      b, PG_PLANE
to_pl:
        ld      a, b
        add     a, c
        NREGA   56h
        push    hl
        push    bc
        ld      bc, 8
        ldir
        pop     bc
        pop     hl
        ld      a, b
        add     a, 8
        ld      b, a
        cp      PG_PLANE+24
        jr      nz, to_pl
        ; palette entry base = palette * 8
        ld      a, (to_pal)
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      (to_pb), hl
        ld      a, 80h
        ld      (to_mask), a
to_x:
        ld      ix, to_tb
        ld      b, 8
to_y:
        push    bc
        ld      a, (to_mask)
        ld      c, a
        ld      e, 0
        ld      a, (ix+0)
        and     c
        jr      z, to_b1
        inc     e
to_b1:
        ld      a, (ix+8)
        and     c
        jr      z, to_b2
        set     1, e
to_b2:
        ld      a, (ix+16)
        and     c
        jr      z, to_b3
        set     2, e
to_b3:
        ld      a, e
        or      a
        jr      z, to_put
        call    hz_colour
to_put:
        ld      hl, (hz_wa)
        ld      (hl), a
        inc     hl
        ld      a, h
        or      l
        jr      nz, to_nw
        ld      a, (hz_wp)
        inc     a
        ld      (hz_wp), a
        NREGA   57h
        ld      hl, 0E000h
to_nw:
        ld      (hz_wa), hl
        inc     ix
        pop     bc
        djnz    to_y
        ld      a, (to_mask)
        srl     a
        ld      (to_mask), a
        jr      nz, to_x
        ret

; hz_colour: E = pixel 1-7 -> A = Layer 2 index (128 + the stage's colour number)
hz_colour:
        ld      d, 0
        ld      hl, (to_pb)
        add     hl, de
        push    hl
        ld      de, WS_CMAP
        add     hl, de
        ld      a, (hl)
        pop     de
        or      a
        ret     nz
        push    hl                      ; map slot
        ex      de, hl
        add     hl, hl
        ld      de, WS_SPAL
        add     hl, de
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a                    ; System 16 colour word
        push    ix
        ld      ix, hc_rgb
        call    nreg9_ix
        pop     ix
        ld      a, (hc_rgb)             ; key = byte 0 * 2 + byte 1
        ld      l, a
        ld      h, 0
        add     hl, hl
        ld      a, (hc_rgb+1)
        or      l
        ld      l, a
        ld      de, WS_COLT
        add     hl, de
        ld      a, (hl)
        or      a
        jr      nz, hc_have
        ld      a, (hz_nc)              ; new colour: number min(count, 126)
        cp      127
        jr      nc, hc_full
        push    hl
        ld      l, a
        ld      h, 0
        add     hl, hl
        ld      de, WS_PALOUT
        add     hl, de
        ld      de, (hc_rgb)
        ld      (hl), e
        inc     hl
        ld      (hl), d
        pop     hl
        ld      a, (hz_nc)
        jr      hc_set
hc_full:
        ld      a, 126
hc_set:
        inc     a
        ld      (hl), a
        ld      hl, hz_nc
        inc     (hl)
        jr      nz, hc_have
        dec     (hl)
hc_have:
        add     a, 127                  ; 128 + number
        pop     hl
        ld      (hl), a
        ret

; hz_font: the arcade's font in the directory page: which of ASCII 32..95 it has (80h),
; its two text palettes' colours 1-7 (C0h), 1-bit glyphs (100h, 8 column bytes,
; bit 0 = top row) and glyph pixels 0-7 (1000h, 64 bytes, column-major)
hz_font:
        NREG    50h, PG_WS
        ld      c, 0
hf_k:
        ld      a, c
        add     a, 32
        call    hf_code
        jp      c, hf_n
        ld      l, a                    ; its rows in each plane
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      a, h
        or      0C0h
        ld      h, a
        ld      de, hf_row
        ld      b, PG_PLANE
hf_p:
        ld      a, b
        NREGA   56h
        push    hl
        push    bc
        ld      bc, 8
        ldir
        pop     bc
        pop     hl
        ld      a, b
        add     a, 8
        ld      b, a
        cp      PG_PLANE+24
        jr      nz, hf_p
        NREG    57h, PG_DIR
        ld      a, c                    ; flag
        add     a, 80h
        ld      l, a
        ld      h, 0E0h
        ld      (hl), 1
        ld      l, c                    ; 1-bit glyph at 100h + k * 8
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, 0E100h
        add     hl, de
        ld      (hf_g), hl
        ld      l, c                    ; pixels at 1000h + k * 64
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, 0F000h
        add     hl, de
        ld      (hf_px), hl
        ld      b, 80h                  ; column x: bit 7 - x of each row
hf_x:
        ld      ix, hf_row
        ld      hl, (hf_px)
        ld      e, 0                    ; 1-bit column
        ld      d, 1                    ; its bit for row y
hf_y:
        push    de
        ld      e, 0
        ld      a, (ix+0)
        and     b
        jr      z, hf_1
        inc     e
hf_1:
        ld      a, (ix+8)
        and     b
        jr      z, hf_2
        set     1, e
hf_2:
        ld      a, (ix+16)
        and     b
        jr      z, hf_3
        set     2, e
hf_3:
        ld      (hl), e
        inc     hl
        ld      a, e
        pop     de
        or      a
        jr      z, hf_4
        ld      a, e
        or      d
        ld      e, a
hf_4:
        inc     ix
        sla     d
        jr      nc, hf_y
        ld      (hf_px), hl
        ld      hl, (hf_g)
        ld      (hl), e
        inc     hl
        ld      (hf_g), hl
        srl     b
        jr      nc, hf_x
hf_n:
        inc     c
        ld      a, c
        cp      64
        jp      nz, hf_k
        ; the two text palettes (raw words saved by hz_prep)
        NREG    57h, PG_DIR
        ld      hl, WS_HUDPAL
        ld      ix, 0E0C0h
        ld      b, 14
hf_pal:
        push    bc
        ld      d, (hl)                 ; big-endian word
        inc     hl
        ld      e, (hl)
        inc     hl
        push    hl
        ex      de, hl
        call    nreg9_ix
        pop     hl
        pop     bc
        djnz    hf_pal
        ret
; hf_code: A = ASCII -> A = its text tile, carry if the font has none
hf_code:
        cp      '-'
        ret     z
        cp      '.'
        jr      nz, hfc_1
        ld      a, 5Bh
        or      a
        ret
hfc_1:
        cp      '0'
        jr      c, hfc_no
        cp      '9'+1
        ccf
        ret     nc
        cp      'A'
        jr      c, hfc_no
        cp      'Z'+1
        ccf
        ret
hfc_no:
        scf
        ret
hf_row      DS  24
hf_g        DW  0
hf_px       DW  0

hz_magic    DB  "NRHZ"
hz_stage    DB  0
hz_fidx     DB  0
hz_np       DB  0
hz_nt       DW  0
hz_nc       DB  0
cv_toff     DW  0
hz_mend     DW  0
hz_wp       DB  0
hz_wa       DW  0
hb_left     DB  0
hb_pg       DB  0
hk_o        DW  0
hp_a        DW  0
hp_d        DW  0
hp_i        DB  0
sp_blk      DB  0
sp_src      DW  0
md_h        DB  0
md_np       DB  0
md_base     DW  0
md_src      DW  0
md_pg       DB  0
md_j        DB  0
md_x        DB  0
md_v        DW  0
md_n        DW  0
tn_pal      DB  0
tn_code     DW  0
tn_ct       DW  0
to_pal      DB  0
to_pb       DW  0
to_mask     DB  0
to_tb       DS  24
hc_rgb      DS  2
hz_par      DS  150
