;;
;; keyboard.asm
;; Keyboard driver
;;
;; Code and computer schematics are released under
;; the therms of the GNU GPL License 3.0 and in the form of "as is", without no
;; kind of warranty: you can use them at your own risk.
;; You are free to use them for any non-commercial use: you are only asked to
;; maintain the copyright notices, include this advice and the note to the 
;; attribution of the original version to Tomeu Capó, if you intend to
;; redistribuite them.

include "globals.inc"
include "psg.inc"
include "keyboard.inc"

        extern CON_PRINT, CON_PUTC, CON_NL, PRHEXBYTE
        extern PSGIOCFG
        extern PAUSE
        extern VDP_SETCOLOR

;;
;; Keyboard state initialization and public entry points.
;;
KB_INIT::
    PUSH AF
    PUSH BC
    PUSH HL

    XOR A
    LD (KBDCHAR), A
    LD (KBDCHARREADY), A
    LD (LASTKEYCODE), A
    LD (KBMODSTATE), A

    ; Default text colours (VDP_DEFAULT_COLOR $F5): white on light blue.
    LD A, 15
    LD (SCR_COLOR_FG), A
    LD A, 5
    LD (SCR_COLOR_BG), A

    LD A, $FF
    LD (KBDROWMSK), A
    LD (KBDCOLMSK), A
    LD (KBDHELDROW), A
    LD (KBDHELDCOL), A

    LD HL, KEYS_LOWCASE
    CALL KB_SETMAP

    POP HL
    POP BC
    POP AF
    RET

KB_KEYSCAN::
    PUSH AF
    PUSH BC
    PUSH DE
    PUSH HL
    CALL KB_POLL
    LD A, (KBDCHARREADY)
    OR A
    JR Z, KB_KEYSCAN_EMPTY
    LD A, (KBDCHAR)
    LD (LASTKEYCODE), A
    JR KB_KEYSCAN_EXIT
KB_KEYSCAN_EMPTY:
    XOR A
    LD (LASTKEYCODE), A
KB_KEYSCAN_EXIT:
    POP HL
    POP DE
    POP BC
    POP AF
    RET

KB_CKINCHAR::
    PUSH BC
    PUSH DE
    PUSH HL
    CALL KB_POLL
    LD A, (KBDCHARREADY)
    OR A
    POP HL
    POP DE
    POP BC
    RET

;;
;; KB_GETCHAR blocks until a new key is pressed. A key is queued once until
;; its matrix position is released; the UART can still be polled separately.
;;
KB_GETCHAR::
    PUSH BC
    PUSH DE
    PUSH HL
KB_GETCHAR_WAIT:
    CALL KB_POLL
    LD A, (KBDCHARREADY)
    OR A
    JR Z, KB_GETCHAR_WAIT

    XOR A
    LD (KBDCHARREADY), A
    LD A, (KBDCHAR)
    LD (LASTKEYCODE), A
    POP HL
    POP DE
    POP BC
    RET

;;
;; KB_WAITKEY_TMO - like KB_GETCHAR, but with a timeout measured in PIT
;; ticks (1 tick = 20ms, 50 ticks = 1 second on Z80AIO).
;;   Input:  DE = timeout in PIT ticks; 0 waits forever.
;;   Output: A = character with NZ set if a key arrived;
;;           A = 0 with Z set if the timeout expired.
;; BC, DE and HL are preserved.
;;
;; Interrupts are enabled while waiting: this routine is reached through
;; RST $20, which enters with DI, and the PIT tick would never advance
;; (no cursor blink, no timeout) if they stayed disabled. The routine
;; therefore returns with interrupts enabled; RST $20 re-enables them
;; anyway on its way out.
;;
;; The start tick and the timeout are kept in two scratch words on the
;; stack (below the saved BC/DE/HL), because KB_POLL clobbers BC/DE/HL.
;; Elapsed time is computed with 16-bit unsigned subtraction, so it stays
;; correct across a PIT_TICKS wrap as long as the timeout itself is
;; shorter than 65536 ticks (~21.8 minutes); BASIC GETKEY(n) limits this
;; to at most 255 seconds (12750 ticks).
;;
KB_WAITKEY_TMO::
    PUSH BC
    PUSH DE
    PUSH HL
    PUSH DE                      ; Scratch: timeout ticks (DE on entry)
    PUSH HL                      ; Scratch: start tick (filled in below)

    DI                           ; Snapshot PIT_TICKS without a torn read
    LD DE, (PIT_TICKS)
    EI
    LD HL, 0
    ADD HL, SP                     ; HL = SP (there is no LD HL,SP on the Z80)
    LD (HL), E
    INC HL
    LD (HL), D                    ; Scratch[0..1] = start tick

