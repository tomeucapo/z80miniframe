; Space Invaders (MSX) -> Z80MiniFrame: BIOS shim + loader
;
; The game image in roms/SPACEINV.BIN starts at file offset 7 (the "AB"
; cartridge header sits at $8000) and runs at $8000-$BFFF, entry $8010.
;
; The monitor only accepts Intel HEX at $81CD and above, so build.py stages
; the game at $8200 and SI_LOADER copies it down to $8000 before jumping to
; $8010.
;
; The included Manic Miner shim (PSG + C64 keyboard matrix) is assembled at
; $EA00 (SI_ORG); its WRTPSG/RDPSG/GTSTCK/GTTRIG entries are reused.  Below
; are TMS9918 BIOS replacements (WRTVDP/RDVRM/WRTVRM/FILVRM/LDIRVM/CHGMOD/
; CHGCLR/RDVDP), DCOMPR replacements for the game's RST $20 uses (on this
; firmware RST $20 is the service dispatcher, not DCOMPR), interrupt handlers
; that call the game's $FD9B hook handler, and the loader.
;
; Interrupt/vector layout: I=$E9, whole vector page $E900-$E9FF filled with
; VDP_ISR entries except $7E (PIT_ISR, which also reloads the PIT).  R1 bit5
; (TMS9918 frame interrupt) is kept clear, so the VDP IRQ never fires;
; PIT_ISR polls the VDP frame flag on every PIT tick (rate derived from the
; 4 MHz clock by the 8253 reload value, not mains-synchronised) and calls
; the game's hook handler.  Filling the page means any vector byte the
; board's encoder produces for the VDP lands on a handler that polls and
; calls the hook instead of jumping into garbage.  The game enables
; interrupts itself after installing its $FD9B hook.

                 .INCLUDE "../manic-miner/shim.asm"

VDPREG          .EQU    $004F
FORCLR          .EQU    $F3E9
BAKCLR          .EQU    $F3EA
BDRCLR          .EQU    $F3EB
SCRMODV         .EQU    $FCAF

;----------------------------------------------------------------------
; WRTVDP ($0047): B = data, C = register. Preserves BC/DE/HL.
;----------------------------------------------------------------------
WRTVDP:         PUSH    BC
                PUSH    DE
                LD      E,C
                LD      A,B
                LD      D,A
                LD      A,E
                CP      1
                JR      NZ,WVDW
                LD      A,D
                AND     $BF             ; R1 bit6: frame interrupt off (PIT polls)
                LD      D,A
WVDW:           LD      A,I             ; IFF1 lands in P/V (JP PO below);
                ; data+register pair must be atomic:
                PUSH    AF              ; a status read in PIT_ISR between
                DI                    ; the two OUTs resets the toggle
                LD      BC,VDPREG
                LD      A,D
                OUT     (C),A
                LD      A,E
                OR      $80
                OUT     (C),A
                POP     AF
                JP      PO,WVD_DONE
                EI
WVD_DONE:       POP     DE
                POP     BC
                RET

;----------------------------------------------------------------------
; RDVDP ($013E): returns VDP status in A.
;----------------------------------------------------------------------
RDVDP:          IN      A,(VDPREG)
                RET

;----------------------------------------------------------------------
; Internal: set VDP address pointer from HL. Preserves BC/HL.
;----------------------------------------------------------------------
SETWRT_I:       PUSH    BC
                LD      A,I             ; address pair must be atomic (see
                PUSH    AF              ; WRTVDP)
                DI
                LD      BC,VDPREG
                LD      A,L
                OUT     (C),A
                LD      A,H
                AND     $3F
                OR      $40
                OUT     (C),A
                NOP
                NOP
                NOP
                NOP
                POP     AF
                JP      PO,SWRT_DONE
                EI
SWRT_DONE:      POP     BC
                RET

SETRD_I:        PUSH    BC
                LD      A,I             ; address pair must be atomic (see
                PUSH    AF              ; WRTVDP)
                DI
                LD      BC,VDPREG
                LD      A,L
                OUT     (C),A
                LD      A,H
                AND     $3F
                OUT     (C),A
                NOP
                NOP
                NOP
                NOP
                POP     AF
                JP      PO,SRD_DONE
                EI
