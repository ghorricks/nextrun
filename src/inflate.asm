; ---------------------------------------------------------------------------
; Next-Run: zip reading and DEFLATE decompression on the Next (RFC 1951).
; Canonical-Huffman decoding in the style of zlib's "puff". Output goes to a
; 32K window (MMU slots 0-3) and to a "sink" that writes the wanted bytes of
; the file into banked memory (slot 6), optionally interleaved.
; ---------------------------------------------------------------------------

PG_WIN      EQU 28                      ; 4 pages: inflate window at 0000-7FFF
PG_IO       EQU 32                      ; compressed input buffer at E000
F_SEEK      EQU 09Fh
F_WRITE     EQU 09Eh

; standard layout for OS calls / screen work; window layout for inflating
map_std:
        NREG    50h, 0FFh
        NREG    51h, 0FFh
        NREG    52h, 10
        NREG    53h, 11
        ret
map_win:
        NREG    50h, PG_WIN
        NREG    51h, PG_WIN+1
        NREG    52h, PG_WIN+2
        NREG    53h, PG_WIN+3
        NREG    57h, PG_IO
        ret

; error exit from anywhere inside inflate: A = error code
inf_error:
        ld      (inf_err), a
        ld      sp, (inf_sp)
        scf
        ret
; sink full: stop early, success
inf_done:
        ld      sp, (inf_sp)
        or      a
        ret

; ---------------------------------------------------------------------------
; inflate_file: decompress the current zip member.
; In: zfh (file handle, positioned at the data), comp_left (24-bit), method,
;     sink set up (sk_skip, sk_left, sk_stride, sk_page, sk_ptr).
; Out: carry on error (inf_err), otherwise the sink got its bytes.
inflate_file:
        ld      (inf_sp), sp
        ld      a, 0FFh
        ld      (img_cache), a
        call    map_win
        ld      a, (sk_page)
        NREGA   56h
        ld      hl, 0
        ld      (wptr), hl
        ld      (in_left), hl
        xor     a
        ld      (bitcnt), a
        ld      a, (zmethod)
        or      a
        jr      z, if_stored_file
        cp      8
        ld      a, 3                    ; unsupported compression method
        jp      nz, inf_error
if_block:
        call    getbit
        ld      (if_last), a
        ld      b, 2
        call    getbits                 ; block type
        ld      a, l
        or      a
        jr      z, if_stored
        dec     a
        jr      z, if_fixed
        dec     a
        jr      z, if_dynamic
        ld      a, 4                    ; bad block type
        jp      inf_error
if_next:
        ld      a, (if_last)
        or      a
        jr      z, if_block
        ; stream ended before the sink was full
        ld      a, 5
        jp      inf_error

if_stored_file:                         ; method 0: copy comp_left bytes
        call    nextbyte
        call    putbyte
        jr      if_stored_file

if_stored:
        xor     a
        ld      (bitcnt), a             ; to a byte boundary
        call    nextbyte
        ld      l, a
        call    nextbyte
        ld      h, a                    ; LEN
        push    hl
        call    nextbyte
        call    nextbyte                ; NLEN (not checked)
        pop     bc
is_l:
        ld      a, b
        or      c
        jr      z, if_next
        push    bc
        call    nextbyte
        call    putbyte
        pop     bc
        dec     bc
        jr      is_l

if_fixed:
        call    build_fixed
        call    codes
        jr      if_next

if_dynamic:
        call    build_dynamic
        call    codes
        jr      if_next

; ---------------------------------------------------------------------------
; bit input (LSB first)
getbit:                                 ; A = next bit (0/1)
        ld      a, (bitcnt)
        or      a
        jr      nz, gb_have
        call    nextbyte
        ld      (bitbuf), a
        ld      a, 8
gb_have:
        dec     a
        ld      (bitcnt), a
        ld      a, (bitbuf)
        srl     a
        ld      (bitbuf), a
        ld      a, 0
        rla
        ret

getbits:                                ; HL = next B bits (B 1..13), LSB first
        ld      hl, 0
        ld      de, 1
        inc     b
        dec     b
        ret     z
gbs_l:
        push    hl
        push    de
        push    bc
        call    getbit
        pop     bc
        pop     de
        pop     hl
        or      a
        jr      z, gbs_z
        add     hl, de
gbs_z:
        ex      de, hl
        add     hl, hl
        ex      de, hl
        djnz    gbs_l
        ret

nextbyte:                               ; A = next compressed byte
        push    hl
        push    de
        push    bc
        ld      hl, (in_left)
        ld      a, h
        or      l
        call    z, refill
        ld      hl, (in_left)
        dec     hl
        ld      (in_left), hl
        ld      hl, (in_ptr)
        ld      a, (hl)
        inc     hl
        ld      (in_ptr), hl
        pop     bc
        pop     de
        pop     hl
        ret

