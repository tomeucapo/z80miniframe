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
                ifdef Z80AIO
                extern DIV_16_16
                endif

;; PSG_INIT - Initialize PSG 

PSG_INIT::
                PUSH    BC

                ld      HL,CHASNDDTN   
                ld      B,11           
                xor     A              
EMPTSNDBFR:     ld      (HL),A
                inc     HL
                djnz    EMPTSNDBFR

                ld      HL,PLYST1       ; PLAY player state: all channels stopped
                ld      B,72            ; (3 channels * 24 bytes; flags = inactive)
                xor     A
EMPTYPST:       ld      (HL),A
                inc     HL
                djnz    EMPTYPST
                xor     A
                ld      (PLYENBL),A     ; PLAY player gated off until INIT enables it after the boot RAM test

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
            ifdef Z80AIO
            PUSH    HL                  ; PLAY is reset by a beep, as on MSX
            LD      HL,7
            CALL    PLY_STOP
            POP     HL
            endif

            LD     A, 0                  ; Channel A tone period low
            LD     C, 100                ; ~1.25 kHz with the board's 2 MHz PSG clock
            CALL   AYREGWRITE

            LD     A, 1                  ; Channel A tone period high
            LD     C, 0
            CALL   AYREGWRITE

            LD     A, 8                  ; R8: channel A volume = 15
            LD     C, 15                 ; (R10/channel C was set here
            CALL   AYREGWRITE            ;  before: beep was silent)

            LD     A, AYMIXCTRL          ; Tone A only, keyboard I/O
            LD     C, 01111110B          ; dirs preserved (as PSG_TONE)
            CALL   AYREGWRITE

            LD     BC, 1500
            CALL   PAUSE

            LD     A, 8                  ; R8: channel A volume = 0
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
            ifdef Z80AIO
            CALL    PLY_STOPALL         ; SOUND takes over the PSG: stop PLAY first
            endif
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

            ifdef Z80AIO
            CALL    PLY_STOPALL         ; Silence PLAY too (interrupts already off here:
                                        ; PSG_OFF only runs under DI, in PSG_TONE or the PIT IRQ)
            endif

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


; ==========================================================================
; BASIC PLAY (MSX1 MML) player -- Z80AIO only.
;
; The BASIC PLAY statement copies up to three MML strings into PLYBUF1..3
; (globals.inc) and arms channels here with PLY_ARM. From then on the
; PIT IRQ (20 ms tick, see PLY_TICK in main.asm) counts PLYTICK down
; per channel and fetches the next note/rest by parsing the MML copy, so
; BASIC keeps running while up to three voices play, like MSX PLAY.
; On Z80FRAME there is no PIT: this whole section is ifdef'd out and the
; BASIC PLAY statement reports NOT SUPPORTED instead (see bas32K.asm).
;
; MML subset (PSG): A-G with +/#/- accidentals, optional octave digit
; (1..8) and/or explicit length (>8) after the note, N0..96, R, L, O, T, V
; (V+../V-.. relative too), <, >, &, M (envelope period), S (envelope
; pattern), dots. Xvar; / =var; never reach the player: the BASIC PLAY
; statement expands them while copying. Durations are timed in PIT ticks:
; ticks = 12000 / (tempo * length) at 50 ticks/sec, dots multiply by
; (2^(n+1)-1)/2^n. AY periods come from PLYNOTES (octave 4 at the board's
; 2 MHz PSG clock, period = 125000/f) shifted by octave.
;
; Register conventions below: helpers preserve IX unless stated otherwise;
; AYREGWRITE preserves BC, DE, HL, IX and returns A = written data.
                ifdef Z80AIO

PLYNOTES:       .WORD   478,451,426,402,379,358,338,319,301,284,268,253 ; C4..B4
PLYSEMI:        defb    9,11,0,2,4,5,7     ; A..G semitone offsets within octave

