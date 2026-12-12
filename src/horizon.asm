; ---------------------------------------------------------------------------
; Next-Run horizon: the arcade's two scrolling tilemap layers (front and back),
; drawn above the road with the blitter. Reference: tools/horizon.py.
;
; Each stage's block (tiles, maps, palette) is loaded from NEXTRUN.DAT into
; pages 96-106. Each layer keeps a 512-pixel ring of its panorama (64 tile
; columns, column-major, pitch = layer height) in pages 107-117; tile columns
; are drawn into it only when the scroll reaches them, and each frame the
; visible 320 columns are copied (transparent) over the sky. Needs 2MB.
; ---------------------------------------------------------------------------

PG_HZ       EQU 96                      ; stage block (up to 11 pages)
HZ_PHYS     EQU 10h                     ; page 96: physical 100000h
HZ_MAP      EQU 288                     ; front map offset in the block
HZ_STAGES   EQU 15                      ; stages with a horizon (15 = all)
PG_HZ_TOP   EQU 117                     ; last page used (2MB test)

; hz_probe: horizon only with the blitter and RAM up to page 117
hz_probe:
        xor     a
        ld      (hz_ok), a
        ld      a, (dma_ok)
        or      a
        ret     z
        NREG    57h, PG_HZ_TOP
        ld      hl, 0E000h
        ld      (hl), 5Ah
        ld      a, (hl)
        cp      5Ah
        ret     nz
        ld      (hl), 0A5h
        ld      a, (hl)
        cp      0A5h
        ret     nz
        ld      a, 1
        ld      (hz_ok), a
        ret

; hz_load: this stage's block, palette 128-254 and fresh rings / scroll
hz_load:
        xor     a
        ld      (hz_on), a
        ld      a, (hz_ok)
        or      a
        ret     z
        ld      a, (stage)
        cp      HZ_STAGES               ; test build: horizon on the first HZ_STAGES only
        ret     nc
        add     a, a
        ld      l, a
        ld      h, 0
        ld      de, hz_dir
        add     hl, de
        ld      a, (hl)                 ; file page index
        inc     hl
        ld      b, (hl)                 ; pages
        or      a
        ret     z                       ; no directory
        ld      c, PG_HZ
        call    load_pages
        NREG    57h, PG_HZ
        ld      a, (0E000h)
        ld      (hz_fg+0), a
        ld      a, (0E001h)
        ld      (hz_bg+0), a
        ld      hl, (0E006h)
        ld      (hz_toff), hl
        ; back map offset = 288 + 512 * fh
        ld      a, (hz_fg+0)
        add     a, a
        inc     a
        ld      h, a
        ld      l, 20h
        ld      (hz_bg+2), hl
        ; palette 128.. from the block
        NREG    43h, 10h
        NREG    40h, 128
        ld      hl, 0E020h
        ld      b, 127
hl_pal:
        ld      a, (hl)
        inc     hl
        NREGA   44h
        ld      a, (hl)
        inc     hl
        NREGA   44h
        djnz    hl_pal
        ld      hl, hz_tags             ; rings empty
        ld      de, hz_tags+1
        ld      bc, 127
        ld      (hl), 0FFh
        ldir
        ld      a, 1
        ld      (hz_snap), a
        ld      (hz_on), a
        ret

; ---------------------------------------------------------------------------
; hz_target: oroad.tilemap_h_target from the next 4 path steps (ORoad::set_tilemap_x)
hz_target:
        ld      a, (hz_on)
        or      a
        ret     z
        call    map_path
        ld      hl, (road_pos+2)
        add     hl, hl
        add     hl, hl
        ld      de, 0C000h
        add     hl, de
        ld      (sx_a), hl
        call    sx_pair
        push    hl
        push    de
        ld      hl, (sx_a)
        ld      de, 8
        add     hl, de
        ld      (sx_a), hl
        call    sx_pair
        pop     bc
        ex      de, hl
        add     hl, bc
        ld      (ht_y), hl              ; y
        pop     bc
        ex      de, hl
        add     hl, bc
        ld      (ht_x), hl              ; x
        ; |y| > |x| ?
        call    abs_hl
        push    hl
        ld      hl, (ht_y)
        call    abs_hl
        pop     de                      ; DE = |x|, HL = |y|
        or      a
        sbc     hl, de
        jr      z, ht_lx
        jr      c, ht_lx
        ld      a, 1
        ld      (ht_ygt), a
        ld      hl, (ht_x)              ; (0x100 * x) / y
        ld      bc, (ht_y)
        jr      ht_div
