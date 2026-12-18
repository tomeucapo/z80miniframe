; Space Invaders (MSX) -> Z80MiniFrame: BIOS shim + loader
;
; Uses the same C64-matrix keyboard and AY PSG routines as the Manic Miner
; port. Space Invaders uses WRTPSG, RDPSG, GTSTCK and GTTRIG. The original
; player-count selector is skipped by seeding its input buffer for one player.
;
; Layout: shared Manic Miner shim, followed by a small game-specific loader.

                 .ORG    $8300
                 .INCLUDE "../manic-miner/shim.asm"

; Space Invaders has its own startup code at $9697. It initializes its
; resources and screen, then transfers to its main loop at $98C2. The original
; loader at $8017 is bypassed because it configures MSX-only I/O and timing.
SI_LOADER:       DI
                 LD      SP,$8300
                 IM      1
                 LD      A,$40
                 LD      (SHADOW7),A
                 LD      HL,SHADOWS
                 LD      B,16
                 XOR     A
SIZERO:          LD      (HL),A
                 INC     HL
                 DJNZ    SIZERO
                 ; Restore original bytes overwritten by the shared shim.
                 LD      HL,$8300
                 LD      DE,SI_BACKUP+$300
                 LD      BC,$0300
                 LDIR
                 LD      A,1
                 LD      B,13             ; firmware VDMODE service
                 RST     $20
                 DI
                 LD      HL,$F3DF         ; MSX SCREEN 1 BIOS shadows
                 LD      (HL),$00
                 INC     HL
                 LD      (HL),$C0
                 INC     HL
                 LD      (HL),$06
                 INC     HL
                 LD      (HL),$80
                 INC     HL
                 LD      (HL),$00
                 INC     HL
                 LD      (HL),$36
                 INC     HL
                 LD      (HL),$07
                 INC     HL
                 LD      (HL),$04
                 LD      A,$40
                 LD      (SHADOW7),A
                 ; The game normally reads MSX keyboard row 8 to choose the
                 ; player count. Seed its keyboard buffer as if "1" were
                 ; pressed so it can start a single-player game.
                 LD      A,$EF             ; row 8, key "1" pressed
                 LD      ($E20B),A
                 JP      $9697

                 .ORG    $C000
SI_BACKUP:       .INCBIN "../../roms/SPACEINV.BIN"
                 .END
