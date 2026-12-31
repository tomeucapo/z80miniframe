; NADAL.ASM - Arbre de Nadal en ensamblador (port de nadal.bas)
;
; Mateix efecte que la versio BASIC (SCREEN 2, arbre verd, bolles
; parpellejants, estrella, missatge amb scroll i Jingle Bells), pero
; sense l'interprete BASIC al mig: cada frame son 17 CIRCLE i 32 VPOKE
; via els serveis del firmware (RST $20), i la musica i el ritme van
; amb els ticks del PIT. Tot el dibuix, el so i el teclat es fa amb
; les rutines del firmware: VDMODE, VDSETCOL, VDLINE, VDCIRCLE,
; VDPOKE, PSGSND i KBWAITKEY (svcroutine.inc).
;
; Carrega des de BASIC (tecles a seques, sense programa carregat):
;   BLOAD "NADAL.BIN",&H9000
;   CALL &H9000
; Tambe es pot pujar per UART amb el monitor: R (enviar roms/NADAL.hex)
; i despres G9000. ESC o Q surt i torna al BASIC (mode text restaurat).
; Rebuild: zmac source/tests/nadal.asm -I source/include -o roms/NADAL.hex
; i convertir el HEX ($9000..) a BIN tal qual (roms/NADAL.BIN).
;
; Notes: periode AY = 125000/freq truncat, com el SOUND del BASIC.
; Es toquen les 49 notes del bucle FOR N=1 TO 49 del BASIC (les dues
; ultimes del DATA, 294 i 262, ja quedaven fora en la versio BASIC).

        include "svcroutine.inc"
        include "globals.inc"        ; PIT_TICKS

FRAME_TICKS .EQU 5                   ; 5 ticks de 20 ms entre frames (minim del BASIC)
NOTE_COUNT  .EQU 49

            .ORG $9000
START:
        LD      A,2                  ; SCREEN 2
        LD      B,VDMODE
        RST     $20
        LD      A,$21                ; COLOR 2,1,1
        LD      E,1
        LD      B,VDSETCOL
        RST     $20

        CALL    DRAW_TREE
        CALL    LOAD_FONT

        LD      HL,WINDOW            ; finestra de scroll buida
        LD      B,32
        XOR     A
CLRWIN: LD      (HL),A
        INC     HL
        DJNZ    CLRWIN
        LD      A,1
        LD      (MP),A
        XOR     A
        LD      (K),A

        CALL    FRAME                ; primer frame, com les linies 650/660

SONG_LOOP:
        LD      HL,MELODY
        LD      (NOTEPTR),HL
        LD      A,NOTE_COUNT
        LD      (NOTECNT),A
NOTE_NEXT:
        LD      HL,(NOTEPTR)
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        INC     HL
        LD      A,(HL)               ; durada en ticks (byte baix)
        INC     HL
        INC     HL
        LD      (NOTEPTR),HL
        LD      (NOTEDUR),A
        LD      H,0
        LD      L,A                  ; HL = ticks; DE = periode (PSGSND)
        LD      B,PSGSND
        RST     $20
        CALL    READ_TICKS
        LD      (T0),HL
        LD      (NEXTFR),HL          ; la nota comenca amb un frame
NOTE_LOOP:
        CALL    READ_TICKS
        LD      (CURT),HL
        CALL    ELAPSED              ; HL = CURT - T0
        LD      A,H
        OR      A
        JR      NZ,NOTE_DONE         ; >= 256 ticks: segur que ha acabat
        LD      B,L
        LD      A,(NOTEDUR)
        CP      B
        JR      NC,NOTE_DONE         ; elapsed >= durada
        LD      HL,(CURT)
        LD      DE,(NEXTFR)
        LD      A,L
        SUB     E
        LD      L,A
        LD      A,H
        SBC     A,D
        LD      H,A                  ; signe = CURT - NEXTFR
        BIT     7,H
        JR      NZ,NOTE_WAIT         ; encara no toca frame
        CALL    FRAME
        LD      HL,(NEXTFR)
        LD      DE,FRAME_TICKS
        ADD     HL,DE
        LD      (NEXTFR),HL
        JR      NOTE_LOOP
NOTE_WAIT:
        LD      DE,2                 ; pausa de 2 ticks llegint el teclat
        LD      B,KBWAITKEY
        RST     $20                  ; B = tecla o 0 si ha expirado
        CALL    CHECK_EXIT
        JR      NOTE_LOOP
NOTE_DONE:
        LD      A,(NOTECNT)
        DEC     A
        LD      (NOTECNT),A
        JR      NZ,NOTE_NEXT

        LD      HL,0                 ; SOUND 440,0: silenci entre repeticions
        LD      DE,0
        LD      B,PSGSND
        RST     $20
        LD      A,20
        LD      (PAUSCNT),A