;; PLY_TICK - PIT IRQ entry: count playing channels down and fetch
;; the next event when a note/rest expires. Preserves all registers.
;; Gated by PLYENBL: during the boot RAM test the PIT IRQ runs (CON_PUTC
;; EIs) while $FA00.. holds test patterns, and the countdown below would
;; corrupt the pattern at PLYTICK (RAM FAIL at $FD02). INIT sets PLYENBL
;; only after BOOT_RAMTEST; PSG_INIT clears it (and the states) at boot.
PLY_TICK::
            PUSH    AF
            LD      A,(PLYENBL)
            OR      A
            JR      Z,PLY_TICK_OFF
            POP     AF
            PUSH    AF
            PUSH    BC
            PUSH    DE
            PUSH    HL
            PUSH    IX
            LD      HL,PLYST1
            LD      E,0
            CALL    PLY_TICK1
            LD      HL,PLYST2
            LD      E,1
            CALL    PLY_TICK1
            LD      HL,PLYST3
            LD      E,2
            CALL    PLY_TICK1
            POP     IX
            POP     HL
            POP     DE
            POP     BC
            POP     AF
            RET
PLY_TICK_OFF: POP   AF          ; Player gated off (boot RAM test running)
            RET

PLY_TICK1:                      ; HL = channel state, E = channel
            PUSH    HL
            POP     IX
            LD      A,(IX+PLYFLAGS)
            AND     PLYF_ACT
            RET     Z           ; Channel not playing
            LD      L,(IX+PLYTICK)
            LD      H,(IX+PLYTICK+1)
            LD      A,L
            OR      H
            JR      Z,PLYTK_FETCH
            DEC     HL
            LD      (IX+PLYTICK),L
            LD      (IX+PLYTICK+1),H
            LD      A,L
            OR      H
            RET     NZ          ; Note still running
PLYTK_FETCH: PUSH   IX
            POP     HL
            JP      PLY_FETCH   ; HL = state, E = channel (fetch RETs to caller)

;; PLY_ARM - (Re)start channels from their PLYBUF copies.
;;      HL = mask, bit n = restart channel n+1. Preserves all registers.
PLY_ARM::
            PUSH    AF
            PUSH    BC
            PUSH    DE
            PUSH    HL
            PUSH    IX
            DI                  ; The IRQ player must not fetch mid-init
            LD      A,L
            LD      (PLY_MASK),A
            XOR     A
            LD      (PLY_CNT),A
PLYARM_LP:  LD      A,(PLY_CNT)
            CP      3
            JR      NC,PLYARM_DONE
            LD      C,A         ; C = channel
            LD      A,(PLY_MASK)
            LD      B,A
            LD      A,C
            OR      A
            JR      Z,PLYARM_BIT
PLYARM_ROT: SRL     B
            DEC     A
            JR      NZ,PLYARM_ROT
PLYARM_BIT: LD      A,B
            AND     1
            JR      Z,PLYARM_NEXT
            CALL    PLY_CHANHL  ; C = channel -> HL = state
            PUSH    HL
            POP     IX
            LD      (IX+PLYLEN),4
            LD      A,120
            LD      (IX+PLYTEMP),A
            LD      A,4
            LD      (IX+PLYOCT),A
            LD      A,8
            LD      (IX+PLYVOL),A
            LD      (IX+PLYFLAGS),PLYF_ACT
            LD      (IX+PLYTICK),0
            LD      (IX+PLYTICK+1),0
            LD      (IX+PLYENVPT),0
            LD      A,255       ; MSX default envelope period (M255)
            LD      (IX+PLYENVFR),A
            LD      (IX+PLYENVFR+1),0
            LD      A,(PLY_CNT) ; Buffer pointer = PLYBUF1 + channel*256
            LD      D,A
            LD      E,0
            LD      HL,PLYBUF1
            ADD     HL,DE
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            PUSH    IX
            POP     HL
            LD      E,C         ; C still = channel (fetch clobbers BC/DE)
            CALL    PLY_FETCHL  ; Play the first event right now
PLYARM_NEXT: LD     A,(PLY_CNT)
            INC     A
            LD      (PLY_CNT),A
            JR      PLYARM_LP
PLYARM_DONE: EI
            POP     IX
            POP     HL
            POP     DE
            POP     BC
            POP     AF
            RET

;; PLY_STOP - Stop channels selected by mask in HL. Preserves all.
PLY_STOP::
            PUSH    AF
            PUSH    BC
            PUSH    DE
            PUSH    HL
            PUSH    IX
            DI
            CALL    PLY_STOPCORE
            EI
            POP     IX
            POP     HL
            POP     DE
            POP     BC
            POP     AF
            RET

