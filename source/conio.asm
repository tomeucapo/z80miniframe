;;
;; conio.asm
;; Console routines
;;

include "globals.inc"

        extern TO_UPPER, CHAR_ISHEX
        extern VDP_PUTCHAR, VDP_CLRSCR, UART_WRITE, BUFF_CKINCHAR, BUFF_GETC
        extern PSG_BEEP
        extern PPI_SND_BYTE
ifdef Z80AIO
        extern KB_CKINCHAR, KB_GETCHAR
endif

;; CON_PRINT - Print string to console (TTY/VDP) until end of string character 0
;;      HL = Address of begin of string

CON_PRINT::          
		LD       A,(HL)          
		OR       A               
        RET      Z               
        RST      08H         
        INC      HL              
        JR       CON_PRINT       
        RET

;; CON_NL - Print line feed and CR

CON_NL::
        PUSH    AF
		LD		A,CR			
		RST		8
		LD		A,LF
		RST 	8
        POP     AF
		RET

;; CON_CLR - Sends character 12 to console (Clear Screen)

CON_CLR::
        PUSH    AF
		LD		A,CS			
		RST		8
        POP     AF
		RET

;; CON_PUTC - Prints a character to console
;;      A = Character to print

CON_PUTC::
        CP       CTRLG          ; BEL: PSG beep, no VDP print (glyph 7
        JR       Z,CON_PUTC_BEL ; is a dot that would advance the cursor)
        CP       CS             ; Clear screen: whole-screen console
        JR       Z,CON_PUTC_CS  ; action, as BEL (not a glyph print)
        ifndef VDP_DISABLE
          DI
          CALL     VDP_PUTCHAR
          EI
        endif

        ; Cursor keys (CUR_UP/CUR_DN/CUR_LF/CUR_RT) only move the local
        ; VDP text cursor: they are console control codes for this
        ; screen, so they must not be echoed to the serial port.
        CP       CUR_UP
        RET    Z
        CP       CUR_DN
        RET    Z
        CP       CUR_LF
        RET    Z
        CP       CUR_RT
        RET    Z

CON_PUTC_SER:
        CALL       UART_WRITE
		RET

CON_PUTC_BEL:
        PUSH     AF
        DI
        CALL     PSG_BEEP
        EI
        POP      AF
        JR       CON_PUTC_SER   ; serial terminal gets its BEL too

CON_PUTC_CS:
        PUSH     AF             ; VDP_CLRSCR trashes BC/DE/HL: keep the
        PUSH     BC             ; CON_PUTC register-preservation contract
        PUSH     DE             ; (callers keep pointers in HL across RST $08)
        PUSH     HL
        ifndef VDP_DISABLE
          DI
          CALL     VDP_CLRSCR
          EI
        endif
        POP      HL
        POP      DE
        POP      BC
        POP      AF
        JR       CON_PUTC_SER   ; serial terminal gets its form feed too

;; CON_CKINCHAR - Check if exists any character into input buffer

CON_CKINCHAR::
ifdef Z80AIO
ifndef PSG_DISABLE
        CALL KB_CKINCHAR
        OR   A
        RET  NZ
endif
endif
        CALL BUFF_CKINCHAR
        RET

;; CON_GETCHAR - Get available character from buffer
;;      Returns readed character to upper into A

CON_GETCHAR::
        PUSH     HL                     ; Callers (GETLIN) keep HL across input: preserve it like KB_GETCHAR/BUFF_GETC
        LD       HL,(ABOOTPTR)          ; Autoboot script being fed? (power-up monitor only)
        LD       A,H
        OR       L
        JR       Z,CON_GETCHAR_NORMAL
        LD       A,(HL)                 ; script character at ABOOTPTR
        OR       A
        JR       Z,CON_GETCHAR_END      ; 0 terminator: clear, retry for a real key
        CP       ';'
        JR       NZ,CON_GETCHAR_ADV
        ; ';' starts a comment only at line start: buffer start
        ; (ABOOT_BUF $F000, see monitor.asm) or previous byte CR/LF.
        ; A ';' mid-line (e.g. in a filename) is an ordinary char.
        PUSH     AF                     ; save ';'
        PUSH     HL                     ; save ptr
        LD       A,L
        OR       A
        JR       NZ,CGC_PREV
        LD       A,H
        CP       $F0
        JR       Z,CGC_COMMENT
CGC_PREV:
        DEC      HL
        LD       A,(HL)
        CP       CR
        JR       Z,CGC_COMMENT
        CP       LF
        JR       Z,CGC_COMMENT
        POP      HL                     ; not a comment: restore ptr
        POP      AF                     ; restore ';'
        JR       CON_GETCHAR_ADV
CGC_COMMENT:
        POP      HL                     ; HL = ptr (at ';')
        POP      AF                     ; discard ';'
        INC      HL
