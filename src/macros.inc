; Next-Run: nextreg and mul macros (engine.asm, scnpage.asm)
NREG    MACRO   reg, val
        DB      0EDh, 091h, reg, val
        ENDM
NREGA   MACRO   reg
        DB      0EDh, 092h, reg
        ENDM
MULDE   MACRO
        DB      0EDh, 030h
        ENDM