;; PLY_STOPALL - Stop all PLAY channels. Preserves all registers and takes
;; no care of DI/EI: callers (PSG_TONE, PSG_OFF) always run with IRQs off.
PLY_STOPALL: PUSH   AF
            PUSH    BC
            PUSH    DE
            PUSH    HL
            LD      HL,7
            CALL    PLY_STOPCORE
            POP     HL
            POP     DE
            POP     BC
            POP     AF
            RET

PLY_STOPCORE:                   ; HL = mask in. Clobbers AF, BC, DE, HL.
            PUSH    IX
            LD      A,L
            LD      (PLY_MASK),A
            XOR     A
            LD      (PLY_CNT),A
PLYST_LP:   LD      A,(PLY_CNT)
            CP      3
            JR      NC,PLYST_DONE
            LD      C,A         ; C = channel
            LD      A,(PLY_MASK)
            LD      B,A
            LD      A,C
            OR      A
            JR      Z,PLYST_BIT
PLYST_ROT:  SRL     B
            DEC     A
            JR      NZ,PLYST_ROT
PLYST_BIT:  LD      A,B
            AND     1
            JR      Z,PLYST_NEXT
            CALL    PLY_CHANHL
            PUSH    HL
            POP     IX
            LD      (IX+PLYFLAGS),0
            LD      (IX+PLYTICK),0
            LD      (IX+PLYTICK+1),0
            LD      E,C
            CALL    PLY_SIL1    ; Volume 0 on this channel
PLYST_NEXT: LD      A,(PLY_CNT)
            INC     A
            LD      (PLY_CNT),A
            JR      PLYST_LP
PLYST_DONE: CALL    PLY_UPDMIX
            POP     IX
            RET

PLY_CHANHL:                     ; C = channel -> HL = state. Clobbers A, DE.
            LD      A,C
            LD      L,A
            LD      H,0
            ADD     HL,HL       ; 2*channel
            ADD     HL,HL       ; 4*channel
            ADD     HL,HL       ; 8*channel
            PUSH    HL
            POP     DE          ; DE = 8*channel
            ADD     HL,HL       ; 16*channel
            ADD     HL,DE       ; 24*channel (state stride)
            LD      DE,PLYST1
            ADD     HL,DE
            RET

PLY_SIL1:                       ; E = channel -> volume register = 0.
                                ; Clobbers A, C. Preserves DE, HL, IX.
            LD      A,8
            ADD     A,E
            LD      C,0
            JP      AYREGWRITE

PLY_UPDMIX:                     ; R7 from the active flags: tone on for
                                ; playing channels, noise off, Port A out /
                                ; Port B in (keyboard). Clobbers A, B, C.
            LD      B,0
            LD      A,(PLYST1+PLYFLAGS)
            AND     PLYF_ACT
            JR      Z,PLYUM_2
            SET     0,B
PLYUM_2:    LD      A,(PLYST2+PLYFLAGS)
            AND     PLYF_ACT
            JR      Z,PLYUM_3
            SET     1,B
PLYUM_3:    LD      A,(PLYST3+PLYFLAGS)
            AND     PLYF_ACT
            JR      Z,PLYUM_4
            SET     2,B
PLYUM_4:    LD      A,00000111B
            XOR     B           ; Bits 0..2 = 1 where the tone is off
            OR      01111000B
            LD      C,A
            LD      A,AYMIXCTRL
            JP      AYREGWRITE

PLY_PNUM:                       ; HL = cursor -> HL after digits, BC = value,
                                ; Z set if there were no digits. Clobbers A, DE.
            LD      (IX+PLYSPAR2),0
            LD      BC,0
PLYP_LP:    LD      A,(HL)
            CP      '0'
            JR      C,PLYP_DONE
            CP      '9'+1
            JR      NC,PLYP_DONE
            LD      (IX+PLYSPAR2),1
            SUB     '0'
            PUSH    AF          ; digit
            PUSH    HL          ; cursor
            LD      H,B
            LD      L,C
            PUSH    HL
            ADD     HL,HL
            ADD     HL,HL
            ADD     HL,HL       ; HL = 8*value
            POP     DE          ; DE = value
            ADD     HL,DE       ; 9*value
            ADD     HL,DE       ; 10*value
            LD      B,H
            LD      C,L         ; BC = value*10
            POP     HL          ; cursor back (kept in HL from here on)
            POP     AF          ; digit back
            LD      E,A
            LD      A,C         ; BC += digit (HL untouched)
            ADD     A,E
            LD      C,A
            LD      A,B
            ADC     A,0
            LD      B,A
            INC     HL          ; HL = cursor after this digit
            JR      PLYP_LP
