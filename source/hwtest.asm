;;
;; hwtest.asm
;; Hardware test menu and basic device sub-tests, entered from the
;; monitor with command 'T' (entry point MON_TEST).
;;
;; Devices covered: TMS9918 VRAM + graphics demo, AY-3-8910 PSG,
;; keyboard matrix, 8253 PIT tick rate, 16550 UART + PPI DIP switches
;; and LEDs, CompactFlash (read-only), cassette motor/input, the
;; reserved RAM sector buffer and the Atari-style joystick. Every
;; sub-test restores the state it temporarily changes (video mode and
;; colours, cassette motor, LED idle pattern, PSG keyboard I/O
;; directions) and returns to this menu.
;;

include "globals.inc"
include "serial.inc"
include "ppi.inc"

                extern PAUSE, TO_UPPER
                extern CON_PRINT, CON_NL, CON_GETCHAR, CON_CKINCHAR, CON_PUTC
                extern PRHEXBYTE, PRHEXWORD
                extern KB_READKEY
                extern JOY_MONITOR
                extern CASMON, CASMOF
                extern CF_INIT, CF_READ_SECTOR
                extern F32MNT
                extern PPI_GETSWSTATE, PPI_LED_BLINK, PPI_IDL
                extern CHIMPSOUND, AYREGREAD
                extern VDP_INIT, VDP_SETCOLOR, VDP_PLOT, VDP_LINE, VDP_CIRCLE
                extern VDP_READ_VIDEO_LOC, VDP_WRITE_VIDEO_LOC

; Same reserved 512-byte sector buffer the monitor HEX loader uses at
; $FE00. The HEX loader and these tests are never active at the same
; time, and BASIC keeps this area out of its arena (see bas32K SETTOP).
HEXBUF          .EQU    $FE00

; Hardware test menu. Each sub-test prints its result and returns here;
; ESC or Q goes back to the monitor prompt. The automatic run (A) only
; calls the non-interactive tests: RAM, VRAM, PIT, UART/DIP/LED, CF and
; sound. All tests are read-only for storage media (CF sector 0 is read,
; never written) and each one restores the state it temporarily changes
; (video mode/colours, cassette motor, LED idle pattern, PSG keyboard
; I/O directions).

MON_TEST::
		LD HL, TST_MENU_MSG
		CALL CON_PRINT
		CALL CON_GETCHAR
		CALL TO_UPPER
		CP ESCAPE
		RET Z
		CP 'Q'
		RET Z
		CP CR
		JR Z, MON_TEST
		CP LF
		JR Z, MON_TEST
		PUSH AF
		CALL CON_PUTC
		CALL CON_NL
		POP AF
		CP 'V'
		JR Z, TSUB_VRAM
		CP 'G'
		JR Z, TSUB_GFX
		CP 'S'
		JR Z, TSUB_SND
		CP 'K'
		JR Z, TSUB_KBD
		CP 'P'
		JR Z, TSUB_PIT
		CP 'U'
		JR Z, TSUB_UART
		CP 'C'
		JR Z, TSUB_CF
		CP 'M'
		JR Z, TSUB_TAPE
		CP 'R'
		JR Z, TSUB_RAM
		CP 'J'
		JR Z, TSUB_JOY
		CP 'A'
		JR Z, TSUB_AUTO
		LD A,'?'
		CALL CON_PUTC
		CALL CON_NL
		JP MON_TEST

TSUB_VRAM:	CALL TST_VRAM
		JP MON_TEST
TSUB_GFX:	CALL TST_GFX
		JP MON_TEST
TSUB_SND:	CALL TST_SOUND
		JP MON_TEST
TSUB_KBD:	CALL TST_KBD
		JP MON_TEST
TSUB_PIT:	CALL TST_PIT
		JP MON_TEST
TSUB_UART:	CALL TST_UART
		JP MON_TEST
TSUB_CF:	CALL TST_CF
		JP MON_TEST
TSUB_TAPE:	CALL TST_TAPE
		JP MON_TEST
TSUB_RAM:	CALL TST_RAM
		JP MON_TEST
