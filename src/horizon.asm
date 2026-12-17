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
HZ_PAN_T    EQU 128                     ; ticks to pan to a new stage's horizon
HZ_MAP      EQU 288                     ; front map offset in the block
HZ_STAGES   EQU 15                      ; stages with a horizon (15 = all)
PG_HZ2      EQU 118                     ; second block (stage changes)
PG_HZ_TOP   EQU 128                     ; last page used (2MB test)

; hz_load: this stage's horizon at once (stage start; hzload.asm in bank 0)
hz_load:
        ld      hl, hz_load0
        jp      b0_call

; pan_step: k = (pos - start) * 128 / bend length (1..128); done at the straight
pan_step:
        ld      hl, (road_pos+2)
        ld      de, (pan_p0)
        or      a
        sbc     hl, de
        jr      nc, ps_go
        ld      a, 1                    ; not there yet: the old view
        ld      (hz_pan), a
        ret
ps_go:
        ld      a, (pan_len)
        ld      c, a
        ld      b, 0
        push    hl
        sbc     hl, bc                  ; past the bend?
        pop     hl
        jr      nc, pan_end
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl                  ; * 128
        ld      de, 0
        call    udiv32_16
        ld      a, l
        or      a
        jr      nz, ps_k
        inc     a
ps_k:
        ld      (hz_pan), a
        ret

; pan_end: the new block becomes the shown one, scroll from its start
pan_end:
        xor     a
        ld      (hz_pan), a
        inc     a                       ; on at the bend's target view (no slide back)
        ld      (hz_snap), a
        ld      hl, (hz_traw)           ; tracking again, from here (the snap to it, whatever
        ld      (hz_t0), hl             ; order this tick runs in); the right fork mirrored
        ld      (hz_tgt), hl
        ld      a, (hz_pdir)
        cpl
        and     1
        ld      (hz_mir), a
        ld      a, 1
        ld      (hz_trk), a
        ld      hl, 0
        ld      (hz_hscr), hl
        ld      (hz_hscr+2), hl
        ld      a, (hz_nxt)
        ld      (hz_act), a
        ; fall into hz_rows
; hz_rows: each layer's rows from the shown block; rings emptied
hz_rows:
        ld      a, (hz_act)
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, hz_ar+3
        add     hl, de
        ld      a, (hl)
        ld      (hz_fg+0), a
        inc     hl
        ld      a, (hl)
        ld      (hz_bg+0), a
hz_clear:
        ld      hl, hz_tags
        ld      de, hz_tags+1
        ld      bc, 127
        ld      (hl), 0FFh
        ldir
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
        ld      de, (hz_off)            ; (the offset a right fork left)
        add     hl, de
        ld      a, h
        and     7
        ld      h, a
        ld      (hz_traw), hl
        ld      a, (split_state)
        or      a
        jr      z, ht_ns
        ld      a, (hz_trk)             ; the fork, until its swap is done: the view holds
        or      a                       ; (as the arcade)
        jr      nz, ht_tk
        ld      hl, (hz_tgt)
        jr      ht_st
ht_tk:
        ld      a, (hz_mir)             ; then the right fork's bend is the left's mirrored,
        or      a                       ; so the view's turn too, about where it was
        jr      z, ht_st
        ex      de, hl
        ld      hl, (hz_t0)
        add     hl, hl
        or      a
        sbc     hl, de                  ; 2 * T0 - target
        ld      a, h
        and     7
        ld      h, a
        jr      ht_st
ht_ns:
        ld      (hz_trk), a             ; no fork: tracking as the road
        ld      a, (hz_mir)
        or      a
        jr      z, ht_st
        xor     a                       ; the next stage after a right fork: from where the
        ld      (hz_mir), a             ; view is (its offset kept: no slide)
        ex      de, hl
        ld      hl, (hz_tgt)
        or      a
        sbc     hl, de
        ld      de, (hz_off)
        add     hl, de
        ld      a, h
        and     7
        ld      h, a
        ld      (hz_off), hl
        ld      hl, (hz_tgt)
ht_st:
        ld      (hz_tgt), hl
        ret