refill:                                 ; read up to 8K of the member into E000
        ld      hl, (comp_left)
        ld      a, (comp_left+2)
        or      h
        or      l
        ld      a, 6                    ; ran out of compressed data
        jp      z, inf_error
        ; n = min(4096, comp_left)
        ld      a, (comp_left+2)
        or      a
        jr      nz, rf_big
        ld      hl, (comp_left)
        ld      de, 1000h
        push    hl
        or      a
        sbc     hl, de
        pop     hl
        jr      c, rf_n
rf_big:
        ld      hl, 1000h
rf_n:
        ld      (in_left), hl
        ; comp_left -= n
        ex      de, hl
        ld      hl, (comp_left)
        or      a
        sbc     hl, de
        ld      (comp_left), hl
        jr      nc, rf_nb
        ld      hl, comp_left+2
        dec     (hl)
rf_nb:
        push    ix
        push    iy
        call    map_std
        NREG    57h, PG_IO
        ld      a, (zfh)
        ld      ix, 0E000h
        ld      bc, (in_left)
        rst     8
        DB      F_READ
        pop     iy
        pop     ix
        push    af
        call    map_win
        ld      a, (sk_page)
        NREGA   56h
        pop     af
        ld      a, 7
        jp      c, inf_error
        ld      hl, 0E000h
        ld      (in_ptr), hl
        ret

; ---------------------------------------------------------------------------
; output: window + sink
putbyte:
        ld      hl, (wptr)
        ld      (hl), a
        inc     hl
        res     7, h
        ld      (wptr), hl
        ; sink: skip, then store with stride until full
        ld      hl, (sk_skip)
        ld      e, a
        ld      a, (sk_skip+2)
        or      h
        or      l
        jr      z, pb_store
        ld      a, l
        sub     1
        ld      l, a
        jr      nc, pb_s1
        dec     h
        ld      a, h
        inc     a
        jr      nz, pb_s1
        ld      a, (sk_skip+2)
        dec     a
        ld      (sk_skip+2), a
pb_s1:
        ld      (sk_skip), hl
        ret
pb_store:
        ld      hl, (sk_ptr)
        ld      (hl), e
        ld      bc, (sk_stride)
        add     hl, bc
        ld      a, h
        cp      0E0h
        jr      c, pb_np
        sub     20h
        ld      h, a
        ld      a, (sk_page)
        inc     a
        ld      (sk_page), a
        NREGA   56h
pb_np:
        ld      (sk_ptr), hl
        ; sk_left -= 1 (24-bit); done at zero
        ld      hl, (sk_left)
        ld      a, l
        sub     1
        ld      l, a
        jr      nc, pb_l1
        dec     h
        ld      a, h
        inc     a
        jr      nz, pb_l1
        ld      a, (sk_left+2)
        dec     a
        ld      (sk_left+2), a
pb_l1:
        ld      (sk_left), hl
        ld      a, h
        or      l
        ret     nz
        ld      a, (sk_left+2)
        or      a
        ret     nz
        jp      inf_done

; ---------------------------------------------------------------------------
; Huffman tables. A table is 16 counts (words) then symbols (words).
; construct: IX = table, HL = lengths (bytes), BC = number of symbols
construct:
        ld      (cs_len), hl
        ld      (cs_n), bc
        ; counts = 0
        push    ix
        pop     hl
        ld      b, 32
cs_z:
        ld      (hl), 0
        inc     hl
        djnz    cs_z
        ; count each length
        ld      hl, (cs_len)
        ld      bc, (cs_n)
cs_c:
        ld      a, (hl)
        inc     hl
        push    hl
        add     a, a
        ld      e, a
        ld      d, 0
        push    ix
        pop     hl
        add     hl, de
        inc     (hl)
        jr      nz, cs_c1
        inc     hl
        inc     (hl)
cs_c1:
        pop     hl
        dec     bc
        ld      a, b
        or      c
        jr      nz, cs_c
        ; offsets: offs[1] = 0, offs[len+1] = offs[len] + count[len]
        ld      hl, 0
        ld      (cs_offs+2), hl
        ld      b, 14
        ld      de, cs_offs+2
        push    ix
        pop     iy
        inc     iy
        inc     iy                      ; count[1]