ht_lx:
        xor     a
        ld      (ht_ygt), a
        ld      hl, (ht_y)              ; (-0x100 * y) / x
        call    neg_hl
        ld      bc, (ht_x)
        ld      a, b
        or      c
        jr      nz, ht_div
        ld      hl, 0
        jr      ht_q
ht_div:
        ld      a, h                    ; DE:HL = HL * 256 (sign-extended)
        ld      e, a
        rla
        sbc     a, a
        ld      d, a
        ld      h, l
        ld      l, 0
        call    sdiv32_16
ht_q:
        ex      de, hl                  ; DE = quotient
        ld      hl, (ht_x)
        ld      a, h
        or      l
        jr      z, ht_x0
        bit     7, h
        ld      hl, 0200h
        jr      z, ht_add
        ld      hl, 0600h
        jr      ht_add
ht_x0:
        ld      hl, (ht_y)
        bit     7, h
        ld      hl, 0200h
        jr      z, ht_add
        ld      hl, 0600h
ht_add:
        add     hl, de
        ld      a, (ht_ygt)
        or      a
        jr      z, ht_done
        ; x * y >= 0 ? -200h : +200h
        ex      de, hl
        ld      hl, (ht_x)
        ld      a, h
        or      l
        jr      z, ht_neg
        ld      hl, (ht_y)
        ld      a, h
        or      l
        jr      z, ht_neg
        ld      a, (ht_x+1)
        ld      hl, ht_y+1
        xor     (hl)
        jp      m, ht_pos
ht_neg:
        ld      hl, -0200h
        add     hl, de
        jr      ht_done
ht_pos:
        ld      hl, 0200h
        add     hl, de
ht_done:
        ld      (hz_tgt), hl
        ret

; ---------------------------------------------------------------------------
; hz_tick: per 30Hz tick (OTiles::h_scroll_tilemaps, v_scroll_tilemaps)
hz_tick:
        ld      a, (hz_on)
        or      a
        ret     z
        ld      hl, (ROAD_Y)            ; horizon_y2 = 224 - (road_y[0] >> 4)
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        sra     h
        rr      l
        ex      de, hl
        ld      hl, 224
        or      a
        sbc     hl, de
        ld      a, (hz_snap)
        or      a
        jr      z, ht_ease
        xor     a
        ld      (hz_snap), a
        ld      (hz_hb), hl
        ld      hl, (hz_tgt)
        ld      (hz_hscr+2), hl
        ld      hl, 0
        ld      (hz_hscr), hl
        ret
ht_ease:
        ld      de, (hz_hb)             ; hb = (hb + horizon_y2) >> 1
        add     hl, de
        sra     h
        rr      l
        ld      (hz_hb), hl
        ld      hl, (hz_tgt)            ; T = target << 5
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      (ht_t), hl
        ld      hl, (hz_hscr)           ; cur = h_scr << 5
        ld      de, (hz_hscr+2)
        ld      b, 5
ht_sl:
        add     hl, hl
        rl      e
        rl      d
        djnz    ht_sl
        ld      b, d                    ; dx = T:0 - cur
        ld      c, e
        ex      de, hl
        ld      hl, 0
        or      a
        sbc     hl, de
        ex      de, hl                  ; DE = dx low
        ld      hl, (ht_t)
        sbc     hl, bc                  ; HL = dx high
        ld      a, h
        or      l
        or      d
        or      e
        ret     z
        ld      a, h                    ; dx >> 8: hi = sign:H, lo = L:D
        rla
        sbc     a, a
        ld      b, a
        ld      c, h
        ld      h, l
        ld      l, d
        ld      a, b
        or      c
        or      h
        or      l
        jr      nz, ht_inc
        ld      hl, (hz_tgt)
        ld      (hz_hscr+2), hl
        ret
ht_inc:
        ld      de, (hz_hscr)
        add     hl, de
        ld      (hz_hscr), hl
        ld      hl, (hz_hscr+2)
        adc     hl, bc
        ld      (hz_hscr+2), hl
        ret

; ---------------------------------------------------------------------------
; hz_draw: after render, both layers over the sky of the back buffer
hz_draw:
        ld      a, (hz_on)
        or      a
        ret     z
        ld      a, (hz_user)            ; switched off in the menu
        or      a
        ret     z
        ; first road line
        ld      hl, LINE_SEL
        ld      b, 0
