
; Constants

SER_BUFSIZE     .EQU     $3F
SER_FULLSIZE    .EQU     $30
SER_EMPTYSIZE   .EQU     $05

; GENERAL EQUATES

CTRLC   .EQU    03H             ; Control "C"
CTRLG   .EQU    07H             ; Control "G"
BKSP    .EQU    08H             ; Back space
LF      .EQU    0AH             ; Line feed
CS      .EQU    0CH             ; Clear screen
CR      .EQU    0DH             ; Carriage return
; Cursor keys (C64 CRSR keys, PA0/PB7 and PA0/PB2; see keymap.inc).
; Unshifted CUR_RT/CUR_DN, SHIFT+key gives CUR_LF/CUR_UP, as on the C64.
; These codes are interpreted by VDP_PUTCHAR (move the text cursor) and
; returned by GETKEY. They deliberately do not use the PETSCII cursor
; codes ($11/$1D/$91/$9D): in this charset 16-31 are the C= graphic
; glyphs, so PRINTing them must keep printing those glyphs. $03 is
; CTRLC (RUN/STOP), hence the gap in the sequence.
CUR_UP  .EQU    01H             ; Cursor up (SHIFT+CRSR up/down)
CUR_DN  .EQU    02H             ; Cursor down
CUR_LF  .EQU    04H             ; Cursor left (SHIFT+CRSR left/right)
CUR_RT  .EQU    05H             ; Cursor right
; Function keys of the C64 keyboard (PA0/PB4,PB5,PB6,PB3: unshifted
; F1,F3,F5,F7; with SHIFT: F2,F4,F6,F8). Codes $80-$87: GETLIN expands
; them to quick macros while typing a line, GETKEY returns them as
; 128-135 so programs can poll them.
FN_F1   .EQU    80H
FN_F2   .EQU    81H
FN_F3   .EQU    82H
FN_F4   .EQU    83H
FN_F5   .EQU    84H
FN_F6   .EQU    85H
FN_F7   .EQU    86H
FN_F8   .EQU    87H
CTRLO   .EQU    0FH             ; Control "O"
CTRLQ	.EQU	11H		        ; Control "Q"
CTRLR   .EQU    12H             ; Control "R"
CTRLS   .EQU    13H             ; Control "S"
CTRLU   .EQU    15H             ; Control "U"
ESC     .EQU    1BH             ; Escape
ESCAPE  .EQU     1BH
DEL     .EQU    7FH             ; Delete

; Firmware memory variables stars at $8000 RAM Address

serBuf          .EQU     $8000                    ; $8000  
serInPtr        .EQU     serBuf+SER_BUFSIZE+1     ; $8040
serRdPtr        .EQU     serInPtr+2               ; $8042
serBufUsed      .EQU     serRdPtr+2               ; $8044
basicStarted    .EQU     serBufUsed+1             ; $8045
bufWrap         .EQU     (serBuf + SER_BUFSIZE) & $FF

SCR_X           .EQU     basicStarted+1           ; $8046
SCR_Y           .EQU     SCR_X+1                  ; $8047
SCR_LAST_CHAR   .EQU     SCR_Y+1
SCR_COLOR_FG    .EQU     SCR_LAST_CHAR+1
SCR_COLOR_BG    .EQU     SCR_COLOR_FG+1

SCR_CUR_X       .EQU     SCR_COLOR_BG+1           
SCR_CUR_Y       .EQU     SCR_CUR_X+1              ; $8049
SCR_SIZE_W      .EQU     SCR_CUR_Y+1              ; $804A
SCR_SIZE_H      .EQU     SCR_SIZE_W+1             ; $804B
SCR_DOT_X       .EQU     SCR_SIZE_H+2             ; Last plotted locations in graphics mode
SCR_DOT_Y       .EQU     SCR_DOT_X+2
X1              .equ     SCR_DOT_X                ; Line variables
Y1              .equ     SCR_DOT_Y
SCR_DOT_COLOR   .EQU     SCR_DOT_Y+1
SCR_MODE        .EQU     SCR_DOT_COLOR+1             ; $804C
SCR_NAM_TB      .EQU     SCR_MODE+2