KB_TMO_WAIT:
    CALL KB_POLL
    LD A, (KBDCHARREADY)
    OR A
    JR NZ, KB_TMO_GOTKEY

    LD HL, 0
    ADD HL, SP                     ; HL = SP (there is no LD HL,SP on the Z80)
    INC HL
    INC HL
    LD A, (HL)                   ; Timeout == 0?
    INC HL
    OR (HL)
    JR Z, KB_TMO_WAIT            ; Yes: wait forever

    DI                           ; Snapshot PIT_TICKS without a torn read
    LD DE, (PIT_TICKS)
    EI

    LD HL, 0
    ADD HL, SP                     ; HL = SP (there is no LD HL,SP on the Z80)
    LD C, (HL)                   ; BC = start tick
    INC HL
    LD B, (HL)
    LD A, E                      ; DE = now - start (16-bit unsigned)
    SUB C
    LD E, A
    LD A, D
    SBC A, B
    LD D, A

    INC HL
    LD C, (HL)                   ; BC = timeout ticks
    INC HL
    LD B, (HL)
    LD A, E                      ; Carry set if elapsed < timeout
    SUB C
    LD A, D
    SBC A, B
    JR C, KB_TMO_WAIT

    XOR A                        ; Timeout: A = 0, Z set
    JR KB_TMO_EXIT

KB_TMO_GOTKEY:
    XOR A
    LD (KBDCHARREADY), A
    LD A, (KBDCHAR)
    LD (LASTKEYCODE), A
    OR A                         ; NZ: a character (never 0) was received

KB_TMO_EXIT:
    POP HL                       ; Discard start-tick scratch
    POP DE                       ; Discard timeout scratch
    POP HL
    POP DE
    POP BC
    RET

KB_READKEY::
    JP KB_GETCHAR

;;
;; Poll the matrix and queue a debounced character on a new key-down.
;;
KB_POLL:
    LD A, (KBDCHARREADY)
    OR A
    RET NZ

    CALL KB_SCANKEYS
    OR A
    JR Z, KB_POLL_NO_KEY

    LD (KBDCHAR), A
    LD A, (KBDROWMSK)
    LD B, A
    LD A, (KBDHELDROW)
    CP B
    JR NZ, KB_POLL_NEW_KEY
    LD A, (KBDCOLMSK)
    LD B, A
    LD A, (KBDHELDCOL)
    CP B
    JR Z, KB_POLL_DUPLICATE

KB_POLL_NEW_KEY:
    LD A, (KBDROWMSK)
    LD (KBDHELDROW), A
    LD A, (KBDCOLMSK)
    LD (KBDHELDCOL), A

    ; Confirm the same matrix position after 5 ms to reject switch bounce.
    LD BC, 50
    CALL PAUSE
    CALL KB_SCANKEYS
    OR A
    JR Z, KB_POLL_BOUNCE
    LD B, A
    LD A, (KBDROWMSK)
    LD C, A
    LD A, (KBDHELDROW)
    CP C
    JR NZ, KB_POLL_BOUNCE
    LD A, (KBDCOLMSK)
    LD C, A
    LD A, (KBDHELDCOL)
    CP C
    JR NZ, KB_POLL_BOUNCE

    LD A, B
    ; CTRL+1..8 / C=+1..8 select the global text colour and are not queued
    ; as characters (the digit must not be typed).
    CALL KB_TRY_COLOR_KEY
    JR C, KB_POLL_COLOR_KEY
    LD (KBDCHAR), A
    LD A, 1
    LD (KBDCHARREADY), A
    RET

