;************************************************************************
; Jet Set Willy (MSX) -> Z80MiniFrame (Z80AIO): standalone BIOS shim + loader
;
; Memory map at runtime:
;   $0000-$7FFF : Z80MiniFrame 32 KiB firmware EPROM (never called)
;   $8000-$BFFF : Relocated 16 KiB Jet Set Willy cartridge (from $4000-$7FFF)
;   $C000-$CFFF : Game workspace, variables, $C141 VRAM blitter, attributes
;   $D000-$DFFF : Game background bitmap buffer (4 KiB)
;   $E000-$EFFF : Game live frame bitmap buffer (4 KiB)
;   $F000-$F3BF : This loader (entry $F000 -> monitor GF000) and BIOS shims
;   $F3C9-$F3CC : MSX BIOS GRPCOL ($2000) and GRPCGP ($0000) shadows
;   $F400-$F7FF : ASCII 0..127 8x8 font (from source/include/vdp/font88.inc)
;   $F800-$FA00 : Descending Z80 stack (512 bytes, SP = $FA00)
;   $FCAF/$FCB7/$FCB9 : MSX BIOS SCRMOD / GRPACX / GRPACY shadows
;
; Hardware I/O ports on Z80MiniFrame (Z80AIO):
;   TMS9918A VDP : data = $4E, control/status = $4F
;   AY-3-8910 PSG: register select / data read = $60, data write = $61
;   Keyboard     : C64 8x8 matrix on AY Port A (R14 out) / Port B (R15 in)
;   Joystick     : Atari active-low port at $E0 (probed at startup)
;************************************************************************

VDPDATA         .EQU    $004E
VDPREG          .EQU    $004F
AYCTRL          .EQU    $0060
AYDATA          .EQU    $0061
JOYPORT         .EQU    $00E0
UART_IER        .EQU    $0021
UART_LCR        .EQU    $0023

GAME_STAGE      .EQU    $8400
GAME_BASE       .EQU    $8000
GAME_SIZE       .EQU    $4000
GAME_ENTRY      .EQU    $8004

STACK_TOP       .EQU    $FA00
GRPCOL          .EQU    $F3C9
GRPCGP          .EQU    $F3CB
FONT88          .EQU    $F400
SCRMODV         .EQU    $FCAF
GRPACX          .EQU    $FCB7
GRPACY          .EQU    $FCB9

                .ORG    $F000

;----------------------------------------------------------------------
; LOADER ($F000): entered from the $8300 staging bootstrap after the
; $F000-$F7FF runtime shim+font block has been copied into high RAM.
;----------------------------------------------------------------------
LOADER:         DI
                LD      SP,STACK_TOP

                ; Mask 16C550 UART interrupts; game runs with interrupts off.
                XOR     A
                OUT     (UART_LCR),A
                OUT     (UART_IER),A
                IM      1

                ; Probe optional 74LS244 Atari joystick port at $E0.
                ; D7-D5 are grounded (0) and D4-D0 pulled high ($1F) when idle;
                ; an unpopulated bus reads floating opcode bytes (!= $1F).
                IN      A,(JOYPORT)
                CP      $1F
                LD      A,0
                JR      NZ,LDR_NOJOY
                INC     A
LDR_NOJOY:      LD      (JOY_PRESENT),A

                ; Relocate staged 16 KiB cartridge from $8400-$C3FF to $8000-$BFFF.
                LD      HL,GAME_STAGE
                LD      DE,GAME_BASE
                LD      BC,GAME_SIZE
                LDIR

                ; Initialize MSX system variables read by the game.
                LD      HL,$2000
                LD      (GRPCOL),HL
                LD      HL,$0000
                LD      (GRPCGP),HL
                XOR     A
                LD      (SCRMODV),A
                LD      (GRPACX),A
                LD      (GRPACY),A
                LD      (KEYBUF),A

                CALL    GICINI
                JP      GAME_ENTRY

;----------------------------------------------------------------------
; WRTVDP ($0047): B = data, C = register. Preserves AF/BC/DE/HL.
;----------------------------------------------------------------------
WRTVDP:         PUSH    AF
                PUSH    BC
                PUSH    DE
                LD      D,B
                LD      E,C
                LD      A,E
                CP      1
                JR      NZ,WVD_OUT
                LD      A,D
                AND     $DF             ; keep VDP frame IRQ (R1 bit 5) off, display (bit 6) on
                LD      D,A