hd_top:
        ld      a, (hl)
        inc     hl
        and     (hl)
        inc     hl
        inc     a
        jr      nz, hd_tf
        inc     b
        ld      a, b
        cp      224
        jr      nz, hd_top
hd_tf:
        ld      a, b
        ld      (hd_road), a
        ; each layer: the hardware's 9-bit scroll and its page pair
        ld      hl, (hz_hscr+2)         ; front: -h
        call    neg_hl
        ld      ix, hz_fg
        ld      de, hz_fgp
        call    hz_view
        ld      hl, (hz_hscr+2)         ; back: ((-h) & 7FFh) * 3 / 4
        call    neg_hl
        ld      a, h
        and     7
        ld      h, a
        ld      d, h
        ld      e, l
        add     hl, hl
        add     hl, de
        srl     h
        rr      l
        srl     h
        rr      l
        ld      ix, hz_bg
        ld      de, hz_bgp
        call    hz_view
        ; the block's maps in slots 6-7
        NREG    56h, PG_HZ
        NREG    57h, PG_HZ+1
        ld      ix, hz_bg
        call    hz_layer
        ld      ix, hz_fg
        call    hz_layer
        ret

; hz_layer: ring update and blit for layer IX
hz_layer:
        ld      a, (ix+0)
        or      a
        ret     z
        call    ring_update
        ; rows: bottom = hb + 10, top = bottom - 8h; visible [max(top, 0), min(bottom, road))
        ld      hl, (hz_hb)
        ld      a, (hz_voff)            ; pushed down during a stage change
        add     a, 10
        ld      e, a
        ld      d, 0
        add     hl, de
        push    hl                      ; bottom
        ld      a, (ix+0)
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        or      a
        sbc     hl, de
        ld      (hl_top), hl
        bit     7, h
        jr      z, hl_t0
        ld      hl, 0
hl_t0:
        ld      (hl_ya), hl
        pop     hl
        ld      a, (hd_road)
        ld      e, a
        ld      d, 0
        call    cmps                    ; HL = min(bottom, road)
        jr      c, hl_b0
        ex      de, hl
hl_b0:
        ld      de, (hl_ya)
        or      a
        sbc     hl, de
        ret     z
        ret     m                       ; nothing visible
        ld      a, h
        or      a
        ret     nz
        ld      a, l
        ld      (hl_cnt), a
        ; sky lines here must be redrawn next time in this buffer
        ld      hl, (lstate)
        add     hl, de
        ld      b, a
hl_ls:
        ld      (hl), 0
        inc     hl
        djnz    hl_ls
        ; row within the strip r0 = ya - top
        ld      hl, (hl_ya)
        ld      de, (hl_top)
        or      a
        sbc     hl, de
        ld      (hl_r0), hl
        ; blitter: transparent 2D, rows = columns, row length = count
        ld      a, 0EFh                 ; port B stride 256
        out     (6Bh), a
        xor     a
        out     (6Bh), a
        inc     a
        out     (6Bh), a
        ld      a, 0EBh                 ; port A stride = ring pitch
        out     (6Bh), a
        ld      a, (ix+1)
        out     (6Bh), a
        xor     a
        out     (6Bh), a
        ld      a, 0E3h
        out     (6Bh), a
        ld      a, (hl_cnt)
        out     (6Bh), a
        xor     a
        out     (6Bh), a
        ; first run: ring x = x0 & 511, up to the ring's end
        ld      l, (ix+10)
        ld      h, (ix+11)
        ld      a, h
        and     1
        ld      h, a
        push    hl                      ; ring x
        ex      de, hl
        ld      hl, 512
        or      a
        sbc     hl, de                  ; columns to the ring's end
        ld      de, 320
        call    cmps
        jr      c, hl_n1
        ex      de, hl
hl_n1:
        ld      (hl_n), hl
        pop     hl
        ld      de, 0
        call    hl_blit
        ld      hl, (hl_n)
        ld      de, 320
        ex      de, hl
        or      a
        sbc     hl, de
        ret     z
        ld      (hl_n2), hl
        ld      (hl_n), hl
        ld      hl, 0
        call    hl_blit                 ; DE = screen column
        ret

; hl_blit: hl_n columns from ring x HL to screen column DE
hl_blit:
        push    de
        ; source = ring + x * pitch + r0
        ld      e, (ix+1)
        call    mul_hl_e                ; E:HL = x * pitch
        ld      bc, (hl_r0)
        add     hl, bc
        jr      nc, hb_1
        inc     e