X2              .equ     SCR_NAM_TB+2
Y2              .equ     X2+2
ER              .equ     Y2+2
E2              .equ     ER+2
SX              .equ     E2+2
SY              .equ     SX+2
DX              .equ     SY+2
DY              .equ     DX+2

XC               .equ     DY+2
YC               .equ     XC+2
RADIUS           .equ     YC+2
XI               .equ     RADIUS+2
YI               .equ     XI+2
DC               .equ     YI+2

VDP_READY       .EQU     DC+1

SCROLL_LAST     .EQU     VDP_READY+1                     ; $804D (1) last column while scrolling (VIDEOBUFF is only 40 bytes)

VIDEOBUFF       .EQU     VDP_READY+2                     ; $804E (40) buffer used for video scrolling and other purposes
VIDTMP1         .EQU     VIDEOBUFF+$28            ; $8075      (2) temporary video word
VIDTMP2         .EQU     VIDTMP1+$02              ; $8078      (2) temporary video word
CURSORSTATE     .EQU     VIDTMP2+1                ; $8079
TMRCNT          .EQU     CURSORSTATE+$01          ; $801A
PIT_TICKS       .EQU     TMRCNT+$01               ; (2) Free-running PIT tick counter, 16-bit little-endian. Byte TMRCNT+3 was unused padding before ENABLEDCURSOR.
CURBACK         .EQU     TMRCNT+$03               ; (1) Character saved under the visible cursor, restored when it is dropped/moved
ENABLEDCURSOR   .EQU     TMRCNT+$04               ; $808A
ENABLECTC       .EQU     ENABLEDCURSOR+$01        ; $808B (1 byte, unused: only referenced from commented-out code)
PROGRUN         .EQU     ENABLECTC+$01            ; $808C (1) 0 = text cursor allowed, 1 = BASIC executing (cursor hidden)
CASMOT          .EQU     ENABLECTC                ; (1) Cassette motor relay mask while motor is on (PC1). Moved here from just below BASIC_WRKSPC: that slot is overwritten by every BASIC stack push (SP starts at BASIC_WRKSPC), which made the PIT LED gate see a stale non-zero "motor on" and skip the LED mirror in BASIC.
CHASNDDTN       .EQU     PROGRUN+$01              ; $808D
CHBSNDDTN       .EQU     CHASNDDTN+$02            ; $808F
CHCSNDDTN       .EQU     CHBSNDDTN+$02            ; $8091

MON_HEX_LEN 	.EQU	 CHCSNDDTN+1
MON_HEX_TYPE 	.EQU	 MON_HEX_LEN+1
MON_HEX_ADDR 	.EQU	 MON_HEX_TYPE+1

; Intel HEX receiver state. MON_HEX_ADDR is a 16-bit little-endian word.
HBASE           .EQU     MON_HEX_ADDR+2
HSTART          .EQU     HBASE+2
HXSUM           .EQU     HSTART+2
HCOUNT          .EQU     HXSUM+1

PPI_CONF        .EQU     HCOUNT+1

KBDROW          .EQU     PPI_CONF+1            
KBDCOL          .EQU     KBDROW+1            
KBDROWMSK       .EQU     KBDCOL+1              
KBDCOLMSK       .EQU     KBDROWMSK+1           
LASTKEYCODE     .EQU     KBDCOLMSK+1         
KBDMAP          .EQU     LASTKEYCODE+1
KBMODSTATE      .EQU     KBDMAP+2               ; bit0=SHIFT, bit1=C= (Commodore), bit2=CTRL
KBDCHAR         .EQU     KBMODSTATE+1
KBDCHARREADY    .EQU     KBDCHAR+1
KBDHELDROW      .EQU     KBDCHARREADY+1
KBDHELDCOL      .EQU     KBDHELDROW+1

CASLASTSINE    .EQU     KBDHELDCOL+1
CASLASTBYTE    .EQU     CASLASTSINE+1
CASBITMASK      .EQU    CASLASTBYTE+1
CASCHKSUM       .EQU    CASBITMASK+1

TMPDBF          .EQU    CASCHKSUM+1
TPBF4           .EQU    TMPDBF+$24