TSUB_JOY:	CALL JOY_MONITOR
		JP MON_TEST
TSUB_AUTO:	CALL TST_AUTO
		JP MON_TEST

; Test hardware routine

TST_KBD:
		LD HL, MON_TEST_KBD_MSG
		CALL CON_PRINT

		LD HL, MSG_TST_KBD
		CALL CON_PRINT
KEYLOOP:
		CALL KB_READKEY

		CP ESCAPE
		RET Z
		CP CTRLC
		RET Z

		PUSH AF			; Save char for the hex dump below
		CP CR
		JR Z, CRNL
		CALL CON_PUTC
		JR KBD_INFO

CRNL:
		LD A, CR
		CALL CON_PUTC
		LD A, LF
		CALL CON_PUTC
KBD_INFO:
		POP AF			; Char
		PUSH AF
		LD A,' '
		CALL CON_PUTC
		LD A,'$'
		CALL CON_PUTC
		POP AF
		CALL PRHEXBYTE		; Hex code (PRHEXBYTE preserves A)

		LD HL, TST_KBD_MOD_MSG
		CALL CON_PRINT
		LD A,(KBMODSTATE)	; bit0 SHIFT, bit1 C=, bit2 CTRL
		CALL PRHEXBYTE

		LD HL, TST_KBD_RC_MSG
		CALL CON_PRINT
		LD A,(KBDROWMSK)
		CALL PRHEXBYTE

		LD HL, TST_KBD_COL_MSG
		CALL CON_PRINT
		LD A,(KBDCOLMSK)
		CALL PRHEXBYTE

		CALL CON_NL
		JR KEYLOOP
			


; ----------------------------------------------------------------------
; Hardware sub-tests. All of them return to the test menu, print their
; own result and clobber registers freely (callers keep no live state).

TSTVRAM		.EQU	$3FF0			; Scratch VRAM cell (unused in text modes)

TST_RAM:
		LD HL, TST_RAM_MSG
		CALL CON_PRINT
		LD HL, TST_PATTERNS
		LD B,4
TRAM_LOOP:
		PUSH HL
		LD C,(HL)
		CALL TST_RAM_ONE
		POP HL
		JR C, TRAM_FAIL
		INC HL
		DJNZ TRAM_LOOP
		LD HL, TST_OK_MSG
		CALL CON_PRINT
		RET
TRAM_FAIL:
		LD HL, TST_FAIL_MSG
		CALL CON_PRINT
		RET

; C = pattern. Carry set on error. Uses only the reserved sector buffer
; at HEXBUF ($FE00-$FFFF), so it is safe from both the monitor prompt
; and a running BASIC program.
TST_RAM_ONE:
		LD HL, HEXBUF
		LD DE, 512
TRAM_FILL:
		LD A,C
		LD (HL),A
		INC HL
		DEC DE
		LD A,D
		OR E
		JR NZ, TRAM_FILL
		LD HL, HEXBUF
		LD DE, 512
TRAM_CHECK:
		LD A,(HL)
		CP C
		JR NZ, TRAM_ONE_FAIL
		INC HL
		DEC DE
		LD A,D
		OR E
		JR NZ, TRAM_CHECK
		XOR A
		RET
TRAM_ONE_FAIL:
		SCF
		RET

TST_VRAM:
		LD HL, TST_VID_MSG
		CALL CON_PRINT
		DI			; Keep the PIT cursor blink out of VRAM
		LD HL, TSTVRAM
		CALL VDP_READ_VIDEO_LOC
		PUSH AF			; Original cell contents
		LD A,$AA
		LD HL, TSTVRAM
		CALL VDP_WRITE_VIDEO_LOC
		LD HL, TSTVRAM
		CALL VDP_READ_VIDEO_LOC
		CP $AA
		JR NZ, VRAM_FAIL
		LD A,$55
		LD HL, TSTVRAM
		CALL VDP_WRITE_VIDEO_LOC
		LD HL, TSTVRAM
		CALL VDP_READ_VIDEO_LOC
		CP $55
		JR NZ, VRAM_FAIL
		POP AF			; Restore original contents
		LD HL, TSTVRAM
		CALL VDP_WRITE_VIDEO_LOC
		EI
		LD HL, TST_OK_MSG
		CALL CON_PRINT
		RET
