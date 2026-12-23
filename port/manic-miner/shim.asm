;************************************************************************
; Manic Miner (MSX) -> Z80MiniFrame: BIOS shim + loader
;
; The MSX game (loaded at $8980, entry $98FB) only uses five BIOS
; routines: WRTPSG ($0093), RDPSG ($0096), SNSMAT ($0141),
; GTSTCK ($00D5) and GTTRIG ($00D8).  build.py patches the game's
; CALL/JP instructions to the entry points below.  VDP port reads
; from BIOS ROM locations $0006/$0007 are patched to $4E; the
; self-patching loop in the game's $8980 routine then adds
; $4E to the port immediates in its $F263 block, turning them into
; the Z80AIO ports $4E/$4F.
;
; Target keyboard: C64 matrix wired to AY-3-8910 ports A/B
; (see source/keyboard.asm: AY port A drives columns PA0-7,
; port B reads rows PB0-7, both active low).  SNSMAT translates
; MSX matrix rows to that matrix.  PSG R7 direction bits are
; forced to the keyboard configuration (bit6=1 port A output,
; bit7=0 port B input) and R14/R15 writes are ignored so the
; game cannot break the keyboard scan.
;
; Layout (sequential from $8300): WRTPSG, RDPSG, SNSMAT, ROWTAB,
; GTSTCK, GTTRIG, SCAN, variables, LOADER.  Stack top = $8300.
; The game never executes EI (audited), so interrupts stay off.
; Entry addresses are taken from the zmac listing by build.py.
;************************************************************************

AYCTRL      .EQU    $0060
AYDATA      .EQU    $0061
VDPDATA     .EQU    $004E

                .ORG    $8300
;----------------------------------------------------------------------
; WRTPSG: A = register, E = data. Preserves BC/DE/HL.
;----------------------------------------------------------------------
WRTPSG:         PUSH    BC
                PUSH    DE
                PUSH    HL
                PUSH    AF              ; saved register number
                CP      7
                JR      Z,WP7
                CP      14
                JR      Z,WPX
                CP      15
                JR      Z,WPX
                POP     AF              ; A = register
                LD      BC,AYCTRL
                OUT     (C),A           ; select register
                PUSH    AF              ; save register for shadow store
                LD      A,E
                LD      BC,AYDATA
                OUT     (C),A           ; write data
                POP     AF              ; A = register
                LD      L,A
                LD      H,0
                PUSH    DE              ; preserve data in E
                LD      DE,SHADOWS
                ADD     HL,DE
                POP     DE
                LD      (HL),E          ; shadow latch for RDPSG
                POP     HL
                POP     DE
                POP     BC
                RET
WPX:            POP     AF              ; discard saved register
                POP     HL
                POP     DE
                POP     BC
                RET
WP7:              ; R7: force keyboard I/O directions, keep tone/noise bits
                LD      A,E
                AND     $3F
                OR      $40             ; bit6=1 (A out), bit7=0 (B in)
                LD      (SHADOW7),A
                POP     AF              ; discard saved register (7)
                LD      BC,AYCTRL
                LD      A,7
                OUT     (C),A
                LD      A,(SHADOW7)
                LD      BC,AYDATA
                OUT     (C),A
                POP     HL
                POP     DE
                POP     BC
                RET

;----------------------------------------------------------------------
; RDPSG: A = register, returns value in A. Preserves BC/DE/HL.
; R7 returns the shadow (with forced directions); R14/R15 = $FF
; (no joystick pressed).
;----------------------------------------------------------------------
RDPSG:          PUSH    BC
                PUSH    DE              ; game $983C keeps its loop counter in D
                PUSH    HL
                CP      7
                JR      Z,RP7
                CP      14
                JR      NC,RPFF         ; 14/15: no joystick -> $FF
                LD      L,A
                LD      H,0
                LD      DE,SHADOWS      ; latch shadow (see WRTPSG)
                ADD     HL,DE
                LD      A,(HL)
                POP     HL
                POP     DE
                POP     BC
                RET
RP7:            LD      A,(SHADOW7)
                POP     HL
                POP     DE
                POP     BC
                RET
RPFF:           LD      A,$FF
                POP     HL
                POP     DE
                POP     BC
                RET

