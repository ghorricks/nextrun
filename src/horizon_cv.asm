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
PG_HUD      EQU 100                 ; the HUD pages (2), built by hz_hud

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
        add     a, SCN_PAGES+1
        ld      (0E060h), a
        ld      a, SND_PAGES
        ld      (0E061h), a
        ld      a, SCN_PAGES+1
        ld      (0E063h), a
        ld      a, PG_SCN+1             ; 2000h-3FFFh first: the start line sprites (2B70h)
        ld      (hb_pg), a
        call    out_write_p
        jp      c, hb_fail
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
        ; the arcade's HUD (as pack.hud_pages): directory 64h, file index after the sound
        call    hz_hud
        NREG    57h, PG_DIR
        ld      a, (0E060h)
        add     a, SND_PAGES
        ld      (0E064h), a
        ld      a, 2
        ld      (0E065h), a
        ld      a, PG_HUD
        ld      (hb_pg), a
        call    out_write_p
        jp      c, hb_fail
        ld      a, PG_HUD+1
        ld      (hb_pg), a
        call    out_write_p
        jp      c, hb_fail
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
        call    spr_build               ; the roadside scenery graphics (NEXTRUN.SPR)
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

; hz_hud: pages PG_HUD-PG_HUD+1: text tiles 0-511's three planes (1000h each), the 8
; text palettes as NextReg 44h pairs (3000h), CPU 0 8C04h (80h bytes, 3080h) and
; BC3Eh (C0h bytes, 3100h), 9C0Ch (80h bytes, 31C0h)
hz_hud:
        ld      c, 0                    ; plane p: page PG_PLANE + 8p, its first 1000h
hh_pl:
        ld      a, c
        add     a, a
        add     a, a
        add     a, a
        add     a, PG_PLANE
        NREGA   56h
        ld      a, c                    ; to PG_HUD + p / 2, E000h + (p & 1) * 1000h
        srl     a
        add     a, PG_HUD
        NREGA   57h
        ld      a, c
        and     1
        add     a, a
        add     a, a
        add     a, a
        add     a, a
        add     a, 0E0h
        ld      d, a
        ld      e, 0
        ld      hl, 0C000h
        push    bc
        ld      bc, 1000h
        ldir
        pop     bc
        inc     c
        ld      a, c
        cp      3
        jr      nz, hh_pl
        ; palettes: 64 big-endian words from CPU 0 16ED8h
        ld      hl, 6ED8h
        ld      ix, hh_buf
        ld      b, 64
hh_pw:
        push    bc
        push    hl
        ld      a, 1
        call    c16                     ; HL = the colour word
        call    nreg9_ix
        pop     hl
        inc     hl
        inc     hl
        pop     bc
        djnz    hh_pw
        ld      hl, 8C04h               ; the mini map table
        ld      de, hh_buf+80h
        ld      b, 80h
        call    hh_cp
        ld      hl, 0BC3Eh              ; the label blocks
        ld      b, 0C0h
        call    hh_cp
        ld      hl, 9C0Ch               ; the bonus texts
        ld      b, 80h
        call    hh_cp
        NREG    57h, PG_HUD+1
        ld      hl, hh_buf
        ld      de, 0F000h
        ld      bc, 240h
        ldir
        ret
hh_cp:                                  ; B bytes from CPU 0 0:HL to DE
        xor     a
        call    c8
        ld      (de), a
        inc     de
        inc     hl
        djnz    hh_cp
        ret
hh_buf      DS  240h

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

