;************************************************************************
; Diagnostic 3: AY register write/read-back test.
; For each (reg,value) in TESTS: write value, read register back,
; silence it (volume regs), print read-back byte as hex.
; Load with monitor R, run G8700.
; Expected if AY registers read back the latch: 05 09 0D 2A 64
; (regs 8,9,10,13,0).  FF (or anything else) means read-back differs.
;************************************************************************
AYCTRL      .EQU    $0060
AYDATA      .EQU    $0061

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
                CALL    AYWR            ; A=reg, E=data
                CALL    AYRD            ; A=reg -> A=value read
                CALL    PRBYTE
                LD      A,' '
                RST     $08
                ; silence volume regs after test (reg in stack? re-read table)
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

TESTS:          .DB     8,5, 9,9, 10,13, 13,42, 0,100, 0

AYWR:           PUSH    BC
                PUSH    AF              ; save register number
                LD      BC,AYCTRL
                OUT     (C),A           ; select register (A=reg)
                LD      A,E
                LD      BC,AYDATA
                OUT     (C),A
                POP     AF              ; A = register again (for AYRD)
                POP     BC
                RET

AYRD:           PUSH    BC
                LD      BC,AYCTRL
                OUT     (C),A           ; select register
                IN      A,(C)           ; read back
                POP     BC
                RET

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