WVD_OUT:        LD      BC,VDPREG
                OUT     (C),D
                LD      A,E
                OR      $80
                OUT     (C),A
                POP     DE
                POP     BC
                POP     AF
                RET

;----------------------------------------------------------------------
; SETWRT ($0053): HL = VRAM write address. Preserves AF/BC/DE/HL.
;----------------------------------------------------------------------
SETWRT:         PUSH    AF
                PUSH    BC
                LD      BC,VDPREG
                LD      A,L
                OUT     (C),A
                LD      A,H
                AND     $3F
                OR      $40
                OUT     (C),A
                NOP
                NOP
                POP     BC
                POP     AF
                RET

;----------------------------------------------------------------------
; WRTVRM ($004D): HL = VRAM address, A = data. Preserves AF/BC/DE/HL.
;----------------------------------------------------------------------
WRTVRM:         PUSH    AF
                PUSH    BC
                CALL    SETWRT
                LD      BC,VDPDATA
                OUT     (C),A
                POP     BC
                POP     AF
                RET

;----------------------------------------------------------------------
; FILVRM ($0056): HL = VRAM address, BC = length, A = data.
; Preserves AF/BC/DE/HL.
;----------------------------------------------------------------------
FILVRM:         PUSH    AF
                PUSH    BC
                PUSH    DE
                LD      E,A
                LD      A,B
                OR      C
                JR      Z,FIL_DONE
                CALL    SETWRT
FIL_LP:         LD      A,E
                OUT     (VDPDATA),A
                NOP
                DEC     BC
                LD      A,B
                OR      C
                JR      NZ,FIL_LP
FIL_DONE:       POP     DE
                POP     BC
                POP     AF
                RET

;----------------------------------------------------------------------
; CHGMOD ($005F): A = mode (game uses SCREEN 2). Preserves AF/BC/DE/HL.
; Configures TMS9918A Graphics II mode, clears VRAM, populates the
; sequential 3-bank Name Table at $1800-$1AFF, and clears sprites.
;----------------------------------------------------------------------
CHGMOD:         PUSH    AF
                PUSH    BC
                PUSH    DE
                PUSH    HL
                LD      (SCRMODV),A
                LD      HL,$2000
                LD      (GRPCOL),HL
                LD      HL,$0000
                LD      (GRPCGP),HL

                ; Blank display while initializing 16 KiB VRAM.
                LD      BC,$8001        ; R1 = $80 (16K, display blanked, IRQ off)
                CALL    WRTVDP

                LD      HL,$0000
                LD      BC,$4000
                XOR     A
                CALL    FILVRM

                ; Fill SCREEN 2 Name Table ($1800-$1AFF) with 0..255 x 3.
                LD      HL,$1800
                CALL    SETWRT
                LD      B,3
CM2_BANK:       XOR     A
CM2_BYTE:       OUT     (VDPDATA),A
                NOP
                INC     A
                JR      NZ,CM2_BYTE
                DJNZ    CM2_BANK

                CALL    CLRSPR

                ; Program TMS9918A Graphics II (SCREEN 2) registers R0..R7.
                LD      HL,VDP_SCR2_REGS
                LD      C,0
CM2_REGS:       LD      B,(HL)
                CALL    WRTVDP
                INC     HL
                INC     C
                LD      A,C
                CP      8
                JR      NZ,CM2_REGS

                POP     HL
                POP     DE
                POP     BC
                POP     AF
                RET

VDP_SCR2_REGS:  .DB     $02             ; R0: Graphics II (M3=1)
                .DB     $C2             ; R1: 16K VRAM, display on, IRQ off, 16x16 sprites
                .DB     $06             ; R2: Name Table at $1800
                .DB     $FF             ; R3: Color Table at $2000 ($1800 bytes)
                .DB     $03             ; R4: Pattern Table at $0000 ($1800 bytes)
                .DB     $36             ; R5: Sprite Attribute Table at $1B00
                .DB     $07             ; R6: Sprite Pattern Table at $3800
                .DB     $01             ; R7: Black backdrop (game sets R7 next)

;----------------------------------------------------------------------
; CLRSPR ($0069): hide all 32 sprites and clear sprite patterns.
; Preserves AF/BC/DE/HL.
;----------------------------------------------------------------------
CLRSPR:         PUSH    AF
                PUSH    BC
                PUSH    DE
                PUSH    HL
                LD      HL,$1B00
                CALL    SETWRT
                LD      B,32