; ---------------------------------------------------------------------------
; spr_build: the roadside scenery graphics -> NEXTRUN.SPR (as sprites.spr_file).
; The sprite types the 15 stages' scenery lists use (CPU 0's tables, PG_SCN), then
; for each sprite ROM half: its 4 files whole into SP_FILE0.., and the four smaller
; frames of every used type that live in that half decoded into 4-bit 16x16
; patterns (SP_OUT..), with an index page (SP_IDX). Errors: no file (no graphics).
spr_build:
        call    map_std
        ld      hl, s_sprg
        call    message
        ; clear the output and index pages
        ld      a, SP_OUT
        ld      b, SP_OUTN+1            ; (SP_IDX follows SP_OUT's pages)
sb_clr:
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
        djnz    sb_clr
        ld      a, LOGO_PG              ; and the logo's pages
        ld      b, 3
sb_lc:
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
        djnz    sb_lc
        call    sp_used
        call    smk_list
        ld      hl, 0
        ld      (sp_pat), hl
        ld      hl, LOGO_PAT0
        ld      (sp_lpat), hl
        ld      ix, fn_zip
        call    f_open_r
        ret     c
        ld      (zfh), a
        xor     a
        ld      (sp_half), a
sb_half:
        call    map_std
        ld      a, (sp_half)
        add     a, 5
        ld      (zp_pass), a
        xor     a
        ld      (zp_found), a
        call    zip_pass
        ld      a, (zp_found)
        cp      0Fh                     ; its 4 files
        jp      nz, sb_zfail
        call    sp_frames
        NREG    56h, HUD_PAGE           ; and the traffic pictures (HUD page: trafcv.asm)
        call    HUD_ENTRY+15
        ld      hl, sp_half
        inc     (hl)
        ld      a, (hl)
        cp      2
        jr      nz, sb_half
        call    map_std
        ld      a, (zfh)
        call    f_close
        ; NEXTRUN.SPR: header, index page, pattern pages
        ld      hl, (sp_pat)
        ld      de, 63
        add     hl, de
        add     hl, hl
        add     hl, hl
        ld      a, h                    ; (n + 63) / 64
        ld      (sp_hdr+6), a
        ld      (sp_npg), a
        ld      a, (dfh)
        ld      (sp_dfh), a
        ld      hl, (sp_lpat)           ; the logo's pages: (n - LOGO_PAT0 + 63) / 64
        ld      de, 63-LOGO_PAT0
        add     hl, de
        add     hl, hl
        add     hl, hl
        ld      a, h
        ld      (sp_hdr+8), a
        ld      ix, fn_spr
        ld      b, 0Eh                  ; write, create or truncate
        ld      a, '*'
        rst     8
        DB      F_OPEN
        ret     c
        ld      (dfh), a
        ld      ix, sp_hdr
        ld      bc, 16
        rst     8
        DB      F_WRITE
        jr      c, sb_wfail
        ld      a, SP_IDX
        call    out_write_p
        jr      c, sb_wfail
        ld      a, SP_OUT
        ld      (sp_wpg), a
sb_w:
        ld      a, (sp_npg)
        ld      b, a
        ld      a, (sp_wpg)
        sub     SP_OUT
        cp      b
        jr      nc, sb_wd
        ld      a, (sp_wpg)
        call    out_write_p
        jr      c, sb_wfail
        ld      hl, sp_wpg
        inc     (hl)
        jr      sb_w
sb_wd:
        ld      a, (sp_hdr+7)           ; the traffic: its index page, its patterns
        or      a
        jr      z, sb_wt
        ld      b, a
        inc     b
        ld      a, 172                  ; (trafcv.asm TC_IDX)
sb_tw:
        push    bc
        push    af
        call    out_write_p
        pop     bc
        ld      a, b
        pop     bc
        jr      c, sb_wfail
        inc     a
        djnz    sb_tw
sb_wt:
        ld      a, (sp_hdr+8)           ; the title logo's pages
        or      a
        jr      z, sb_wl
        ld      b, a
        ld      a, LOGO_PG
sb_lw:
        push    bc
        push    af
        call    out_write_p
        pop     bc
        ld      a, b
        pop     bc
        jr      c, sb_wfail
        inc     a
        djnz    sb_lw
sb_wl:
        call    map_std
        ld      a, (dfh)
        call    f_close
        ld      a, (sp_dfh)
        ld      (dfh), a
        or      a
        ret
sb_wfail:
        call    map_std
        ld      a, (dfh)
        call    f_close
        ld      a, (sp_dfh)
        ld      (dfh), a
        scf
        ret
sb_zfail:
        call    map_std
        ld      a, (zfh)
        call    f_close
        scf
        ret

; sp_used: sp_map bit t = sprite type t is in some stage's scenery
sp_used:
        ld      hl, sp_map
        ld      de, sp_map+1
        ld      bc, 31
        ld      (hl), 0
        ldir
        xor     a
        ld      (sp_i), a
su_st:
        ld      a, (sp_i)
        cp      15                      ; then the split section's list (1DFA4h + 8: the
        jr      nz, su_stg              ; checkpoint sign)
        ld      hl, 0DFACh
        ld      a, 1
        jr      su_lst
su_stg:
        ld      e, a
        ld      d, 0
        ld      hl, SCN_SID
        add     hl, de
        ld      l, (hl)
        ld      h, 0
        add     hl, hl
        add     hl, hl
        ld      de, 0E528h
        add     hl, de
        xor     a
        call    c32                     ; the stage's entry
        ld      de, 32
        add     hl, de
        adc     a, 0
