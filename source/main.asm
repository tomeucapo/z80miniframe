;;******************************************************************
;; Firmware main code
;; Tomeu Capó 2022     
;;                
;; Code and computer schematics are released under
;; the therms of the GNU GPL License 3.0 and in the form of "as is", without no
;; kind of warranty: you can use them at your own risk.
;; You are free to use them for any non-commercial use: you are only asked to
;; maintain the copyright notices, include this advice and the note to the 
;; attribution of the original version to Tomeu Capó, if you intend to
;; redistribuite them.
;;******************************************************************

include "globals.inc"
include "ppi.inc"
include "svcroutine.inc"

                public IRQFAULT_VECTOR

                extern SVC_ROUTINE
                extern UART_INIT, UART_READ 
                
                extern PPI_INIT, PPI_GETSWSTATE, PPI_LED_BLINK, PPI_LWRT, PPI_IDL
                ifdef Z80AIO
                extern PIT_INIT, PIT_RESET
                endif
                extern KB_INIT
                extern PSG_INIT, CHIMPSOUND, PSG_OFF
                ifdef Z80AIO
                extern PLY_TICK
                endif
                extern VDP_INIT, VDP_BLINK_CURSOR, BUFF_PUTC, KB_KEYSCAN

                extern CON_PRINT, CON_PUTC, CON_CKINCHAR, CON_GETCHAR
                extern MON_WELCOM, BASIC_INIT, MON_MAIN, BOOT_RAMTEST, MON_AUTOBOOT
               

                .ORG $0000
                DI                       ;Disable interrupts
                JP       INIT            ;Initialize Hardware and go

;------------------------------------------------------------------------------
; Put character to output

                .ORG     $0008
                JP       CON_PUTC
                      
;------------------------------------------------------------------------------
; Get character for buffer if is available

                .ORG    $0010
                JP      CON_GETCHAR

;------------------------------------------------------------------------------
; Check if any character into buffer are available

                .ORG    $0018
                JP      CON_CKINCHAR 

;------------------------------------------------------------------------------
; Firmware service routine dispatcher

                .ORG    $0020
                DI 

                PUSH     AF
                PUSH     BC
                PUSH     HL
                CALL     SVC_ROUTINE
                POP      HL
                LD       A,B            ; B may be a service result (VDPEEK,
                                      ; KBWAITKEY, JOYREAD: see svcroutine.inc);
                                      ; keep it across the BC restore below,
                                      ; which would otherwise put the service
                                      ; id back into B (GETKEY always gave 30)
                POP      BC
                LD       B,A
                POP      AF
                JP       SVC_RETURN

SVC_RETURN:
                EI
                RETI            

;------------------------------------------------------------------------------
; Interrupt mode 1 routine

                ifndef IM_2
                .ORG   $0038            
                JP     INT_HND_UART
                endif

;------------------------------------------------------------------------------
; NMI Interrupt routine

                .ORG    $0066
                ; RETN restores IFF1 from IFF2; do not force-enable IRQs here.
                RETN
              
                .ORG    $0170
                defw    INT_HND_USR4        ; $70
                defw    INT_HND_USR3        ; $72
                defw    INT_HND_USR2        ; $74
                defw    INT_HND_USR1        ; $76 
                defw    INT_HND_EXT1        ; $78
                defw    INT_HND_VDP         ; $7A
                defw    INT_HND_UART        ; $7C
                ifdef Z80AIO
                defw    INT_HND_PIT         ; $7E
                else
                defw    INT_HND_SPURIOUS    ; $7E (no PIT on Z80FRAME)
                endif
                
;------------------------------------------------------------------------------
; Main code