KB_POLL_COLOR_KEY:
    XOR A
    LD (KBDCHAR), A
    LD (KBDCHARREADY), A
    RET

KB_POLL_DUPLICATE:
    XOR A
    LD (KBDCHAR), A
    RET

KB_POLL_BOUNCE:
KB_POLL_NO_KEY:
    LD A, $FF
    LD (KBDHELDROW), A
    LD (KBDHELDCOL), A
    XOR A
    LD (KBDCHAR), A
    RET

;;
;; Scan the C64 matrix. Shift, right-shift, CTRL and C= are modifiers, not
;; characters. CTRL/C= combined with keys 1-8 select the text colour (see
;; KB_TRY_COLOR_KEY); KBMODSTATE records every modifier held during the scan.
;; Return a keymap character in A, or zero if no printable key is down.
;;
;; Matrix wiring: AY port A drives C64 columns (PA0..PA7), port B reads rows
;; (PB0..PB7), both active low. The keymap is laid out as [PA][PB].
;;
KB_SCANKEYS:
    CALL PSGIOCFG

    XOR A
    LD (KBMODSTATE), A
    LD HL, KEYS_LOWCASE
    CALL KB_SETMAP

    ; First pass detects SHIFT, CTRL and C=, regardless of scan order.
    LD A, MASK
KB_SCAN_SHIFT:
    CALL KB_READ_ROWS
    LD A, (KBDCOLMSK)
    CP $FD                         ; C64 left shift: PA1, PB7
    JR NZ, KB_CHECK_RIGHT_SHIFT
    LD A, (KBDROWMSK)
    AND $80
    JR Z, KB_SHIFT_PRESSED
KB_CHECK_RIGHT_SHIFT:
    LD A, (KBDCOLMSK)
    CP $BF                         ; C64 right shift: PA6, PB4
    JR NZ, KB_CHECK_MODS
    LD A, (KBDROWMSK)
    AND $10
    JR Z, KB_SHIFT_PRESSED
    JR KB_NEXT_SHIFT
KB_CHECK_MODS:
    LD A, (KBDCOLMSK)
    CP $7F                         ; C64 CTRL/C= column: PA7
    JR NZ, KB_NEXT_SHIFT
    LD A, (KBDROWMSK)
    AND $20                        ; C= key: PB5
    JR NZ, KB_CHECK_CTRL_MOD
    LD A, (KBMODSTATE)
    OR KBMOD_CBM
    LD (KBMODSTATE), A
KB_CHECK_CTRL_MOD:
    LD A, (KBDROWMSK)
    AND $04                        ; CTRL key: PB2
    JR NZ, KB_NEXT_SHIFT
    LD A, (KBMODSTATE)
    OR KBMOD_CTRL
    LD (KBMODSTATE), A
KB_NEXT_SHIFT:
    LD A, (KBDCOLMSK)
    SCF
    RRA                            ; Walk active-low bit down through PA7..PA0
    JP C, KB_SCAN_SHIFT
    JR KB_SCAN_KEY_START

KB_SHIFT_PRESSED:
    LD A, (KBMODSTATE)
    OR KBMOD_SHIFT
    LD (KBMODSTATE), A
    LD HL, KEYS_UPCASE
    CALL KB_SETMAP
    JR KB_NEXT_SHIFT

