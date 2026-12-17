; ---------------------------------------------------------------------------
; Next-Run: the road split at the end of stages 1-4 (CannonBall OInitEngine
; check_road_split / init_split1-10 / init_split_next_level).
;
; At the end of a stage the split section's track is loaded, the road widens
; into two roads (road 1 drawn mirrored), the route is fixed by which road the
; car is on when they are 168h apart (car_x > 0: road 0, the right-hand stage),
; the other road is removed, the road merges back, and the next stage starts:
; one row down the pyramid, +1 for the right-hand route.
;
; road_ctrl: 0 both roads, 1 both with road 1 mirrored (ROAD_BOTH_P0_INV),
;            2 road 0 only (ROAD_R0_SPLIT), 3 road 1 only, mirrored (ROAD_R1_SPLIT)
; ---------------------------------------------------------------------------

SPLIT_PAGE  EQU 95                      ; NEXTRUN.DAT page of the split section
RD_WIDTH_MERGE EQU 0D4h

split_state DB  0
road_ctrl   DB  0
rw_orig     DW  0                       ; road_width_orig
rw_merge    DW  0                       ; road_width_merge
route_sel   DB  0                       ; 0 or FFh (road 0 kept)
route_upd   DB  0
stage_off   DB  0                       ; pyramid row * 8 + column
width_old   DW  0                       ; for keeping the car on its road as the width changes

stage_ids8  DB  0, 1, 3, 6, 10          ; first stage index of each pyramid row

; stage_from_off: A = stage index (0-14) for stage_off
stage_from_off:
        ld      a, (stage_off)
        ld      c, a
        rrca
        rrca
        rrca
        and     7                       ; row
        ld      e, a
        ld      d, 0
        ld      hl, stage_ids8
        add     hl, de
        ld      a, c
        and     7                       ; column
        add     a, (hl)
        ret

; off_from_stage: stage_off for stage index (stage)
off_from_stage:
        ld      a, (stage)
        ld      b, 0                    ; row
        ld      hl, stage_ids8+1
ofs_l:
        cp      (hl)
        jr      c, ofs_got
        inc     hl
        inc     b
        ld      c, a
        ld      a, b
        cp      4
        ld      a, c
        jr      c, ofs_l
ofs_got:
        dec     hl
        sub     (hl)                    ; column
        ld      c, a
        ld      a, b
        add     a, a
        add     a, a
        add     a, a
        add     a, c
        ld      (stage_off), a
        ret

; road_curve: NZ if the road at the current position bends (CannonBall road_curve)
road_curve:
        ld      hl, (road_pos+2)
        ld      de, CURV
        add     hl, de
        ld      a, (hl)
        or      a
        ret

; pos16: HL = road_pos >> 16
pos16:
        ld      hl, (road_pos+2)
        ret

; check_split: called every tick before the width/height events
check_split:
        ld      a, (split_state)
        or      a
        jr      nz, cs_state
        ; state 0: no split yet. The goal's bonus done: a new game
        ld      a, (bon_st)
        cp      5
        jr      nz, cs_bon
        xor     a
        ld      (bon_st), a
        ld      hl, stats_new
        call    b0_call
        jp      reload_stage1
cs_bon:
        ; near the end of the last stage: the goal (bonus)
        ld      a, (stage_off)
        cp      32
        jr      c, cs_ng
        ld      a, (bon_st)
        or      a
        jr      nz, cs_ng
        call    pos16
        ld      de, ROAD_END            ; at the stage's end (its road goes on 320 more)
        call    cmps
        jr      c, cs_ng
        ld      a, 1
        ld      (bon_st), a
cs_ng:
        call    pos16
        ld      de, ROAD_END+1
        call    cmps                    ; pos < ROAD_END + 1 ?
        ret     c
        ld      a, (stage_off)
        cp      32                      ; rows 0-3 split; the last row: the goal
        jp      c, init_split1
        call    pos16                   ; braking: stopped by force before the road's data
        ld      de, ROAD_END+100h       ; runs out
        call    cmps
        ret     c
        ld      hl, 0
        ld      (speed), hl
        ret