CGC_SKIP:
        LD       A,(HL)
        INC      HL
        OR       A
        JR       Z,CON_GETCHAR_END      ; EOF mid-comment: clear, retry
        CP       CR
        JR       Z,CGC_ENDLINE
        CP       LF
        JR       Z,CGC_ENDLINE
        JR       CGC_SKIP
CGC_ENDLINE:
        LD       (ABOOTPTR),HL          ; first char of the next line
        LD       A,CR                   ; deliver an empty line
        POP      HL
        RET
CON_GETCHAR_ADV:
        INC      HL
        LD       (ABOOTPTR),HL
CON_GETCHAR_SCRIPT:
        POP      HL
        RET                             ; A = script character, as if typed
CON_GETCHAR_END:
        XOR      A                      ; End of script: clear and fall through to a real key
        LD       (ABOOTPTR),A
        LD       (ABOOTPTR+1),A
        POP      HL
        JR       CON_GETCHAR
CON_GETCHAR_NORMAL:
        POP      HL
ifdef Z80AIO
ifndef PSG_DISABLE
CON_GETCHAR_WAIT:
        CALL KB_CKINCHAR
        OR   A
        JR   NZ, CON_GETCHAR_KEYBOARD

        CALL BUFF_CKINCHAR
        JR   Z, CON_GETCHAR_WAIT
        CALL BUFF_GETC
        RET

CON_GETCHAR_KEYBOARD:
        CALL KB_GETCHAR
        RET
else
        CALL BUFF_GETC
        RET
endif
else
        CALL BUFF_GETC
        RET
endif
				
;; GETHEXBYTE
;;      Return HEX byte into A

GETHEXBYTE::
            CALL    GET_HEX_NIB			;Get high nibble
            RET		C

            RLC     A					;Rotate nibble into high nibble
            RLC     A
            RLC     A
            RLC     A
            LD      B,A					;Save upper four bits
            CALL    GET_HEX_NIB			;Get lower nibble
            RET		C

            OR      B					;Combine both nibbles
            OR      A					;Clear carry: zero is a valid byte
            RET				
			
;; GETHEXWORD
;;      Return two HEX bytes into HL

GETHEXWORD::
			PUSH    AF
            CALL    GETHEXBYTE		;Get high byte
            JR		C,GHWERR
            LD		H,A
            CALL    GETHEXBYTE    	;Get low byte
            JR		C,GHWERR
            LD      L,A
            POP     AF
            OR		A					;Clear carry on success
            RET
GHWERR:
			POP		AF
			SCF
			RET
						
;; PRHEXBYTE - Print two hex digit value to console
;;     A = Value to print

PRHEXBYTE::
			PUSH	AF					;Save registers
            PUSH    BC
            LD		B,A					;Save for low nibble
            RRCA						;Rotate high nibble into low nibble
			RRCA
			RRCA
			RRCA
            CALL    PRINT_HEX_NIB		;Print high nibble
            LD		A,B					;Restore for low nibble
            CALL    PRINT_HEX_NIB		;Print low nibble
            POP     BC					;Restore registers
            POP		AF
			RET
			
;; PRHEXWORD - Prints the four hex digits of a word to the console from HL
;;      HL = Value to print

PRHEXWORD::     
			PUSH 	HL
            PUSH	AF
            LD		A,H
			CALL	PRHEXBYTE		;Print high byte
            LD		A,L
            CALL    PRHEXBYTE		;Print low byte
            POP		AF
			POP		HL
            RET		        

;; GET_HEX_NIB - Translates char to HEX nibble in bottom 4 bits of A
;;      Return lower 4 bits into A

GET_HEX_NIB:      
			CALL	CON_GETCHAR
			CP		ESCAPE
			JR		Z,GHABRT

			CALL	TO_UPPER

            CALL    CHAR_ISHEX      	;Is it a hex digit?
            JP      NC,GET_HEX_NIB  	;Yes - Jump / No - Continue
			CALL    CON_PUTC
            
			CP      '9' + 1         	;Is it a digit less or equal '9' + 1?
            JP      C,GET_HEX_NIB_1 	;Yes - Jump / No - Continue
            SUB     $07             	;Adjust for A-F digits
GET_HEX_NIB_1:                
            SUB     '0'             	;Subtract to get nib between 0->15
            AND     $0F             	;Only return lower 4 bits
			OR		A					;Clear carry; nibble 0 is valid
            RET	            
GHABRT:
			SCF
			RET


;; PRINT_HEX_NIB - Prints a low nibble in hex notation from A to console
;;      A = Value to print

PRINT_HEX_NIB:
			PUSH 	AF
            AND     $0F             	;Only low nibble in byte
            ADD     A,'0'             	;Adjust for char offset
            CP      '9' + 1         	;Is the hex digit > 9?
            JP      C,PRINT_HEX_NIB_1	;Yes - Jump / No - Continue
            ADD     A,'A' - '0' - $0A 	;Adjust for A-F
PRINT_HEX_NIB_1:
			RST 	8	        		;Print the nibble
			POP		AF
			RET