SRD_DONE:       POP     BC
                RET

;----------------------------------------------------------------------
; WRTVRM ($004D): HL = VRAM address, A = data. Preserves BC/DE/HL.
;----------------------------------------------------------------------
WRTVRM:         PUSH    BC
                PUSH    AF
                CALL    SETWRT_I
                POP     AF
                LD      BC,VDPDATA
                OUT     (C),A
                POP     BC
                RET

;----------------------------------------------------------------------
; RDVRM ($004A): HL = VRAM address, returns byte in A. Preserves BC/DE/HL.
;----------------------------------------------------------------------
RDVRM:          PUSH    BC
                CALL    SETRD_I
                NOP
                NOP
                NOP
                NOP
                LD      BC,VDPDATA
                IN      A,(C)
                POP     BC
                RET

;----------------------------------------------------------------------
; FILVRM ($0056): A = data, HL = VRAM address, BC = length.
; Preserves HL/DE; BC ends at 0 (as the MSX BIOS routine).
;----------------------------------------------------------------------
FILVRM:         PUSH    DE
                LD      E,A             ; E = fill data
                CALL    SETWRT_I
FIL_LP:         LD      A,E
                OUT     (VDPDATA),A
                DEC     BC
                LD      A,B
                OR      C
                JR      NZ,FIL_LP
                POP     DE
                RET

;----------------------------------------------------------------------
; LDIRVM ($005C): HL = RAM source, DE = VRAM destination, BC = length.
; Exit state matches what the game expects from the MSX BIOS routine:
; HL = original DE (VRAM destination), DE = source + length, BC = 0.
;----------------------------------------------------------------------
LDIRVM:         PUSH    DE
                PUSH    HL
                LD      H,D
                LD      L,E
                CALL    SETWRT_I
                POP     HL              ; HL = RAM source
LVM_LP:         LD      A,(HL)
                INC     HL
                OUT     (VDPDATA),A
                DEC     BC
                LD      A,B
                OR      C
                JR      NZ,LVM_LP
                POP     DE              ; DE = VRAM destination
                EX      DE,HL           ; HL = dst, DE = src + length
                RET

;----------------------------------------------------------------------
; LDIRMV ($0059): HL = VRAM source, DE = RAM destination, BC = length.
; Not called by this game (kept for completeness). Preserves nothing
; documented MSX BIOS behaviour aside from the transfer itself.
;----------------------------------------------------------------------
LDIRMV:         CALL    SETRD_I
LDM_LP:         IN      A,(VDPDATA)
                LD      (DE),A
                INC     DE
                INC     HL
                DEC     BC
                LD      A,B
                OR      C
                JR      NZ,LDM_LP
                RET

;----------------------------------------------------------------------
; CHGMOD ($005F): A = screen mode. Only SCREEN 2 (mode 2, used by the
; game at $8027) and SCREEN 1 are needed; mode 0 falls back to a
; SCREEN 1 register set with name table at $0000.
; R1 bit6 (frame interrupt) stays clear: the game's $FD9B hook is driven
; by polling from PIT_ISR instead of relying on the VDP IRQ vector.
; SCREEN 2 register set follows the MSX BIOS table for the TMS9918A
; this board carries (R0=$12: M3=1 selects Graphics II on the 9918A,
; unlike the V9938-oriented $02 in the firmware config; R3=$FF colour
; table, R6=$07 sprite patterns at $3800; R1=$E2 with bit6 masked off
; by WRTVDP).
;----------------------------------------------------------------------
CHGMOD:         PUSH    HL
                PUSH    DE
                PUSH    BC
                LD      E,A             ; E = mode
                LD      (SCRMODV),A
                CP      2
                JR      Z,CM2
                CP      1
                JR      Z,CM1
                LD      B,$00
                LD      C,0
                CALL    WRTVDP
                LD      B,$C0
                LD      C,1
                CALL    WRTVDP
                LD      B,$00
                LD      C,2
                CALL    WRTVDP
                LD      B,$80
                LD      C,3
                CALL    WRTVDP
                JR      CM45