su_lst:
        call    c32                     ; its scenery list
        ld      (sp_a), hl
        ld      (sp_a+2), a
        ld      hl, 0
        ld      (sp_prev), hl
        ld      (sp_n), hl
su_pt:
        ld      hl, (sp_n)
        ld      de, 300
        or      a
        sbc     hl, de
        jp      nc, su_next
        ld      hl, (sp_a)
        ld      a, (sp_a+2)
        call    c16                     ; position
        ld      a, h
        and     l
        inc     a
        jp      z, su_next              ; FFFFh
        ld      de, (sp_prev)
        push    hl
        or      a
        sbc     hl, de
        pop     hl
        jp      c, su_next              ; before the last: the end
        ld      (sp_prev), hl
        ld      hl, (sp_a)
        ld      a, (sp_a+2)
        ld      de, 3
        add     hl, de
        adc     a, 0
        call    c8                      ; pattern
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        ld      de, 0A43Ch
        add     hl, de
        ld      a, 1
        adc     a, 0                    ; 1A43Ch + pattern * 4
        call    c32                     ; the pattern's table
        ld      (sp_tt), hl
        ld      (sp_tt+2), a
        inc     hl
        inc     hl
        call    c16                     ; reload: (entries - 1) * 8
        srl     h
        rr      l
        srl     h
        rr      l
        srl     h
        rr      l
        inc     hl
        ld      (sp_cnt), hl
        ld      hl, (sp_tt)
        ld      a, (sp_tt+2)
        ld      de, 9                   ; first entry + 5: its type
        add     hl, de
        adc     a, 0
su_ty:
        push    af
        push    hl
        call    c8
        ld      c, a                    ; set bit c
        srl     a
        srl     a
        srl     a
        ld      e, a
        ld      d, 0
        ld      hl, sp_map
        add     hl, de
        ld      a, c
        and     7
        ld      b, a
        ld      a, 1
        jr      z, su_b0
su_sh:
        add     a, a
        djnz    su_sh
su_b0:
        or      (hl)
        ld      (hl), a
        pop     hl
        pop     af
        ld      de, 8
        add     hl, de
        adc     a, 0
        ld      de, (sp_cnt)
        dec     de
        ld      (sp_cnt), de
        push    af
        ld      a, d
        or      e
        jr      z, su_tyd
        pop     af
        jr      su_ty
su_tyd:
        pop     af
        ld      hl, (sp_a)
        ld      a, (sp_a+2)
        ld      de, 4
        add     hl, de
        adc     a, 0
        ld      (sp_a), hl
        ld      (sp_a+2), a
        ld      hl, (sp_n)
        inc     hl
        ld      (sp_n), hl
        jp      su_pt
su_next:
        ld      hl, sp_i
        inc     (hl)
        ld      a, (hl)
        cp      16
        jp      nz, su_st
        ; the start line sprites (2B70h: 68 entries of 16 bytes, init_startline_sprites):
        ; their types (+4, a word: type * 4)
        ld      hl, 2B70h+4
        ld      b, 68
su_sl:
        push    bc
        push    hl
        xor     a
        call    c16
        srl     h
        rr      l
        srl     h
        rr      l
        ld      a, l
        call    su_set
        pop     hl
        ld      de, 16
        add     hl, de
        pop     bc
        djnz    su_sl
        ret
su_set:                                 ; sp_map bit A
        ld      c, a
        srl     a
        srl     a
        srl     a
        ld      e, a
        ld      d, 0
        ld      hl, sp_map
        add     hl, de
        ld      a, c
        and     7
        ld      b, a
        ld      a, 1
        jr      z, ss_b0
ss_sh:
        add     a, a
        djnz    ss_sh
ss_b0:
        or      (hl)
        ld      (hl), a
        ret

; sp_frames: every used type's frames 1-4 that are in this half (sp_half)
sp_frames:
        xor     a
        ld      (sp_t), a
sf_t:
        ld      a, (sp_t)
        ld      c, a
        srl     a
        srl     a
        srl     a
        ld      e, a
        ld      d, 0
        ld      hl, sp_map
        add     hl, de
        ld      a, c
        and     7
        ld      b, a
        ld      a, (hl)
        jr      z, sf_b0
sf_sh:
        rrca
        djnz    sf_sh
