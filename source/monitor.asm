;****************************************************************************
; Monitor 
; Simple monitor firmware for Z80
; Tomeu Capó 2019/22 (C)
;****************************************************************************

include "globals.inc"
include "svcroutine.inc"
include "bas32k.inc"

				extern PAUSE, TO_UPPER, CHAR_ISHEX
				extern CON_PRINT, CON_NL, CON_GETCHAR, GETHEXBYTE, GETHEXWORD, PRHEXWORD, PRHEXBYTE
				extern BASCOLD, BASWARM
				extern CON_PUTC, PRHEXBYTE
				extern CASWRLEADER
				extern CVT83
				extern F32LOAD
				extern UART_GETCHAR
				extern MON_TEST

MON_MAIN::
				; Show the text cursor while in the monitor. BASIC hides it
				; (CURSOR_HIDE: PROGRUN=1, ENABLEDCURSOR=0) before executing
				; the MONITOR statement, and nothing re-enabled it, so the
				; monitor prompt waited with no blinking cursor. Mirror
				; BASIC's CURSOR_SHOW: PROGRUN=0 first (VDP_PUT_CURSOR
				; suppresses the glyph while PROGRUN is set), blink off
				; while the glyph is painted, then blink on. Graphics
				; mode 2 has no text cursor, as in BASIC.
				XOR     A
				LD      (PROGRUN),A
				LD      (ENABLEDCURSOR),A
				LD      A,(SCRMODE)
				CP      2
				JR      Z,MON_LOOP
				LD      A,1
				LD      B,VDCURSOR
				RST     $20
				LD      A,1
				LD      (ENABLEDCURSOR),A
MON_LOOP:		EI
				LD	      HL, MON_PRMPT
				CALL	  CON_PRINT
				CALL	  CON_GETCHAR
				CALL	  TO_UPPER
				LD		  C,A		; save char across comment check
				CP		  ';'
				JR		  NZ,MON_DISPATCH
				; ';' in command position: script comment only
				; when feeding the autoboot script (a hand-typed
				; ';' stays an unknown command, as before).
				LD		  HL,(ABOOTPTR)
				LD		  A,H
				OR		  L
				JR		  Z,MON_DISPATCH_RESTORE
				JR		  MON_SKIP
MON_SKIP:		CALL	  CON_GETCHAR
				CALL	  TO_UPPER
				LD		  C,A
				LD		  HL,(ABOOTPTR)
				LD		  A,H
				OR		  L
				JR		  Z,MON_DISPATCH_RESTORE	; script ended: C is a real key
				LD		  A,C
				CP		  CR
				JR		  Z,MON_LOOP
				CP		  LF
				JR		  Z,MON_LOOP
				JR		  MON_SKIP
MON_DISPATCH_RESTORE:
				LD		  A,C
MON_DISPATCH:	LD		  H,A
				RST		  8	  
				CALL	  MON_OPTIONS
				JP		  MON_LOOP
						
 MON_OPTIONS:	
				CP        'B'
				JP		  Z, BASIC_INIT
 				CP		  'D'
				JP		  Z, MEMORY_DUMP_COMMAND
 				CP		  'R'
				JP		  Z, RECEIVE_HEX_COMMAND
 				CP		  'G'
				JP		  Z, GO_COMMAND
 				CP		  'T'
				JP		  Z, MON_TEST
				CP		  'C'
				JP		  Z, CF_INIT_COMMAND
				CP		  'F'
				JP		  Z, FAT32_MOUNT_COMMAND
				CP		  'M'
				JP		  Z, FAT32_LIST_COMMAND
				CP		  'L'
				JP		  Z, CF_LOAD_COMMAND
				CP		  'W'
				JP		  Z, CF_WRITE_COMMAND
				CP		  '?'
				JP		  Z, MON_HELP
				CP		  CR
				RET		  Z
				CP		  LF
				RET		  Z
				CP		  BKSP
				RET		  Z
				CP		  CUR_UP
				RET		  Z
				CP		  CUR_DN
				RET		  Z
				CP		  CUR_LF
				RET		  Z
				CP		  CUR_RT
				RET		  Z
				CP		  0
				RET		  Z
				CP		  ESCAPE
				RET	      Z

				CALL	  NZ, MON_UNK_CMD
				RET