cs_state:
        cp      2
        jr      nz, cs_3
        call    pos16                   ; split: widen from position 3Fh
        ld      de, 3Fh
        call    cmps
        ret     c
        jp      init_split2
cs_3:
        cp      3
        jp      z, init_split2
        cp      4
        jp      z, init_split3
        cp      5
        jr      nz, cs_6
        call    road_curve
        ret     nz
        ld      a, 6
        ld      (split_state), a
        jp      init_split5
cs_6:
        cp      6
        jp      z, init_split5
        cp      7
        jp      z, init_split6
        cp      8
        jr      nz, cs_9
        ld      a, 9                    ; (traffic would be told here)
        ld      (split_state), a
        ret
cs_9:
        cp      11
        jp      c, init_split9          ; 9, 10
        jp      init_split10            ; 11-15

; init_split1: start of the split section
init_split1:
        ld      a, 2
        ld      (split_state), a
        ld      a, 1
        ld      (road_ctrl), a          ; both roads, road 1 mirrored
        ld      hl, (road_width+2)
        ld      (rw_orig), hl
        ld      hl, 0
        ld      (road_pos), hl
        ld      (road_pos+2), hl
        ld      a, SPLIT_PAGE - 40
        call    load_block              ; split track into pages 46-48
        call    track_in                ; its curves and width/height events
        ld      hl, SCN_ENTRY+15        ; and its scenery: the checkpoint
        jp      sc_call

; width during the split: ((pos - 3Fh) << 3) + road_width_orig
split_width:
        call    pos16
        ld      de, 3Fh
        or      a
        sbc     hl, de
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, (rw_orig)
        add     hl, de
        ld      (road_width+2), hl
        ret

init_split2:
        ld      a, 3
        ld      (split_state), a
        call    split_width
        ld      de, 100h
        call    cmps                    ; width < 100h ?
        ret     c
        ld      a, (route_upd)
        and     0FEh
        ld      (route_upd), a
        ; fall into init_split3
init_split3:
        ld      a, 4
        ld      (split_state), a
        call    split_width
        ld      a, (route_upd)
        and     1
        jr      nz, is3_wide
        ld      de, 169h
        call    cmps                    ; width <= 168h ?
        jr      c, is3_wide
        ; the route is chosen now: which road is the car on?
        ld      a, (route_upd)
        or      1
        ld      (route_upd), a
        xor     a
        ld      (route_sel), a
        ld      hl, (car_x)
        bit     7, h
        jr      nz, is3_go
        ld      a, h
        or      l
        jr      z, is3_go
        ld      a, 0FFh                 ; car_x > 0: road 0, the right-hand route
        ld      (route_sel), a
        ld      hl, stage_off
        inc     (hl)
is3_go:
        ld      a, (route_sel)          ; the horizon: its way for this fork; the right
        ld      (hz_pdir), a            ; fork's bends mirror the view from here
        cpl
        and     1
        ld      (hz_mir), a
        ld      hl, (hz_traw)
        ld      (hz_t0), hl
        ld      hl, split_trans         ; the next stage's colours and horizon come in
        call    b0_call
is3_wide:
        ld      hl, (road_width+2)
        ld      de, 301h
        call    cmps                    ; width > 300h ?
        ret     c
        ; fall into init_split4
init_split4:
        ld      a, 5
        ld      (split_state), a
        ld      a, (route_sel)
        or      a
        ld      a, 2                    ; road 0 only
        jr      nz, is4_r
        inc     a                       ; road 1 only (mirrored)
is4_r:
        ld      (road_ctrl), a
        call    road_curve
        ret     nz
        ; fall into init_split5
init_split5:
        ld      a, 6
        ld      (split_state), a
        call    road_curve
        ret     z
        ; fall into init_split6
init_split6:
        ld      a, 7
        ld      (split_state), a
        call    road_curve
        ret     nz
        ; fall into init_split7