CM1:            LD      B,$00
                LD      C,0
                CALL    WRTVDP
                LD      B,$C0
                LD      C,1
                CALL    WRTVDP
                LD      B,$06
                LD      C,2
                CALL    WRTVDP
                LD      B,$80
                LD      C,3
                CALL    WRTVDP
                JR      CM45
CM2:            LD      B,$12
                LD      C,0
                CALL    WRTVDP
                LD      B,$E2
                LD      C,1
                CALL    WRTVDP
                LD      B,$06
                LD      C,2
                CALL    WRTVDP
                LD      B,$FF
                LD      C,3
                CALL    WRTVDP
                ; MSX BIOS CHGMOD(2) also fills the name table at $1800
                ; with sequential tile numbers (tile = cell index within
                ; each 8-row sector); this game never writes the name
                ; table itself, it only writes glyphs into the pattern
                ; table slots that the sequential mapping points at.
                LD      HL,$1800
                CALL    SETWRT_I
                LD      B,3
CM2NS:          XOR     A
CM2NL:          OUT     (VDPDATA),A
                INC     A
                JR      NZ,CM2NL
                DJNZ    CM2NS
CM45:           LD      B,$03
                LD      C,4
                CALL    WRTVDP
                LD      B,$36
                LD      C,5
                CALL    WRTVDP
                LD      B,$07
                LD      C,6
                CALL    WRTVDP
                LD      B,$07
                LD      C,6
                CALL    WRTVDP
                LD      A,E
                CP      2
                JR      Z,CM7B
                LD      A,(FORCLR)
                RLCA
                RLCA
                RLCA
                RLCA
                AND     $F0
                LD      E,A
                LD      A,(BAKCLR)
                AND     $0F
                OR      E
                JR      CM7W
CM7B:           LD      A,(BDRCLR)
                AND     $0F
CM7W:           LD      B,A
                LD      C,7
                CALL    WRTVDP
                POP     BC
                POP     DE
                POP     HL
                RET

;----------------------------------------------------------------------
; CHGCLR ($0062): set VDP R7 from FORCLR/BAKCLR/BDRCLR shadows.
;----------------------------------------------------------------------
CHGCLR:         PUSH    HL
                PUSH    DE
                PUSH    BC
                LD      A,(SCRMODV)
                CP      2
                JR      Z,CCB
                LD      A,(FORCLR)
                RLCA
                RLCA
                RLCA
                RLCA
                AND     $F0
                LD      E,A
                LD      A,(BAKCLR)
                AND     $0F
                OR      E
                JR      CCW
CCB:            LD      A,(BDRCLR)
                AND     $0F
CCW:            LD      B,A
                LD      C,7
                CALL    WRTVDP
                POP     BC
                POP     DE
                POP     HL
                RET

;----------------------------------------------------------------------
; DCOMPR replacements. The game uses RST $20 as the MSX DCOMPR vector
; (compare HL with DE: Z if equal, C if HL < DE). build.py rewrites each
; RST $20 site (plus the following branch/opcode it replaces) to call or
; jump to one of these helpers. All preserve HL/DE/BC.
;----------------------------------------------------------------------
DCSWAP:         PUSH    HL
                AND     A
                SBC     HL,DE
                POP     HL
                RET     NC
                EX      DE,HL
                RET

DCEQ9461:       PUSH    HL
                AND     A
                SBC     HL,DE
                POP     HL
                JR      NZ,DCEQ9461R
                LD      HL,0
                ADD     HL,SP
                LD      (HL),$61
                INC     HL
                LD      (HL),$94
DCEQ9461R:      RET

DCEQ946E:       PUSH    HL
                AND     A
                SBC     HL,DE
                POP     HL
                JR      NZ,DCEQ946ER
                LD      HL,0
                ADD     HL,SP
                LD      (HL),$6E
                INC     HL
                LD      (HL),$94
DCEQ946ER:      RET

DC92E2:         PUSH    HL
                AND     A
                SBC     HL,DE
                POP     HL
                JR      NC,DC92E2R
                LD      HL,0
                ADD     HL,SP
                LD      (HL),$F0
                INC     HL
                LD      (HL),$92
DC92E2R:        RET

DC91A0:         PUSH    HL
                AND     A
                SBC     HL,DE
                POP     HL
                RET     C
                LD      A,($E04C)
                JP      $91AB

