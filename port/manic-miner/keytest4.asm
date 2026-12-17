;************************************************************************
; Diagnostic 4: test the game's WRTPSG/RDPSG shim (loaded at $8300).
; Load MANIC_MINER_Z80MF.hex first (R), then this file (R), run G8700.
; Writes 5,9,13 to regs 8,9,10 and $78 to reg 7, reads each back
; with RDPSG and prints: expected "05 09 0D 78 " per line.
; If it hangs inside the shim, the screen freezes mid-line.
;************************************************************************
WRTPSG      .EQU    $8300
RDPSG       .EQU    $834D

                .ORG    $8700
START:          DI
                LD      HL,TESTS
TLOOP:          LD      A,(HL)
                OR      A
                JR      Z,TEND
                INC     HL
                LD      E,(HL)
                INC     HL
                PUSH    HL
                CALL    WRTPSG          ; A=reg, E=data
                CALL    RDPSG           ; A=reg -> A=read-back
                CALL    PRBYTE
                LD      A,' '
                RST     $08
                POP     HL
                JR      TLOOP
TEND:           LD      A,13
                RST     $08
                LD      A,10
                RST     $08
                LD      C,200
DLY2:           LD      B,255
DLY1:           DJNZ    DLY1
                DEC     C
                JR      NZ,DLY2
                JR      START

TESTS:          .DB     8,5, 9,9, 10,13, 7,$78, 0

PRBYTE:         PUSH    BC
                PUSH    HL
                LD      C,A
                RRCA
                RRCA
                RRCA
                RRCA
                AND     $0F
                CALL    PRNIB
                LD      A,C
                AND     $0F
                CALL    PRNIB
                POP     HL
                POP     BC
                RET

PRNIB:          LD      HL,HEXTAB
                LD      E,A
                LD      D,0
                ADD     HL,DE
                LD      A,(HL)
                RST     $08
                RET

HEXTAB:         .DB     "0123456789ABCDEF",0
                .END