hb_1:
        ld      c, (ix+7)
        ld      b, (ix+8)
        add     hl, bc
        ld      a, e
        adc     a, (ix+9)
        ld      e, a
        ld      a, 0DFh                 ; physical, 2D, transparent
        out     (6Bh), a
        ld      a, 07h
        out     (6Bh), a
        ld      a, 0E7h
        out     (6Bh), a
        ld      a, (hl_n)
        out     (6Bh), a
        ld      a, (hl_n+1)
        out     (6Bh), a
        ld      a, 0D7h
        out     (6Bh), a
        ld      a, e
        out     (6Bh), a
        ld      a, 1Dh
        out     (6Bh), a
        ld      a, l
        out     (6Bh), a
        ld      a, h
        out     (6Bh), a
        pop     de
        ld      hl, (dma_base)
        add     hl, de
        ld      a, 0DBh
        out     (6Bh), a
        ld      a, h
        out     (6Bh), a
        ld      a, 0ADh
        out     (6Bh), a
        ld      a, (hl_ya)
        add     a, 16
        out     (6Bh), a
        ld      a, l
        out     (6Bh), a
        ld      a, 0CFh
        out     (6Bh), a
        ld      a, 87h
        out     (6Bh), a
        ret

; mul_hl_e: E:HL = HL * E (HL < 512)
mul_hl_e:
        push    bc
        ld      a, e
        ld      b, h                    ; high part 0/1
        ld      d, l
        MULDE                           ; DE = l * pitch
        ld      h, d
        ld      l, e
        ld      e, 0
        ld      a, b
        or      a
        jr      z, mh_d
        ld      a, (ix+1)               ; + 256 * pitch
        add     a, h
        ld      h, a
        jr      nc, mh_d
        inc     e
mh_d:
        pop     bc
        ret

; ---------------------------------------------------------------------------
; hz_view: layer IX at scroll HL (page pairs at DE): left/right name tables for
; bits 9-10, window start S = (192 - (HL & 1FFh)) & 3FFh
hz_view:
        ld      a, h
        srl     a
        and     3
        add     a, a
        add     a, e
        ld      e, a
        jr      nc, hv_1
        inc     d
hv_1:
        ld      a, (de)
        ld      (ix+12), a              ; left table's first tile column
        inc     de
        ld      a, (de)
        ld      (ix+13), a              ; right table's
        ld      a, h
        and     1
        ld      h, a
        ex      de, hl
        ld      hl, 192
        or      a
        sbc     hl, de
        ld      a, h
        and     3
        ld      h, a
        ld      (ix+10), l
        ld      (ix+11), h
        ret

hz_fgp  DB      0, 64, 64, 128, 128, 192, 192, 0
hz_bgp  DB      0, 64, 64, 128, 128, 0

; ring_update: the 41 tile columns from S >> 3 of the 1024 window; ring slot = column
; & 63, tagged with its table's first column (FFh = empty)
ring_update:
        ld      l, (ix+10)
        ld      h, (ix+11)
        srl     h
        rr      l
        srl     h
        rr      l
        srl     h
        rr      l
        ld      a, l
        ld      (ru_v), a
        ld      b, 41
ru_l:
        push    bc
        ld      a, (ru_v)
        and     127
        ld      c, a
        cp      64
        ld      a, (ix+12)
        jr      c, ru_tl
        ld      a, (ix+13)
ru_tl:
        ld      b, a
        ld      a, c
        and     63
        ld      e, a
        ld      d, 0
        ld      l, (ix+14)
        ld      h, (ix+15)
        add     hl, de
        ld      a, b
        cp      (hl)
        jr      z, ru_have
        ld      (hl), a
        add     a, e
        call    ring_col
ru_have:
        ld      hl, ru_v
        inc     (hl)
        pop     bc
        djnz    ru_l
        ret