cs_o:
        ld      a, (de)
        ld      l, a
        inc     de
        ld      a, (de)
        ld      h, a
        dec     de
        ld      a, (iy+0)
        add     a, l
        ld      l, a
        ld      a, (iy+1)
        adc     a, h
        ld      h, a
        inc     de
        inc     de
        ex      de, hl
        ld      (hl), e
        inc     hl
        ld      (hl), d
        dec     hl
        ex      de, hl
        inc     iy
        inc     iy
        djnz    cs_o
        ; symbols in order of length
        ld      hl, (cs_len)
        ld      bc, 0                   ; symbol number
cs_s:
        ld      a, (hl)
        or      a
        jr      z, cs_sn
        push    hl
        add     a, a
        ld      e, a
        ld      d, 0
        ld      hl, cs_offs
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)                 ; offs[len]
        inc     de
        ld      (hl), d
        dec     hl
        ld      (hl), e                 ; offs[len]++
        dec     de
        ex      de, hl
        add     hl, hl
        ld      de, 32
        add     hl, de
        push    ix
        pop     de
        add     hl, de                  ; &symbol[offs]
        ld      (hl), c
        inc     hl
        ld      (hl), b
        pop     hl
cs_sn:
        inc     hl
        inc     bc
        push    hl
        ld      hl, (cs_n)
        or      a
        sbc     hl, bc
        pop     hl
        jr      nz, cs_s
        ret

; decode: IX = table. HL = symbol.
decode:
        ld      hl, 0
        ld      (dc_code), hl
        ld      (dc_first), hl
        ld      (dc_index), hl
        push    ix
        pop     iy
        inc     iy
        inc     iy                      ; count[1]
        ld      b, 15
dc_l:
        push    bc
        call    getbit
        pop     bc
        ld      hl, (dc_code)
        or      l
        ld      l, a                    ; code |= bit
        ld      (dc_code), hl
        ; if code - first < count: symbol[index + code - first]
        ld      de, (dc_first)
        or      a
        sbc     hl, de                  ; code - first
        ld      e, (iy+0)
        ld      d, (iy+1)               ; count
        push    hl
        or      a
        sbc     hl, de
        pop     hl
        jr      c, dc_found
        ; index += count; first = (first + count) << 1; code <<= 1
        ld      hl, (dc_index)
        add     hl, de
        ld      (dc_index), hl
        ld      hl, (dc_first)
        add     hl, de
        add     hl, hl
        ld      (dc_first), hl
        ld      hl, (dc_code)
        add     hl, hl
        ld      (dc_code), hl
        inc     iy
        inc     iy
        djnz    dc_l
        ld      a, 8                    ; bad code
        jp      inf_error
dc_found:
        ld      de, (dc_index)
        add     hl, de
        add     hl, hl
        ld      de, 32
        add     hl, de
        push    ix
        pop     de
        add     hl, de
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
        ret

build_fixed:
        ld      hl, lengths
        ld      b, 144
        ld      a, 8
        call    bf_fill
        ld      b, 112
        ld      a, 9
        call    bf_fill
        ld      b, 24
        ld      a, 7
        call    bf_fill
        ld      b, 8
        ld      a, 8
        call    bf_fill
        ld      ix, lencode
        ld      hl, lengths
        ld      bc, 288
        call    construct
        ld      hl, lengths
        ld      b, 30
        ld      a, 5
        call    bf_fill
        ld      ix, distcode
        ld      hl, lengths
        ld      bc, 30
        jp      construct
bf_fill:
        ld      (hl), a
        inc     hl
        djnz    bf_fill
        ret

build_dynamic:
        ld      b, 5
        call    getbits
        ld      de, 257
        add     hl, de
        ld      (bd_nlen), hl
        ld      b, 5
        call    getbits
        inc     hl
        ld      (bd_ndist), hl
        ld      b, 4
        call    getbits
        ld      a, l
        add     a, 4
        ld      (bd_ncode), a
        ; code length code lengths, in the RFC's order
        ld      hl, lengths
        ld      b, 19
bd_z:
        ld      (hl), 0
        inc     hl
        djnz    bd_z
        ld      hl, cl_order
        ld      a, (bd_ncode)
        ld      b, a
bd_cl:
        push    bc
        push    hl
        ld      b, 3
        call    getbits
        ld      a, l
        pop     hl
        ld      e, (hl)
        inc     hl
        ld      d, 0
        push    hl
        ld      hl, lengths
        add     hl, de
        ld      (hl), a
        pop     hl
        pop     bc
        djnz    bd_cl
        ld      ix, lencode
        ld      hl, lengths
        ld      bc, 19
        call    construct
        ; literal/length and distance code lengths
        ld      hl, (bd_nlen)
        ld      de, (bd_ndist)
        add     hl, de
        ld      (bd_total), hl
        ld      hl, 0
        ld      (bd_index), hl
