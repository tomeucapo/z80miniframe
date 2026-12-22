;;
;; ppi.asm
;; PPI Routines that initializes PPI 82C55
;;
;; Code are released under the therms of the GNU GPL License 3.0 and in the form of "as is", without no
;; kind of warranty: you can use them at your own risk.
;; You are free to use them for any non-commercial use: you are only asked to
;; maintain the copyright notices, include this advice and the note to the 
;; attribution of the original version to Tomeu Capó, if you intend to
;; redistribuite them.
;;

include "globals.inc"
include "ppi.inc"
include "tape.inc"

        extern PAUSE
ifdef Z80AIO
ifndef PSG_DISABLE
        extern KB_CKINCHAR, KB_GETCHAR
endif
endif
                
;; PPI_INIT
;;      Init PIO 82C55
;;

PPI_INIT::                     
        LD      A,10010000B    ; A=IN, B=OUT C=OUT (default)
        LD      (PPI_CONF),A   ; Save configuration into RAM         
        OUT     (PIO1CONT),A
        XOR     A
        LD      (CASMOT),A
        OUT     (PIO1C),A      ; Ensure cassette relay is off at startup
        RET

;; PPI_PBIN
;;     Configure PORTB as output

PPI_PBIN::
        PUSH    AF
        LD      A, (PPI_CONF)
        OR      PBIN
        OUT     (PIO1CONT),A        
        POP     AF
        RET

;; PPI_PBOUT
;;     Configure PORTB as output

PPI_PBOUT::
        PUSH    AF
        LD      A, (PPI_CONF)
        AND     PBOUT
        OUT     (PIO1CONT),A        
        POP     AF
        RET

;**************************************************************
; Get configuration switch states
;   B = LSB switches (2,3)
;   C = MSB switches (0,1)

PPI_GETSWSTATE::
        IN	 A,(SW_PORT)       ; Get 2 last bits switch state => B
        AND	 A,$0C
        RRA       
        RRA
        LD       B, A
        IN	 A,(SW_PORT)       ; Get 2 first bits switch state => C
        AND	 A,$03
        LD       C, A
        RET

PPI_LED_BLINK::
        PUSH    AF
        PUSH    BC

        LD      A, LED_PIN_1
        CALL    PPI_LWRT
        
        LD      BC, 500
        CALL    PAUSE       

        LD      A, LED_PIN_2
        CALL    PPI_LWRT
        
        LD      BC, 500
        CALL    PAUSE       
        
        LD      A, 0
        CALL    PPI_LWRT

        POP     BC
        POP     AF
        RET                    

; Set LEDs to a fixed idle/ready state (D1 on, D2 off).
; This is called once after boot; do not toggle LEDs from ISRs.
PPI_IDL::
        PUSH    AF
        LD      A, LED_PIN_1
        CALL    PPI_LWRT
        POP     AF
        RET

; Write the LED port without disturbing the cassette relay. On Z80AIO
; the relay shares PC1 with LED2, so LED2 is suppressed when the motor is off.
PPI_LWRT::
        PUSH    AF
        PUSH    BC
        LD      B,A
        ifdef Z80AIO
        LD      A,(CASMOT)
        OR      A
        LD      A,B
        JR      Z,LED_NO_MOTOR
        OR      CASMMSK
        JR      LED_WRITE
LED_NO_MOTOR:
        AND     $FD
LED_WRITE:
        endif
        ifdef Z80FRAME
        LD      A,B
        endif
        OUT     (LED_PORT),A
        POP     BC
        POP     AF
        RET

; Cassette relay control. PC1 is independent of the PA4 input.
CASMON::
        LD      A,CASMMSK
        LD      (CASMOT),A
        OUT     (PIO1C),A
        RET

CASMOF::
        XOR     A
        LD      (CASMOT),A
        OUT     (PIO1C),A
        RET

;;
;; PPI_SND_BYTE - Send byte to cassette via PPI Port C and D/A 6-bit conversor
;; Destroys HL, BC
;; A = Byte to send 
;;

PPI_SND_BYTE:: 
        LD  (CASLASTBYTE), A            ; Store byte to send
        LD  A, (CASMOT)                 ; Keep relay asserted on PC1
        LD  C, A
        LD  A, 1
        LD  (CASBITMASK), A             ; Reset bit mask