VRAM_FAIL:
		POP AF
		LD HL, TSTVRAM
		CALL VDP_WRITE_VIDEO_LOC
		EI
		LD HL, TST_FAIL_MSG
		CALL CON_PRINT
		RET

TST_GFX:
		LD HL, TST_GFX_MSG
		CALL CON_PRINT
		LD A,(SCR_MODE)		; Save mode and colours to restore later
		LD (TMPDBF),A
		LD A,(SCR_COLOR_FG)
		LD (TMPDBF+1),A
		LD A,(SCR_COLOR_BG)
		LD (TMPDBF+2),A
		LD E,2
		CALL VDP_INIT
		LD B,0			; Top border (256 pixels)
GFX_TOP:
		LD A,B
		LD E,0
		LD C,15
		CALL VDP_PLOT
		DJNZ GFX_TOP
		LD B,0			; Bottom border
GFX_BOT:
		LD A,B
		LD E,191
		LD C,15
		CALL VDP_PLOT
		DJNZ GFX_BOT
		LD B,190		; Left border
GFX_LEFT:
		LD A,0
		LD E,B
		LD C,9
		CALL VDP_PLOT
		DJNZ GFX_LEFT
		LD B,190		; Right border
GFX_RIGHT:
		LD A,255
		LD E,B
		LD C,9
		CALL VDP_PLOT
		DJNZ GFX_RIGHT
		LD A,0			; Diagonal: (0,0)-(255,191)
		LD E,0
		LD D,255
		LD H,191
		LD C,12
		CALL VDP_LINE
		LD B,10			; Concentric circles: centre (128,96),
GFX_CIRC:			; radii 10,20,...,90 (colour = radius/10 + 2)
		PUSH BC
		LD A,B
		LD C,2
GFX_CIRC_COL:
		SUB 10
		JR C, GFX_CIRC_COLOK
		INC C
		JR GFX_CIRC_COL
GFX_CIRC_COLOK:
		LD A,128
		LD E,96
		LD D,B			; D = radius (B and C from the stack frame)
		CALL VDP_CIRCLE
		POP BC
		LD A,B
		ADD A,10
		LD B,A
		CP 91
		JR C, GFX_CIRC
		CALL CON_GETCHAR	; Any key (keyboard or serial) exits demo
		LD A,(TMPDBF)		; Restore text mode
		LD E,A
		CALL VDP_INIT
		LD A,(TMPDBF+1)		; Restore colours: fg<<4 | bg, E = bg
		ADD A,A
		ADD A,A
		ADD A,A
		ADD A,A
		LD B,A
		LD A,(TMPDBF+2)
		LD E,A
		AND $0F
		OR B
		CALL VDP_SETCOLOR
		LD HL, TST_GFX_DONE_MSG
		CALL CON_PRINT
		RET

TST_SOUND:
		LD HL, MON_TEST_SND_MSG
		CALL CON_PRINT
		CALL CHIMPSOUND		; Sweep; also restores PSG keyboard I/O dirs
		LD A,7			; AY reg 7: mixer + I/O directions
		CALL AYREGREAD
		PUSH AF
		LD HL, TST_SND_REG_MSG
		CALL CON_PRINT
		POP AF
		PUSH AF
		CALL PRHEXBYTE
		POP AF
		AND $C0			; Port A out (bit6), Port B in (bit7)
		CP $40
		JR NZ, TSND_FAIL
		LD HL, TST_OK_MSG
		CALL CON_PRINT
		RET
TSND_FAIL:
		LD HL, TST_FAIL_MSG
		CALL CON_PRINT
		RET