DC9163:         PUSH    HL
                AND     A
                SBC     HL,DE
                POP     HL
                RET     C
                LD      A,($E04D)
                JP      $9168

DC8967:         PUSH    HL
                AND     A
                SBC     HL,DE
                POP     HL
                JR      NZ,DC8967N
                POP     AF
                POP     HL
                JP      $896B
DC8967N:        POP     AF
                POP     HL
                JP      $896C

DC8B7B:         PUSH    HL
                AND     A
                SBC     HL,DE
                POP     HL
                JR      NC,DC8B7BN
                POP     AF
                POP     DE
                JP      $8B92
DC8B7BN:        POP     AF
                POP     DE
                JP      $8B7F

;----------------------------------------------------------------------
; Interrupt handlers (IM2 vector page $E9; see loader).
;----------------------------------------------------------------------
; Both ISRs preserve the active and shadow register banks and IX/IY:
; the game's score-print routine $910C toggles EXX without undoing it
; (the MSX BIOS KEYINT entry/exit restored both banks), so saving only
; the active bank would leave the interrupted thread with the wrong
; bank active whenever the hook handler runs it an odd number of times.
VDP_ISR:        PUSH    IX
                PUSH    IY
                PUSH    AF
                PUSH    BC
                PUSH    DE
                PUSH    HL
                EXX
                PUSH    AF
                EX      AF,AF'
                PUSH    AF
                EX      AF,AF'
                PUSH    BC
                PUSH    DE
                PUSH    HL
                IN      A,(VDPREG)      ; acknowledge / clear VDP interrupt
                LD      HL,($FD9B)      ; game's hook handler pointer
                LD      A,H
                CP      $80
                JR      C,VDP_DONE
                CP      $C0
                JR      NC,VDP_DONE
                CALL    VDP_CALLHL
VDP_DONE:       POP     HL
                POP     DE
                POP     BC
                EX      AF,AF'
                POP     AF
                EX      AF,AF'
                POP     AF
                EXX
                POP     HL
                POP     DE
                POP     BC
                POP     AF
                POP     IY
                POP     IX
                EI
                RETI

VDP_CALLHL:     JP      (HL)

PIT_ISR:        PUSH    IX
                PUSH    IY
                PUSH    AF
                PUSH    BC
                PUSH    DE
                PUSH    HL
                EXX
                PUSH    AF
                EX      AF,AF'
                PUSH    AF
                EX      AF,AF'
                PUSH    BC
                PUSH    DE
                PUSH    HL
                LD      A,$31           ; PIT mode 0 control word (reload)
                OUT     ($83),A
                LD      A,$40
                OUT     ($80),A
                LD      A,$9C
                OUT     ($80),A
                IN      A,(VDPREG)      ; frame flag? (clears it when read)
                BIT     7,A
                JR      Z,PIT_DONE
                LD      HL,($FD9B)
                LD      A,H
                CP      $80
                JR      C,PIT_DONE
                CP      $C0
                JR      NC,PIT_DONE
                CALL    PIT_CALLHL
PIT_DONE:       POP     HL
                POP     DE
                POP     BC
                EX      AF,AF'
                POP     AF
                EX      AF,AF'
                POP     AF
                EXX
                POP     HL
                POP     DE
                POP     BC
                POP     AF
                POP     IY
                POP     IX
                EI
                RETI

PIT_CALLHL:     JP      (HL)

;----------------------------------------------------------------------
; Wrapper for the game's sound-start routine $A9E2 (A9EC copies the
; channel template, then A9E5 stores the pattern pointer and active
; flag byte by byte).  Transition code ($82B1 explosion, $9438 bonus)
; calls it with interrupts enabled while hook handler $841A processes
; the same channel structs in AA50; an interrupt landing between the
; template copy and the pointer stores lets AA50 follow a half-built
; pattern pointer and jump through the command table to $0000 (cold
; BASIC).  Run it with interrupts masked, preserving the caller's IFF
; (handler calls must stay masked so AA50 is never re-entered).
;----------------------------------------------------------------------
WRAP_A9E2:      PUSH    AF
                LD      A,I
                PUSH    AF
                DI
                CALL    $A9E2
                POP     AF
                JP      PO,WA9_DONE
                EI