PAUSE_LOOP:
        CALL    READ_TICKS
        LD      (T0),HL
        CALL    FRAME
PAUSE_WAIT:
        CALL    READ_TICKS
        LD      (CURT),HL
        CALL    ELAPSED
        LD      A,H
        OR      A
        JR      NZ,PAUSE_NEXT
        LD      A,L
        CP      8
        JR      NC,PAUSE_NEXT        ; com el minim de 8 ticks del BASIC
        LD      DE,2
        LD      B,KBWAITKEY
        RST     $20
        CALL    CHECK_EXIT
        JR      PAUSE_WAIT
PAUSE_NEXT:
        LD      A,(PAUSCNT)
        DEC     A
        LD      (PAUSCNT),A
        JR      NZ,PAUSE_LOOP
        JP      SONG_LOOP

CHECK_EXIT:                          ; ESC o Q: surt sense retornar aqui
        LD      A,B
        CP      27                   ; ESC
        JR      Z,EXIT_CMD
        CP      'Q'
        JR      Z,EXIT_CMD
        CP      'q'
        RET     NZ
EXIT_CMD:
        LD      HL,0
        LD      DE,0
        LD      B,PSGSND
        RST     $20
        LD      A,0                  ; torna al mode de text del BASIC
        LD      B,VDMODE
        RST     $20
        POP     BC                   ; descarta la tornada de CHECK_EXIT
        RET                          ; torna al BASIC (adreca del CALL)

READ_TICKS:                          ; HL = PIT_TICKS (atomic)
        DI
        LD      HL,(PIT_TICKS)
        EI
        RET

ELAPSED:                             ; HL = CURT - T0 (16 bits, amb wrap)
        LD      HL,(CURT)
        LD      DE,(T0)
        LD      A,L
        SUB     E
        LD      L,A
        LD      A,H
        SBC     A,D
        LD      H,A
        RET

FRAME:
        CALL    SCROLL_STEP
        CALL    BALLS
        RET

; --- Scroll: desplaca la finestra i escriu la fila 22 ($1AC0) ---
SCROLL_STEP:
        LD      HL,WINDOW
        LD      DE,WINDOW+1
        LD      BC,31
        LDIR
        LD      A,(MP)
        DEC     A                    ; MSG[MP-1]
        LD      E,A
        LD      D,0
        LD      HL,MSG
        ADD     HL,DE
        LD      A,(HL)
        LD      (WINDOW+31),A
        LD      A,(MP)
        INC     A
        CP      41
        JR      C,MP_OK
        LD      A,1
MP_OK:  LD      (MP),A
        LD      HL,$1AC0
        LD      (VPTR),HL
        LD      HL,WINDOW
        LD      (WPTR),HL
        LD      A,32
        LD      (SCNT),A
SCROLL_WR:
        LD      HL,(WPTR)
        LD      A,(HL)
        INC     HL
        LD      (WPTR),HL
        PUSH    AF
        LD      HL,(VPTR)
        LD      DE,1
        ADD     HL,DE
        LD      (VPTR),HL
        LD      HL,(VPTR)
        DEC     HL
        POP     AF
        LD      B,VDPOKE             ; HL = $1AC0+X, A = codi de glyph
        RST     $20
        LD      A,(SCNT)
        DEC     A
        LD      (SCNT),A
        JR      NZ,SCROLL_WR
        RET

; --- Bolles i estrella (linies 2000-2090 del BASIC) ---
BALLS:
        LD      A,(K)
        INC     A
        CP      6
        JR      C,BK_OK
        XOR     A
BK_OK:  LD      (K),A                ; K: 1,2,3,4,5,0,...
        LD      HL,BALLTAB
        LD      (BPTR),HL
        LD      A,1
        LD      (BIDX),A
        LD      A,16
        LD      (BCNT),A
BLOOP:
        LD      HL,(BPTR)
        LD      A,(HL)
        INC     HL
        LD      (BTMPX),A
        LD      A,(HL)
        INC     HL
        LD      (BTMPY),A
        LD      A,(HL)
        INC     HL
        LD      (BPTR),HL
        LD      (BTMPC),A
        LD      A,(K)                ; (I+K) imparell -> color 2
        LD      C,A
        LD      A,(BIDX)
        ADD     A,C
        AND     1
        LD      A,(BTMPC)
        LD      C,A
        JR      Z,BLOOP_COK
        LD      C,2