; Initialize the CompactFlash card and report the result.
CF_INIT_COMMAND:
				CALL	CON_NL
				LD		HL, CF_INIT_START_MSG
				CALL	CON_PRINT
				LD		B,CFINITSVC
				RST		$20
				JR		C, CF_INIT_FAILED
				LD		HL, CF_INIT_OK_MSG
				CALL	CON_PRINT
				RET

CF_INIT_FAILED:
				PUSH	AF
				LD		HL, CF_INIT_ERROR_MSG
				CALL	CON_PRINT
				POP		AF
				PUSH	AF
				CALL	PRHEXBYTE
				LD		HL, CF_INIT_ERRREG_MSG
				CALL	CON_PRINT
				LD		BC,$00A1		; CF_ERROR register
				IN		A,(C)
				CALL	PRHEXBYTE
				POP		AF
				CALL	CON_NL
				RET

; Mount FAT32 through the common RST $20 service.
FAT32_MOUNT_COMMAND:
				LD		B,F32MOUNTSVC
				RST		$20
				JR		C,FAT32_MOUNT_FAILED
				LD		HL,FAT32_MOUNT_OK_MSG
				CALL	CON_PRINT
				RET

FAT32_MOUNT_FAILED:
				PUSH	AF
				LD		HL,FAT32_MOUNT_ERROR_MSG
				CALL	CON_PRINT
				POP		AF
				CALL	PRHEXBYTE
				CALL	CON_NL
				RET

; List the FAT32 root through the same RST $20 service used by BASIC FILES.
FAT32_LIST_COMMAND:
				CALL	CON_NL
				LD		B,F32DIRSVC
				RST		$20
				RET

; Write a RAM range to a FAT32 root file (e.g. a binary loaded with R).
; Prompts for start address, length (hex) and an 8.3 filename.  The
; range must not wrap past $FFFF nor overlap the FAT32 sector buffer
; at $FE00-$FFFF.  ESC aborts at any prompt.
CF_WRITE_COMMAND:
				CALL	CON_NL
				LD		HL, CFW_ADDR_MSG
				CALL	CON_PRINT
				CALL	GETHEXWORD
				RET		C			; ESC: abort
				PUSH	HL			; start address
				LD		HL, CFW_LEN_MSG
				CALL	CON_PRINT
				CALL	GETHEXWORD
				JP		C, CFW_ABORT1
				LD		(FLEN),HL		; length
				POP		DE			; DE = start address
				PUSH	DE
				LD		A,(FLEN+1)
				OR		A
				JR		NZ, CFW_CHKRANGE
				LD		A,(FLEN)
				OR		A
				JR		Z, CFW_NAME	; zero length: no range to check
CFW_CHKRANGE:
				ADD		HL,DE			; HL = start + length
				JP		C, CFW_RANGEERR
				DEC		HL			; HL = last byte address
				LD		A,H
				CP		$FE
				JP		NC, CFW_RANGEERR
CFW_NAME:
				LD		HL, CFW_NAME_MSG
				CALL	CON_PRINT
				; Typed-name state lives in memory (FNEED = buffer
				; pointer, FSECT = character count; both are FAT32
				; file workspace, unused until F32SAVE is called)
				; because CON_GETCHAR/CON_PUTC may clobber registers.
				; The name buffer at HEXBUF is the future FAT32
				; sector buffer, reused only after CVT83 has copied
				; the converted name into FNAME.
				LD		HL,HEXBUF
				LD		(FNEED),HL
				XOR		A
				LD		(FSECT),A
CFW_NAMELOOP:
				CALL	CON_GETCHAR
				CP		ESCAPE
				JP		Z, CFW_ABORTNAME
				CP		CTRLC
				JP		Z, CFW_ABORTNAME
				CP		CR
				JR		Z, CFW_NAMECR
				CP		LF
				JR		Z, CFW_NAMECR
				CP		BKSP
				JR		Z, CFW_NAMEBS
				CP		$7F
				JR		Z, CFW_NAMEBS
				PUSH	AF			; save char across count check
				LD		A,(FSECT)
				CP		12
				JR		NC, CFW_NAMEFULL
				POP		AF
				PUSH	AF
				CALL	CON_PUTC		; echo char
				POP		AF
				LD		HL,(FNEED)
				LD		(HL),A
				INC		HL
				LD		(FNEED),HL
				LD		A,(FSECT)
				INC		A
				LD		(FSECT),A
				JR		CFW_NAMELOOP