PLYP_DONE:  LD      A,(IX+PLYSPAR2)
            OR      A
            RET

PLY_DOTS:                       ; HL = cursor -> HL after '.'s, D = count.
                                ; Clobbers A only.
            LD      D,0
PLYDT_LP:   LD      A,(HL)
            CP      '.'
            JR      NZ,PLYDT_DONE
            INC     D
            INC     HL
            JR      PLYDT_LP
PLYDT_DONE: RET

PLY_CALCT:                      ; Event duration from (IX+PLYDIV) and
                                ; (IX+PLYTDOTS): BC = ticks (min 1).
                                ; Clobbers AF, DE, HL. Preserves IX.
            LD      A,46        ; 12000 = 46*256+224
            LD      C,224
            LD      E,(IX+PLYDIV)
            LD      D,0
            CALL    DIV_16_16   ; AC = 12000 / divisor
            LD      E,(IX+PLYTEMP)
            LD      D,0
            CALL    DIV_16_16   ; AC = ticks without dots
            LD      B,A         ; BC = ticks (C already holds AC low byte)
            LD      A,(IX+PLYTDOTS)
            OR      A
            JR      Z,PLYF_TICKMIN
            LD      D,A         ; D = dot count
            PUSH    BC          ; ticks
            LD      A,1
            LD      B,D
PLYF_DENLP: SLA     A
            DJNZ    PLYF_DENLP  ; A = den = 2^dots
            LD      E,A         ; E = den (survives the POP BC below)
            POP     BC          ; BC = ticks again
            LD      A,E
            ADD     A,A
            DEC     A           ; A = num = 2*den-1
            PUSH    AF          ; num
            LD      D,B
            LD      E,C         ; DE = ticks
            LD      H,B
            LD      L,C         ; HL = ticks
            POP     AF
            LD      B,A         ; B = num
PLYF_MULLP: DEC     B
            JR      Z,PLYF_MULDONE
            ADD     HL,DE
            JR      PLYF_MULLP  ; HL = ticks*num
PLYF_MULDONE: LD     A,E        ; E still = den? No: E was overwritten by
            ; (DE held ticks) -- recompute den from the dot count.
            LD      A,(IX+PLYTDOTS)
            LD      B,A
            LD      A,1
PLYF_DEN2:  SLA     A
            DJNZ    PLYF_DEN2   ; A = den
            PUSH    AF
            SRL     A
            LD      C,A
            LD      B,0
            ADD     HL,BC       ; rounding: HL += den/2
            POP     AF          ; A = den (power of two: shift count = dots)
            LD      B,(IX+PLYTDOTS)
PLYF_SHLLP: SRL     H
            RR      L
            DJNZ    PLYF_SHLLP  ; HL = ticks*num/den
            LD      B,H
            LD      C,L
PLYF_TICKMIN: LD    A,B
            OR      C
            RET     NZ
            LD      BC,1
            RET

;; PLY_FETCH - Parse MML from the state pointer until the next note/rest
;; (or end of string). HL = state, E = channel. Wrapper with its own RET.
PLY_FETCHL: PUSH    HL
            POP     IX
            CALL    PLY_FETCH
            RET

PLY_FETCH:                      ; HL = state, E = channel. Clobbers AF, BC,
                                ; DE, HL. Preserves caller's IX (push/pop).
            PUSH    IX
            PUSH    HL
            POP     IX
            LD      (IX+PLYCHAN),E
PLYF_IN:    LD      L,(IX+PLYPTR) ; Consume the next MML character
            LD      H,(IX+PLYPTR+1)
            LD      A,(HL)
            OR      A
            JP      Z,PLYF_END
            INC     HL
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            CP      'a'         ; Fold lowercase to uppercase
            JR      C,PLYF_F1
            CP      'z'+1
            JR      NC,PLYF_F1
            SUB     'a'-'A'