sf_b0:
        rra
        jr      nc, sf_nt
        ld      a, (sp_t)
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        ld      de, 1ED2h
        add     hl, de
        ld      a, 1                    ; 11ED2h + t * 4
        call    c32                     ; the type's frame table
        ld      (sp_ft), hl
        ld      (sp_ft+2), a
        ld      a, 1
        ld      (sp_k), a
sf_k:
        ld      a, (sp_k)
        ld      b, a
        ld      hl, (sp_ft)
        ld      a, (sp_ft+2)
        ld      de, 10
sf_10:
        add     hl, de
        adc     a, 0
        djnz    sf_10
        ld      (sp_F), hl
        ld      (sp_F+2), a
        ld      a, (sp_k)
        dec     a
        call    z, sf_big               ; frame 1: maybe the biggest frame instead
        ld      hl, (sp_F)
        ld      a, (sp_F+2)
        ld      de, 7
        add     hl, de
        adc     a, 0
        call    c8                      ; bank
        ld      (sp_bank), a
        rrca
        and     1
        ld      hl, sp_half
        cp      (hl)
        call    z, sp_decode
        ld      hl, sp_k
        inc     (hl)
        ld      a, (hl)
        cp      5
        jr      nz, sf_k
sf_nt:
        ld      hl, sp_t
        inc     (hl)
        jp      nz, sf_t
        ; then the smoke frames of this half (type 0F0h + u, frame 1)
        xor     a
        ld      (smk_u), a
sm_u:
        ld      a, (smk_n)
        ld      b, a
        ld      a, (smk_u)
        cp      b
        jp      nc, lg_frames
        ld      l, a
        ld      h, 0
        ld      e, l
        ld      d, h
        add     hl, hl
        add     hl, de                  ; u * 3
        ld      de, smk_tab
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      a, (hl)
        ld      (sp_F), de
        ld      (sp_F+2), a
        ld      (sp_ft), de
        ld      (sp_ft+2), a
        ex      de, hl
        ld      de, 7
        add     hl, de
        adc     a, 0
        call    c8                      ; bank
        ld      (sp_bank), a
        rrca
        and     1
        ld      hl, sp_half
        cp      (hl)
        jr      nz, sm_n
        ld      a, (smk_u)
        add     a, 0F0h
        ld      (sp_t), a
        ld      a, 1
        ld      (sp_k), a
        call    sp_decode
sm_n:
        ld      hl, smk_u
        inc     (hl)
        jr      sm_u

; lg_frames: the title logo's pictures of this half (type 0D0h + u, frame 1), numbered
; from LOGO_PAT0 (pages 216+) with no size limit but their 3 pages
lg_frames:
        ld      hl, (sp_pat)
        ld      (sp_pat0), hl
        ld      hl, (sp_lpat)
        ld      (sp_pat), hl
        ld      a, 1
        ld      (sp_logo), a
        xor     a
        ld      (lg_u), a
lg_ul:
        ld      a, (lg_u)
        cp      LOGO_NF
        jr      nc, lg_done
        add     a, a
        ld      l, a
        ld      h, 0
        ld      de, lg_tab
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      a, 1                    ; all at 1xxxxh
        ld      (sp_F), de
        ld      (sp_F+2), a
        ld      (sp_ft), de
        ld      (sp_ft+2), a
        ex      de, hl
        ld      de, 7
        add     hl, de
        adc     a, 0
        call    c8                      ; bank
        ld      (sp_bank), a
        rrca
        and     1
        ld      hl, sp_half
        cp      (hl)
        jr      nz, lg_n
        ld      a, (lg_u)
        add     a, 0D0h
        ld      (sp_t), a
        ld      a, 1
        ld      (sp_k), a
        call    sp_decode
lg_n:
        ld      hl, lg_u
        inc     (hl)
        jr      lg_ul
lg_done:
        ld      hl, (sp_pat)
        ld      (sp_lpat), hl
        ld      hl, (sp_pat0)
        ld      (sp_pat), hl
        xor     a
        ld      (sp_logo), a
        ret
; bg, car, bird 1, bird 2, base, text, palm 1-3 (CPU 0 1xxxxh)
lg_tab      DW  1162h, 128Eh, 12C0h, 12F2h, 125Ch, 1194h, 11C6h, 11F8h, 122Ah
lg_u        DB  0
sp_logo     DB  0
sp_pat0     DW  0
sp_lpat     DW  LOGO_PAT0

; smk_list: the smoke kinds' animations (as sprites.smoke_frames): their frames, once
; each, in smk_tab; kind i's 8 frames at index (0E0h + i) * 32 + f * 4: u | flags << 6,
; z, palette, x / y
smk_list:
        xor     a
        ld      (smk_n), a
        ld      (smk_i), a