CS_ATTR:        LD      A,$D0
                OUT     (VDPDATA),A
                NOP
                XOR     A
                OUT     (VDPDATA),A
                NOP
                OUT     (VDPDATA),A
                NOP
                OUT     (VDPDATA),A
                NOP
                DJNZ    CS_ATTR
                LD      HL,$3800
                LD      BC,$0800
                XOR     A
                CALL    FILVRM
                POP     HL
                POP     DE
                POP     BC
                POP     AF
                RET

;----------------------------------------------------------------------
; GRPPRT ($008D): print ASCII character A at (GRPACX, GRPACY) in SCREEN 2.
; Preserves AF/BC/DE/HL (caller $4314 relies on A remaining unchanged!).
;----------------------------------------------------------------------
GRPPRT:         PUSH    AF
                PUSH    BC
                PUSH    DE
                PUSH    HL

                ; Compute glyph address: FONT88 + (A & $7F) * 8
                AND     $7F
                LD      L,A
                LD      H,0
                ADD     HL,HL
                ADD     HL,HL
                ADD     HL,HL
                LD      DE,FONT88
                ADD     HL,DE
                EX      DE,HL           ; DE = glyph pointer

                ; Cell offset in SCREEN 2: H = GRPACY >> 3, L = GRPACX & $F8
                LD      A,(GRPACY)
                SRL     A
                SRL     A
                SRL     A
                LD      B,A
                LD      A,(GRPACX)
                AND     $F8
                LD      C,A             ; BC = cell byte offset ($0000..$17F8)

                ; Write 8 pattern bytes to (GRPCGP) + BC
                LD      HL,(GRPCGP)
                ADD     HL,BC
                CALL    SETWRT
                PUSH    BC
                LD      B,8
GP_PAT:         LD      A,(DE)
                OUT     (VDPDATA),A
                INC     DE
                DJNZ    GP_PAT
                POP     BC

                ; Write 8 attribute bytes ($F1: white on black) to (GRPCOL) + BC
                LD      HL,(GRPCOL)
                ADD     HL,BC
                CALL    SETWRT
                LD      B,8
                LD      A,$F1
GP_COL:         OUT     (VDPDATA),A
                NOP
                DJNZ    GP_COL

                ; Advance GRPACX by 8 pixels (wrap GRPACY + 8 on carry).
                LD      A,(GRPACX)
                ADD     A,8
                LD      (GRPACX),A
                JR      NC,GP_DONE
                LD      A,(GRPACY)
                ADD     A,8
                LD      (GRPACY),A

GP_DONE:        POP     HL
                POP     DE
                POP     BC
                POP     AF
                RET

;----------------------------------------------------------------------
; GICINI ($0090): reset AY-3-8910 channels while preserving C64 keyboard
; I/O port directions (Port A output = bit6 1, Port B input = bit7 0).
; Preserves AF/BC/DE/HL.
;----------------------------------------------------------------------
GICINI:         PUSH    AF
                PUSH    BC
                PUSH    DE
                LD      E,0
                XOR     A
GIC_LP:         CP      7
                JR      Z,GIC_SKIP
                CALL    WRTPSG
GIC_SKIP:       INC     A
                CP      14
                JR      C,GIC_LP
                LD      A,7
                LD      E,$78           ; tones enabled (volumes 0), Port A out / Port B in
                CALL    WRTPSG
                LD      BC,AYCTRL
                LD      A,14
                OUT     (C),A
                LD      BC,AYDATA
                LD      A,$FF           ; release all keyboard columns
                OUT     (C),A
                POP     DE
                POP     BC
                POP     AF
                RET

;----------------------------------------------------------------------
; WRTPSG ($0093): A = register, E = data.
; MUST preserve AF/BC/DE/HL ($7078 calls WRTPSG then INC A for high byte!).
; Forces R7 bit6=1 (Port A out) and bit7=0 (Port B in) and ignores R14/R15
; so game sound writes never disrupt C64 keyboard scanning.
;----------------------------------------------------------------------
WRTPSG:         PUSH    AF
                PUSH    BC
                PUSH    DE
                CP      7
                JR      Z,WP_R7
                CP      14
                JR      NC,WP_DONE
                LD      BC,AYCTRL
                OUT     (C),A
                LD      A,E
                LD      BC,AYDATA
                OUT     (C),A
                JR      WP_DONE
WP_R7:          LD      A,E
                AND     $3F
                OR      $40             ; bit6=1 (Port A out), bit7=0 (Port B in)
                LD      (SHADOW7),A
                LD      E,A
                LD      A,7
                LD      BC,AYCTRL
                OUT     (C),A
                LD      A,E
                LD      BC,AYDATA
                OUT     (C),A