; ---------------------------------------------------------------------------
; hz_tick: per 30Hz tick (OTiles::h_scroll_tilemaps, v_scroll_tilemaps)
hz_tick:
        ld      a, (hz_on)
        or      a
        ret     z
        ld      a, (hz_pan)             ; stage change: the pan follows the bend
        or      a
        jr      z, ht_np
        call    pan_step
ht_np:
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
        jp      z, cb_none
        ld      a, (hz_user)            ; switched off in the menu
        or      a
        jp      z, cb_none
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
        ld      a, (hz_pan)             ; stage change: panning to the new horizon
        or      a
        jr      nz, hd_pan
        call    hz_views
        jr      hd_go
hd_pan:
        ld      ix, hz_fg
        call    pan_view
        ld      ix, hz_bg
        call    pan_view
hd_go:
        ld      a, 0FFh                 ; (nothing drawn yet)
        ld      (cb_ya), a
        ld      a, 03h                  ; the back layer: a plain copy (empty pixels: 0,
        ld      (hb_mode+1), a          ; transparent), so no sky has to be under it
        ld      ix, hz_bg
        call    hz_layer
        ld      hl, (cb_ya)
        ld      (cb_bya), hl
        ld      a, 07h                  ; the front layer: transparent over it
        ld      (hb_mode+1), a
        ld      ix, hz_fg
        call    hz_layer
        jp      cop_band

; hz_views: each layer's window and page pair from the scroll (normal play)
hz_views:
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
        jp      hz_view

; pan_view: layer IX during a stage change: the old table on the left, the new
; stage's first on the right; the window moves up from s0 (the scenery right to left,
; as the arcade's split scroll on screen) round the ring to 704 (the new view)
pan_view:
        ld      a, (hz_pdir)            ; right fork (0): scenery right to left
        or      a
        jr      z, pv_up
        ld      l, (ix+16)              ; left fork: left to right (the window moving down)
        ld      h, (ix+17)
        push    hl
        ld      de, 320                 ; distance (s0 + 320) & 3FFh
        add     hl, de
        call    pv_dist
        ex      de, hl
        pop     hl
        or      a
        sbc     hl, de                  ; s0 - distance * k / 128
        jr      pv_set
pv_up:
        ld      l, (ix+16)
        ld      h, (ix+17)
        push    hl
        ex      de, hl
        ld      hl, 704                 ; distance (704 - s0) & 3FFh
        or      a
        sbc     hl, de
        call    pv_dist
        pop     de
        add     hl, de                  ; s0 + distance * k / 128
pv_set:
        ld      a, h
        and     3
        ld      h, a
        ld      (ix+10), l
        ld      (ix+11), h
        ld      a, (ix+18)
        ld      (ix+12), a
        ld      a, (hz_nxt)
        add     a, a
        add     a, a
        ld      (ix+13), a
        ret

pv_dist:                                ; HL = (HL & 3FFh) * k / 128
        ld      a, h
        and     3
        ld      h, a
        srl     h
        rr      l
        ld      a, (hz_pan)
        call    mul_hl_a
        ld      b, 6
pv_s:
        srl     h
        rr      l
        djnz    pv_s
        ret

mul_hl_a:                               ; HL = HL * A (16-bit)
        ex      de, hl
        ld      hl, 0
        ld      b, 8
mla_l:
        add     hl, hl
        rla
        jr      nc, mla_n
        add     hl, de
mla_n:
        djnz    mla_l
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
        ld      de, (hz_ymin)           ; no higher than the band's first row
        call    cmps
        jr      nc, hl_t0
        ex      de, hl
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
        ld      (cb_n), a
        ld      a, e
        ld      (cb_ya), a
        ld      a, l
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
        ld      a, 0DFh                 ; physical, 2D, transparent (or plain: hb_mode)
        out     (6Bh), a