sl_i:
        ld      a, (smk_i)
        ld      e, a
        ld      d, 0
        ld      hl, smk_kinds
        add     hl, de
        ld      a, (hl)
        add     a, a
        add     a, a
        ld      l, a
        ld      h, 0
        ld      de, 0ACC6h
        add     hl, de
        xor     a
        call    c32                     ; the kind's animation table
        ld      (smk_a), hl
        ld      (smk_a+2), a
        xor     a
        ld      (smk_f), a
sl_f:
        ld      a, (smk_f)
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, (smk_a)
        ld      a, (smk_a+2)
        add     hl, de
        adc     a, 0
        ld      (smk_e), hl
        ld      (smk_e+2), a
        call    c32                     ; the frame
        ld      (smk_fa), hl
        ld      (smk_fa+2), a
        ld      ix, smk_tab             ; seen before?
        ld      b, 0
sl_fd:
        ld      a, (smk_n)
        cp      b
        jr      z, sl_add
        ld      a, (ix+0)
        cp      l
        jr      nz, sl_fn
        ld      a, (ix+1)
        cp      h
        jr      nz, sl_fn
        ld      a, (smk_fa+2)
        cp      (ix+2)
        jr      z, sl_got
sl_fn:
        inc     ix
        inc     ix
        inc     ix
        inc     b
        jr      sl_fd
sl_add:
        ld      (ix+0), l
        ld      (ix+1), h
        ld      a, (smk_fa+2)
        ld      (ix+2), a
        ld      hl, smk_n
        inc     (hl)
sl_got:
        ld      a, b
        ld      (smk_v), a              ; u
        ld      hl, (smk_e)             ; flags (+7): bits 0-1 -> 6-7
        ld      a, (smk_e+2)
        ld      de, 7
        add     hl, de
        adc     a, 0
        call    c8
        and     3
        rrca
        rrca
        ld      hl, smk_v
        or      (hl)
        ld      (smk_v), a
        ld      a, (smk_i)              ; destination: SP_IDX 1C00h + i * 32 + f * 4
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      a, (smk_f)
        add     a, e                    ; i * 8 + f
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        ld      de, 0FC00h
        add     hl, de
        push    hl
        ld      hl, (smk_e)             ; z (+4), palette (+5), x / y (+6)
        ld      a, (smk_e+2)
        ld      de, 4
        add     hl, de
        adc     a, 0
        ld      b, a
        call    c8
        ld      (smk_v+1), a
        inc     hl
        ld      a, b
        call    c8
        ld      (smk_v+2), a
        inc     hl
        ld      a, b
        call    c8
        ld      (smk_v+3), a
        NREG    57h, SP_IDX
        pop     de
        ld      hl, smk_v
        ld      bc, 4
        ldir
        ld      hl, smk_f
        inc     (hl)
        ld      a, (hl)
        cp      8
        jp      nz, sl_f
        ld      hl, smk_i
        inc     (hl)
        ld      a, (hl)
        cp      8
        jp      nz, sl_i
        ret
smk_kinds   DB  0, 2, 5, 6, 7, 8, 9, 10
smk_n       DB  0
smk_i       DB  0
smk_f       DB  0
smk_u       DB  0
smk_a       DS  3
smk_e       DS  3
smk_fa      DS  3
smk_v       DS  4
smk_tab     DS  48

; sf_big: types whose second frame is not about half the biggest (rows h0, h1: unless
; h0 <= 4 * h1 <= 3 * h0) are other pictures, not sizes: frame 1 is the biggest frame
sf_big:
        ld      hl, (sp_ft)
        ld      a, (sp_ft+2)
        ld      de, 3
        add     hl, de
        adc     a, 0
        call    c8
        ld      (sp_hb0), a             ; h0
        ld      hl, (sp_ft)
        ld      a, (sp_ft+2)
        ld      de, 13
        add     hl, de
        adc     a, 0
        call    c8                      ; h1
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl                  ; 4 * h1
        ld      a, (sp_hb0)
        ld      e, a
        ld      d, 0
        push    hl
        or      a
        sbc     hl, de
        pop     hl
        jr      c, sb_use               ; 4 * h1 < h0
        ex      de, hl                  ; DE = 4 * h1, HL = h0
        ld      b, h
        ld      c, l
        add     hl, hl
        add     hl, bc                  ; 3 * h0
        or      a
        sbc     hl, de
        ret     nc                      ; 4 * h1 <= 3 * h0: sizes that halve