INIT::            
               LD       HL,TEMPSTACK           ; Set up a temporary stack
               LD       SP,HL               

               XOR      A
               LD       (IRQFAULT_VECTOR),A    ; Clear unhandled IRQ record
               LD       (VDP_READY),A          ; Video not ready until VDP_INIT below:
                                              ; RAM is garbage at reset, and with this
                                              ; flag clear CON_PUTC is serial-only, so
                                              ; the first boot log lines cannot touch
                                              ; an uninitialized VDP
                LD       (ENABLEDCURSOR),A      ; Cursor blink off too: on a warm
                                              ; reset the 8253 PIT keeps running
                                              ; across RESET (it is not reset by
                                              ; the CPU), and the EI inside
                                              ; CON_PUTC would let its blink IRQ
                                              ; fire before VDP_INIT - painting
                                              ; the cursor through the stale
                                              ; screen state. VDP_INIT turns the
                                              ; blink back on for text modes.
                LD       (PROGRUN),A            ; Not executing a BASIC program

               CALL	    PPI_INIT               ; Initialize PPI
               CALL     PPI_GETSWSTATE         ; Get dipswitches configuration for UART speed

               LD        A, C
               LD       (TMPDBF),A             ; Baud index for the boot log below
               LD        H, 0   
               LD	     L, C
               CALL      UART_INIT              ; Initialize UART at C speed
              
               ifdef    IM_2         
                   IM   2                       ; Interrupt mode 2
                   ld   a, 1                    
                   ld   I, A                    ; Set high byte of interrupt vectors to point to page 0                   
               else
                   IM   1                       ; Interrupt mode 1
               endif

               ; Boot log: every device reports here as it is initialized,
               ; through CON_PRINT, so each line goes to the serial port
               ; and, once the VDP is up, also to the video output. The
               ; PPI and UART lines are printed now, right after the
               ; UART exists: before UART_INIT there is no output channel
               ; to report on yet, and the video side stays silent until
               ; VDP_INIT sets VDP_READY (see the flag clear above).
               CALL      MON_WELCOM             ; "Z80MiniFrame 32K" + firmware line,
                                                ; first thing on the boot log
               LD        HL,BOOTMSG_HDR
               CALL      CON_PRINT
               LD        HL,BOOTMSG_PPI
               CALL      CON_PRINT
               LD        HL,BOOTMSG_UART
               CALL      CON_PRINT
               LD        A,(TMPDBF)            ; DIP baud index saved above
               OR        A
               JR        Z,BOOT_UART_1200
               CP        1
               JR        Z,BOOT_UART_2400
               CP        2
               JR        Z,BOOT_UART_9600
               CP        3
               JR        Z,BOOT_UART_19200
               JR        BOOT_UART_1200        ; Unknown index: BAUDTABLE[0]
BOOT_UART_2400:
               LD        HL,BOOTMSG_B2400
               JR        BOOT_UART_PR
BOOT_UART_9600:
               LD        HL,BOOTMSG_B9600
               JR        BOOT_UART_PR
BOOT_UART_19200:
               LD        HL,BOOTMSG_B19200
               JR        BOOT_UART_PR
BOOT_UART_1200:
               LD        HL,BOOTMSG_B1200