KB_SCAN_KEY_START:
    ; C= held: alphabetic keys produce their left-side graphic glyphs
    ; (KEYS_CBMGRAPHICS) instead of letters, regardless of SHIFT. Digits
    ; still return '1'..'8' from that map so KB_TRY_COLOR_KEY can consume
    ; them as colour keys.
    LD A, (KBMODSTATE)
    AND KBMOD_CBM
    JR Z, KB_SCAN_KEY_START_CONT
    LD HL, KEYS_CBMGRAPHICS
    CALL KB_SETMAP
KB_SCAN_KEY_START_CONT:
    LD A, MASK
KB_SCAN_KEY:
    CALL KB_READ_ROWS
    LD A, (KBDROWMSK)
    CP $FF
    JR Z, KB_NEXT_KEY

    CALL KB_REMOVE_SHIFT
    LD A, (KBDROWMSK)
    CP $FF
    JR Z, KB_NEXT_KEY
    CALL KB_KEYCODE
    OR A
    RET NZ                         ; Ignore unmapped keys and modifier keys

KB_NEXT_KEY:
    LD A, (KBDCOLMSK)
    SCF
    RRA                            ; Walk active-low bit down through PA7..PA0
    JP C, KB_SCAN_KEY
    LD A, $FF
    LD (KBDROWMSK), A
    LD (KBDCOLMSK), A
    XOR A
    RET

;;
;; Drive one column on AY port A and read the row mask from port B.
;;
KB_READ_ROWS:
    LD (KBDCOLMSK), A
    LD A, AYPORTA
    LD BC, AYCTRL
    OUT (C), A
    LD A, (KBDCOLMSK)
    LD BC, AYDATA
    OUT (C), A
    LD A, AYPORTB
    LD BC, AYCTRL
    OUT (C), A
    IN A, (C)
    LD (KBDROWMSK), A
    RET

KB_REMOVE_SHIFT:
    LD A, (KBDCOLMSK)
    CP $FD                         ; Left shift column (PA1)
    JR NZ, KB_REMOVE_RIGHT_SHIFT
    LD A, (KBDROWMSK)
    OR $80                         ; Ignore left shift row (PB7)
    LD (KBDROWMSK), A
    RET
KB_REMOVE_RIGHT_SHIFT:
    CP $BF                         ; Right shift column (PA6)
    JR NZ, KB_REMOVE_MODS
    LD A, (KBDROWMSK)
    OR $10                         ; Ignore right shift row (PB4)
    LD (KBDROWMSK), A
    RET
KB_REMOVE_MODS:
    CP $7F                         ; CTRL/C= column (PA7)
    RET NZ
    LD A, (KBDROWMSK)
    OR $24                         ; Ignore CTRL (PB2) and C= (PB5) rows
    LD (KBDROWMSK), A
    RET

;;
;; KB_TRY_COLOR_KEY - CTRL+1..8 / C=+1..8 select the global text colour.
;;   Input:  A = debounced keymap character.
;;   Output: Carry set if the key was consumed as a colour key (the digit
;;           must not be queued); Carry clear and A = original character
;;           otherwise. BC/DE/HL are preserved on both paths.
;;   Only text modes 0 and 1 are affected; in other modes the character is
;;   passed through untouched.
;;
KB_TRY_COLOR_KEY:
    LD E, A                        ; E keeps the character (restored by POP DE)
    PUSH BC
    PUSH DE
    PUSH HL

    ; Digit index (0..7) in C, accepting '1'..'8' and SHIFT+1..8 symbols.
    LD A, E
    CP '1'
    JR C, KB_COLOR_CHECK_SHIFTED
    CP '9'
    JR NC, KB_COLOR_CHECK_SHIFTED
    SUB '1'
    LD C, A
    JR KB_COLOR_HAVE_DIGIT
KB_COLOR_CHECK_SHIFTED:
    LD HL, KB_SHIFTED_DIGITS
    LD B, 0
KB_COLOR_SHIFTED_LOOP:
    LD A, E
    CP (HL)
    JR Z, KB_COLOR_SHIFTED_FOUND
    INC HL
    INC B
    LD A, B
    CP 8
    JR NZ, KB_COLOR_SHIFTED_LOOP
    JR KB_COLOR_NOT_CONSUMED