sb_use:
        ld      hl, (sp_ft)
        ld      (sp_F), hl
        ld      a, (sp_ft+2)
        ld      (sp_F+2), a
        ret

; sp_decode: frame at sp_F -> patterns at sp_pat, index entry
sp_decode:
        ld      hl, (sp_F)
        ld      a, (sp_F+2)
        inc     hl
        inc     hl
        inc     hl
        call    c8
        ld      (sp_h), a
        ld      hl, (sp_F)
        ld      a, (sp_F+2)
        ld      de, 5
        add     hl, de
        adc     a, 0
        call    c8
        ld      (sp_pitch), a
        ld      hl, (sp_F)
        ld      a, (sp_F+2)
        ld      de, 8
        add     hl, de
        adc     a, 0
        call    c16
        ld      (sp_W), hl              ; word address in the half: (bank & 1) << 16 | offset
        ld      a, (sp_bank)
        and     1
        ld      (sp_W+2), a
        ; widths: the longest row in words (end marker, at most 64)
        xor     a
        ld      (sp_nw), a
        call    sp_rows0
pd_wr:
        call    sp_wcount
        ld      hl, sp_nw
        cp      (hl)
        jr      c, pd_wn
        ld      (hl), a
pd_wn:
        call    sp_rownext
        jr      nz, pd_wr
        ; tw = (words + 1) / 2, th = (h + 16) / 16
        ld      a, (sp_nw)
        inc     a
        srl     a
        ld      (sp_tw), a
        ld      a, (sp_h)
        ld      l, a
        ld      h, 0
        ld      de, 16
        add     hl, de
        srl     h
        rr      l
        srl     l
        srl     l
        srl     l
        ld      a, l
        ld      (sp_th), a
        ; room?
        ld      a, (sp_tw)
        ld      e, a
        ld      a, (sp_th)
        ld      b, a
        ld      d, 0
        ld      hl, 0
pd_tt:
        add     hl, de
        djnz    pd_tt
        ld      (sp_tn), hl
        ld      a, (sp_logo)            ; the logo: anything that fits its pages
        or      a
        jr      z, pd_room
        ld      de, (sp_pat)
        add     hl, de
        ld      de, LOGO_PAT0+LOGO_N+1
        or      a
        sbc     hl, de
        ret     nc
        jr      pd_ok
pd_room:
        ld      a, h                    ; more than 32 tiles: left out (the game can't show
        or      a                       ; it: its pattern half is 32)
        ret     nz
        ld      a, l
        cp      33
        ret     nc
        ld      de, (sp_pat)
        add     hl, de
        ld      de, SP_OUTN*64+1
        or      a
        sbc     hl, de
        ret     nc                      ; no room: left out
pd_ok:
        ld      a, (sp_k)               ; frame 1 also keeps the biggest frame's rows (SIZE1:
        dec     a                       ; the game sizes types whose frames do not halve by it)
        jr      z, sd_h0y
        xor     a                       ; (other frames: 0)
        jr      sd_h0n
sd_h0y:
        ld      hl, (sp_ft)
        ld      a, (sp_ft+2)
        ld      de, 3
        add     hl, de
        adc     a, 0
        call    c8
        inc     a
sd_h0n:
        ld      (sp_h0), a
        ; index: t * 32 + (k - 1) * 8: first, tw, th, width, rows, (frame 1) SIZE1 rows
        NREG    57h, SP_IDX
        ld      a, (sp_t)
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      a, (sp_k)
        dec     a
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0E0h
        add     hl, de
        ld      de, (sp_pat)
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      a, (sp_tw)
        ld      (hl), a
        inc     hl
        ld      a, (sp_th)
        ld      (hl), a
        inc     hl
        ld      a, (sp_nw)
        add     a, a
        add     a, a
        add     a, a
        ld      (hl), a
        inc     hl
        ld      a, (sp_h)
        inc     a
        ld      (hl), a
        inc     hl
        ld      a, (sp_h0)
        ld      (hl), a
        ; L0 = first * 128
        ld      hl, (sp_pat)
        xor     a
        srl     h
        rr      l
        rra
        ld      (sp_L0), a              ; (L0 bits 0-7)
        ld      (sp_L0+1), hl           ; bits 8-23
        ld      hl, (sp_pat)
        ld      de, (sp_tn)
        add     hl, de
        ld      (sp_pat), hl
        ; pixels, row by row
        xor     a
        ld      (sp_r), a
        call    sp_rows0