;----------------------------------------------------------------------
; SNSMAT: A = MSX keyboard row (0-8), returns row byte in A
; (bit = 0 if pressed). Preserves BC/DE/HL/IX/IY.
; Row tables (ROWTAB below): one byte per MSX bit (bit7 first),
; encoded (PA<<3)|PB for target matrix position, $FC = either
; SHIFT key, $F8-$FB = CRSR right/left/down/up (shift selects
; left/up on the C64 keys), $FF = not present on this keyboard.
;----------------------------------------------------------------------
SNSMAT:         PUSH    BC
                PUSH    DE
                PUSH    HL
                PUSH    AF              ; MSX row
                CALL    SCAN
                POP     AF              ; A = row
                LD      C,$FF           ; result byte
                CP      9
                JP      NC,SNSX         ; rows 9-10: nothing pressed
                LD      L,A
                LD      H,0
                ADD     HL,HL           ; row * 8
                ADD     HL,HL
                ADD     HL,HL
                LD      DE,ROWTAB
                ADD     HL,DE           ; HL = row table
                LD      A,$80
                LD      (MASKB),A
                LD      B,8
SNSLP:          LD      A,(HL)
                INC     HL
                LD      E,A             ; E = table entry
                CP      $FF
                JR      Z,SNSNEXT       ; unmapped key
                CP      $FC
                JR      Z,SNSSET        ; either SHIFT (checked below)
                CP      $F8
                JR      NC,SNSCUR       ; cursor specials $F8-$FB
                ; Normal entry: PA = entry>>3, PB = entry&7
                LD      A,E
                AND     7
                LD      D,A             ; D = PB
                LD      A,E
                SRL     A
                SRL     A
                SRL     A               ; A = PA
                PUSH    HL
                PUSH    DE              ; preserve PB in D (LD DE,MATBUF clobbers it)
                LD      L,A
                LD      H,0
                LD      DE,MATBUF
                ADD     HL,DE
                LD      A,(HL)          ; matrix byte for column PA
                POP     DE              ; D = PB again
                POP     HL
                LD      E,A             ; E = matrix byte
                LD      A,D
                OR      A
                JR      Z,SNST0         ; PB = 0: test bit 0
                INC     D               ; PB+1 rotations put bit PB in carry
SNSTLP:         LD      A,E
                RRA                     ; carry = tested bit after PB+1 rotations
                LD      E,A
                DEC     D
                JR      NZ,SNSTLP
                JR      C,SNSNEXT       ; bit=1: not pressed
                JR      SNSPRESS
SNST0:          LD      A,E
                AND     1
                JR      NZ,SNSNEXT
                JR      SNSPRESS
SNSSET:         LD      A,(SHIFTDET)    ; $FC entry: pressed iff any shift
                OR      A
                JR      Z,SNSNEXT
                JR      SNSPRESS
SNSCUR:           ; E=$F8 right, $F9 left, $FA down, $FB up
                LD      A,E
                AND     1               ; want_shift (F9/FB odd)
                LD      D,A
                LD      A,E
                CP      $FA
                JR      C,SNCURRT       ; F8/F9: CRSR right/left key (PA0/PB2)
                LD      A,(MATBUF)      ; PA0 byte
                BIT     7,A             ; CRSR down/up key (PA0/PB7)
                JR      Z,SNCURCK
                JR      SNSNEXT
SNCURRT:        LD      A,(MATBUF)
                BIT     2,A
                JR      Z,SNCURCK
                JR      SNSNEXT
SNCURCK:        LD      A,(SHIFTDET)
                CP      D               ; pressed iff shift matches variant
                JR      NZ,SNSNEXT
SNSPRESS:       LD      A,(MASKB)
                CPL
                AND     C
                LD      C,A
SNSNEXT:        LD      A,(MASKB)
                SRL     A
                LD      (MASKB),A
                DJNZ    SNSLP
SNSX:           LD      A,C
                POP     HL
                POP     DE
                POP     BC
                RET