TST_PIT:
		LD HL, TST_PIT_MSG
		CALL CON_PRINT
	ifndef Z80AIO
		LD HL, TST_PIT_NONE_MSG
		CALL CON_PRINT
		RET
	endif
	ifdef Z80AIO
		DI
		LD HL,(PIT_TICKS)
		EI
		LD (TMPDBF),HL
		LD BC,10000		; PAUSE nominal 1 second
		CALL PAUSE
		DI
		LD HL,(PIT_TICKS)
		EI
		LD DE,(TMPDBF)
		LD A,L
		SUB E
		LD L,A
		LD A,H
		SBC A,D
		LD H,A			; HL = ticks elapsed during PAUSE
		PUSH HL
		LD HL, TST_PIT_DELTA_MSG
		CALL CON_PRINT
		POP HL
		CALL PRHEXWORD		; Prints HL, preserves it
		LD A,H
		OR A
		JR NZ, TPIT_FAIL	; Delta > 255 ticks in ~1 s
		LD A,L
		CP 40
		JR C, TPIT_FAIL
		CP 61
		JR NC, TPIT_FAIL
		LD HL, TST_OK_MSG
		CALL CON_PRINT
		RET
TPIT_FAIL:
		LD HL, TST_FAIL_MSG
		CALL CON_PRINT
		RET
	endif
		RET

TST_UART:
		CALL TST_UART_INFO
		LD HL, TST_UART_ECHO_MSG
		CALL CON_PRINT
UECHO_LOOP:
		CALL CON_GETCHAR
		CP ESCAPE
		RET Z
		CP CTRLC
		RET Z
		CP CR
		JR Z, UECHO_CR
		CALL CON_PUTC
		JR UECHO_LOOP
UECHO_CR:
		LD A,CR
		CALL CON_PUTC
		LD A,LF
		CALL CON_PUTC
		JR UECHO_LOOP

TST_UART_INFO:
		LD HL, TST_UART_MSG
		CALL CON_PRINT
		CALL PPI_GETSWSTATE	; B = PA3-2, C = PA1-0
		LD A,B
		LD (TMPDBF),A
		LD A,C
		LD (TMPDBF+1),A
		LD HL, TST_UART_DIP_MSG
		CALL CON_PRINT
		LD A,(TMPDBF)
		CALL PRHEXBYTE
		LD HL, TST_UART_DIP2_MSG
		CALL CON_PRINT
		LD A,(TMPDBF+1)
		CALL PRHEXBYTE
		CALL CON_NL
		LD A,$80		; Read divisor latch back (DLAB=1)
		OUT (UART3),A
		IN A,(UART0)
		LD (TMPDBF+2),A
		IN A,(UART1)
		LD (TMPDBF+3),A
		LD A,$03
		OUT (UART3),A
		LD HL, TST_UART_DIV_MSG
		CALL CON_PRINT
		LD A,(TMPDBF+2)
		CALL PRHEXBYTE
		LD A,'/'
		CALL CON_PUTC
		LD A,(TMPDBF+3)
		CALL PRHEXBYTE
		CALL CON_NL
		LD A,(TMPDBF+2)
		CP 208
		JR Z, UBAUD_1200
		CP 104
		JR Z, UBAUD_2400
		CP 26
		JR Z, UBAUD_9600
		CP 13
		JR Z, UBAUD_19200
		LD HL, TST_UART_BUNK_MSG
		JR UBAUD_PR
UBAUD_1200:
		LD HL, TST_B1200_MSG
		JR UBAUD_PR
UBAUD_2400:
		LD HL, TST_B2400_MSG
		JR UBAUD_PR
UBAUD_9600:
		LD HL, TST_B9600_MSG
		JR UBAUD_PR
UBAUD_19200:
		LD HL, TST_B19200_MSG
UBAUD_PR:
		CALL CON_PRINT
		LD A,$A5		; Scratch register round-trip
		OUT (UART7),A
		IN A,(UART7)
		CP $A5
		JR NZ, UART_SCR_FAIL
		LD HL, TST_UART_SCR_OK_MSG
		CALL CON_PRINT
		JR UART_LSR
UART_SCR_FAIL:
		LD HL, TST_UART_SCR_FAIL_MSG
		CALL CON_PRINT