hb_mode:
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
hb_adj:
        add     a, 16                   ; (the band's offset: cop_frame)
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
        ld      a, (hz_act)             ; tables 4-7: the second block
        add     a, a
        add     a, a
        ld      c, a
        ld      a, (de)
        add     a, c
        ld      (ix+12), a              ; left table
        inc     de
        ld      a, (de)
        add     a, c
        ld      (ix+13), a              ; right table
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

hz_fgp  DB      0, 1, 1, 2, 2, 3, 3, 0
hz_bgp  DB      0, 1, 1, 2, 2, 0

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
        ld      c, e
        call    ring_col
ru_have:
        ld      hl, ru_v
        inc     (hl)
        pop     bc
        djnz    ru_l
        ret

; ring_col: tile column A of layer IX into ring slot A & 63
ring_col:
        ld      (rc_tab), a
        ld      a, c
        ld      (rc_t), a               ; column = ring slot
        ld      a, (rc_tab)             ; the table's block
        and     4
        add     a, a
        ld      e, a
        ld      d, 0
        ld      iy, hz_ar
        add     iy, de
        ld      a, (ix+19)              ; this layer's rows in that block
        or      a
        ld      a, (iy+3)
        jr      z, rcl_f
        ld      a, (iy+4)
rcl_f:
        ld      (rc_h), a
        ld      hl, HZ_MAP              ; map: front at 288, back after it
        ld      a, (ix+19)
        or      a
        jr      z, rcl_b
        ld      a, (iy+3)
        add     a, a
        add     a, h
        ld      h, a
rcl_b:
        push    hl
        ld      a, (rc_tab)             ; t = table * 64 + column
        and     3
        rrca
        rrca
        ld      b, a
        ld      a, (rc_t)
        or      b
        ld      d, a
        ld      a, (rc_h)
        ld      e, a
        MULDE
        ex      de, hl
        add     hl, hl
        pop     de
        add     hl, de
        ld      a, h
        or      0C0h
        ld      h, a
        ld      (rc_map), hl
        ld      a, (iy+0)               ; the block's maps in slots 6-7
        NREGA   56h
        inc     a
        NREGA   57h
        ld      a, (ix+0)               ; empty rows above a lower block
        ld      hl, rc_h
        sub     (hl)
        ld      (rc_skip), a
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
        ld      a, (rc_skip)
        or      a
        jr      z, rc_rd
        dec     a
        ld      (rc_skip), a
        jr      rc_empty
rc_rd:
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
        ld      e, (iy+5)               ; + the block's tiles offset
        ld      d, (iy+6)
        add     hl, de
        jr      nc, rc_s1
        inc     c
rc_s1:
        ld      a, h                    ; + the block's physical address
        add     a, (iy+2)
        ld      h, a
        ld      a, c
        adc     a, (iy+1)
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
        DW      0                       ; +16 pan start window
        DB      0, 0                    ; +18 old table, +19 layer (0 front)
hz_bg   DB      0, 144
        DW      0
        DB      0, 0, 0
        DW      0A000h                  ; page 109: 11A000h
        DB      11h
        DW      0
        DB      0, 0
        DW      hz_tags+64
        DW      0
        DB      0, 1
hz_tags DS      128

; blocks: +0 first page, +1/+2 physical address bits 23-16 / 15-8, +3 front rows,
; +4 back rows, +5 tiles offset, +7 palette base
hz_ar   DB      PG_HZ, 10h, 00h, 0, 0
        DW      0
        DB      128
        DB      PG_HZ2, 12h, 0C0h, 0, 0
        DW      0
        DB      128
hz_act  DB      0                       ; the block shown
hz_nxt  DB      0                       ; the block coming in
hz_pan  DB      0                       ; stage change pan step 1-128 (0 = none)
hz_pdir DB      0                       ; its way: 0 right fork, FFh left
hz_mir  DB      0                       ; 1: the right fork's bends mirror the view
hz_t0   DW      0                       ; (about the target at the swap's end)
hz_traw DW      0                       ; the target before mirroring
hz_off  DW      0                       ; added to the target (after a right fork)
hz_trk  DB      0                       ; 1: the fork's swap done, the view tracks again
pan_p0  DW      0                       ; road position where the pan started
pan_len DB      0                       ; positions to the end of that bend
rc_tab  DB      0
rc_h    DB      0
rc_skip DB      0

hz_ok   DB      0
hz_on   DB      0
hz_snap DB      0
hz_ncol DB      0, 0                    ; colours of each block
hz_tgt  DW      0
hz_hscr DS      4
hz_hb   DW      0
hz_dir  DS      30
ht_x    DW      0
ht_y    DW      0
ht_ygt  DB      0
ht_t    DW      0
hd_road DB      0
hz_ymin DW      0
cb_ya   DB      0FFh
cb_n    DB      0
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