BYT_SIZ         .equ     TPBF4+$02     ; (2) file size in bytes
SCT_SIZ         .equ     BYT_SIZ+$02     ; (1) file size in sectors

; IM2 vector last recorded by the fail-safe unhandled-interrupt handler.
; Zero means no unhandled interrupt has been recorded since startup.
IRQFAULT_VECTOR .EQU     SCT_SIZ+2

; CompactFlash sector API parameters:
; CF_LBA is a four-byte little-endian LBA28 address.
; CF_BUFFER is a two-byte little-endian pointer to a 512-byte buffer.
CF_LBA          .EQU     IRQFAULT_VECTOR+1
CF_BUFFER       .EQU     CF_LBA+4

; FAT32 API workspace (all multibyte values are little-endian).
FNAME      .EQU     CF_BUFFER+2       ; 11-byte, space-padded 8.3 name
FSIZE .EQU     FNAME+11     ; 4-byte on-disk file size
FCLST   .EQU     FSIZE+4 ; 4-byte first cluster
FPLBA  .EQU     FCLST+4   ; 4-byte partition start
FFLBA   .EQU     FPLBA+4  ; 4-byte first FAT sector
FDLBA  .EQU     FFLBA+4   ; 4-byte first data sector
FFSIZE  .EQU     FDLBA+4  ; 4-byte sectors per FAT
FROOT   .EQU     FFSIZE+4  ; 4-byte root directory cluster
FSPC       .EQU     FROOT+4   ; sectors per cluster
FNFT     .EQU     FSPC+1       ; number of FAT copies
FMONT   .EQU     FNFT+1
FPTR  .EQU     FMONT+1   ; 2-byte caller buffer pointer
FLEN  .EQU     FPTR+2  ; 2-byte transfer length
FWCNT .EQU    FLEN+2

; FAT32 file transfer workspace (F32LOAD/F32SAVE).
FREM            .EQU     FWCNT+1       ; (2) bytes remaining in the transfer
FNEED           .EQU     FREM+2        ; (2) clusters still needed (SAVE)
FVRAM           .EQU     FNEED         ; (1) F32LOADVRAM mode flag; FNEED is SAVE-only, unused by LOAD
FCUR            .EQU     FNEED+2       ; (4) current cluster
FPREV           .EQU     FCUR+4        ; (4) previous cluster allocated (SAVE)
FOLDCLU         .EQU     FPREV+4       ; (4) first cluster of the file being overwritten
FSECT           .EQU     FOLDCLU+4     ; (1) sectors remaining in the current cluster
FFATV           .EQU     FSECT+1       ; (4) FAT entry value to write
FFATOF          .EQU     FFATV+4       ; (2) byte offset of a FAT entry in its sector
FFATCNT         .EQU     FFATOF+2      ; (1) FAT copies remaining (F32FATSET)
FDIRLBA         .EQU     FFATCNT+1     ; (4) LBA of the sector holding a directory entry
FDIRIDX         .EQU     FDIRLBA+4     ; (2) offset of that entry in the sector buffer
FDIRFOUND       .EQU     FDIRIDX+2     ; (1) 0 = no slot, 1 = free slot, 2 = existing entry

; FAT32 root-directory traversal workspace.
DCLST           .EQU     FDIRFOUND+1   ; Current cluster, 4 bytes
DLBA            .EQU     DCLST+4       ; Current sector LBA, 4 bytes
DWORK           .EQU     DLBA+4        ; Scratch dword
DSEC            .EQU     DWORK+4       ; Sectors left in cluster
DIDX            .EQU     DSEC+1        ; Directory entries left in sector
DPTR            .EQU     DIDX+1        ; Current directory entry pointer
DNAME           .EQU     DPTR+2        ; Printable 8.3 name buffer
DSZIDX          .EQU     DNAME+13      ; (1) Byte loop index while printing a file size in F32DIR
DSZREM          .EQU     DSZIDX+1      ; (1) Remainder of the running /=10 in F32DIR
DSZCNT          .EQU     DSZREM+1      ; (1) Digits found while printing a file size in F32DIR

