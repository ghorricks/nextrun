; ---------------------------------------------------------------------------
; Next-Run: what the engine and the scenery page (scnpage.asm) share
; ---------------------------------------------------------------------------
SCN_PAGE    EQU 212                     ; the scenery code page (.nex bank 106), in slot 6 via sc_call
SCN_ENTRY   EQU 0C000h                  ; its jump table: +0 init, +3 stage, +6 tick, +9 draw
SCN_PG      EQU 175                     ; CPU 0 2000h-3FFFh, then E000h-3DFFFh (NEXTRUN.DAT): 175-199
SPR_IDX_PG  EQU 139                     ; NEXTRUN.SPR: index page
SPR_PAT_PG  EQU 140                     ; and its pattern pages (up to 35: 140-174)
SCN_BUFPG   EQU 209                     ; sprite attribute buffers (E000h, E200h when in slot 7)
SCN_HW      EQU 58                      ; hardware sprites 0-57: the scenery (the ISR writes them)
CAR_SPR     EQU 58                      ; the car and passengers from sprite 58 (40), then
SMK_SPR     EQU 98                      ; the smoke 98-127 (on top: as the arcade, over the car)
SMK_PAL     EQU 15                      ; its sprite palette; its patterns go with the scenery's
SMK_REC     EQU 0E400h                  ; (SCN_BUFPG in slot 7) the smoke for the next picture:
SMK_LEN     EQU 12                      ; mask, first (word), tw, th, w, h, tiles, scale, x, y, mirrors
TRF_N       EQU 0E43Fh                  ; (SCN_BUFPG) the traffic's vis records for this picture:
TRF_VIS     EQU 0E440h                  ; how many, then 8 x 22 (trafgame.asm)
SMK_BREC    EQU 0F0h                    ; and in each attribute buffer at +1F0h, with the
                                        ; frame's first pattern after it
scn_show    EQU 7CF0h                   ; (word) the buffer the ISR shows
scn_next    EQU 7CF2h                   ; (word) the one for the picture being drawn (shown at the flip)
DBG_ON      EQU 5E00h                   ; D key debug text: on (byte)
DBG_TXT     EQU 5E10h                   ; its lines: DBG_LINES of DBG_W bytes (40 characters, 0)
DBG_W       EQU 41
DBG_LINES   EQU 6
TOPBAND     EQU 48                      ; layer 2 palette entry of the top band (red: sprites ran out)
KNUM        EQU 192                     ; copper road: road and roadside x scaled by KNUM/256
HUD_PAGE    EQU 213                     ; the HUD's code page (.nex bank 106, after the scenery's), slot 6 via hd_call
HUD_ENTRY   EQU 0C000h                  ; its jump table: +0 init, +3 update, +6 all again, +9 bonus tick

; the title logo (NEXTRUN.SPR's last pages): its 9 pictures at index (0D0h + u) * 32, their
; patterns numbered from LOGO_PAT0 (the converter's SP_OUT + 112 = page 216, as in the game)
LOGO_PG     EQU 216                     ; pages 216-218
LOGO_PAT0   EQU (216-104)*64
LOGO_N      EQU 192
LOGO_NF     EQU 9
FE_PAGE     EQU 220                     ; the front end's code page (.nex bank 110), slot 6 via fe_call
FE_ENTRY    EQU 0C000h                  ; +0 title (returns when a game starts)
MD_IDX_PG   EQU 68                      ; the Mega Drive traffic index (pages 69-72 its patterns, at 1C00h the palettes)
MD_TPG      EQU 69
MD_FPG      EQU 221                     ; the Mega Drive Ferrari's 10 poses (221-223)
ARC_TGB     EQU (50-140)*64               ; the arcade traffic's first pattern in scnpage's numbering
MD_TGB      EQU (MD_TPG-140)*64