pd_row:
        ; rowL = L0 + (r >> 4) * tw * 128 + (r & 15) * 8
        ld      a, (sp_r)
        rrca
        rrca
        rrca
        rrca
        and     0Fh
        ld      b, a
        ld      a, (sp_tw)
        ld      e, a
        ld      d, 0
        ld      hl, 0
        inc     b
        jr      pd_ty1
pd_ty:
        add     hl, de
pd_ty1:
        djnz    pd_ty                   ; HL = tiles above * tw
        ; * 128 -> A:H:L (24 bits) ... as (HL << 7)
        xor     a
        srl     h
        rr      l
        rra                             ; H:L:A = HL >> 1 ... = (HL << 7) >> 8
        ld      c, a                    ; bits 0-7
        ld      a, h
        ld      h, l
        ld      l, c                    ; now A:H:L = HL << 7 (A bits 16-23)
        ld      b, a
        ld      a, (sp_r)
        and     0Fh
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        add     hl, de
        ld      a, b
        adc     a, 0
        ld      b, a
        ld      de, (sp_L0)
        add     hl, de
        ld      a, (sp_L0+2)
        adc     a, b
        ld      (sp_rL), hl
        ld      (sp_rL+2), a
        ; the words of this row
        ld      hl, (sp_ra)
        ld      a, (sp_ra+2)
        ld      (sp_wa), hl
        ld      (sp_wa+2), a
        xor     a
        ld      (sp_j), a
pd_word:
        ; L = rowL + (j >> 1) * 128 + (j & 1) * 4
        ld      a, (sp_j)
        ld      e, 0
        srl     a                       ; j >> 1, carry = j & 1
        jr      nc, pd_j0
        ld      e, 4
pd_j0:
        ld      h, a
        ld      l, 0
        srl     h
        rr      l                       ; HL = (j >> 1) * 128
        ld      d, 0
        add     hl, de
        ld      de, (sp_rL)
        add     hl, de
        ld      a, (sp_rL+2)
        adc     a, 0
        ld      (sp_L), hl
        ld      (sp_L+2), a
        ; bytes 3, 2, 1, 0 of the word: pixels left to right
        ld      c, 3
pd_byte:
        push    bc
        call    sp_fbyte                ; A = lane C's byte of word sp_wa
        ld      (sp_lb), a
        ; 15 -> 0 in each half
        ld      b, a
        and     0F0h
        cp      0F0h
        ld      a, b
        jr      nz, pd_h
        and     0Fh
pd_h:
        ld      b, a
        and     0Fh
        cp      0Fh
        ld      a, b
        jr      nz, pd_l
        and     0F0h