; Cassette writer workspace
CASREM          .EQU     DSZCNT+1      ; Remaining data bytes (16-bit)
CDPTR           .EQU     CASREM+2      ; Next data byte to write
CFNPTR          .EQU     CDPTR+2       ; BASIC filename string pointer
CFLEN           .EQU     CFNPTR+2      ; Filename length, capped at 8
CCHUNK          .EQU     CFLEN+1       ; Length of current data block
CNMBUF          .EQU     CCHUNK+1      ; 15-byte Dragon namefile payload
CBTYPE          .EQU     CNMBUF+15    ; Current received block type
CBLEN           .EQU     CBTYPE+1     ; Current received block length
CBMAX           .EQU     CBLEN+1      ; Maximum allowed block payload (16-bit)
CLEFT           .EQU     CBMAX+2      ; Filename comparison count
CLDSIZ          .EQU     CLEFT+1      ; Total bytes loaded (16-bit)
CRRMIN          .EQU     CLDSIZ+2     ; Shortest measured cassette period
CRRMAX          .EQU     CRRMIN+1     ; Longest measured cassette period
CRRTHR          .EQU     CRRMAX+1     ; Frequency decision threshold
CRRSYNC         .EQU     CRRTHR+1     ; Period detector has acquired an edge
CRRWIN          .EQU     CRRSYNC+1    ; Sliding sync-byte window
CRRBITS         .EQU     CRRWIN+1     ; Bits seen while searching sync
CRRVAL          .EQU     CRRBITS+1    ; Temporary received bit/period
CASPAD          .EQU     CRRVAL+1     ; (1) Unused padding (was CASMOT; see CASMOT at ENABLECTC above)
PLYENBL         .EQU     CASPAD         ; (1) BASIC PLAY enable gate: 0 = PIT IRQ player must not touch $FA00.. (boot RAM test); set by INIT after the test. Reuses the CASPAD padding byte so the low RAM map (and BASTXT) does not move.
SND_LEFT        .EQU     CASPAD+1     ; (2) PIT ticks left for a timed PSG tone (BASIC SOUND); 0 = no tone running
FKEYPTR         .EQU     SND_LEFT+2     ; (2) Pointer to a string fed char by char: F-key macro in GETLIN, or the monitor autoboot script (ABOOTPTR) in CON_GETCHAR, 0 = none
ABOOTPTR        .EQU     FKEYPTR        ; (2) Monitor autoboot script pointer (power-up only; shares the F-key slot, cleared by GETLIN on each new BASIC line)

BASIC_WRKSPC    .EQU     FKEYPTR+2

; BASIC PLAY (MSX1 MML) workspace. The MML strings are copied here by the
; BASIC PLAY statement (with Xvar; / =var; expanded) so the PIT IRQ player
; in psg.asm can parse them while BASIC keeps running: the player never
; points into BASIC string space, which moves/edits under it. Buffers are
; allocated on both hardware variants (identical RAM map); on Z80FRAME
; (no PIT) the player code is not compiled and PLAY only reports error.
; NOTE: this block deliberately lives at the TOP of RAM ($FA00.., below
; the $FE00 FAT32 sector cache), NOT in the low globals chain above:
; growing that chain would raise BASIC_WRKSPC/BASTXT and break BLOAD
; destinations that rely on the historical program base (the game ports
; in port/ load at &H8300, just above the original BASTXT $8299).
; SETTOP/WARMST in bas32K.asm keep BASIC string space below PLYBUF1 by
; reserving PLYRESERVE bytes under STRSPC.
PLYRESERVE      .EQU     $0400          ; Bytes reserved at the top of RAM for PLAY (STRSPC stays below)
PLYBUF1         .EQU     $FA00          ; (256) Channel 1 MML copy, 0-terminated (max 255 chars)
PLYBUF2         .EQU     PLYBUF1+256    ; (256) Channel 2 MML copy
PLYBUF3         .EQU     PLYBUF2+256    ; (256) Channel 3 MML copy

; Per-channel player state, 24 bytes each (offsets are the PLYxxx equates below)
PLYST1          .EQU     PLYBUF3+256    ; Channel 1 state
PLYST2          .EQU     PLYST1+24      ; Channel 2 state
PLYST3          .EQU     PLYST2+24      ; Channel 3 state