CFW_NAMEFULL:
				POP		AF			; discard char, name full
				JR		CFW_NAMELOOP
CFW_NAMEBS:
				LD		A,(FSECT)
				OR		A
				JR		Z, CFW_NAMELOOP
				LD		HL,(FNEED)
				DEC		HL
				LD		(FNEED),HL
				DEC		A
				LD		(FSECT),A
				LD		A,BKSP
				CALL	CON_PUTC
				LD		A,' '
				CALL	CON_PUTC
				LD		A,BKSP
				CALL	CON_PUTC
				JR		CFW_NAMELOOP
CFW_NAMECR:
				LD		A,(FSECT)
				OR		A
				JR		Z, CFW_NAMELOOP	; ignore a leading CR/LF (leftover
				JR		CFW_NAMEDONE		; from the length entry)
CFW_NAMEDONE:
				CALL	CON_NL
				LD		HL,HEXBUF
				LD		A,(FSECT)
				CALL	CVT83			; HL = name, A = length -> FNAME
				JR      NC, CFW_SAVE
				POP		HL			; discard start address
				LD		HL, CFW_NAMEERR_MSG
				CALL	CON_PRINT
				RET
CFW_SAVE:
				POP		HL			; start address
				LD		(FPTR),HL
				LD		B,F32SAVESVC
				RST		$20
				JR		C, CFW_FAIL
				LD		HL, CFW_OK_MSG
				CALL	CON_PRINT
				RET
CFW_FAIL:
				PUSH	AF
				LD		HL, CFW_FAIL_MSG
				CALL	CON_PRINT
				POP		AF
				CALL	PRHEXBYTE
				CALL	CON_NL
				RET
CFW_RANGEERR:
				POP		HL			; discard start address
				LD		HL, CFW_RANGE_MSG
				CALL	CON_PRINT
				RET
CFW_ABORTNAME:
				POP		HL			; discard start address
				RET
CFW_ABORT1:
				POP		HL			; discard start address
				RET

; Load a root file from the FAT32 CF into RAM (counterpart of W).
; Prompts for destination address (hex) and an 8.3 filename; the
; capacity is $FE00-address, like BASIC BLOAD.  ESC aborts anywhere.
CF_LOAD_COMMAND:
				CALL	CON_NL
				LD		HL, CFW_ADDR_MSG
				CALL	CON_PRINT
				CALL	GETHEXWORD
				RET		C			; ESC: abort
				LD		A,H
				CP		$FE
				JP		NC, CFL_RANGEERR
				LD		(FPTR),HL
				LD		A,L
				LD		E,A
				LD		A,H
				LD		D,A
				LD		HL,$FE00
				OR		A
				SBC		HL,DE		; HL = capacity to the sector buffer
				LD		(FLEN),HL
				LD		HL, CFW_NAME_MSG
				CALL	CON_PRINT
				LD		HL,HEXBUF
				LD		(FNEED),HL
				XOR		A
				LD		(FSECT),A
CFL_NAMELOOP:
				CALL	CON_GETCHAR
				CP		ESCAPE
				RET		Z
				CP		CTRLC
				RET		Z
				CP		CR
				JR		Z, CFL_NAMECR
				CP		LF
				JR		Z, CFL_NAMECR
				CP		BKSP
				JR		Z, CFL_NAMEBS
				CP		$7F
				JR		Z, CFL_NAMEBS
				PUSH	AF
				LD		A,(FSECT)
				CP		12
				JR		NC, CFL_NAMEFULL
				POP		AF
				PUSH	AF
				CALL	CON_PUTC
				POP		AF
				LD		HL,(FNEED)
				LD		(HL),A
				INC		HL
				LD		(FNEED),HL
				LD		A,(FSECT)
				INC		A
				LD		(FSECT),A
				JR		CFL_NAMELOOP
CFL_NAMEFULL:
				POP		AF
				JR		CFL_NAMELOOP