NEXTBIT:
        LD  HL, TAPE_SINE_TAB
        LD   A, (CASLASTSINE)        ; Get last used SIN value
        OR   C
        OUT  (CAS_PORT_OUT), A              ; Sends to cassette

        LD A, (CASLASTBYTE)             ; Test bit 
	LD B, A
 	LD A, (CASBITMASK)
	AND B
	JR Z, SEND_LOW
	JR SEND_HIGH

SEND_LOW:
        LD B, 36
SENDL:	LD  A, (HL)
        OR  C
        OUT (CAS_PORT_OUT), A
        INC HL
	DJNZ SENDL
        JR NEXT

SEND_HIGH:
        LD B, 18
SENDH:  LD  A, (HL)
        OR  C
        OUT (CAS_PORT_OUT), A
        INC HL
        INC HL
        DJNZ SENDH     	

NEXT:   AND $FD                       ; Do not retain the relay bit in waveform state
        LD (CASLASTSINE), A
        LD A, (CASBITMASK)
	RLCA
	LD (CASBITMASK), A
	JR NC, NEXTBIT
	RET

;;
;; Cassette input receiver
;; The LM393 output is connected to PA4. Bits are represented by one
;; complete waveform cycle: short periods are 1 and long periods are 0.
;;

; PPI_RPER - Acquire/measure one full input waveform period.
; Returns A = polling-loop count, carry set on timeout.
PPI_RPER::
        LD      A,(CRRSYNC)
        OR      A
        JR      NZ, RPER_MEASURE

        ; First acquire a rising edge, with a bounded wait for tape activity.
        LD      C,4
        LD      HL,$FFFF
RPER_WAIT_LOW:
        IN      A,(CAS_PORT_IN)
        AND     CAS_INPUT_MASK
        JR      Z,RPER_WAIT_HIGH
        DEC     HL
        LD      A,H
        OR      L
        JR      NZ,RPER_WAIT_LOW
        DEC     C
        JR      Z,RPER_NO_EDGE
        LD      HL,$FFFF
        JR      RPER_WAIT_LOW
RPER_NO_EDGE:
        SCF
        RET
RPER_WAIT_HIGH:
        LD      C,4
        LD      HL,$FFFF
RPER_WAIT_HIGH_LOOP:
        IN      A,(CAS_PORT_IN)
        AND     CAS_INPUT_MASK
        JR      NZ,RPER_LOCKED
        DEC     HL
        LD      A,H
        OR      L
        JR      NZ,RPER_WAIT_HIGH_LOOP
        DEC     C
        JR      Z,RPER_NO_RISE
        LD      HL,$FFFF
        JR      RPER_WAIT_HIGH_LOOP
RPER_NO_RISE:
        SCF
        RET
RPER_LOCKED:
        LD      A,1
        LD      (CRRSYNC),A

RPER_MEASURE:
        LD      C,0
RPER_FALL:
        IN      A,(CAS_PORT_IN)
        AND     CAS_INPUT_MASK
        JR      Z,RPER_RISE
        INC     C
        JR      NZ,RPER_FALL
        SCF
        RET
RPER_RISE:
        IN      A,(CAS_PORT_IN)
        AND     CAS_INPUT_MASK
        JR      NZ,RPER_DONE
        INC     C
        JR      NZ,RPER_RISE
        SCF
        RET
RPER_DONE:
        LD      A,C
        OR      A                       ; Clear carry
        RET

; PPI_CANCEL - Poll the keyboard once for RUN/STOP (CTRLC) or ESC.
; Returns carry set if pressed (the key is consumed either way).
; Preserves BC/DE/HL. Pure matrix scanning: needs no interrupts, so
; it works under the loader's DI; the DI is restored afterwards
; because KB_POLL's colour-key path ends with EI. On targets
; without the keyboard it never cancels.
PPI_CANCEL::
ifdef Z80AIO
ifndef PSG_DISABLE
        CALL    KB_CKINCHAR     ; NZ if a key press is queued
        JR      Z,PPI_CANCEL_NO
        CALL    KB_GETCHAR      ; A = key, consumed
        DI
        CP      CTRLC           ; RUN/STOP
        JR      Z,PPI_CANCEL_YES
        CP      ESCAPE
        JR      NZ,PPI_CANCEL_NO