; ring_col: tile column A of layer IX into ring slot A & 63
ring_col:
        ld      (rc_t), a
        ; map offset = base + t * h * 2
        ld      d, a
        ld      e, (ix+0)
        MULDE
        ex      de, hl
        add     hl, hl
        ld      e, (ix+2)
        ld      d, (ix+3)
        add     hl, de
        ld      a, h
        or      0C0h
        ld      h, a
        ld      (rc_map), hl
        ; ring destination = ring + slot * 8 * pitch
        ld      a, (rc_t)
        and     63
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl                  ; slot * 8 (< 512)
        ld      e, (ix+1)
        call    mul_hl_e
        ld      c, (ix+7)
        ld      b, (ix+8)
        add     hl, bc
        ld      a, e
        adc     a, (ix+9)
        ld      (rc_d+2), a
        ld      (rc_d), hl
        ; tile copies: 8 rows of 8 bytes, A stride 8, B stride pitch
        ld      a, 0EBh
        out     (6Bh), a
        ld      a, 8
        out     (6Bh), a
        xor     a
        out     (6Bh), a
        ld      a, 0EFh
        out     (6Bh), a
        ld      a, (ix+1)
        out     (6Bh), a
        xor     a
        out     (6Bh), a
        ld      a, 0E3h
        out     (6Bh), a
        ld      a, 8
        out     (6Bh), a
        xor     a
        out     (6Bh), a
        ld      a, 0F7h                 ; fill value for empty tiles
        out     (6Bh), a
        xor     a
        out     (6Bh), a
        ld      b, (ix+0)
rc_row:
        push    bc
        ld      hl, (rc_map)
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      (rc_map), hl
        ld      a, d
        or      e
        jr      z, rc_empty
        ; source = 100000h + tiles_off + (n - 1) * 64
        dec     de
        ex      de, hl
        ld      c, 0
        ld      b, 6
rc_s:
        add     hl, hl
        rl      c
        djnz    rc_s
        ld      de, (hz_toff)
        add     hl, de
        ld      a, c
        adc     a, HZ_PHYS
        ld      c, a
        ld      a, 0DFh
        out     (6Bh), a
        ld      a, 03h
        out     (6Bh), a
        ld      a, 0E7h
        out     (6Bh), a
        ld      a, 8
        out     (6Bh), a
        xor     a
        out     (6Bh), a
        ld      a, 0D7h
        out     (6Bh), a
        ld      a, c
        out     (6Bh), a
        ld      a, 1Dh
        out     (6Bh), a
        ld      a, l
        out     (6Bh), a
        ld      a, h
        out     (6Bh), a
        jr      rc_dst
rc_empty:
        ld      a, 0DFh
        out     (6Bh), a
        ld      a, 0Bh
        out     (6Bh), a
        ld      a, 0F7h
        out     (6Bh), a
        xor     a
        out     (6Bh), a
        ld      a, 0E7h
        out     (6Bh), a
        ld      a, 8
        out     (6Bh), a
        xor     a
        out     (6Bh), a
rc_dst:
        ld      hl, (rc_d)
        ld      a, 0DBh
        out     (6Bh), a
        ld      a, (rc_d+2)
        out     (6Bh), a
        ld      a, 0ADh
        out     (6Bh), a
        ld      a, l
        out     (6Bh), a
        ld      a, h
        out     (6Bh), a
        ld      a, 0CFh
        out     (6Bh), a
        ld      a, 87h
        out     (6Bh), a
        ld      de, 8                   ; next tile row
        add     hl, de
        ld      (rc_d), hl
        jr      nc, rc_n
        ld      hl, rc_d+2
        inc     (hl)
rc_n:
        pop     bc
        dec     b
        jp      nz, rc_row
        ret

; layers: +0 rows, +1 pitch, +2 map offset, +7 ring address (24-bit), +10 window
; start S, +12/+13 left/right table's first tile column, +14 ring tags
hz_fg   DB      0, 24
        DW      HZ_MAP
        DB      0, 0, 0
        DW      6000h                   ; page 107: 116000h
        DB      11h
        DW      0
        DB      0, 0
        DW      hz_tags
hz_bg   DB      0, 144
        DW      0
        DB      0, 0, 0
        DW      0A000h                  ; page 109: 11A000h
        DB      11h
        DW      0
        DB      0, 0
        DW      hz_tags+64
hz_tags DS      128

hz_ok   DB      0
hz_on   DB      0
hz_snap DB      0
hz_toff DW      0
hz_tgt  DW      0
hz_hscr DS      4
hz_hb   DW      0
hz_dir  DS      30
ht_x    DW      0
ht_y    DW      0
ht_ygt  DB      0
ht_t    DW      0
hd_road DB      0
hl_top  DW      0
hl_ya   DW      0
hl_cnt  DB      0
hl_r0   DW      0
hl_n    DW      0
hl_n2   DW      0
ru_v    DB      0
rc_t    DB      0
rc_map  DW      0
rc_d    DS      3
