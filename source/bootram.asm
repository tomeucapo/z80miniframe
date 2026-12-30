;;
;; bootram.asm
;; BIOS-style boot RAM check (POST memory test), entry point BOOT_RAMTEST.
;; Called once from INIT in main.asm, after the device boot log lines.
;; Boot only: the test is destructive (see BOOT_RAMTEST below).
;;

include "globals.inc"

                extern CON_PRINT, CON_PUTC, CON_NL, PRHEXBYTE, PRHEXWORD

;------------------------------------------------------------------------------
; BIOS-style boot RAM test (POST memory check)
;
; Destructively tests every RAM byte from TEMPSTACK+1 to $FFFF: the
; whole 32 KiB RAM except the firmware variables and the boot stack
; below TEMPSTACK (calls and interrupts during the test only push
; below TEMPSTACK, never into the tested range). This includes the
; $FE00 sector buffer, unused this early and overwritten on first
; CF/FAT use. Each 1 KiB block is filled and verified with the
; patterns $00 $FF $55 $AA (same set as hardware test R) and, once
; the block passes, the "NN KB" counter field is rewritten in place:
; BACKSPACE moves back over the field on both outputs (VDP DELCHAR
; erases/moves left, a serial terminal just moves left), whereas CR
; would not move the VDP cursor at all. The last block is the short
; remainder up to $FFFF and still counts as one block, so a healthy
; 32 KiB RAM counts up to 32 KB.
;
; On a mismatch the failing address and expected/got bytes are
; reported on both outputs and the machine halts instead of booting
; BASIC on bad RAM. Boot only: never call this from the monitor or
; BASIC, where the tested range holds live program and data.
; The TMPDBF block is reused as scratch; nothing else runs at boot.
; Clobbers all registers.

BRT_KB          .EQU    TMPDBF          ; (1) 1 KiB blocks passed so far
BRT_PTR         .EQU    TMPDBF+1        ; (2) Current block start
BRT_END         .EQU    TMPDBF+3        ; (2) Current block end ($0000 wraps past $FFFF)
BRT_DISP        .EQU    TMPDBF+5        ; (1) Set once the counter field is on screen
BRT_NPAT        .EQU    TMPDBF+6        ; (1) Patterns left in this block
BRT_PATPTR      .EQU    TMPDBF+7        ; (2) Next pattern byte
BRT_FAILA       .EQU    TMPDBF+9        ; (2) Failing address
BRT_FAILX       .EQU    TMPDBF+11       ; (1) Expected pattern byte
BRT_FAILG       .EQU    TMPDBF+12       ; (1) Byte read back

BOOT_RAMTEST::
                LD        HL,BOOTMSG_RAM
                CALL      CON_PRINT
                XOR       A
                LD        (BRT_KB),A
                LD        (BRT_DISP),A
                LD        HL,TEMPSTACK+1
                LD        (BRT_PTR),HL
                CALL      BRT_UPDATE     ; Initial " 0 KB" field

BRT_BLOCK:
                LD        HL,(BRT_PTR)   ; Block start
                LD        BC,1024
                ADD       HL,BC          ; Block end; carry past $FFFF
                JR        C,BRT_ENDWRAP
                LD        D,H
                LD        E,L            ; DE = block end
                JR        BRT_ENDSET
BRT_ENDWRAP:    LD        DE,0           ; End wraps to $0000
BRT_ENDSET:     LD        (BRT_END),DE

                LD        HL,BOOT_RAM_PATTERNS
                LD        (BRT_PATPTR),HL
                LD        A,4
                LD        (BRT_NPAT),A
BRT_PATLOOP:
                LD        HL,(BRT_PATPTR)
                LD        C,(HL)         ; Pattern byte
                INC       HL
                LD        (BRT_PATPTR),HL

                LD        HL,(BRT_PTR)   ; Fill the block
                LD        DE,(BRT_END)
BRT_FILL:       LD        A,C
                LD        (HL),A
                INC       HL
                LD        A,H
                CP        D
                JR        NZ,BRT_FILL
                LD        A,L
                CP        E
                JR        NZ,BRT_FILL

                LD        HL,(BRT_PTR)   ; Verify the block
                LD        DE,(BRT_END)