CFL_NAMEBS:
				LD		A,(FSECT)
				OR		A
				JR		Z, CFL_NAMELOOP
				LD		HL,(FNEED)
				DEC		HL
				LD		(FNEED),HL
				DEC		A
				LD		(FSECT),A
				LD		A,BKSP
				CALL	CON_PUTC
				LD		A,' '
				CALL	CON_PUTC
				LD		A,BKSP
				CALL	CON_PUTC
				JR		CFL_NAMELOOP
CFL_NAMECR:
				LD		A,(FSECT)
				OR		A
				JR		Z, CFL_NAMELOOP
				CALL	CON_NL
				LD		HL,HEXBUF
				LD		A,(FSECT)
				CALL	CVT83
				JR		NC, CFL_LOAD
				LD		HL, CFL_NAMEERR_MSG
				CALL	CON_PRINT
				CALL	ABOOT_ABORT		; Bad script name: do not run the rest
				RET
CFL_LOAD:
				DI
				CALL	F32LOAD			; Direct CALL: RST $20 restores AF, losing carry. DI/EI like the $0020 wrapper: F32LOAD must run with IRQs off
				EI
				JR		C, CFL_FAIL
				LD		HL, CFL_OK_MSG
				CALL	CON_PRINT
				LD		HL,(FLEN)
				CALL	PRHEXWORD
				CALL	CON_NL
				RET
CFL_FAIL:
				PUSH	AF
				LD		HL, CFL_FAIL_MSG
				CALL	CON_PRINT
				POP		AF
				CALL	PRHEXBYTE
				CALL	CON_NL
				CALL	ABOOT_ABORT		; Load failed: a scripted G must not run
				RET
CFL_RANGEERR:
				LD		HL, CFL_RANGE_MSG
				CALL	CON_PRINT
				CALL	ABOOT_ABORT		; Bad address: do not run the rest of a script
				RET

MON_UNK_CMD:
				CALL	CON_NL
				CALL	CON_PUTC
				LD		A,'?'
				CALL	CON_PUTC
				RET

MON_HELP:		LD	 HL, MON_MENU
				CALL CON_PRINT
				RET

MON_WELCOM::
  			    LD        HL,WELCOMEMSG  ; Print welcome message      
                CALL      CON_PRINT
				RET

; Power-up autoboot: if AUTOBOOT.TXT (FAT32 root, 8.3) exists on the CF,
; load it into ABOOT_BUF and feed it char by char through CON_GETCHAR
; into MON_MAIN, exactly as if typed at the monitor prompt. The monitor
; is a character stream, not line based, e.g. the file content:
;   L8300BBCZ80.BIN<CR>GC100<CR>
; Lines starting with ';' are comments and are skipped.
; (no space before the filename: the name loop would take it as part of
; the name). Returns carry if there is no usable script; the caller then
; boots BASIC as usual. On success MON_MAIN is entered by the caller and
; normally never returns: a trailing G jumps away for good (GO_COMMAND).
ABOOT_BUF       .EQU    $F000           ; Scratch RAM below the $FE00 sector buffer; script is consumed before BASIC starts
ABOOT_BUFSIZ    .EQU    $0100           ; Max script size; larger files are rejected (RANGE) and BASIC boots normally

MON_AUTOBOOT::
                CALL    ABOOT_ABORT     ; No script pointer until a load really succeeds
                LD      HL,ABOOT_FNAME
                LD      DE,FNAME
                LD      BC,11
                LDIR
                LD      HL,ABOOT_BUF
                LD      (FPTR),HL
                LD      HL,ABOOT_BUFSIZ
                LD      (FLEN),HL
                DI
                CALL    F32LOAD         ; CF_INIT + mount + find + load. Direct CALL, not RST $20: the service trampoline restores AF, so carry (the result) would be lost. DI/EI like the $0020 wrapper: F32LOAD must run with IRQs off
                EI
                RET     C               ; No CF, no script, or script too large
                LD      HL,ABOOT_MSG
                CALL    CON_PRINT
                LD      HL,(FLEN)       ; Actual bytes loaded
                LD      DE,ABOOT_BUF
                ADD     HL,DE
                LD      (HL),0          ; Terminate (also when the file exactly fills the buffer)
                LD      HL,ABOOT_BUF
                LD      (ABOOTPTR),HL
                XOR     A
                RET