PLYF_F1:    CP      'A'
            JR      C,PLYF_C1
            CP      'G'+1
            JR      NC,PLYF_C1
            JP      PLYF_NOTE   ; A = 'A'..'G', HL after the letter
PLYF_C1:    CP      'R'
            JP      Z,PLYF_REST
            CP      'N'
            JP      Z,PLYF_NNOTE
            CP      'L'
            JP      Z,PLYF_CMDL
            CP      'O'
            JP      Z,PLYF_CMDO
            CP      'T'
            JP      Z,PLYF_CMDT
            CP      'V'
            JP      Z,PLYF_CMDV
            CP      'M'
            JP      Z,PLYF_CMDM
            CP      'S'
            JP      Z,PLYF_CMDS
            CP      '>'
            JR      Z,PLYF_GT
            CP      '<'
            JR      Z,PLYF_LT
            CP      '&'
            JR      Z,PLYF_AMP
            CP      'X'
            JR      Z,PLYF_XSKIP
            JP      PLYF_IN     ; Unknown char (digits, dots, spaces...): skip

PLYF_GT:    LD      A,(IX+PLYOCT)
            CP      8
            JR      NC,PLYF_IN
            INC     A
            LD      (IX+PLYOCT),A
            JP      PLYF_IN
PLYF_LT:    LD      A,(IX+PLYOCT)
            CP      2
            JR      C,PLYF_IN   ; Already at octave 1
            DEC     A
            LD      (IX+PLYOCT),A
            JP      PLYF_IN
PLYF_AMP:   LD      A,(IX+PLYFLAGS)
            OR      PLYF_TIE
            LD      (IX+PLYFLAGS),A
            JP      PLYF_IN
PLYF_XSKIP: LD      A,(HL)      ; Safety net: X should have been expanded
            OR      A           ; by BASIC; skip the substring anyway
            JR      Z,PLYF_XST
            CP      ';'
            JR      Z,PLYF_XSEMI
            INC     HL
            JR      PLYF_XSKIP
PLYF_XSEMI: INC     HL
PLYF_XST:   LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            JP      PLYF_IN

PLYF_CMDL:  CALL    PLY_PNUM
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            JP      Z,PLYF_IN   ; "L" without number: keep the last length
            LD      A,B
            OR      A
            JR      NZ,PLYF_L64
            LD      A,C
            CP      65
            JR      C,PLYF_LPUT
PLYF_L64:   LD      A,64
PLYF_LPUT:  OR      A
            JR      NZ,PLYF_LSTORE
            LD      A,1
PLYF_LSTORE: LD     (IX+PLYLEN),A
            JP      PLYF_IN

PLYF_CMDO:  CALL    PLY_PNUM
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            JP      Z,PLYF_IN
            LD      A,B
            OR      A
            JR      NZ,PLYF_O8
            LD      A,C
            CP      9
            JR      C,PLYF_OPUT
PLYF_O8:    LD      A,8
PLYF_OPUT:  OR      A
            JR      NZ,PLYF_OSTORE
            LD      A,1
PLYF_OSTORE: LD     (IX+PLYOCT),A
            JP      PLYF_IN

PLYF_CMDT:  CALL    PLY_PNUM
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            JP      Z,PLYF_IN
            LD      A,B
            OR      A
            JR      NZ,PLYF_T255
            LD      A,C
            CP      32
            JR      NC,PLYF_TSTORE
            LD      A,32
PLYF_TSTORE: LD     (IX+PLYTEMP),A
            JP      PLYF_IN
PLYF_T255:  LD      A,255
            JR      PLYF_TSTORE

PLYF_CMDS:  CALL    PLY_PNUM
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            JP      Z,PLYF_IN
            LD      A,B
            OR      A
            JR      NZ,PLYF_S15
            LD      A,C
            CP      16
            JR      C,PLYF_SPUT
PLYF_S15:   LD      A,15
PLYF_SPUT:  LD      (IX+PLYENVPT),A
            LD      A,(IX+PLYFLAGS)
            OR      PLYF_ENV
            LD      (IX+PLYFLAGS),A
            JP      PLYF_IN