pd_l:
        call    sp_put                  ; at sp_L, then sp_L + 1
        pop     bc
        dec     c
        jp      p, pd_byte
        ; end of the row? (byte 0's high nibble 15) or 64 words
        ld      a, (sp_lb)
        and     0F0h
        cp      0F0h
        jr      z, pd_rowd
        ld      hl, sp_j
        inc     (hl)
        ld      a, (hl)
        cp      64
        jr      z, pd_rowd
        ld      hl, (sp_wa)
        ld      a, (sp_wa+2)
        inc     hl
        ld      b, a
        ld      a, h
        or      l
        ld      a, b
        jr      nz, pd_wi
        inc     a
pd_wi:
        and     1
        ld      (sp_wa), hl
        ld      (sp_wa+2), a
        jp      pd_word
pd_rowd:
        ld      hl, sp_r
        inc     (hl)
        call    sp_rownext
        jp      nz, pd_row
        ret

; rows: sp_ra = the current row's first word address, sp_rr = rows left
sp_rows0:
        ld      hl, (sp_W)
        ld      a, (sp_W+2)
        ld      (sp_ra), hl
        ld      (sp_ra+2), a
        ld      a, (sp_h)
        inc     a
        ld      (sp_rr), a
        ret
sp_rownext:                             ; next row: NZ while there is one
        ld      a, (sp_pitch)
        ld      e, a
        ld      d, 0
        ld      hl, (sp_ra)
        add     hl, de
        ld      a, (sp_ra+2)
        adc     a, 0
        and     1
        ld      (sp_ra), hl
        ld      (sp_ra+2), a
        ld      hl, sp_rr
        dec     (hl)
        ret

; sp_wcount: A = words in the row at sp_ra (up to the end marker, at most 64)
sp_wcount:
        ld      hl, (sp_ra)
        ld      a, (sp_ra+2)
        ld      (sp_wa), hl
        ld      (sp_wa+2), a
        ld      b, 0
wc_l:
        inc     b
        push    bc
        ld      c, 0
        call    sp_fbyte
        pop     bc
        and     0F0h
        cp      0F0h
        jr      z, wc_d
        ld      a, b
        cp      64
        jr      z, wc_d
        ld      hl, (sp_wa)
        ld      a, (sp_wa+2)
        inc     hl
        ld      c, a
        ld      a, h
        or      l
        ld      a, c
        jr      nz, wc_i
        inc     a
wc_i:
        and     1
        ld      (sp_wa), hl
        ld      (sp_wa+2), a
        jr      wc_l
wc_d:
        ld      a, b
        ret

; sp_fbyte: A = lane C (0-3: its file) byte of word sp_wa (17 bits) - slot 1
sp_fbyte:
        ld      a, (sp_wa+2)
        and     1
        add     a, a
        add     a, a
        add     a, a                    ; bit 16 -> 8 pages
        ld      b, a
        ld      a, (sp_wa+1)
        rlca
        rlca
        rlca
        and     7
        or      b                       ; address >> 13
        ld      b, a
        ld      a, c
        add     a, a
        add     a, a
        add     a, a
        add     a, a                    ; lane * 16 pages
        add     a, b
        add     a, SP_FILE0
        NREGA   51h
        ld      hl, (sp_wa)
        ld      a, h
        and     1Fh
        or      20h
        ld      h, a
        ld      a, (hl)
        ret

; sp_put: A to output byte sp_L (24 bits), sp_L++ - slot 0
sp_put:
        push    af
        ld      hl, (sp_L+1)            ; bits 8-23
        ld      a, h
        rlca
        rlca
        rlca
        ld      b, a
        ld      a, l                    ; page = L >> 13 = (bits 8-23) >> 5
        rlca
        rlca
        rlca
        and     7
        ld      c, a
        ld      a, h
        add     a, a
        add     a, a
        add     a, a
        or      c
        add     a, SP_OUT
        NREGA   50h
        ld      a, (sp_L+1)
        and     1Fh
        ld      h, a
        ld      a, (sp_L)
        ld      l, a
        pop     af
        ld      (hl), a
        ld      hl, (sp_L)
        inc     hl
        ld      (sp_L), hl
        ld      a, h
        or      l
        ret     nz
        ld      hl, sp_L+2
        inc     (hl)
        ret

; CPU 0 reads (PG_SCN: its first 128K) - slot 7
c8:
        push    hl
        push    bc
        add     a, a
        add     a, a
        add     a, a                    ; bits 16-17 x 8 pages
        ld      c, a
        ld      a, h
        rlca
        rlca
        rlca
        and     7
        add     a, c
        add     a, PG_SCN
        NREGA   57h
        ld      a, h
        or      0E0h
        ld      h, a
        ld      a, (hl)
        pop     bc
        pop     hl
        ret
c16:
        push    af
        call    c8
        ld      b, a
        pop     af
        inc     hl
        call    c8
        ld      l, a
        ld      h, b
        ret
c32:                                    ; A:HL = the low 18 bits of the long at A:HL
        push    af
        push    hl
        inc     hl
        inc     hl
        call    c16
        ld      (c32_lo), hl
        pop     hl
        pop     af
        inc     hl
        call    c8
        and     3
        ld      hl, (c32_lo)
        ret

c32_lo      DW  0
sp_half     DB  0
sp_pat      DW  0
sp_npg      DB  0
sp_wpg      DB  0
sp_dfh      DB  0
sp_i        DB  0
sp_a        DS  3
sp_prev     DW  0
sp_n        DW  0
sp_tt       DS  3
sp_cnt      DW  0
sp_t        DB  0
sp_k        DB  0
sp_h0       DB  0
sp_hb0      DB  0
sp_ft       DS  3
sp_F        DS  3
sp_bank     DB  0
sp_h        DB  0
sp_pitch    DB  0
sp_W        DS  3
sp_nw       DB  0
sp_tw       DB  0
sp_th       DB  0
sp_tn       DW  0
sp_L0       DS  3
sp_r        DB  0
sp_rL       DS  3
sp_ra       DS  3
sp_rr       DB  0
sp_wa       DS  3
sp_j        DB  0
sp_L        DS  3
sp_lb       DB  0
sp_map      DS  32
sp_hdr      DB  "NRSPR", 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
fn_spr      DB  "NEXTRUN.SPR", 0
s_sprg      DB  "SCENERY GRAPHICS", 0