UART_LSR:
		LD HL, TST_UART_LSR_MSG
		CALL CON_PRINT
		IN A,(UART5)
		CALL PRHEXBYTE
		CALL CON_NL
		CALL PPI_LED_BLINK
		CALL PPI_IDL
		RET

TST_CF:
		LD HL, TST_CF_MSG
		CALL CON_PRINT
		CALL CF_INIT
		JR C, CF_FAIL
		LD HL, TST_CF_INIT_OK_MSG
		CALL CON_PRINT
		XOR A
		LD (CF_LBA),A
		LD (CF_LBA+1),A
		LD (CF_LBA+2),A
		LD (CF_LBA+3),A
		LD HL,HEXBUF
		LD (CF_BUFFER),HL
		CALL CF_READ_SECTOR
		JR C, CF_FAIL
		LD HL, TST_CF_READ_OK_MSG
		CALL CON_PRINT
		LD HL,HEXBUF+510
		LD A,(HL)
		LD (TMPDBF),A
		CALL PRHEXBYTE
		INC HL
		LD A,(HL)
		CALL PRHEXBYTE
		CP $AA
		JR NZ, CF_SIG_BAD
		LD A,(TMPDBF)
		CP $55
		JR NZ, CF_SIG_BAD
		LD HL, TST_OK_MSG
		CALL CON_PRINT
		JR CF_FAT
CF_SIG_BAD:
		LD HL, TST_CF_SIG_BAD_MSG
		CALL CON_PRINT
CF_FAT:
		CALL F32MNT
		JR C, CF_FAT_FAIL
		LD HL, TST_CF_FAT_OK_MSG
		CALL CON_PRINT
		RET
CF_FAT_FAIL:
		PUSH AF
		LD HL, TST_CF_FAT_FAIL_MSG
		CALL CON_PRINT
		POP AF
		CALL PRHEXBYTE
		CALL CON_NL
		RET
CF_FAIL:
		PUSH AF
		LD HL, TST_CF_FAIL_MSG
		CALL CON_PRINT
		POP AF
		CALL PRHEXBYTE
		CALL CON_NL
		RET

TST_TAPE:
		LD HL, TST_TAPE_MSG
		CALL CON_PRINT
		CALL CASMON
TAPE_LOOP:
		CALL CON_CKINCHAR
		JR Z, TAPE_SAMPLE
		CALL CON_GETCHAR
		CP ESCAPE
		JR Z, TAPE_DONE
		CP CTRLC
		JR Z, TAPE_DONE
		JR TAPE_LOOP
TAPE_SAMPLE:
		IN A,(CAS_PORT_IN)	; PA4 cassette comparator level
		AND CAS_INPUT_MASK
		JR Z, TAPE_ZERO
		LD A,'1'
		JR TAPE_OUT
TAPE_ZERO:
		LD A,'0'
TAPE_OUT:
		CALL CON_PUTC
		LD BC,500
		CALL PAUSE
		JR TAPE_LOOP
TAPE_DONE:
		CALL CASMOF
		LD HL, TST_TAPE_DONE_MSG
		CALL CON_PRINT
		RET

TST_AUTO:
		LD HL, TST_AUTO_MSG
		CALL CON_PRINT
		CALL TST_RAM
		CALL TST_VRAM
		CALL TST_PIT
		CALL TST_UART_INFO
		CALL TST_CF
		CALL TST_SOUND
		LD HL, TST_AUTO_DONE_MSG
		CALL CON_PRINT
		RET

MON_TEST_SND_MSG:	.BYTE CR,LF," * Testing sound",CR,LF,0
MON_TEST_VID_MSG:	.BYTE " * Testing video",CR,LF,0
MON_TEST_KBD_MSG:	.BYTE " * Testing keyboard", CR,LF,0

MSG_TST_KBD:
    .BYTE "Press keys: char $hex MOD R C (ESC exits)", CR, LF, 0