PPI_CANCEL_YES:
        SCF
        RET
PPI_CANCEL_NO:
        OR      A               ; Carry clear: no cancel
        RET
endif
endif
        OR      A               ; No keyboard to poll: never cancels
        RET

; PPI_RCAL - Calibrate from the alternating 0/1 cassette leader.
; Returns carry set if there is no usable two-tone signal.
;
; The motor is started by CASMON immediately before calibration, so
; the first periods come from a tape that is still accelerating and
; may overflow the 8-bit period counter in PPI_RPER. Tolerate those
; failures: first discard periods until the speed stabilises (period
; <= 48 counts, 16 in a row; at 4 MHz full-speed periods are ~21/39
; counts), then collect the samples, retrying on overflow with
; CRRSYNC locked.
;
; CLOAD is normally issued BEFORE PLAY is pressed on the deck, so a
; failed attempt must not abort: with the tape stopped PA4 is static
; and PPI_RPER's acquisition timeout expires (~3.3 s: 4 x $FFFF
; polling passes), and a spurious edge/noise lock samples a single
; tone and fails the contrast check. Either way, retry whole
; calibration rounds (1 s PAUSE between them, motor left on) and
; wait indefinitely for PLAY - there is no overall timeout. The
; user cancels by pressing RUN/STOP (CTRLC) or ESC, polled between
; attempts (never inside the period-measurement loops, whose timing
; it would disturb); the poll uses the matrix scan, which needs no
; interrupts, so it works with the DI the loader runs under. Worst
; cancel latency is one attempt (~3.3 s with PA4 static). A cancel
; is the only abort: it returns carry with CCHUNK=12/'C'.
; Scratch counters use CASLASTSINE/CASLASTBYTE/CASBITMASK (TX-only).
; Budgets are 16-bit: settle 1024 measures, sample retries 512.
PPI_RCAL::
RCAL_WAIT:                  ; (re)start one calibration attempt
        XOR     A
        LD      (CRRSYNC),A
        LD      (CRRMAX),A
        LD      (CRRTHR),A
        LD      (CRRVAL),A
        LD      (CASLASTSINE),A ; stable-period count = 0
        LD      (CASLASTBYTE),A ; settle budget $0400 (low)
        LD      A,4
        LD      (CASBITMASK),A  ; settle budget (high)
        LD      A,$FF
        LD      (CRRMIN),A
RCAL_SETTLE:
        CALL    PPI_RPER
        JR      C,RCAL_SETTLE_CARRY
        CP      49
        JR      NC,RCAL_SETTLE_SLOW
        LD      A,(CASLASTSINE)
        INC     A
        LD      (CASLASTSINE),A
        CP      17
        JR      NC,RCAL_SAMPLE_INIT
        JR      RCAL_SETTLE_NEXT
RCAL_SETTLE_SLOW:
        XOR     A
        LD      (CASLASTSINE),A
        JR      RCAL_SETTLE_NEXT
RCAL_SETTLE_CARRY:
        LD      A,(CRRSYNC)
        OR      A
        JR      NZ,RCAL_SETTLE_OVF
        JP      RCAL_WAIT_ROUND ; no edges seen: tape still stopped
RCAL_SETTLE_OVF:
        XOR     A               ; period overflow: tape still slow;
        LD      (CASLASTSINE),A ; drop the lock so the next measure
        LD      (CRRSYNC),A     ; re-acquires (and paces) instead of
                                ; burning the settle budget on overflows
RCAL_SETTLE_NEXT:
        LD      A,(CASLASTBYTE)
        DEC     A
        LD      (CASLASTBYTE),A
        JR      NZ,RCAL_SETTLE
        LD      A,(CASBITMASK)
        DEC     A
        LD      (CASBITMASK),A
        JR      NZ,RCAL_SETTLE
        ; Budget exhausted (e.g. deck running constantly slow):
        ; fall through and sample at whatever speed we have.
RCAL_SAMPLE_INIT:
        XOR     A
        LD      (CASLASTBYTE),A ; sample-retry budget $0200 (low)
        LD      A,2
        LD      (CASLASTSINE),A ; sample-retry budget (high)
        LD      B,16