; Discard whatever autoboot script is left (e.g. after a failed L, so a
; following G in the script does not jump to unloaded code). Harmless when
; the monitor was entered by hand: ABOOTPTR is 0 then.
ABOOT_ABORT:
                XOR     A
                LD      (ABOOTPTR),A
                LD      (ABOOTPTR+1),A
                RET

;**************************************************************************************
; Decide if start BASIC in Warm or Cold start mode
;**************************************************************************************

BASIC_INIT::   LD        A,(basicStarted); Check the BASIC STARTED flag
               CP        'Y'             ; to see if this is power-up
               JR        NZ,COLDSTART    ; If not BASIC started then always do cold start
               LD        HL, BASICSTARTMSG
               CALL      CON_PRINT
CORW:              
               CALL     CON_GETCHAR
			   CALL		TO_UPPER
               CP       'C'
               JR       NZ, CHECKWARM
               RST      08H               
               CALL     CON_NL
               
COLDSTART:     LD        A,'Y'           ; Set the BASIC STARTED flag
               LD        (basicStarted),A
               JP        BASCOLD           ; Start BASIC COLD
CHECKWARM:
               CP        'W'
               JR        NZ, CORW
               RST       08H
               CALL      CON_NL
               JP        BASWARM           ; Start BASIC WARM

GO_COMMAND:
;			CALL CON_NL
;			LD  A,'*'
;			RST 8

			; Get Address to write
			CALL GETHEXWORD
			RET C
			JP (HL)


RECEIVE_HEX_COMMAND:
			CALL CON_NL
			LD		HL,HXMSG0
			CALL	CON_PRINT
			XOR		A
			LD		(HBASE),A
			LD		(HBASE+1),A

; Intel HEX records are read from the UART only. Ignore leading CR/LF/noise.
RXSEEK:
			CALL	UART_GETCHAR
			CP		ESCAPE
			JP		Z,RXABRT
			CP		':'
			JR		NZ,RXSEEK

			XOR		A
			LD		(HXSUM),A

; Record length.
			CALL	RXBYTE
			JP		C,RXERR
			LD		(MON_HEX_LEN),A
			CALL	HXADD

; 16-bit address, Intel HEX byte order is high then low.
			CALL	RXBYTE
			JP		C,RXERR
			LD		(MON_HEX_ADDR+1),A
			CALL	HXADD
			CALL	RXBYTE
			JP		C,RXERR
			LD		(MON_HEX_ADDR),A
			CALL	HXADD

; Record type.
			CALL	RXBYTE
			JP		C,RXERR
			LD		(MON_HEX_TYPE),A
			CALL	HXADD

; Buffer data until the checksum is verified, so a bad record writes nothing.
			LD		A,(MON_HEX_LEN)
			LD		(HCOUNT),A
			LD		HL,HEXBUF
RXDATA:
			LD		A,(HCOUNT)
			OR		A
			JR		Z,RXCSUM
			CALL	RXBYTE
			JP		C,RXERR
			LD		(HL),A
			INC		HL
			CALL	HXADD
			LD		A,(HCOUNT)
			DEC		A
			LD		(HCOUNT),A
			JR		RXDATA

; Sum of length, address, type, data and checksum must be zero modulo 256.
RXCSUM:
			CALL	RXBYTE
			JP		C,RXERR
			CALL	HXADD
			LD		A,(HXSUM)
			OR		A
			JP		NZ,RXERR

			LD		A,(MON_HEX_TYPE)
			OR		A
			JP		Z,RXWRIT
			CP		1
			JP		Z,RXEOF
			CP		2
			JP		Z,RXSEG
			CP		4
			JP		Z,RXLINE
			CP		3
			JP		Z,RXIGNR
			CP		5
			JP		Z,RXIGNR
			JP		RXERR

; Data record: address = segment base + record offset.
RXWRIT:
			LD		HL,(MON_HEX_ADDR)
			LD		DE,(HBASE)
			ADD		HL,DE
			JP		C,RXRANG
			LD		(HSTART),HL
			LD		A,(MON_HEX_LEN)
			OR		A
			JP		Z,RXSEEK

