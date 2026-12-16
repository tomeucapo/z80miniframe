;************************************************************************
; Diagnostic 2: call the game's patched SNSMAT shim (at $8358 in the
; current build) for rows 8, 5, 3 and print the returned bytes.
; Load MANIC_MINER_Z80MF.hex first (R), then this file (R), run G8700.
; No key: FF FF FF.  SPACE held: first byte FE.
; S held: second byte FE.  F held: third byte has bit 3 = 0 (F7...).
;************************************************************************
SNSMAT      .EQU    $8358

                .ORG    $8700
START:          DI                      ; match game context (no IRQs)
                LD      A,8
                CALL    SNSMAT
                CALL    PRBYTE
                LD      A,' '
                RST     $08
                LD      A,5
                CALL    SNSMAT
                CALL    PRBYTE
                LD      A,' '
                RST     $08
                LD      A,3
                CALL    SNSMAT
                CALL    PRBYTE
                LD      A,13
                RST     $08
                LD      A,10
                RST     $08
                LD      C,200           ; ~165 ms between lines
DLY2:           LD      B,255
DLY1:           DJNZ    DLY1
                DEC     C
                JR      NZ,DLY2
                JR      START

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