BOOT_UART_PR:
               CALL      CON_PRINT

            ;    LD        A, B
            ;    LD        (ENABLECTC), A         ; Check if starts without VDP, CTC and PSG
            ;    CP        0
            ;    JR        Z, ONLY_CORE

            ;    LD      A, 3
            ;    OUT     (LED_PORT), A

               ifndef    VDP_DISABLE
               DI                               ; No IRQs inside VDP_INIT (next line): the
                                 ; boot log above left interrupts enabled via
                                 ; CON_PUTC, and on a warm reset the still-
                                 ; running PIT would fire its cursor blink
                                 ; IRQ during VDP_INIT's multi-byte VRAM
                                 ; sequences (clear/load charset), relocating
                                 ; the VDP address mid-stream and scrambling
                                 ; them. Interrupts stay off until the PIT
                                 ; tick variables are zeroed below: CON_PUTC
                                 ; ends with EI, so each early log line is
                                 ; followed by a DI (restoring the pre-bootlog
                                 ; invariant that no IRQ runs before then).
               LD        E, 0                   ; VDP Set video text mode
               CALL      VDP_INIT
               LD        HL,BOOTMSG_VDP        ; First line also on video
               CALL      CON_PRINT
               DI                               ; Off again until PIT vars zeroed 
               endif
            
                ifndef    PSG_DISABLE
                CALL      PSG_INIT               ; Initialize PSG
                 LD        HL,BOOTMSG_PSG
                 CALL      CON_PRINT
                 DI                               ; Off again until PIT vars zeroed
                CALL      CHIMPSOUND             ; Welcome sound
                CALL      KB_INIT                ; Reset C64 keyboard scanner state
                 LD        HL,BOOTMSG_KBD
                 CALL      CON_PRINT
                 DI                               ; Off again until PIT vars zeroed
                endif
             
                ifdef Z80AIO
                CALL      PIT_INIT               ; Initialize the Allinone 8253 PIT
                endif
                CALL      PPI_LED_BLINK          ; PPI LED Hello world welcome
                        
               LD   A, 25
               LD   (TMRCNT), A                ; 25 * 20ms PIT ticks = 0.5s blink

               XOR  A
               LD   (PIT_TICKS), A             ; Free-running 20ms tick counter starts at 0
               LD   (PIT_TICKS+1), A

               XOR  A
               LD   (CURSORSTATE), A      ; 0 = cursor glyph not painted yet

               ; PIT tick variables are valid from here on, so the PIT
               ; interrupt (let through by CON_PUTC's EI) can only run
               ; its normal blink/count path while this line prints.
               ifdef Z80AIO
               LD        HL,BOOTMSG_PIT
               CALL      CON_PRINT
               endif
                
               CALL      PPI_LED_BLINK          ; PPI LED Hello world welcome
               CALL      PPI_IDL                 ; Fixed LED state: D1=on (ready), D2=off
               CALL      BOOT_RAMTEST          ; Full RAM check, BIOS-style KB counter
               LD        A,1
               LD        (PLYENBL),A           ; PLAY player on: RAM test done, $FA00.. is free for it to touch

               EI

               LD        A, 'N'
               LD        (basicStarted),A

               ; Autoboot: AUTOBOOT.TXT on the CF (monitor commands as
               ; typed keystrokes, e.g. L8300BBCZ80.BIN / GC100). If a
               ; script was loaded, enter the monitor feeding it (a
               ; scripted G never returns here); otherwise go to BASIC.
               CALL      MON_AUTOBOOT
               JR        C,BOOT_BASIC
               JP        MON_MAIN
BOOT_BASIC:
               CALL      BASIC_INIT
                 
;;-----------------------------------------------------------------------------
;; Interrupt handler routines

                ; NOTE: INIT above now reaches ~$0232 (boot log + RAM test), so the
                ; handlers must not sit at $0200 any more: the two segments would
                ; overlap in the linked image and corrupt both. Keep this .ORG
                ; safely past the end of INIT.
                .ORG    $0300
                
INT_HND_UART:  DI
               EX AF, AF'
               EXX

		       CALL	 UART_READ

               EXX
               EX AF, AF'     
               EI
               RETI

                ifdef Z80AIO
INT_HND_PIT:   DI
               PUSH   AF
               PUSH   BC
               PUSH   DE
               PUSH   HL

               CALL   PIT_RESET

               ; Free-running tick for timed waits (e.g. BASIC GETKEY(n)):
               ; incremented on every 20ms PIT tick, independent of the
               ; cursor-blink divider below (which is gated by ENABLEDCURSOR).
               LD     HL,PIT_TICKS
               INC    (HL)
               JR     NZ,PIT_TK_DONE
               INC    HL
               INC    (HL)
PIT_TK_DONE:

                ; PSG tone countdown for BASIC SOUND: decrement the
                ; ticks left (SND_LEFT); silence the PSG on expiry.
                LD     HL,(SND_LEFT)
                LD     A,L
                OR     H
                JR     Z,PIT_SND_DONE   ; No tone running
                DEC    HL
                LD     (SND_LEFT),HL
                LD     A,L
                OR     H
                JR     NZ,PIT_SND_DONE  ; Tone still running
                CALL   PSG_OFF          ; Expired: silence all channels
PIT_SND_DONE:

                ; BASIC PLAY (MSX1 MML) player: count channel notes down
                ; and fetch the next event when one expires.
                CALL   PLY_TICK

               ; Blink text cursor and D1 LED together every 0.5 seconds.
               ; PIT ticks ~20ms; count 25 ticks = 0.5s.
               ; PROGRUN gates the blink too while BASIC prints in a program,
               ; so no cursor can be painted even on a flag transition.
               LD     A,(ENABLEDCURSOR)
               OR     A
               JR     Z,PIT_NO_BLINK
               LD     A,(PROGRUN)
               OR     A
               JR     NZ,PIT_NO_BLINK

               LD     A,(TMRCNT)
               DEC    A
               LD     (TMRCNT),A
               JR     NZ,PIT_NO_BLINK
               LD     A,25
               LD     (TMRCNT),A

               CALL   VDP_BLINK_CURSOR

               ; Mirror cursor phase on LED D1 (ON when cursor visible).
               ; Skip LED write while cassette motor is on (Z80AIO shares PC1/port C).
               LD     A,(CASMOT)
               OR     A
               JR     NZ,PIT_NO_BLINK
               LD     A,(CURSORSTATE)
               OR     A
               JR     Z,PIT_LED_OFF
               LD     A,LED_PIN_1
               JR     PIT_LED_SET
PIT_LED_OFF:   XOR    A
PIT_LED_SET:   CALL   PPI_LWRT

PIT_NO_BLINK:
               POP    HL
               POP    DE
               POP    BC
               POP    AF
               EI
               RETI
                endif

INT_HND_VDP:
                PUSH    AF
                LD      A,$7A
                JR      INT_HND_UNHANDLED

INT_HND_EXT1:
                PUSH    AF
                LD      A,$78
                JR      INT_HND_UNHANDLED

INT_HND_USR1:
                PUSH    AF
                LD      A,$76
                JR      INT_HND_UNHANDLED

INT_HND_USR2:
                PUSH    AF
                LD      A,$74
                JR      INT_HND_UNHANDLED

INT_HND_USR3:
                PUSH    AF
                LD      A,$72
                JR      INT_HND_UNHANDLED

INT_HND_USR4:
                PUSH    AF
                LD      A,$70
                JR      INT_HND_UNHANDLED

INT_HND_SPURIOUS:
                PUSH    AF
                LD      A,$7E

; No device-specific acknowledge routine is installed for this vector.
; Record the IM2 byte and stop until reset.  Returning to application code
; could execute an EI and re-enable a still-asserted level-triggered source.
INT_HND_UNHANDLED:
                DI
                LD      (IRQFAULT_VECTOR),A
IRQ_FAULT_HALT:
                HALT
                JR      IRQ_FAULT_HALT

CTCENABLEDMSG:  .BYTE    "PIT Enabled", CR,LF,0
UARTENABLEDMSG: .BYTE   "UART Enabled", CR,LF,0

BOOTMSG_HDR:    .BYTE     CR,LF,"Z80MiniFrame boot",CR,LF,0
BOOTMSG_PPI:    .BYTE     "PPI 82C55 OK",CR,LF,0
BOOTMSG_UART:   .BYTE     "UART 16550 @ ",0
BOOTMSG_B1200:  .BYTE     "1200 baud OK",CR,LF,0
BOOTMSG_B2400:  .BYTE     "2400 baud OK",CR,LF,0
BOOTMSG_B9600:  .BYTE     "9600 baud OK",CR,LF,0
BOOTMSG_B19200: .BYTE     "19200 baud OK",CR,LF,0
BOOTMSG_VDP:    .BYTE     "VDP TMS9918 OK",CR,LF,0
BOOTMSG_PSG:    .BYTE     "PSG AY-3-8910 OK",CR,LF,0
BOOTMSG_KBD:    .BYTE     "Keyboard OK",CR,LF,0
BOOTMSG_PIT:    .BYTE     "PIT 8253 OK",CR,LF,0

               .end