WP_DONE:        POP     DE
                POP     BC
                POP     AF
                RET

;----------------------------------------------------------------------
; CHSNS ($009C) & CHGET ($009F): non-blocking check for music control keys.
; In Jet Set Willy ($42A3..$42B7):
;   $0D (RETURN) -> turns in-game music OFF
;   $18 (SELECT -> mapped to F1 or RUN/STOP) -> turns in-game music ON
; Preserves BC/DE/HL.
;----------------------------------------------------------------------
CHSNS:          CALL    SCAN
                LD      A,(MATBUF+0)
                BIT     1,A             ; RETURN (PA0/PB1)
                JR      Z,CHS_RET
                BIT     4,A             ; F1 (PA0/PB4)
                JR      Z,CHS_SEL
                LD      A,(MATBUF+7)
                BIT     7,A             ; RUN/STOP (PA7/PB7)
                JR      Z,CHS_SEL
                XOR     A               ; Z = 1, A = 0 (no key)
                LD      (KEYBUF),A
                RET
CHS_RET:        LD      A,$0D
                JR      CHS_GOT
CHS_SEL:        LD      A,$18
CHS_GOT:        LD      (KEYBUF),A
                LD      A,$FF
                OR      A               ; Z = 0, A = $FF (key ready)
                RET

CHGET:          LD      A,(KEYBUF)
                RET

;----------------------------------------------------------------------
; GTSTCK ($00D5): A = stick ID (0 = keyboard, 1 = Atari joystick on $E0).
; Returns MSX direction code in A: 0 = none, 3 = right, 7 = left.
; Keyboard left : SHIFT+CRSR->, O, Q, A, Z
; Keyboard right: CRSR-> (unshifted), P, W, D, X
; Preserves BC/DE/HL.
;----------------------------------------------------------------------
GTSTCK:         PUSH    BC
                PUSH    DE
                PUSH    HL
                OR      A
                JR      Z,GTS_KBD
                CP      1
                JR      Z,GTS_JOY
                XOR     A
                JR      GTS_EXIT

GTS_KBD:        CALL    SCAN
                LD      B,0             ; B = left flag
                LD      C,0             ; C = right flag

                ; C64 CRSR ->/<- key (PA0/PB2): SHIFT selects Left, else Right
                LD      A,(MATBUF+0)
                BIT     2,A
                JR      NZ,GTS_KEYS
                LD      A,(SHIFTDET)
                OR      A
                JR      Z,GTS_CRSR_R
                LD      B,1
                JR      GTS_KEYS
GTS_CRSR_R:     LD      C,1

GTS_KEYS:       ; Dedicated Left keys: O (PA4/PB6), Q (PA7/PB6), A (PA1/PB2), Z (PA1/PB4)
                LD      A,(MATBUF+4)
                BIT     6,A
                JR      Z,GTS_SETL
                LD      A,(MATBUF+7)
                BIT     6,A
                JR      Z,GTS_SETL
                LD      A,(MATBUF+1)
                AND     $14             ; PB4 ('Z') or PB2 ('A') low?
                CP      $14
                JR      Z,GTS_CHKR
GTS_SETL:       LD      B,1

GTS_CHKR:       ; Dedicated Right keys: P (PA5/PB1), W (PA1/PB1), D (PA2/PB2), X (PA2/PB7)
                LD      A,(MATBUF+5)
                BIT     1,A
                JR      Z,GTS_SETR
                LD      A,(MATBUF+1)
                BIT     1,A
                JR      Z,GTS_SETR
                LD      A,(MATBUF+2)
                AND     $84             ; PB7 ('X') or PB2 ('D') low?
                CP      $84
                JR      Z,GTS_RESOLVE
GTS_SETR:       LD      C,1
                JR      GTS_RESOLVE

GTS_JOY:        LD      A,(JOY_PRESENT)
                OR      A
                JR      Z,GTS_NONE
                IN      A,(JOYPORT)
                LD      D,A
                AND     $E0             ; D7-D5 must read 0 on valid 74LS244 port
                JR      NZ,GTS_NONE
                LD      B,0
                LD      C,0
                BIT     2,D             ; D2 low = Left
                JR      NZ,GTS_JOYR
                LD      B,1
GTS_JOYR:       BIT     3,D             ; D3 low = Right
                JR      NZ,GTS_RESOLVE
                LD      C,1