WA9_DONE:       POP     AF
                RET

;----------------------------------------------------------------------
; Diagnostic trap for the pattern interpreter.  The $AB55 fetch
; (CALL $AC63) is rerouted here: after the real fetch it snapshots
; A/E/D (pattern triple), the channel pattern base (IX+0/1), the
; offset after this fetch (IX+3/4) and channel state (IX+2,7,12,13,14)
; at $F000 (layout: flag, A, E, D, off_lo, off_hi, base_lo, base_hi,
; IX+2, IX+7, IX+12, IX+13, IX+14).  A command byte in $F0/$F1 would
; make the $AC9B table jump to $0101/$0000, and $80-$EF jumps into
; pattern data; those freeze the snapshot (flag at $F000 = 1) so it
; survives the jump to $0000 and can be dumped with MF000.
;----------------------------------------------------------------------
DIAGFLAG        .EQU    $F000
DIAGSHIM:       CALL    $AC63
                PUSH    HL
                PUSH    DE
                PUSH    AF
                PUSH    BC
                LD      B,A
                LD      A,(DIAGFLAG)
                OR      A
                JR      NZ,DS_OUT
                LD      HL,DIAGFLAG+1
                LD      (HL),B
                INC     HL
                LD      (HL),E
                INC     HL
                LD      (HL),D
                INC     HL
                LD      A,(IX+3)
                LD      (HL),A
                INC     HL
                LD      A,(IX+4)
                LD      (HL),A
                INC     HL
                LD      A,(IX+0)
                LD      (HL),A
                INC     HL
                LD      A,(IX+1)
                LD      (HL),A
                INC     HL
                LD      A,(IX+2)
                LD      (HL),A
                INC     HL
                LD      A,(IX+7)
                LD      (HL),A
                INC     HL
                LD      A,(IX+12)
                LD      (HL),A
                INC     HL
                LD      A,(IX+13)
                LD      (HL),A
                INC     HL
                LD      A,(IX+14)
                LD      (HL),A
                LD      A,B
                BIT     7,A
                JR      Z,DS_OUT
                CP      $F2
                JR      NC,DS_OUT
                LD      A,1
                LD      (DIAGFLAG),A
DS_OUT:         POP     BC
                POP     AF
                POP     DE
                POP     HL
                RET

DUMMY_ISR:      EI
                RETI

;----------------------------------------------------------------------
; Loader (run with monitor G<SI_LOADER>): copy the staged game image
; from $8200 down to $8000, initialise the PSG shim state, silence the
; UART interrupt source, install the IM2 vector table at $E970, then
; jump to the game entry $8010 with interrupts still disabled (the game
; enables them itself after installing its $FD9A hook).
;----------------------------------------------------------------------
SI_LOADER:      DI
                LD      SP,$F200
                LD      HL,$8200
                LD      DE,$8000
                LD      BC,$4000
                LDIR
                LD      A,$40
                LD      (SHADOW7),A
                LD      HL,SHADOWS
                LD      B,16
                XOR     A
SICLR:          LD      (HL),A
                INC     HL
                DJNZ    SICLR
                LD      BC,AYCTRL
                LD      A,7
                OUT     (C),A
                LD      A,$40
                LD      BC,AYDATA
                OUT     (C),A
                XOR     A
                OUT     ($0023),A       ; UART LCR = 0 (DLAB = 0)
                OUT     ($0021),A       ; UART IER = 0 (interrupts off)
                LD      HL,$E900
                LD      DE,VDP_ISR
                LD      BC,$0080
SIVEC:          LD      (HL),E
                INC     HL
                LD      (HL),D
                INC     HL
                DEC     BC
                LD      A,B
                OR      C
                JR      NZ,SIVEC
                LD      HL,$E97A
                LD      DE,VDP_ISR
                LD      (HL),E
                INC     HL
                LD      (HL),D
                LD      HL,$E97E
                LD      DE,PIT_ISR
                LD      (HL),E
                INC     HL
                LD      (HL),D
                LD      A,$E9
                LD      I,A
                IM      2
                JP      $8010

                .END
