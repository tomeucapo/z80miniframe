;
; psg.asm
; AY-3-8910 Sound Generator driver module 
;
; Tomeu Capó 2022
;
; This is adapted version from Leonardo Millani https://github.com/leomil72/LM80C  
;
; Code and computer schematics are released under
; the therms of the GNU GPL License 3.0 and in the form of "as is", without no
; kind of warranty: you can use them at your own risk.
; You are free to use them for any non-commercial use: you are only asked to
; maintain the copyright notices, include this advice and the note to the 
; attribution of the original version to Leonardo Miliani, if you intend to
; redistribuite them.
;

include "globals.inc"
include "psg.inc"

                extern PAUSE

;; PSG_INIT - Initialize PSG 

PSG_INIT::
                PUSH    BC

                ld      HL,CHASNDDTN   
                ld      B,11           
                xor     A              
EMPTSNDBFR:     ld      (HL),A         
                inc     HL             
                djnz    EMPTSNDBFR     

CLRPSGREGS:     ld     B, 16           
                ld     HL,SNDREGCFG    
                ld     D,$00           
RSTPSG:         LD     A, D
                LD     C, (HL)
                CALL   AYREGWRITE   
                inc    D               
                inc    HL              
                djnz   RSTPSG          

                POP    BC
                ret                     

;; PSGIOCFG - Configure I/O submodule to use for keyboard

PSGIOCFG::
                ld      A, AYMIXCTRL
                CALL    AYREGREAD
                set     6,A            ; Port A drives the keyboard columns
                res     7,A            ; Port B reads the keyboard rows
                ld      C,A
                ld      A, AYMIXCTRL
                CALL    AYREGWRITE
                RET   

;; CHIMPSOUND - Sample sound code

CHIMPSOUND::  
             PUSH   DE
             PUSH   AF
             PUSH   BC

             LD     A, AYMIXCTRL
             LD     C, 01111110b      ; Tone A on, B/C off, noise off; I/O dirs as board expects
             CALL   AYREGWRITE

             LD     A, 1              ; Channel A period coarse = 1
             LD     C, 1
             CALL   AYREGWRITE

             LD     D, 4              ; Volume ramp 4..10

LOOP1VOL:    LD     A, 8              ; Channel A volume
             LD     C, D
             CALL   AYREGWRITE

             LD     E, 120            ; Start period fine (lower pitch)
LOOP2PITCH:  LD     A, 0              ; Channel A period fine
             LD     C, E
             CALL   AYREGWRITE

             LD     BC, 10            ; ~1ms per step
             CALL   PAUSE
             
             DEC    E
             LD     A, 40             ; End period fine (higher pitch)
             CP     E
             JR     NZ, LOOP2PITCH   

             INC    D
             LD     A, 11
             CP     D
             JR     NZ, LOOP1VOL

             LD     A, 8              ; Silence
             LD     C, 0
             CALL   AYREGWRITE   

             CALL   PSGIOCFG          ; Restore keyboard I/O port directions

             POP    BC
             POP    AF
             POP    DE
             RET


PSG_BEEP::
            PUSH    AF
            PUSH    BC

            LD     A, 0                  ; Channel A tone period low
            LD     C, 100                ; ~1.25 kHz with the board's 2 MHz PSG clock
            CALL   AYREGWRITE

            LD     A, 1                  ; Channel A tone period high
            LD     C, 0
            CALL   AYREGWRITE

            LD     A, R10               
            LD     C, 255
            CALL   AYREGWRITE


            LD     A, AYMIXCTRL
            LD     C, 200
            CALL   AYREGWRITE

            LD     BC, 1500
            CALL   PAUSE

            LD     A, R10
            LD     C, 0
            CALL   AYREGWRITE


            POP    BC
            POP    AF
            RET