BLOOP_COK:
        LD      A,(BTMPY)
        LD      E,A
        LD      A,(BTMPX)
        LD      D,2                  ; radi 2
        LD      B,VDCIRCLE           ; A=X, E=Y, D=R, C=color
        RST     $20
        LD      A,(BIDX)
        INC     A
        LD      (BIDX),A
        LD      A,(BCNT)
        DEC     A
        LD      (BCNT),A
        JR      NZ,BLOOP
        LD      A,(K)                ; estrella: 11 si K parell, 10 si no
        AND     1
        LD      C,11
        JR      Z,BSTAR
        LD      C,10
BSTAR:  LD      A,128
        LD      E,12
        LD      D,4
        LD      B,VDCIRCLE
        RST     $20
        RET

; --- Dibuix inicial: estrella, arbre i tronc (linies 70-180) ---
DRAW_TREE:
        LD      A,128                ; estrella: cercle r=4, color 11
        LD      E,12
        LD      D,4
        LD      C,11
        LD      B,VDCIRCLE
        RST     $20
        LD      A,128                ; linia vertical
        LD      E,5
        LD      D,128
        LD      H,19
        LD      C,11
        LD      B,VDLINE
        RST     $20
        LD      A,120                ; linia horitzontal
        LD      E,12
        LD      D,136
        LD      H,12
        LD      C,11
        LD      B,VDLINE
        RST     $20
        LD      A,24                 ; arbre: Y=24..140 pas 3
        LD      (TY),A
TLOOP:
        LD      A,(TY)
        SUB     20
        LD      (TMPY20),A
        LD      HL,0                 ; HL = (Y-20)*55
        LD      B,55
TMUL:   LD      A,(TMPY20)
        LD      E,A
        LD      D,0
        ADD     HL,DE
        DJNZ    TMUL
        XOR     A                    ; THW = HL/100 (restes successives)
        LD      (THW),A
TDIV:   LD      A,H
        OR      A
        JR      NZ,TDIV_SUB
        LD      A,L
        CP      100
        JR      C,TDIV_DONE
TDIV_SUB:
        LD      DE,100
        OR      A
        SBC     HL,DE
        LD      A,(THW)
        INC     A
        LD      (THW),A
        JR      TDIV
TDIV_DONE:
        LD      A,(THW)              ; HW = (Y-20)*0.55 truncat
        LD      B,A
        LD      A,128
        ADD     A,B
        LD      (TX2),A
        LD      A,128
        SUB     B
        LD      (TX1),A
        LD      A,H                  ; resto > 0: la X1 del BASIC (float
        OR      L                    ; truncada) baixa 1 pixel mes
        JR      Z,TX1_OK
        LD      A,(TX1)
        DEC     A
        LD      (TX1),A
TX1_OK:
        LD      A,(TY)               ; LINE 128-HW,Y,128+HW,Y,2
        LD      E,A
        LD      H,A
        LD      A,(TX2)
        LD      D,A
        LD      C,2
        LD      A,(TX1)
        LD      B,VDLINE
        RST     $20
        LD      A,(TY)
        ADD     A,3
        LD      (TY),A
        CP      141
        JR      C,TLOOP
        LD      A,141                ; tronc: Y=141..162
        LD      (TY),A
TRLOOP:
        LD      A,(TY)
        LD      E,A
        LD      H,A
        LD      A,120
        LD      D,136
        LD      C,6
        LD      B,VDLINE
        RST     $20
        LD      A,(TY)
        INC     A
        LD      (TY),A
        CP      163
        JR      C,TRLOOP
        RET

; --- Font 5x7 de la banda 22 (linies 200-410 del BASIC) ---
LOAD_FONT:
        LD      HL,FONTDAT
        LD      (FONTPTR),HL
        LD      HL,$1608             ; patro: $1600+T*8+R, T=1..
        LD      (VPTR),HL
        LD      HL,$201E             ; color del BASIC: $2000+T*8+22
        LD      (VPTR2),HL
        LD      HL,$3608             ; color per linia: $3600+T*8+R
        LD      (VPTR3),HL
        LD      A,1
        LD      (GTN),A
GLOOP:
        LD      A,8
        LD      (GCNT),A