PLYF_CMDM:  CALL    PLY_PNUM
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            JP      Z,PLYF_IN   ; "M" without number: keep the last period
            LD      (IX+PLYENVFR),C
            LD      (IX+PLYENVFR+1),B
            JP      PLYF_IN

PLYF_CMDV:  LD      (IX+PLYSPAR),0 ; 0 = absolute, 1 = +, 2 = -
            LD      A,(HL)
            CP      '+'
            JR      Z,PLYF_VP
            CP      '-'
            JR      Z,PLYF_VM
            JR      PLYF_VABS
PLYF_VP:    LD      (IX+PLYSPAR),1
            INC     HL
            JR      PLYF_VNUM
PLYF_VM:    LD      (IX+PLYSPAR),2
            INC     HL
PLYF_VNUM:  CALL    PLY_PNUM
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            JP      Z,PLYF_IN
            LD      A,(IX+PLYSPAR)
            CP      1
            JR      Z,PLYF_VADD
            CP      2
            JR      Z,PLYF_VSUB
            JR      PLYF_VABS2
PLYF_VABS:  CALL    PLY_PNUM
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            JP      Z,PLYF_IN
PLYF_VABS2: LD      A,B
            OR      A
            JR      NZ,PLYF_V15
            LD      A,C
            CP      16
            JR      C,PLYF_VPUT
            LD      A,15
            JR      PLYF_VPUT
PLYF_VADD:  LD      A,(IX+PLYVOL)
            ADD     A,C
            JR      C,PLYF_V15
            CP      16
            JR      C,PLYF_VPUT
            LD      A,15
            JR      PLYF_VPUT
PLYF_VSUB:  LD      A,(IX+PLYVOL)
            SUB     C
            JR      C,PLYF_V0
            JR      PLYF_VPUT
PLYF_V15:   LD      A,15
            JR      PLYF_VPUT
PLYF_V0:    XOR     A
PLYF_VPUT:  LD      (IX+PLYVOL),A
            JP      PLYF_IN

PLYF_REST:  CALL    PLY_PNUM
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            JR      Z,PLYF_RDEF
            LD      A,B
            OR      A
            JR      NZ,PLYF_R64
            LD      A,C
            CP      65
            JR      C,PLYF_RPUT
PLYF_R64:   LD      A,64
            JR      PLYF_RPUT
PLYF_RDEF:  LD      A,(IX+PLYLEN)
PLYF_RPUT:  OR      A           ; R0: fall back to the default length
            JR      NZ,PLYF_RDIV
            LD      A,(IX+PLYLEN)
PLYF_RDIV:  LD      (IX+PLYDIV),A
            CALL    PLY_DOTS
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            LD      (IX+PLYTDOTS),D
            JR      PLYF_DOREST

PLYF_NNOTE: CALL    PLY_PNUM
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            JR      Z,PLYF_NRDEF ; Bare N: short pause with L length
            LD      A,B
            OR      A
            JR      NZ,PLYF_NCLAMP
            LD      A,C
            OR      A
            JR      Z,PLYF_NRDEF ; N0 = no sound, short pause
            DEC     A
            CP      96
            JR      C,PLYF_NABS
PLYF_NCLAMP: LD     A,95
PLYF_NABS:  LD      (IX+PLYSEM),A
            LD      A,(IX+PLYLEN)
            LD      (IX+PLYDIV),A
            CALL    PLY_DOTS
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            LD      (IX+PLYTDOTS),D
            JP      PLYF_NDO

PLYF_NRDEF: LD      A,(IX+PLYLEN)
            LD      (IX+PLYDIV),A
            CALL    PLY_DOTS
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            LD      (IX+PLYTDOTS),D
PLYF_DOREST: CALL   PLY_CALCT
            LD      (IX+PLYTICK),C
            LD      (IX+PLYTICK+1),B
            LD      A,(IX+PLYFLAGS)
            AND     11110101B   ; Clear TIE and SND (rest: channel muted)
            LD      (IX+PLYFLAGS),A
            LD      E,(IX+PLYCHAN)
            CALL    PLY_SIL1
            CALL    PLY_UPDMIX
            JP      PLYF_EXIT

