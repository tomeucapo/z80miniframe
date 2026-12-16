;************************************************************************
; Diagnostic: run SCAN continuously and print MATBUF as hex.
; Load with monitor R, run G8700, press keys and watch bytes change.
; No key pressed: FF FF FF FF FF FF FF FF
; SPACE: byte 8 (index 7) bit 4 = 0.  S: byte 2 bit 5 = 0.
; SHIFT: byte 2 bit 7 = 0 (left) or byte 7 bit 4 = 0 (right, also SPACE bit).
;************************************************************************
AYCTRL      .EQU    $0060
AYDATA      .EQU    $0061

                .ORG    $8700
START:          DI                      ; match game context (no IRQs)
                CALL    SCAN
                LD      HL,MATBUF
                LD      B,8
PRT:            LD      A,(HL)
                INC     HL
                CALL    PRBYTE
                LD      A,' '
                RST     $08
                DJNZ    PRT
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
                LD      E,A             ; A = nibble value (<16, caller masks)
                LD      D,0
                ADD     HL,DE
                LD      A,(HL)
                RST     $08
                RET

HEXTAB:         .DB     "0123456789ABCDEF",0

                ; --- copy of SCAN from shim.asm ---
SCAN:           PUSH    BC
                PUSH    DE
                PUSH    HL
                LD      BC,AYCTRL       ; ensure keyboard I/O dirs
                LD      A,7
                OUT     (C),A
                LD      A,(SHADOW7)
                LD      BC,AYDATA
                OUT     (C),A
                LD      HL,MATBUF
                LD      DE,POSCODE
                LD      A,8             ; counter in memory: BC is the
                LD      (SCANCTR),A     ; port address inside the loop
SCANLP:         LD      A,14            ; AY port A = column drive
                LD      BC,AYCTRL
                OUT     (C),A
                LD      A,(DE)
                INC     DE
                LD      BC,AYDATA
                OUT     (C),A
                LD      A,15            ; AY port B = row read
                LD      BC,AYCTRL
                OUT     (C),A
                IN      A,(C)
                LD      (HL),A
                INC     HL
                LD      A,(SCANCTR)
                DEC     A
                LD      (SCANCTR),A
                JR      NZ,SCANLP
                LD      A,14            ; columns idle (all high)
                LD      BC,AYCTRL
                OUT     (C),A
                LD      A,$FF
                LD      BC,AYDATA
                OUT     (C),A
                LD      A,(MATBUF+1)    ; left shift PA1/PB7
                BIT     7,A
                JR      Z,SCSH
                LD      A,(MATBUF+6)    ; right shift PA6/PB4
                BIT     4,A
                JR      Z,SCSH
                XOR     A
                JR      SCST
SCSH:           LD      A,1
SCST:           LD      (SHIFTDET),A
                POP     HL
                POP     DE
                POP     BC
                RET

MATBUF:         .DS     8
SHIFTDET:       .DB     0
SHADOW7:        .DB     $78
SCANCTR:        .DB     0
POSCODE:        .DB     $FE,$FD,$FB,$F7,$EF,$DF,$BF,$7F
                .END
