; ---------------------------------------------------------------------------
; Next-Run: what the engine and the scenery page (scnpage.asm) share
; ---------------------------------------------------------------------------
SCN_PAGE    EQU 212                     ; the scenery code page (.nex bank 106), in slot 6 via sc_call
SCN_ENTRY   EQU 0C000h                  ; its jump table: +0 init, +3 stage, +6 tick, +9 draw
SCN_PG      EQU 175                     ; CPU 0 2000h-3FFFh, then E000h-3DFFFh (NEXTRUN.DAT): 175-199
SPR_IDX_PG  EQU 139                     ; NEXTRUN.SPR: index page
SPR_PAT_PG  EQU 140                     ; and its pattern pages (up to 35: 140-174)
SCN_BUFPG   EQU 209                     ; sprite attribute buffers (E000h, E200h when in slot 7)
SCN_HW      EQU 88                      ; hardware sprites 0-87: the scenery (the ISR writes them)
CAR_SPR     EQU 88                      ; the car and passengers from sprite 88 (on top)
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