PLYF_NOTE:                      ; A = 'A'..'G', HL after the letter, pointer stored
            SUB     'A'
            LD      E,A
            LD      D,0
            LD      HL,PLYSEMI
            ADD     HL,DE
            LD      A,(HL)
            LD      (IX+PLYSEM),A ; Base semitone (accidental applied next)
            LD      L,(IX+PLYPTR)
            LD      H,(IX+PLYPTR+1)
            LD      A,(HL)
            CP      '+'
            JR      Z,PLYF_ACCINC
            CP      '#'
            JR      Z,PLYF_ACCINC
            CP      '-'
            JR      NZ,PLYF_ACCDONE
            LD      A,(IX+PLYSEM) ; Flat: don't go below the octave's C here;
            OR      A             ; the octave wrap is applied by the clamp
            JR      Z,PLYF_ACCDONE
            DEC     A
            LD      (IX+PLYSEM),A
            INC     HL
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            JR      PLYF_ACCDONE
PLYF_ACCINC: INC    HL
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            LD      A,(IX+PLYSEM)
            INC     A
            LD      (IX+PLYSEM),A ; May become 12 (B#): wraps by absolute sum
PLYF_ACCDONE: LD    L,(IX+PLYPTR)
            LD      H,(IX+PLYPTR+1)
            LD      A,(IX+PLYOCT)
            LD      (IX+PLYTOCT),A
            LD      A,(IX+PLYLEN)
            LD      (IX+PLYDIV),A
            CALL    PLY_PNUM    ; Optional octave digit (1..8) or length (>8)
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            JR      Z,PLYF_NOTEDOTS
            LD      A,B
            OR      A
            JR      NZ,PLYF_N64
            LD      A,C
            CP      9
            JR      C,PLYF_NUMOCT
            CP      65
            JR      C,PLYF_NDIVPUT
PLYF_N64:   LD      A,64
PLYF_NDIVPUT: LD    (IX+PLYDIV),A
            JR      PLYF_NOTEDOTS
PLYF_NUMOCT: OR     A           ; Note octave digit: 0 is ignored
            JR      Z,PLYF_NOTEDOTS
            LD      (IX+PLYTOCT),A
PLYF_NOTEDOTS: CALL PLY_DOTS
            LD      (IX+PLYPTR),L
            LD      (IX+PLYPTR+1),H
            LD      (IX+PLYTDOTS),D
            LD      A,(IX+PLYTOCT) ; Absolute semitone = (octave-1)*12 + semi
            DEC     A
            JR      Z,PLYF_ABSADD ; Octave 1: A is already 0
            LD      B,A
            LD      A,0
PLYF_ABS12: ADD     A,12
            DJNZ    PLYF_ABS12
PLYF_ABSADD: ADD    A,(IX+PLYSEM)
            CP      96
            JR      C,PLYF_ABSOK
            LD      A,95
PLYF_ABSOK: LD      (IX+PLYSEM),A
            JR      PLYF_NDO

PLYF_NDO:                       ; (IX+PLYSEM) = absolute semitone 0..95 (C1 = 0)
            LD      A,(IX+PLYSEM)
            LD      B,0         ; B = octave index (C1 = 0), A = semitone in octave
PLYF_OCTLP: CP      12
            JR      C,PLYF_OCTDONE
            SUB     12
            INC     B
            JR      PLYF_OCTLP
PLYF_OCTDONE: LD     L,A
            LD      H,0
            ADD     HL,HL
            LD      DE,PLYNOTES
            ADD     HL,DE
            LD      E,(HL)
            INC     HL
            LD      D,(HL)      ; DE = period at octave 4 (C4 = index 3)
            LD      A,B
            CP      3
            JR      Z,PLYF_PERCLAMP
            JR      C,PLYF_PERLEFT
            SUB     3           ; Shift right (octave-4) times, rounded
            LD      (IX+PLYSPAR),A
            LD      C,1         ; Rounding addend = 1 << (shift-1)
            DEC     A
            JR      Z,PLYF_PRND
PLYF_PRNDLP: SLA     C
            DEC     A
            JR      NZ,PLYF_PRNDLP
PLYF_PRND:  LD      A,E
            ADD     A,C
            LD      E,A
            LD      A,D
            ADC     A,0
            LD      D,A
            LD      A,(IX+PLYSPAR)
            LD      B,A
PLYF_PRIGHT: SRL    D
            RR      E
            DJNZ    PLYF_PRIGHT
            JR      PLYF_PERCLAMP
PLYF_PERLEFT: LD     A,3
            SUB     B           ; Shift left (3-octave) times
            LD      B,A
PLYF_PLEFT: SLA     E
            RL      D
            DJNZ    PLYF_PLEFT
PLYF_PERCLAMP: LD    A,D
            OR      E
            JR      NZ,PLYF_PERHI
            LD      DE,1
            JR      PLYF_PEROK
PLYF_PERHI: LD      A,D
            CP      16
            JR      C,PLYF_PEROK
            LD      DE,4095
PLYF_PEROK: LD      (IX+PLYTMPLO),E
            LD      (IX+PLYTMPHI),D
            CALL    PLY_CALCT   ; BC = duration ticks
            LD      A,(IX+PLYFLAGS) ; Tie ('&') to the same pitch: just extend
            AND     PLYF_TIE
            JR      Z,PLYF_START
            LD      A,(IX+PLYFLAGS)
            AND     PLYF_SND
            JR      Z,PLYF_START ; Previous event was a rest: no tie
            LD      A,(IX+PLYTMPLO)
            CP      (IX+PLYLPER)
            JR      NZ,PLYF_START
            LD      A,(IX+PLYTMPHI)
            CP      (IX+PLYLPER+1)
            JR      NZ,PLYF_START
            LD      (IX+PLYTICK),C
            LD      (IX+PLYTICK+1),B
            LD      A,(IX+PLYFLAGS)
            AND     11111101B   ; Clear TIE, keep sounding
            LD      (IX+PLYFLAGS),A
            JP      PLYF_EXIT
PLYF_START: LD      A,(IX+PLYTMPLO)
            LD      (IX+PLYLPER),A
            LD      A,(IX+PLYTMPHI)
            LD      (IX+PLYLPER+1),A
            LD      (IX+PLYTICK),C
            LD      (IX+PLYTICK+1),B
            LD      A,(IX+PLYCHAN) ; Period low -> R(2*channel)
            ADD     A,A
            LD      C,(IX+PLYTMPLO)
            CALL    AYREGWRITE
            LD      A,(IX+PLYCHAN) ; Period high -> R(2*channel+1)
            ADD     A,A
            INC     A
            PUSH    AF
            LD      A,(IX+PLYTMPHI)
            AND     0FH
            LD      C,A
            POP     AF
            CALL    AYREGWRITE
            LD      A,(IX+PLYFLAGS) ; Envelope generator if an S was given
            AND     PLYF_ENV
            JR      Z,PLYF_VOL
            LD      A,11
            LD      C,(IX+PLYENVFR)
            CALL    AYREGWRITE
            LD      A,12
            LD      C,(IX+PLYENVFR+1)
            CALL    AYREGWRITE
            LD      A,13
            LD      C,(IX+PLYENVPT)
            CALL    AYREGWRITE
PLYF_VOL:   LD      A,(IX+PLYCHAN) ; Volume -> R(8+channel)
            ADD     A,8
            PUSH    AF
            LD      A,(IX+PLYVOL)
            AND     0FH
            LD      C,A
            LD      A,(IX+PLYFLAGS)
            AND     PLYF_ENV
            JR      Z,PLYF_VOLSET
            LD      A,C
            OR      00010000B   ; Bit 4: envelope-controlled volume
            LD      C,A
PLYF_VOLSET: POP    AF
            CALL    AYREGWRITE
            LD      A,(IX+PLYFLAGS)
            OR      PLYF_SND
            AND     11111101B   ; Sounding, tie consumed
            LD      (IX+PLYFLAGS),A
            CALL    PLY_UPDMIX
            JR      PLYF_EXIT

PLYF_END:                       ; End of the MML string: stop the channel
            XOR     A
            LD      (IX+PLYFLAGS),A
            LD      (IX+PLYTICK),A
            LD      (IX+PLYTICK+1),A
            LD      E,(IX+PLYCHAN)
            CALL    PLY_SIL1
            CALL    PLY_UPDMIX
PLYF_EXIT:  POP     IX
            RET

                endif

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