TST_MENU_MSG:	.BYTE CR,LF," * Hardware tests",CR,LF
		.BYTE " V Video VRAM",CR,LF
		.BYTE " G Graphics demo",CR,LF
		.BYTE " S PSG sound",CR,LF
		.BYTE " K Keyboard",CR,LF
		.BYTE " P PIT ticks",CR,LF
		.BYTE " U UART/DIP/LED + echo",CR,LF
		.BYTE " C CompactFlash (read-only)",CR,LF
		.BYTE " M Cassette motor/input",CR,LF
		.BYTE " R RAM sector buffer",CR,LF
		.BYTE " J Joystick (Atari)",CR,LF
		.BYTE " A Automatic (safe tests)",CR,LF
		.BYTE " ESC/Q back",CR,LF,0

TST_OK_MSG:	.BYTE " OK",CR,LF,0
TST_FAIL_MSG:	.BYTE " FAIL",CR,LF,0

TST_RAM_MSG:	.BYTE "RAM $FE00 patterns 00 FF 55 AA...",0
TST_PATTERNS:	.BYTE $00,$FF,$55,$AA

TST_VID_MSG:	.BYTE "VRAM $3FF0 write/read AA/55...",0

TST_GFX_MSG:	.BYTE CR,LF,"Graphics demo: press any key to restore text mode",CR,LF,0
TST_GFX_DONE_MSG: .BYTE "Text mode restored",CR,LF,0

TST_SND_REG_MSG: .BYTE "PSG mixer reg7=$",0

TST_KBD_MOD_MSG: .BYTE " MOD=$",0
TST_KBD_RC_MSG:	.BYTE " R=$",0
TST_KBD_COL_MSG: .BYTE " C=$",0

TST_PIT_MSG:	.BYTE "PIT ticks in ~1s (expect 50)... ",0
TST_PIT_NONE_MSG: .BYTE "no PIT on Z80FRAME",CR,LF,0
TST_PIT_DELTA_MSG: .BYTE "delta=$",0

TST_UART_MSG:	.BYTE CR,LF," * UART/PPI info",CR,LF,0
TST_UART_DIP_MSG: .BYTE "DIP PA3-2=$",0
TST_UART_DIP2_MSG: .BYTE " PA1-0=$",0
TST_UART_DIV_MSG: .BYTE "UART divisor=$",0
TST_UART_BUNK_MSG: .BYTE "Baud=?(divisor not in table)",CR,LF,0
TST_B1200_MSG:	.BYTE "Baud=1200",CR,LF,0
TST_B2400_MSG:	.BYTE "Baud=2400",CR,LF,0
TST_B9600_MSG:	.BYTE "Baud=9600",CR,LF,0
TST_B19200_MSG: .BYTE "Baud=19200",CR,LF,0
TST_UART_SCR_OK_MSG: .BYTE "UART scratch reg OK",CR,LF,0
TST_UART_SCR_FAIL_MSG: .BYTE "UART scratch reg FAIL",CR,LF,0
TST_UART_LSR_MSG: .BYTE "UART LSR=$",0
TST_UART_ECHO_MSG: .BYTE "Echo test: type - ESC exits",CR,LF,0

TST_CF_MSG:	.BYTE CR,LF," * CompactFlash (read-only)",CR,LF,0
TST_CF_INIT_OK_MSG: .BYTE "CF init OK",CR,LF,0
TST_CF_READ_OK_MSG: .BYTE "Read LBA0 OK, boot sig=$",0
TST_CF_SIG_BAD_MSG: .BYTE " (no 55AA sig)",CR,LF,0
TST_CF_FAT_OK_MSG: .BYTE "FAT32 mount OK",CR,LF,0
TST_CF_FAT_FAIL_MSG: .BYTE "FAT32 mount FAIL code=$",0
TST_CF_FAIL_MSG: .BYTE "CF FAIL status=$",0

TST_TAPE_MSG:	.BYTE CR,LF,"Cassette: motor on, PA4 level shown; PLAY tape, ESC exits",CR,LF,0
TST_TAPE_DONE_MSG: .BYTE CR,LF,"Cassette motor off OK",CR,LF,0

TST_AUTO_MSG:	.BYTE CR,LF," * Automatic tests",CR,LF,0
TST_AUTO_DONE_MSG: .BYTE "Automatic tests done",CR,LF,0

.END