PLYPTR          .EQU     0              ; (2) Next MML char to parse
PLYTICK         .EQU     2              ; (2) PIT ticks left on the current note/rest
PLYLEN          .EQU     4              ; (1) Default note length divisor (L4 = quarter)
PLYTEMP         .EQU     5              ; (1) Tempo, quarter notes per minute (T120)
PLYOCT          .EQU     6              ; (1) Current octave 1..8
PLYVOL          .EQU     7              ; (1) Current volume 0..15
PLYFLAGS        .EQU     8              ; (1) Flags below
PLYLPER         .EQU     9              ; (2) AY period of the note currently sounding (tie checks)
PLYENVPT        .EQU     11             ; (1) Envelope pattern 0..15 (S command)
PLYENVFR        .EQU     12             ; (2) Envelope period (M command, AY R11/R12)
PLYDIV          .EQU     14             ; (1) Scratch: length divisor of the event being fetched
PLYSEM          .EQU     15             ; (1) Scratch: absolute semitone of the note being fetched
PLYTDOTS        .EQU     16             ; (1) Scratch: dot count of the event being fetched
PLYTOCT         .EQU     17             ; (1) Scratch: octave of the note being fetched
PLYCHAN         .EQU     18             ; (1) Scratch: channel number 0..2 of the fetch in progress
PLYTMPLO        .EQU     19            ; (1) Scratch: AY period low of the note being fetched
PLYTMPHI        .EQU     20            ; (1) Scratch: AY period high of the note being fetched
PLYSPAR         .EQU     21             ; (1) Scratch spare byte
PLYSPAR2        .EQU     22             ; (1) Scratch spare byte

PLYF_ACT        .EQU     00000001B      ; Channel is playing (bit0)
PLYF_TIE        .EQU     00000010B      ; '&' seen: next same-pitch note extends the current one
PLYF_ENV        .EQU     00000100B      ; An S command was given: notes use the envelope generator
PLYF_SND        .EQU     00001000B      ; A note (not a rest) is currently sounding on the channel

PLY_DPTR        .EQU     PLYST3+24      ; (2) BASIC PLAY copy: destination cursor in a PLYBUFx
PLY_ARGMASK     .EQU     PLY_DPTR+2     ; (1) Channels to (re)start after parsing a PLAY statement
PLYSTOPMSK      .EQU     PLY_ARGMASK+1  ; (1) Channels to stop after parsing a PLAY statement
PLY_NARG        .EQU     PLYSTOPMSK+1   ; (1) BASIC PLAY channel index / player loop counter scratch
PLY_SRCLEN      .EQU     PLY_NARG+1     ; (1) BASIC PLAY: length of the string being copied
PLY_DCNTR       .EQU     PLY_SRCLEN+1   ; (1) BASIC PLAY: expanded chars still allowed (255 cap)
PLY_DEPTH       .EQU     PLY_DCNTR+1    ; (1) BASIC PLAY X-expansion recursion depth
PLY_XN1         .EQU     PLY_DEPTH+1    ; (1) BASIC PLAY: variable name byte 1 being looked up
PLY_XN2         .EQU     PLY_XN1+1      ; (1) BASIC PLAY: variable name byte 2 (bit7 = string type)
PLY_XLEN        .EQU     PLY_XN2+1      ; (1) BASIC PLAY: length of the X variable / digit count scratch
PLY_XPTR        .EQU     PLY_XLEN+1     ; (2) BASIC PLAY: data pointer of the X variable found
PLY_XEND        .EQU     PLY_XPTR+2     ; (2) BASIC PLAY: end of the simple-variable table (VAREND copy)
PLY_CNT         .EQU     PLY_XEND+2     ; (1) Player loop counter scratch (psg.asm ARM/STOP)
PLY_MASK        .EQU     PLY_CNT+1      ; (1) Player mask scratch (psg.asm ARM/STOP)

TEMPSTACK       .EQU     BASIC_WRKSPC+$61                  ;  Top of BASIC line input buffer so is "free ram" when BASIC resets

; CP/M CBIOS Address
BOOT_CPM                .EQU     $4388