; Reject overflow and the reserved FAT32 sector-buffer region ($FE00-$FFFF).
			DEC		A
			LD		E,A
			LD		D,0
			LD		HL,(HSTART)
			ADD		HL,DE
			JP		C,RXRANG
			LD		A,H
			CP		$FE
			JP		NC,RXRANG

; Keep the monitor's globals and stack below TEMPSTACK intact while receiving.
			LD		HL,(HSTART)
			LD		DE,TEMPSTACK+1
			OR		A
			SBC		HL,DE
			JP		C,RXRANG

			LD		A,(MON_HEX_LEN)
			LD		B,A
			LD		HL,(HSTART)
			LD		DE,HEXBUF
RXCOPY:
			LD		A,(DE)
			LD		(HL),A
			INC		DE
			INC		HL
			DJNZ	RXCOPY
			JP		RXSEEK

; Extended segment address record (type 02), segment << 4.
RXSEG:
			LD		A,(MON_HEX_LEN)
			CP		2
			JP		NZ,RXERR
			LD		HL,(MON_HEX_ADDR)
			LD		A,H
			OR		L
			JP		NZ,RXERR
			LD		A,(HEXBUF)
			CP		$10
			JP		NC,RXRANG
			LD		H,A
			LD		A,(HEXBUF+1)
			LD		L,A
			ADD		HL,HL
			ADD		HL,HL
			ADD		HL,HL
			ADD		HL,HL
			LD		(HBASE),HL
			JP		RXSEEK

; Extended linear address record (type 04). Only the 64-KiB address space
; is available; accept the zero upper word and reject addresses above it.
RXLINE:
			LD		A,(MON_HEX_LEN)
			CP		2
			JP		NZ,RXERR
			LD		HL,(MON_HEX_ADDR)
			LD		A,H
			OR		L
			JP		NZ,RXERR
			LD		A,(HEXBUF)
			LD		B,A
			LD		A,(HEXBUF+1)
			OR		B
			JP		NZ,RXRANG
			XOR		A
			LD		(HBASE),A
			LD		(HBASE+1),A
			JP		RXSEEK

; Start-address records are checksum-validated, then ignored.
RXIGNR:
			LD		A,(MON_HEX_LEN)
			CP		4
			JP		NZ,RXERR
			JP		RXSEEK

RXEOF:
			LD		A,(MON_HEX_LEN)
			OR		A
			JP		NZ,RXERR
			LD		HL,(MON_HEX_ADDR)
			LD		A,H
			OR		L
			JP		NZ,RXERR
			LD		HL,HXMSG1
			CALL	CON_PRINT
			CALL	CON_NL
			RET

; Read one byte represented by two hex digits; carry reports malformed input.
RXBYTE:
			CALL	RXNIB
			RET		C
			RLCA
			RLCA
			RLCA
			RLCA
			LD		B,A
			CALL	RXNIB
			RET		C
			OR		B
			OR		A
			RET

RXNIB:
			CALL	UART_GETCHAR
			CP		'0'
			JR		C,RXNBAD
			CP		'9'+1
			JR		C,RXNDIG
			CALL	TO_UPPER
			CP		'A'
			JR		C,RXNBAD
			CP		'F'+1
			JR		NC,RXNBAD
			SUB		'A'-10
			OR		A
			RET
RXNDIG:
			SUB		'0'
			OR		A
			RET
RXNBAD:
			SCF
			RET

; Add A to the modulo-256 record checksum and return A unchanged.
HXADD:
			LD		B,A
			LD		A,(HXSUM)
			ADD		A,B
			LD		(HXSUM),A
			LD		A,B
			RET

RXRANG:
			LD		HL,HXMSG3
			CALL	CON_PRINT
			CALL	CON_NL
			RET
RXERR:
			LD		HL,HXMSG2
			CALL	CON_PRINT
			CALL	CON_NL
			RET
RXABRT:
			LD		HL,HXMSG4
			CALL	CON_PRINT
			CALL	CON_NL
			RET

; Reuse the RAM sector-cache area; the monitor and FAT routines are not
; active concurrently.  Keep the top 512 bytes reserved from BASIC.
HEXBUF		.EQU	$FE00
HXMSG0:		.BYTE	"Send Intel HEX; ESC cancels",CR,LF,0
HXMSG1:		.BYTE	"Intel HEX received",CR,LF,0
HXMSG2:		.BYTE	"Intel HEX format/checksum error",CR,LF,0
HXMSG3:		.BYTE	"Intel HEX address out of range",CR,LF,0
HXMSG4:		.BYTE	"Intel HEX receive cancelled",CR,LF,0