RCAL_SAMPLE:
        PUSH    BC
        CALL    PPI_RPER
        POP     BC
        JR      C,RCAL_RETRY
        LD      (CRRVAL),A
        LD      D,A
        LD      A,(CRRMIN)
        CP      D
        JR      C,RCAL_NOT_MIN
        LD      A,D
        LD      (CRRMIN),A
RCAL_NOT_MIN:
        LD      A,(CRRMAX)
        CP      D
        JR      NC,RCAL_NOT_MAX
        LD      A,D
        LD      (CRRMAX),A
RCAL_NOT_MAX:
        DJNZ    RCAL_SAMPLE

        ; Reject a constant/noisy input; the leader must contain both tones.
        LD      A,(CRRMIN)
        LD      E,A
        LD      A,(CRRMAX)
        SUB     E
        CP      3
        JR      C,RCAL_ERROR
        LD      A,(CRRMIN)
        LD      E,A
        LD      A,(CRRMAX)
        ADD     E
        SRL     A
        LD      (CRRTHR),A
        OR      A                       ; Clear carry
        RET
RCAL_ERROR:
        JP      RCAL_WAIT_ROUND ; contrast < 3: spurious/single-tone
                                ; lock, the real leader has not arrived
RCAL_RETRY:
        LD      A,(CRRSYNC)
        OR      A
        JR      NZ,RCAL_RETRY_OVF
        JP      RCAL_WAIT_ROUND ; lost lock entirely: no signal now
RCAL_RETRY_OVF:
        LD      A,(CASLASTBYTE)
        DEC     A
        LD      (CASLASTBYTE),A
        JR      NZ,RCAL_SAMPLE
        LD      A,(CASLASTSINE)
        DEC     A
        LD      (CASLASTSINE),A
        JR      NZ,RCAL_SAMPLE
        JP      RCAL_WAIT_ROUND ; 512 overflows in a row: no usable signal
; One calibration attempt failed. There is no overall timeout: poll
; for RUN/STOP (CTRLC, the C64 RUN/STOP key) or ESC to cancel -
; waited on indefinitely otherwise - then PAUSE ~1 s and retry.
; The keyboard poll is pure matrix scanning (no interrupts needed,
; the loader runs with DI); KB_GETCHAR consumes the key so the
; scanner does not latch it, and the DI is restored afterwards
; because KB_POLL's colour-key path ends with EI.
RCAL_WAIT_ROUND:
        CALL    PPI_CANCEL
        JR      C,RCAL_CANCEL
        LD      A,(CRRSYNC)
        OR      A
        JP      NZ,RCAL_WAIT    ; signal present (tape moving): retry
                                ; at once - the 128-byte leader lasts
                                ; only ~0.35 s and a pause loses it
        LD      BC,10000        ; no signal yet: ~1 s between attempts
        CALL    PAUSE
        JP      RCAL_WAIT
RCAL_CANCEL:
        LD      A,12            ; 'C': cancelled by RUN/STOP/ESC
        LD      (CCHUNK),A      ; reader error-stage variable
        JP      RCAL_ABORT
RCAL_ABORT:
        SCF
        RET

; PPI_RBIT - Read one tone-coded bit using the calibrated threshold.
; Returns A = 0/1, carry set on timeout.
PPI_RBIT::
        CALL    PPI_RPER
        RET     C
        LD      B,A
        LD      A,(CRRTHR)
        CP      B
        LD      A,0
        JR      C,RBIT_LONG
        INC     A                       ; Short period = logical one
RBIT_LONG:
        OR      A                       ; Clear carry
        RET

; PPI_RCV_BYTE - Read eight serial bits, least-significant bit first.
; DE is preserved; carry set indicates loss of input/timing.
PPI_RCV_BYTE::
        PUSH    DE
        LD      B,8
        LD      C,0
        LD      D,1
RCV_BYTE_BIT:
        PUSH    BC
        CALL    PPI_RBIT
        POP     BC
        JR      C,RCV_BYTE_ERROR
        OR      A
        JR      Z,RCV_BYTE_ZERO
        LD      A,C
        OR      D
        LD      C,A
RCV_BYTE_ZERO:
        SLA     D
        DJNZ    RCV_BYTE_BIT
        LD      A,C
        POP     DE
        OR      A                       ; Clear carry
        RET
RCV_BYTE_ERROR:
        POP     DE
        SCF
        RET