GLINE:
        LD      HL,(FONTPTR)
        LD      A,(HL)
        INC     HL
        LD      (FONTPTR),HL
        PUSH    AF
        LD      HL,(VPTR)
        LD      DE,1
        ADD     HL,DE
        LD      (VPTR),HL
        LD      HL,(VPTR)
        DEC     HL
        POP     AF
        LD      B,VDPOKE
        RST     $20
        LD      A,$F0                ; blanc sobre negre, 8 linies
        PUSH    AF
        LD      HL,(VPTR3)
        LD      DE,1
        ADD     HL,DE
        LD      (VPTR3),HL
        LD      HL,(VPTR3)
        DEC     HL
        POP     AF
        LD      B,VDPOKE
        RST     $20
        LD      A,(GCNT)
        DEC     A
        LD      (GCNT),A
        JR      NZ,GLINE
        LD      A,$F0                ; la VPOKE de color del BASIC, tal qual
        LD      HL,(VPTR2)
        LD      DE,1
        ADD     HL,DE
        LD      (VPTR2),HL
        LD      HL,(VPTR2)
        DEC     HL
        LD      B,VDPOKE
        RST     $20
        LD      A,(GTN)
        INC     A
        LD      (GTN),A
        CP      13
        JR      C,GLOOP
        RET

; --- Dades (les mateixes que els DATA del BASIC) ---

; Glyphs com els DATA 290-410 del BASIC: espai,*,B,O,N,A,D,L,I,F,E,S,T
; (el bucle carrega els 12 primers, T=1..12, com el BASIC)
FONTDAT:
        .DEFB   0,0,0,0,0,0,0,0
        .DEFB   0,42,28,62,28,42,0,0
        .DEFB   0,60,34,34,60,34,34,60
        .DEFB   0,28,34,34,34,34,34,28
        .DEFB   0,34,50,42,38,34,34,34
        .DEFB   0,28,34,34,62,34,34,34
        .DEFB   0,60,34,34,34,34,34,60
        .DEFB   0,32,32,32,32,32,32,62
        .DEFB   0,62,8,8,8,8,8,62
        .DEFB   0,62,32,32,60,32,32,32
        .DEFB   0,62,32,32,60,32,32,62
        .DEFB   0,30,32,32,28,2,2,60
        .DEFB   0,62,8,8,8,8,8,8

; Bolles: X, Y, color base (16)
BALLTAB:
        .DEFB   128,34,9, 120,44,11, 136,46,13, 114,58,7
        .DEFB   128,60,9, 142,60,11, 108,76,13, 124,78,15
        .DEFB   138,76,7, 150,80,9, 100,96,11, 116,98,13
        .DEFB   132,96,8, 148,98,9, 108,120,15, 144,120,11

; Missatge: 0=espai 1=* 2=B 3=O 4=N 5=A 6=D 7=L 8=I 9=F 10=E 11=S 12=T
MSG:
        .DEFB   0,0,0,1,1,1,0,2,3,4,0,4,5,6,5,7,0,8,0,2
        .DEFB   3,4,10,11,0,9,10,11,12,10,11,0,1,1,1,0,0,0,0,0

; Jingle Bells: periode AY (125000/freq), durada en ticks de 20 ms
; 330 Hz -> 378, 262 -> 477, 294 -> 425, 349 -> 358, 392 -> 318
MELODY:                                ; cada nota: .DEFW periode, durada_ticks
        .DEFW   378,12, 378,12, 378,24
        .DEFW   378,12, 378,12, 378,24
        .DEFW   378,12, 318,12, 477,18, 425,6, 378,36
        .DEFW   358,12, 358,12, 358,18, 358,6
        .DEFW   358,12, 378,12, 378,12, 378,6, 378,6
        .DEFW   378,12, 425,12, 425,12, 378,12, 425,24, 318,24
        .DEFW   378,12, 378,12, 378,24
        .DEFW   378,12, 378,12, 378,24
        .DEFW   378,12, 318,12, 477,18, 425,6, 378,36
        .DEFW   358,12, 358,12, 358,18, 358,6
        .DEFW   358,12, 378,12, 378,12, 378,6, 378,6
        .DEFW   318,12, 318,12, 358,12, 425,12, 477,36

; --- Variables ---
WINDOW:     .DEFB   0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
K:          .DEFB   0
MP:         .DEFB   0
NOTEPTR:    .DEFW   0
NOTECNT:    .DEFB   0
NOTEDUR:    .DEFB   0
T0:         .DEFW   0
CURT:       .DEFW   0
NEXTFR:     .DEFW   0
PAUSCNT:    .DEFB   0
VPTR:       .DEFW   0
VPTR2:      .DEFW   0
VPTR3:      .DEFW   0
WPTR:       .DEFW   0
SCNT:       .DEFB   0
BPTR:       .DEFW   0
BIDX:       .DEFB   0
BCNT:       .DEFB   0
BTMPX:      .DEFB   0
BTMPY:      .DEFB   0
BTMPC:      .DEFB   0
TY:         .DEFB   0
TMPY20:     .DEFB   0
THW:        .DEFB   0
TX1:        .DEFB   0
TX2:        .DEFB   0
FONTPTR:    .DEFW   0
GTN:        .DEFB   0
GCNT:       .DEFB   0

        .END