BRT_VERIFY:     LD        A,(HL)
                CP        C
                JR        NZ,BRT_FAIL    ; HL = address, A = got, C = expected
                INC       HL
                LD        A,H
                CP        D
                JR        NZ,BRT_VERIFY
                LD        A,L
                CP        E
                JR        NZ,BRT_VERIFY

                LD        A,(BRT_NPAT)
                DEC       A
                LD        (BRT_NPAT),A
                JR        NZ,BRT_PATLOOP

                LD        A,(BRT_KB)     ; Block passed: count it, show it
                INC       A
                LD        (BRT_KB),A
                LD        HL,(BRT_END)
                LD        (BRT_PTR),HL   ; Next block start ($0000 = done)
                CALL      BRT_UPDATE
                LD        HL,(BRT_PTR)
                LD        A,H
                OR        L
                JP        NZ,BRT_BLOCK

                LD        HL,BOOTMSG_RAMOK
                CALL      CON_PRINT
                RET

; Rewrite the "NN KB" counter field at the cursor. The first call
; just prints it; later calls send BKSP over the previous 5-byte
; field first (see the note above), keeping the field a fixed
; width - a blank tens digit instead of a leading zero - so both
; outputs show the same counting line. Preserves nothing.
BRT_UPDATE:
                LD        A,(BRT_DISP)
                OR        A
                JR        Z,BRT_UPD_PRINT
                LD        B,5
BRT_UPD_BS:     LD        A,BKSP
                CALL      CON_PUTC
                DJNZ      BRT_UPD_BS
BRT_UPD_PRINT:
                LD        A,1
                LD        (BRT_DISP),A
                LD        A,(BRT_KB)
                LD        C,0            ; C = tens
BRT_UPD_TENS:   CP        10
                JR        C,BRT_UPD_UNITS
                SUB       10
                INC       C
                JR        BRT_UPD_TENS
BRT_UPD_UNITS:  LD        D,A            ; D = units (CON_PUTC preserves BC/DE)
                LD        A,C
                OR        A
                JR        NZ,BRT_UPD_TENSOK
                LD        A,' '
                JR        BRT_UPD_TENSP
BRT_UPD_TENSOK: ADD       A,'0'
BRT_UPD_TENSP:  CALL      CON_PUTC
                LD        A,D
                ADD       A,'0'
                CALL      CON_PUTC
                LD        HL,BOOTMSG_KB  ; " KB": 5-byte field in total
                CALL      CON_PRINT
                RET

BRT_FAIL:
                LD        (BRT_FAILA),HL ; Failing address
                LD        (BRT_FAILG),A  ; Byte read back
                LD        A,C
                LD        (BRT_FAILX),A  ; Expected pattern
                CALL      CON_NL
                LD        HL,BOOTMSG_RAMFAIL1
                CALL      CON_PRINT
                LD        HL,(BRT_FAILA)
                CALL      PRHEXWORD
                LD        HL,BOOTMSG_RAMFAIL2
                CALL      CON_PRINT
                LD        A,(BRT_FAILX)
                CALL      PRHEXBYTE
                LD        HL,BOOTMSG_RAMFAIL3
                CALL      CON_PRINT
                LD        A,(BRT_FAILG)
                CALL      PRHEXBYTE
                CALL      CON_NL
BRT_HALT:       DI
                HALT
                JR        BRT_HALT

BOOTMSG_RAM:    .BYTE     "RAM test: ",0
BOOTMSG_KB:     .BYTE     " KB",0
BOOTMSG_RAMOK:  .BYTE     " OK",CR,LF,0
BOOTMSG_RAMFAIL1: .BYTE   "RAM FAIL at $",0
BOOTMSG_RAMFAIL2: .BYTE   " expected $",0
BOOTMSG_RAMFAIL3: .BYTE   " got $",0
BOOT_RAM_PATTERNS: .BYTE  $00,$FF,$55,$AA

                .end