MEMORY_DUMP_COMMAND:
			LD 		HL, MDC_1			
			CALL    CON_PRINT
			CALL    GETHEXWORD		
			RET		C
			PUSH	HL
			CALL	CON_NL
			POP		HL

			LD		D,10				; Ten rows, eight bytes per row
MEMORY_DUMP_LINE:
			CALL	PRHEXWORD			; Address of the first byte in this row
			LD		A,' '
			CALL	CON_PUTC
			LD		B,8
MEMORY_DUMP_BYTES:
			LD		A,(HL)
			CALL	PRHEXBYTE
			INC		HL
			LD		A,' '
			CALL	CON_PUTC
			DJNZ	MEMORY_DUMP_BYTES
			CALL	CON_NL
			DEC		D
			JR		NZ,MEMORY_DUMP_LINE
			RET

			


; Hardware tests (command 'T', entry point MON_TEST) live in hwtest.asm.

WELCOMEMSG:    .BYTE     "Z80MiniFrame 32K",CR,LF
               .BYTE     "Firmware v2.0 by Tomeu Capo",CR,LF,0


MON_PRMPT:		.BYTE   CR,LF,">",0

MON_MENU:		.BYTE	CR,LF,"Monitor v2.0",CR,LF,CR,LF
				.BYTE	"B - Z80 BASIC",CR,LF
				.BYTE	"D - Dump memory",CR,LF
				.BYTE   "R - Receive HEX",CR,LF
				.BYTE   "G - Go",CR,LF
				.BYTE   "T - Hardware tests", CR, LF
				.BYTE   "C - Initialize CompactFlash", CR, LF
				.BYTE   "F - Mount FAT32 volume", CR, LF
				.BYTE   "M - List FAT32 root directory", CR, LF
				.BYTE   "L - Load binary from CF file", CR, LF
				.BYTE   "W - Write RAM range to CF file", CR, LF
				.BYTE	"? - This help", CR, LF, 0

CF_INIT_START_MSG: .BYTE "Initializing CompactFlash...", CR, LF, 0
CF_INIT_OK_MSG:    .BYTE "CompactFlash initialized (8-bit PIO)", CR, LF, 0
CF_INIT_ERROR_MSG: .BYTE "CompactFlash init failed; status=$", 0
CF_INIT_ERRREG_MSG: .BYTE " error=$", 0
CFW_ADDR_MSG: .BYTE "RAM address (hex): ",0
CFW_LEN_MSG: .BYTE "Length (hex): ",0
CFW_NAME_MSG: .BYTE "Filename: ",0
CFW_OK_MSG:    .BYTE "CF file written", CR, LF, 0
CFW_FAIL_MSG:  .BYTE "CF write failed; error=$", 0
CFW_RANGE_MSG: .BYTE "CF write failed; bad range", CR, LF, 0
CFW_NAMEERR_MSG: .BYTE "CF write failed; bad filename", CR, LF, 0
CFL_RANGE_MSG: .BYTE "CF load failed; bad address", CR, LF, 0
CFL_NAMEERR_MSG: .BYTE "CF load failed; bad filename", CR, LF, 0
CFL_FAIL_MSG:  .BYTE "CF load failed; error=$", 0
CFL_OK_MSG:    .BYTE "CF file loaded, bytes=$", 0
ABOOT_FNAME: .BYTE "AUTOBOOTTXT"        ; 11 bytes: 8 name + 3 ext, no dot, no separator
ABOOT_MSG:   .BYTE "Autoboot: AUTOBOOT.TXT", CR, LF, 0
FAT32_MOUNT_OK_MSG: .BYTE "FAT32 volume mounted", CR, LF, 0
FAT32_MOUNT_ERROR_MSG: .BYTE "FAT32 mount failed; code/status=$", 0

BASICSTARTMSG: .BYTE     CR,LF
               .BYTE     "(C)old or (W)arm start? ",0

MDC_1: 			.BYTE CR,LF
	   			.BYTE "Address (in hex): ",0

.END