GTS_RESOLVE:    LD      A,B
                XOR     C               ; both or neither -> 0
                JR      Z,GTS_NONE
                LD      A,B
                OR      A
                LD      A,7             ; 7 = Left
                JR      NZ,GTS_EXIT
                LD      A,3             ; 3 = Right
                JR      GTS_EXIT
GTS_NONE:       XOR     A
GTS_EXIT:       POP     HL
                POP     DE
                POP     BC
                RET

;----------------------------------------------------------------------
; GTTRIG ($00D8): A = trigger ID (0 = keyboard SPACE/M, 1 = joystick fire).
; Returns A = $FF (NZ) when pressed, A = $00 (Z) when released.
; Preserves BC/DE/HL.
;----------------------------------------------------------------------
GTTRIG:         PUSH    BC
                PUSH    DE
                PUSH    HL
                OR      A
                JR      Z,GTT_KBD
                CP      1
                JR      Z,GTT_JOY
                JR      GTT_OFF

GTT_KBD:        CALL    SCAN
                LD      A,(MATBUF+7)
                BIT     4,A             ; SPACE (PA7/PB4)
                JR      Z,GTT_ON
                LD      A,(MATBUF+4)
                BIT     4,A             ; M (PA4/PB4)
                JR      Z,GTT_ON
                JR      GTT_OFF

GTT_JOY:        LD      A,(JOY_PRESENT)
                OR      A
                JR      Z,GTT_OFF
                IN      A,(JOYPORT)
                LD      D,A
                AND     $E0
                JR      NZ,GTT_OFF
                BIT     4,D             ; D4 low = Fire
                JR      Z,GTT_ON

GTT_OFF:        XOR     A
                JR      GTT_EXIT
GTT_ON:         LD      A,$FF
                OR      A
GTT_EXIT:       POP     HL
                POP     DE
                POP     BC
                RET

;----------------------------------------------------------------------
; SCAN: scan C64 8x8 keyboard matrix via AY-3-8910 Port A (columns PA0..7)
; and Port B (rows PB0..7, read through AYCTRL $0060 on Z80AIO).
; Populates MATBUF[0..7] and SHIFTDET (1 if Left or Right SHIFT held).
; Preserves AF/BC/DE/HL.
;----------------------------------------------------------------------
SCAN:           PUSH    AF
                PUSH    BC
                PUSH    DE
                PUSH    HL

                ; Ensure PSG R7 keeps Port A = output, Port B = input.
                LD      BC,AYCTRL
                LD      A,7
                OUT     (C),A
                LD      A,(SHADOW7)
                LD      BC,AYDATA
                OUT     (C),A

                LD      HL,MATBUF
                LD      DE,POSCODE
                LD      A,8
                LD      (SCANCTR),A
SCAN_LP:        LD      BC,AYCTRL
                LD      A,14            ; R14 = AY Port A (column select)
                OUT     (C),A
                LD      A,(DE)
                INC     DE
                LD      BC,AYDATA
                OUT     (C),A
                LD      BC,AYCTRL
                LD      A,15            ; R15 = AY Port B (row read on AYCTRL)
                OUT     (C),A
                IN      A,(C)
                LD      (HL),A
                INC     HL
                LD      A,(SCANCTR)
                DEC     A
                LD      (SCANCTR),A
                JR      NZ,SCAN_LP

                ; Release all columns high ($FF).
                LD      BC,AYCTRL
                LD      A,14
                OUT     (C),A
                LD      BC,AYDATA
                LD      A,$FF
                OUT     (C),A

                ; Detect Left SHIFT (PA1/PB7) or Right SHIFT (PA6/PB4).
                LD      A,(MATBUF+1)
                BIT     7,A
                JR      Z,SCAN_SH1
                LD      A,(MATBUF+6)
                BIT     4,A
                JR      Z,SCAN_SH1
                XOR     A
                JR      SCAN_SH2
SCAN_SH1:       LD      A,1
SCAN_SH2:       LD      (SHIFTDET),A

                POP     HL
                POP     DE
                POP     BC
                POP     AF
                RET

POSCODE:        .DB     $FE,$FD,$FB,$F7,$EF,$DF,$BF,$7F
MATBUF:         .DS     8
SHIFTDET:       .DB     0
SCANCTR:        .DB     0
SHADOW7:        .DB     $78
KEYBUF:         .DB     0
JOY_PRESENT:    .DB     0

                .END