ROWTAB:         ; MSX rows 0-8, entries bit7..bit0: (PA<<3)|PB,
                ; $FC either SHIFT, $F8 right, $F9 left, $FA down,
                ; $FB up, $FF unmapped. See README for the map.
                .DB     $18,$13,$10,$0B,$08,$3B,$38,$23   ; 0: 7 6 5 4 3 2 1 0
                .DB     $32,$32,$2D,$30,$35,$2B,$FF,$FF   ; 1: ; ] [ \ = - 9 8
                .DB     $1C,$0A,$FF,$37,$2C,$2F,$2E,$1B   ; 2: B A DEAD / . , ` '
                .DB     $22,$21,$1D,$1A,$15,$0E,$12,$14   ; 3: J I H G F E D C
                .DB     $11,$3E,$29,$26,$27,$24,$2A,$25   ; 4: R Q P O N M L K
                .DB     $0C,$19,$17,$09,$1F,$1E,$16,$0D   ; 5: Z Y X W V U T S
                .DB     $04,$FF,$03,$FF,$FF,$FF,$3A,$FC   ; 6: F3 F2 F1 CODE CAPS GRAPH CTRL SHIFT
                .DB     $01,$FF,$00,$3F,$FF,$FF,$05,$04   ; 7: RET SEL BS STOP TAB ESC F5 F4
                .DB     $F8,$FA,$FB,$F9,$00,$FF,$33,$3C   ; 8: -> down up <- DEL INS HOME SPACE

;----------------------------------------------------------------------
; GTSTCK: A = stick (ignored; all read the cursor keys).
; Returns MSX direction: 0 none, 1 up, 2 up-right, 3 right,
; 4 down-right, 5 down, 6 down-left, 7 left, 8 up-left.
; Cursor keys: PA0/PB2 = right (left with SHIFT),
; PA0/PB7 = down (up with SHIFT), as in the firmware keymap.
; Preserves BC/DE/HL.
;----------------------------------------------------------------------
GTSTCK:         PUSH    BC
                PUSH    DE
                PUSH    HL
                CALL    SCAN
                LD      B,0             ; up flag
                LD      C,0             ; down flag
                LD      H,0             ; left flag
                LD      L,0             ; right flag
                LD      A,(MATBUF)
                BIT     7,A             ; CRSR down/up key
                JR      NZ,GT1
                LD      A,(SHIFTDET)
                OR      A
                JR      Z,GTDOWN
                LD      B,1
                JR      GT1
GTDOWN:         LD      C,1
GT1:            LD      A,(MATBUF)
                BIT     2,A             ; CRSR right/left key
                JR      NZ,GT2
                LD      A,(SHIFTDET)
                OR      A
                JR      Z,GTRIGHT
                LD      H,1
                JR      GT2
GTRIGHT:        LD      L,1
GT2:            LD      E,0
                LD      A,B
                OR      A
                JR      Z,GT3
                LD      E,1             ; up
                LD      A,L
                OR      A
                JR      Z,GT3
                LD      E,2             ; up+right
                JR      GTX
GT3:            LD      A,C
                OR      A
                JR      Z,GT4
                LD      E,5             ; down
                LD      A,L
                OR      A
                JR      Z,GTX
                LD      E,4             ; down+right
                JR      GTX
GT4:            LD      A,L
                OR      A
                JR      Z,GT5
                LD      E,3             ; right
                JR      GTX
GT5:            LD      A,H
                OR      A
                JR      Z,GTX
                LD      E,7             ; left
                LD      A,B
                OR      A
                JR      Z,GTX
                LD      E,8             ; up+left
GTX:            LD      A,E
                POP     HL
                POP     DE
                POP     BC
                RET

;----------------------------------------------------------------------
; GTTRIG: A = trigger (0 space, 1/2 joystick A, 3/4 joystick B).
; Returns $FF pressed, $00 not. Triggers 0-2 read the SPACE key
; (PA7/PB4); 3/4 (no second button here) return not pressed.
; Preserves BC/HL.
;----------------------------------------------------------------------
GTTRIG:         PUSH    BC
                PUSH    HL
                CP      3
                JR      NC,GTOFF
                CALL    SCAN
                LD      A,(MATBUF+7)
                BIT     4,A             ; SPACE
                JR      Z,GTON
                JR      GTOFF
GTON:           LD      A,$FF
                JR      GTX2
GTOFF:          XOR     A
GTX2:           POP     HL
                POP     BC
                RET

;----------------------------------------------------------------------
; SCAN: read target C64 matrix into MATBUF (8 bytes, PA0-PA7,
; active low PB bits) and set SHIFTDET. Preserves BC/DE/HL.
;----------------------------------------------------------------------
SCAN:           PUSH    BC
                PUSH    DE
                PUSH    HL
                LD      BC,AYCTRL       ; ensure keyboard I/O dirs
                LD      A,7
                OUT     (C),A
                LD      A,(SHADOW7)
                LD      BC,AYDATA
                OUT     (C),A
                LD      HL,MATBUF
                LD      DE,POSCODE
                LD      A,8             ; counter in memory: BC is the
                LD      (SCANCTR),A     ; port address inside the loop
SCANLP:         LD      A,14            ; AY port A = column drive
                LD      BC,AYCTRL
                OUT     (C),A
                LD      A,(DE)
                INC     DE
                LD      BC,AYDATA
                OUT     (C),A
                LD      A,15            ; AY port B = row read
                LD      BC,AYCTRL
                OUT     (C),A
                IN      A,(C)
                LD      (HL),A
                INC     HL
                LD      A,(SCANCTR)
                DEC     A
                LD      (SCANCTR),A
                JR      NZ,SCANLP
                LD      A,14            ; columns idle (all high)
                LD      BC,AYCTRL
                OUT     (C),A
                LD      A,$FF
                LD      BC,AYDATA
                OUT     (C),A
                LD      A,(MATBUF+1)    ; left shift PA1/PB7
                BIT     7,A
                JR      Z,SCSH
                LD      A,(MATBUF+6)    ; right shift PA6/PB4
                BIT     4,A
                JR      Z,SCSH
                XOR     A
                JR      SCST
SCSH:           LD      A,1
SCST:           LD      (SHIFTDET),A
                POP     HL
                POP     DE
                POP     BC
                RET

MATBUF:         .DS     8               ; PA0-PA7 row masks (active low)
SHIFTDET:       .DB     0               ; 1 if either SHIFT is held
SHADOW7:        .DB     $40             ; PSG R7 shadow (dirs forced)
MASKB:          .DB     0               ; SNSMAT running bitmask
SCANCTR:        .DB     0               ; SCAN loop counter
POSCODE:        .DB     $FE,$FD,$FB,$F7,$EF,$DF,$BF,$7F  ; ~(1<<PA): driven
                ; low bit k selects firmware PA index k (KB_MASK_INDEX:
                ; first zero bit from bit 0; mask $FE -> PA0 ... $7F -> PA7)
SHADOWS:        .DS     16              ; AY register latch shadows R0-R13
                ; (RDPSG returns these; hardware read-back of the volume
                ; registers does not reliably return the written latch
                ; on this board and the game's $97FC wait loop needs it)

;----------------------------------------------------------------------
; Loader: run with monitor G<LOADER>. Sets up stack/interrupts,
; SCREEN 1 + MSX font in VRAM (firmware VDMODE service, RST $20),
; BIOS variable shadows the game reads ($F3C1, $F3E0...),
; then jumps to the game entry $98FB.
;----------------------------------------------------------------------
VDMODE          .EQU    13
LOADER:         DI
                LD      SP,$8300
                LD      A,1             ; SCREEN 1 (graphics mode 1)
                LD      B,VDMODE
                RST     $20             ; firmware VDP_INIT: charset at VRAM $0000
                DI
                IM      1               ; MSX native mode; game never EI
                LD      HL,$F3BD        ; T32NAM = $1800
                LD      (HL),$00
                INC     HL
                LD      (HL),$18
                INC     HL              ; T32COL = $2000
                LD      (HL),$00
                INC     HL
                LD      (HL),$20
                INC     HL              ; T32CGP = $0000 (font VRAM base)
                LD      (HL),$00
                INC     HL
                LD      (HL),$00
                INC     HL              ; T32ATR = $1B00
                LD      (HL),$00
                INC     HL
                LD      (HL),$1B
                INC     HL              ; T32PAT = $3800
                LD      (HL),$00
                INC     HL
                LD      (HL),$38
                LD      HL,$F3DF        ; RG0SAV..RG7SAV (SCREEN 1 defaults)
                LD      (HL),$00
                INC     HL
                LD      (HL),$C0        ; RG1SAV: 16K VRAM, display on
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
                LD      (HL),$04        ; RG7SAV backdrop = border colour 4
                INC     HL
                LD      (HL),$00        ; STATFL
                LD      A,$40
                LD      (SHADOW7),A
                LD      HL,SHADOWS      ; clear AY latch shadows
                LD      B,16
                XOR     A
SHCL:           LD      (HL),A
                INC     HL
                DJNZ    SHCL
                ; Silence the AY hardware channels (the shadows above
                ; are only the RDPSG latch; entering from BASIC on
                ; basic_sound firmware, a SOUND tone may still be
                ; playing in hardware because the PIT countdown that
                ; would stop it no longer runs with interrupts off)
                LD      BC,AYCTRL
                LD      A,8
                OUT     (C),A
                LD      BC,AYDATA
                XOR     A
                OUT     (C),A
                LD      BC,AYCTRL
                LD      A,9
                OUT     (C),A
                LD      BC,AYDATA
                XOR     A
                OUT     (C),A
                LD      BC,AYCTRL
                LD      A,10
                OUT     (C),A
                LD      BC,AYDATA
                XOR     A
                OUT     (C),A
                JP      $98FB           ; game entry (CLEAR 100,&H8500 image)
                .END
