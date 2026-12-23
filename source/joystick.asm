;;
;; joystick.asm
;; Atari-style joystick support for the Z80 MiniFrame All-in-One.
;;
;; The 74LS244 at $E0 is enabled by Y7 of the address decoder. Lines are
;; active low: 0 means pressed. JOY_READ returns the raw byte, while
;; JOY_GETDIR/JOY_TRIGGER convert it to convenient active-high values.
;;
;; Released under the terms of the GNU GPL License 3.0, as is, without
;; warranty. Please keep the copyright notice and attribution to
;; Tomeu Capó when redistributing.

        include "globals.inc"
        include "joystick.inc"

        extern CON_PRINT, CON_NL, CON_GETCHAR, CON_CKINCHAR, CON_PUTC, TO_UPPER, PRHEXBYTE, PAUSE

;; JOY_READ - Read the raw joystick byte.
;;   Out: A = $E0 port byte (bit 0 = up, 1 = down, 2 = left, 3 = right,
;;        4 = fire; 0 = pressed). D5-D7 always read as 0.
;;   Destroys: A only.

JOY_READ::
        IN      A,(JOY_PORT)
        RET

;; JOY_GETDIR - Get the stick direction.
;;   Out: A = 0 centre, 1 up, 2 up-right, 3 right, 4 down-right,
;;        5 down, 6 down-left, 7 left, 8 up-left (MSX GTSTCK codes).
;;   Opposing directions are cancelled (up+down, left+right).
;;   Destroys: A, E, H, L (B, C preserved).

JOY_GETDIR::
        PUSH    BC
        CALL    JOY_READ
        CPL                             ; Active-low -> active-high bits
        AND     $1F
        LD      C,A                     ; C = pressed mask

        ; Vertical component: 0 none, 1 up, 2 down.
        AND     $03
        CP      $03                     ; Up+down cancel out
        JR      Z,JG_VNONE
        OR      A                       ; Neither pressed -> centre
        JR      Z,JG_VNONE
        LD      A,C
        AND     $01
        LD      A,1
        JR      NZ,JG_VSET
        LD      A,2
        JR      JG_VSET
JG_VNONE:
        XOR     A
JG_VSET:
        LD      B,A

        ; Horizontal component: 0 none, 1 right, 2 left.
        LD      A,C
        AND     $0C
        CP      $0C                     ; Left+right cancel out
        JR      Z,JG_HNONE
        OR      A                       ; Neither pressed -> no horizontal
        JR      Z,JG_HNONE
        LD      A,C
        AND     $04
        LD      A,2
        JR      NZ,JG_HSET
        LD      A,1
        JR      JG_HSET
JG_HNONE:
        XOR     A
JG_HSET:
        LD      C,A

        ; Index = vertical * 3 + horizontal, into 3x3 direction table.
        LD      A,B
        ADD     A,A
        ADD     A,B
        ADD     A,C
        LD      L,A
        LD      H,0
        LD      DE,JG_DIRTAB
        ADD     HL,DE
        LD      A,(HL)
        POP     BC
        RET

JG_DIRTAB:
        .BYTE   0,3,7                   ; none, right, left
        .BYTE   1,2,8                   ; up, up-right, up-left
        .BYTE   5,4,6                   ; down, down-right, down-left

;; JOY_TRIGGER - Get the fire button state.
;;   Out: A = 1 if pressed, 0 otherwise.
;;   Destroys: A only.

JOY_TRIGGER::
        CALL    JOY_READ
        CPL
        AND     JOY_FIRE
        JR      Z,JT_RELEASED
        LD      A,1
        RET
JT_RELEASED:
        XOR     A
        RET

;; JOY_MONITOR - Interactive test called from the hardware test menu
;;               (monitor 'T') 'J' option in hwtest.asm.
;; Polls the joystick continuously and redraws whenever the raw byte
;; changes; ESC or Q exits back to the hardware test menu.

JOY_MONITOR::
        CALL    CON_NL
        LD      HL,JM_TITLE
        CALL    CON_PRINT
        LD      HL,JM_HINT
        CALL    CON_PRINT
        LD      A,$FF
        LD      (JM_LAST),A             ; Force a first draw
JM_LOOP:
        CALL    JOY_READ
        LD      C,A
        LD      A,(JM_LAST)
        CP      C
        JR      Z,JM_NOCHANGE
        LD      A,C
        LD      (JM_LAST),A
        CALL    PRHEXBYTE               ; Raw port byte

        LD      HL,JM_DIRMSG
        CALL    CON_PRINT
        CALL    JOY_GETDIR
        LD      E,A
        LD      D,0
        LD      HL,JM_DIRNAMES
        ADD     HL,DE
        ADD     HL,DE
        ADD     HL,DE
        LD      B,3
JM_PRDIR:
        LD      A,(HL)
        CALL    CON_PUTC
        INC     HL
        DJNZ    JM_PRDIR

        LD      HL,JM_FIREMSG
        CALL    CON_PRINT
        CALL    JOY_TRIGGER
        OR      A
        LD      HL,JM_NO
        JR      Z,JM_PRFIRE
        LD      HL,JM_YES
JM_PRFIRE:
        CALL    CON_PRINT
        CALL    CON_NL
JM_NOCHANGE:
        LD      BC,200                  ; ~20 ms between polls
        CALL    PAUSE
        CALL    CON_CKINCHAR
        OR      A
        JR      Z,JM_LOOP
        CALL    CON_GETCHAR
        CALL    TO_UPPER
        CP      ESCAPE
        RET     Z
        CP      'Q'
        RET     Z
        JR      JM_LOOP                 ; Other keys are ignored

JM_TITLE:
        .BYTE   CR,LF,"Joystick test (port $E0)",CR,LF,0
JM_HINT:
        .BYTE   "Move stick/fire (ESC/Q exits)",CR,LF,0
JM_LAST:
        .BYTE   $FF                     ; Last raw byte shown
JM_DIRMSG:
        .BYTE   "  dir=",0
JM_FIREMSG:
        .BYTE   "  fire=",0
JM_NO:
        .BYTE   "no",0
JM_YES:
        .BYTE   "yes",0

; Three characters per direction, indexed by JOY_GETDIR's code.
JM_DIRNAMES:
        .BYTE   "ctr","up ","ur ","rgt","dr ","dn ","dl ","lft","ul "

        .END