;; PSG_TONE - Start a PSG tone on channel A without blocking, or silence
;;            all sound. Firmware service for BASIC SOUND (RST $20, B=PSGSND).
;;      DE = AY channel A tone period TP (1..4095): f = PSG_CLK / (16 * TP)
;;      HL = Duration in 20 ms PIT ticks. The PIT IRQ counts SND_LEFT down
;;           and calls PSG_OFF when it expires, so BASIC keeps running
;;           while the tone sounds. HL = 0 silences everything at once
;;           (DE is then ignored).
;;      On boards without a PIT (Z80FRAME) the countdown never runs and
;;      the tone lasts until the next SOUND with duration 0.
;; Preserves all registers.

PSG_TONE::
            PUSH    AF
            PUSH    BC
            PUSH    DE
            PUSH    HL

            DI                          ; IRQ must not expire the tone
                                        ; between the countdown store
                                        ; and the register writes below
            LD      A, H
            OR      L
            JR      Z, PSG_TONE_OFF     ; Duration 0 -> all sound off

            LD      (SND_LEFT), HL

            LD      A, 0                ; Channel A period fine (TP low)
            LD      C, E
            CALL    AYREGWRITE

            LD      A, D                ; Channel A period coarse (TP high)
            AND     0FH
            LD      C, A
            LD      A, 1
            CALL    AYREGWRITE

            LD      A, 8                ; R8: channel A volume = 15 (steady)
            LD      C, 15
            CALL    AYREGWRITE

            LD      A, 9                ; R9: channel B volume = 0
            LD      C, 0
            CALL    AYREGWRITE

            LD      A, 10               ; R10: channel C volume = 0
            LD      C, 0
            CALL    AYREGWRITE

            LD      A, AYMIXCTRL        ; R7: tone A on, B/C + noise off;
            LD      C, 01111110B        ; Port A out / Port B in (keyboard)
            CALL    AYREGWRITE
            JR      PSG_TONE_DONE

PSG_TONE_OFF:
            CALL    PSG_OFF

PSG_TONE_DONE:
            POP     HL
            POP     DE
            POP     BC
            POP     AF
            EI
            RET


;; PSG_OFF - Silence all PSG channels and cancel any timed tone.
;; Preserves all registers; safe to call from the PIT IRQ when the
;; SOUND countdown in SND_LEFT reaches zero.

PSG_OFF::
            PUSH    AF
            PUSH    BC
            PUSH    DE
            PUSH    HL

            XOR     A                   ; Cancel the tone countdown
            LD      (SND_LEFT), A
            LD      HL, SND_LEFT+1
            LD      (HL), A

            LD      A, 8                ; R8: channel A volume = 0
            LD      C, 0
            CALL    AYREGWRITE

            LD      A, 9                ; R9: channel B volume = 0
            LD      C, 0
            CALL    AYREGWRITE

            LD      A, 10               ; R10: channel C volume = 0
            LD      C, 0
            CALL    AYREGWRITE

            LD      A, AYMIXCTRL        ; R7: all tones/noise off,
            LD      C, 01111111B        ; Port A out / Port B in (keyboard)
            CALL    AYREGWRITE

            POP     HL
            POP     DE
            POP     BC
            POP     AF
            RET


;; AYREGWRITE - Modify PSG register
;;      A = Register number
;;      C = Data

AYREGWRITE::    
            PUSH BC
            LD BC, AYCTRL       ; Select PSG register to write
            OUT (C), A
            POP BC                                
            LD  A, C
            PUSH BC
            LD BC, AYDATA       ; Write data to PSG selected register
            OUT (C), A
            POP BC
            RET

;; AYREGREAD - Read PSG register data
;;      A = Register number
;;      Return data into A

AYREGREAD:: 
            PUSH BC
            LD BC, AYCTRL       ; Select PSG register to read
            OUT (C), A
            IN  A, (C)          ; Read selected PSG register (data on AYCTRL for this board)
            POP BC         
            RET
                
SNDREGCFG:      defb $00,$00,$00,$00,$00,$00,$00,01111111b
                defb $00,$00,$00,$00,$00,$00,$00,$00