init_split7:
        ld      a, 8
        ld      (split_state), a
        xor     a
        ld      (road_ctrl), a          ; both roads again
        ld      a, (route_sel)
        cpl
        ld      (route_sel), a
        ld      hl, (road_width+2)
        add     hl, hl                  ; width * 2
        or      a
        jr      nz, is7_p
        call    neg_hl
is7_p:
        ld      de, (car_x)
        add     hl, de
        ld      (car_x), hl             ; the kept road becomes the other road of the pair
        call    pos16
        ld      (rw_orig), hl
        ld      hl, (road_width+2)
        srl     h
        rr      l
        srl     h
        rr      l
        srl     h
        rr      l
        ld      (rw_merge), hl
        ret

; the road merges back to the normal width
init_split9:
        ld      a, 10
        ld      (split_state), a
        call    pos16
        ld      de, (rw_orig)
        or      a
        sbc     hl, de                  ; pos - orig
        ex      de, hl
        ld      hl, (rw_merge)
        or      a
        sbc     hl, de
        add     hl, hl
        add     hl, hl
        add     hl, hl                  ; d0 (16-bit, unsigned compare as the arcade)
        push    hl
        ld      de, RD_WIDTH_MERGE+1
        or      a
        sbc     hl, de
        pop     hl
        jr      nc, is9_w
        ld      hl, RD_WIDTH_MERGE
        ld      (road_width+2), hl
        jr      init_split10
is9_w:
        ld      (road_width+2), hl
        ret

init_split10:
        ld      a, 11
        ld      (split_state), a
        call    pos16
        ld      de, 181h
        call    cmps                    ; pos <= 180h ?
        ret     c
        xor     a
        ld      (split_state), a
        ld      a, (stage_off)          ; next row of the pyramid
        add     a, 8
        ld      (stage_off), a
        ; fall into next_level

; next_level: the next stage follows on from the split: position 0, its
; track, colours and path; the road, car and height state carry on
next_level:
        ld      hl, 0
        ld      (road_pos), hl
        ld      (road_pos+2), hl
        call    stage_from_off
        ld      (stage), a
        ld      b, a
        add     a, a
        add     a, b
        add     a, 6                    ; its first page in NEXTRUN.DAT
        call    load_block              ; colours and horizon changed during the split
        call    track_in
        call    hz_target
        ld      hl, route_next          ; the route map
        call    b0_call
        ld      hl, stats_next          ; checkpoint sound, the new stage's lap time
        call    b0_call
        ld      hl, SCN_ENTRY+12        ; its scenery list (the objects on the way stay)
        call    sc_call
        ld      hl, stage_hud
        jp      b0_call

; reload_stage1: after the last row, back to stage 1 from the start
reload_stage1:
        xor     a
        ld      (stage), a
        jp      start_stage

; track_in: curves and width/height events of the loaded block (page 46) into work
; RAM, from its first event; the path is read from pages 47-48 as it is needed
track_in:
        NREG    57h, STAGE_PAGE0
        ld      hl, 0E000h+I_WH
        ld      de, WHLIST
        ld      bc, 256
        ldir
        ld      hl, 0E000h+I_CURV
        ld      de, CURV
        ld      bc, ROAD_END+320
        ldir
        ld      a, (0E000h+I_NWH)
        ld      (nwh), a
        xor     a
        ld      (wh_offset), a
        ld      a, 1
        ld      (x_first), a
        ret

; keep_on_road: as the road width changes, move the car with its road
; (OFerrari set_ferrari_x): car_x += change, negated when car_x < 0. Every tick.
keep_on_road:
        ld      hl, (road_width+2)
        ld      de, (width_old)
        ld      (width_old), hl
        or      a
        sbc     hl, de
        ret     z
        ld      a, (car_x+1)
        bit     7, a
        jr      z, kor_p
        call    neg_hl
kor_p:
        ld      de, (car_x)
        add     hl, de
        ld      (car_x), hl
        ret
