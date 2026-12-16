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
             LD     C, 00111110b      ; Tone A on, tone B/C off, noise off
             CALL   AYREGWRITE

             LD     A, 1              ; Channel A period coarse = 1
             LD     C, 1
             CALL   AYREGWRITE

             LD     D, 1              ; Volume ramp 1..12

LOOP1VOL:    LD     A, 8              ; Channel A volume
             LD     C, D
             CALL   AYREGWRITE

             LD     E, 200            ; Start period fine (lower pitch)
LOOP2PITCH:  LD     A, 0              ; Channel A period fine
             LD     C, E
             CALL   AYREGWRITE

             LD     BC, 200
             CALL   PAUSE
             
             DEC    E
             LD     A, 40             ; End period fine (higher pitch)
             CP     E
             JR     NZ, LOOP2PITCH   

             LD     A, 8
             LD     C, 0
             CALL   AYREGWRITE   

             INC    D
             LD     A, D
             CP     12               ; Max volume (keep within 0-15)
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
            LD     C, 100                ; ~2.2 kHz with 3.5 MHz clock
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
            IN  A, (C)          ; Read PSG register data
            POP BC         
            RET
                
SNDREGCFG:      defb $00,$00,$00,$00,$00,$00,$00,01111111b
                defb $00,$00,$00,$00,$00,$00,$00,$00