KB_COLOR_SHIFTED_FOUND:
    LD C, B
KB_COLOR_HAVE_DIGIT:
    LD A, (SCR_MODE)
    CP 2
    JR NC, KB_COLOR_NOT_CONSUMED

    ; Table selection: C= takes precedence if both modifiers are held.
    LD A, (KBMODSTATE)
    AND KBMOD_CBM
    JR NZ, KB_COLOR_CBM_TABLE
    LD A, (KBMODSTATE)
    AND KBMOD_CTRL
    JR Z, KB_COLOR_NOT_CONSUMED
    LD HL, KB_COLORS_CTRL
    JR KB_COLOR_LOOKUP
KB_COLOR_CBM_TABLE:
    LD HL, KB_COLORS_CBM
KB_COLOR_LOOKUP:
    LD B, 0
    ADD HL, BC                     ; BC = 0:index (index in C)
    LD A, (HL)                     ; TMS9918 foreground colour code
    SLA A
    SLA A
    SLA A
    SLA A                          ; foreground << 4
    LD B, A
    LD A, (SCR_COLOR_BG)
    AND $0F
    LD E, A                        ; backdrop = current background
    OR B                           ; A = fg<<4 | bg
    DI                             ; Keep PIT cursor blink out of the VDP writes
    CALL VDP_SETCOLOR
    EI
    JR KB_COLOR_CONSUMED

KB_COLOR_NOT_CONSUMED:
    POP HL
    POP DE
    POP BC
    LD A, E
    OR A                           ; Carry clear
    RET
KB_COLOR_CONSUMED:
    POP HL
    POP DE
    POP BC
    SCF
    RET

;; KB_KEYCODE maps the current row/column masks to a character in A.
;; Keymap index = PA_index * 8 + PB_index.
KB_KEYCODE:
    LD A, (KBDCOLMSK)
    CALL KB_MASK_INDEX
    JR C, KB_KEYCODE_INVALID
    LD (KBDCOL), A

    LD A, (KBDROWMSK)
    CALL KB_MASK_INDEX
    JR C, KB_KEYCODE_INVALID
    LD (KBDROW), A

    LD A, (KBDCOL)                 ; PA index selects the keymap row
    SLA A
    SLA A
    SLA A
    LD B, A
    LD A, (KBDROW)                 ; PB index selects the key within row
    ADD A, B
    LD E, A
    LD D, 0
    CALL GETKEYMAP
    ADD HL, DE
    LD A, (HL)
    RET
KB_KEYCODE_INVALID:
    XOR A
    RET

; Return the index of the lowest active-low bit in A. Carry means no bit.
KB_MASK_INDEX:
    LD D, A
    LD B, 0
    LD C, 1
KB_MASK_INDEX_LOOP:
    LD A, D
    AND C
    JR Z, KB_MASK_INDEX_FOUND
    SLA C
    INC B
    LD A, B
    CP 8
    JR NZ, KB_MASK_INDEX_LOOP
    SCF
    RET
KB_MASK_INDEX_FOUND:
    LD A, B
    OR A
    RET

KB_SETMAP:
    LD A, H
    LD (KBDMAP), A
    LD A, L
    LD (KBDMAP+1), A
    RET

GETKEYMAP:
    LD A, (KBDMAP)
    LD H, A
    LD A, (KBDMAP+1)
    LD L, A
    RET


PR_STATUS:
    PUSH AF

    LD HL, MSG_ROW
    CALL CON_PRINT

    LD A, (KBDROWMSK)
    CALL PRHEXBYTE

    LD A,','
    CALL CON_PUTC

    LD HL, MSG_COL
    CALL CON_PRINT

    LD A, (KBDCOLMSK) 
    CALL PRHEXBYTE
    CALL CON_NL

    POP AF
    RET

    ; Keyboard keymap data matrix

    include "keymap.inc"