bd_len:
        ld      hl, (bd_index)
        ld      de, (bd_total)
        or      a
        sbc     hl, de
        jr      nc, bd_built
        ld      ix, lencode
        call    decode                  ; HL = symbol 0..18
        ld      a, l
        cp      16
        jr      nc, bd_rep
        call    bd_put                  ; a length
        jr      bd_len
bd_rep:
        cp      16
        jr      nz, bd_r17
        ld      hl, (bd_index)          ; repeat previous 3..6
        ld      a, h
        or      l
        ld      a, 9
        jp      z, inf_error
        dec     hl
        ld      de, lengths
        add     hl, de
        ld      a, (hl)
        ld      (bd_prev), a
        ld      b, 2
        call    getbits
        ld      a, l
        add     a, 3
        jr      bd_fillrep
bd_r17:
        cp      17
        jr      nz, bd_r18
        xor     a
        ld      (bd_prev), a
        ld      b, 3
        call    getbits
        ld      a, l
        add     a, 3
        jr      bd_fillrep
bd_r18:
        xor     a
        ld      (bd_prev), a
        ld      b, 7
        call    getbits
        ld      a, l
        add     a, 11
bd_fillrep:
        ld      b, a
bd_fr:
        push    bc
        ld      a, (bd_prev)
        call    bd_put
        pop     bc
        djnz    bd_fr
        jr      bd_len
bd_put:                                 ; lengths[index++] = A
        ld      hl, (bd_index)
        ld      de, lengths
        push    hl
        add     hl, de
        ld      (hl), a
        pop     hl
        inc     hl
        ld      (bd_index), hl
        ret
bd_built:
        ld      ix, lencode
        ld      hl, lengths
        ld      bc, (bd_nlen)
        call    construct
        ld      hl, (bd_nlen)
        ld      de, lengths
        add     hl, de
        ld      ix, distcode
        ld      bc, (bd_ndist)
        jp      construct

; codes: decode literals, lengths and distances until end of block
codes:
        ld      ix, lencode
        call    decode
        ld      a, h
        or      a
        jr      nz, co_len
        ld      a, l
        call    putbyte                 ; literal
        jr      codes
co_len:
        ld      a, l
        or      a
        ret     z                       ; 256: end of block
        dec     a                       ; symbol - 257
        cp      29
        ld      b, a
        ld      a, 10
        jp      nc, inf_error
        ld      a, b
        ld      l, a
        ld      h, 0
        push    hl
        add     hl, hl
        ld      de, len_base
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      (co_length), de
        pop     hl
        ld      de, len_extra
        add     hl, de
        ld      b, (hl)
        call    getbits
        ld      de, (co_length)
        add     hl, de
        ld      (co_length), hl
        ld      ix, distcode
        call    decode
        ld      a, l
        cp      30
        ld      a, 11
        jp      nc, inf_error
        push    hl
        add     hl, hl
        ld      de, dist_base
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      (co_dist), de
        pop     hl
        ld      de, dist_extra
        add     hl, de
        ld      b, (hl)
        call    getbits
        ld      de, (co_dist)
        add     hl, de                  ; distance
        ; copy from window[wptr - dist]
        ex      de, hl
        ld      hl, (wptr)
        or      a
        sbc     hl, de
        res     7, h
        ld      (co_src), hl
co_copy:
        ld      hl, (co_src)
        ld      a, (hl)
        inc     hl
        res     7, h
        ld      (co_src), hl
        call    putbyte
        ld      hl, (co_length)
        dec     hl
        ld      (co_length), hl
        ld      a, h
        or      l
        jr      nz, co_copy
        jp      codes

len_base    DW 3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258
len_extra   DB 0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0
dist_base   DW 1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073
            DW 4097,6145,8193,12289,16385,24577
dist_extra  DB 0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13
cl_order    DB 16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15

inf_sp      DW 0
inf_err     DB 0
if_last     DB 0
wptr        DW 0
in_ptr      DW 0
in_left     DW 0
comp_left   DS 3
bitbuf      DB 0
bitcnt      DB 0
zfh         DB 0
zmethod     DB 0
sk_skip     DS 3
sk_left     DS 3
sk_stride   DW 0
sk_page     DB 0
sk_ptr      DW 0
cs_len      DW 0
cs_n        DW 0
cs_offs     DS 32
dc_code     DW 0
dc_first    DW 0
dc_index    DW 0
bd_nlen     DW 0
bd_ndist    DW 0
bd_ncode    DB 0
bd_total    DW 0
bd_index    DW 0
bd_prev     DB 0
co_length   DW 0
co_dist     DW 0
co_src      DW 0
