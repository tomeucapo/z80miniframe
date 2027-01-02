;;
;; svcroutine.inc
;; This a service firmware routine dispacher
;;
;; Tomeu Capó 2022
;;
;; Code and computer schematics are released under
;; the therms of the GNU GPL License 3.0 and in the form of "as is", without no
;; kind of warranty: you can use them at your own risk.
;; You are free to use them for any non-commercial use: you are only asked to
;; maintain the copyright notices, include this advice and the note to the 
;; attribution of the original version to Tomeu Capó, if you intend to
;; redistribuite them.
;;

include "svcroutine.inc"

                extern MON_MAIN
                extern VDP_INIT, VDP_LOCATE, VDP_SETCOLOR, VDP_WRITE_VIDEO_LOC, VDP_READ_VIDEO_LOC, VDP_PLOT
                extern VDP_CURSOR, VDP_LINE, VDP_CIRCLE, KB_READKEY, KB_WAITKEY_TMO
                extern F32DIR, F32LOAD, F32LVRAM, F32SAVE, F32DEL, F32MNT, CF_INIT
                extern JOY_GETDIR, JOY_TRIGGER, PSG_TONE
                ifdef Z80AIO
                extern PLY_ARM, PLY_STOP
                endif

;;
;; Main RST 20 firmware service routine dispacher
;;
SVC_ROUTINE::
                EX      AF, AF'

                ;; Monitor 

                LD      A, B
                CP      MONMAIN             
                JR      Z, _MONITOR

                ;; VDP Commands

                CP      VDSETCOL
                JR      Z, _VDP_SETCOLOR
                CP      VDSETPOS
                JR      Z, _VDP_SETPOS
                CP      VDMODE
                JR      Z, _VDP_MODE
                CP      VDPOKE
                JR      Z, _VDP_WRITE_VIDEO_LOC
                CP      VDPEEK
                JR      Z, _VDP_READ_VIDEO_LOC
                CP      VDCURSOR
                JR      Z, _VDP_CURSOR          
                CP      VDPLOT
                JR      Z, _VDP_PLOT  
                CP      VDLINE
                JR      Z, _VDP_LINE
                CP      VDCIRCLE
                JP      Z, _VDP_CIRCLE      ; JP (was JR): chain grew with F32VRAMSVC below

                ;; Keyboard control

                CP      KBWAITKEY
                JP      Z, _KB_WAITFORKEY   ; JP (was JR): chain grew with F32VRAMSVC below
                CP      F32DIRSVC
                JP      Z, _F32_DIR
                CP      F32LOADSVC
                JP      Z, _F32_LOAD
                CP      F32SAVESVC
                JP      Z, _F32_SAVE
                CP      F32DELSVC
                JP      Z, _F32_DEL
                CP      F32MOUNTSVC
                JP      Z, _F32_MOUNT
                CP      CFINITSVC
                JP      Z, _CF_INIT
                CP      PSGSND
                JP      Z, _PSG_TONE
                ifdef Z80AIO
                CP      PLAYARM
                JP      Z, _PLAY_ARM
                CP      PLAYSTOP
                JP      Z, _PLAY_STOP
                endif

                CP      F32VRAMSVC
                JP      Z, _F32_VRAM
                CP      JOYREAD
                JP      Z, _JOY_READ

                EX      AF, AF'
                JP      END20

_MONITOR:       EX      AF, AF'
                CALL    MON_MAIN
                JP      END20

_VDP_SETCOLOR:  EX      AF, AF'
                CALL    VDP_SETCOLOR
                JP      END20
_VDP_SETPOS:    EX      AF, AF'
                CALL    VDP_LOCATE
                JP      END20

_VDP_MODE:      EX      AF, AF'
                LD      E, A            
                CALL    VDP_INIT
                JP      END20

_VDP_WRITE_VIDEO_LOC:
                EX      AF, AF'
                CALL    VDP_WRITE_VIDEO_LOC
                JP      END20

_VDP_READ_VIDEO_LOC:
                EX      AF, AF'
                CALL    VDP_READ_VIDEO_LOC
                LD      B, A
                JP      END20
_VDP_CURSOR:    EX      AF, AF'
                CALL    VDP_CURSOR
                JP      END20
_VDP_PLOT:      EX      AF, AF'
                CALL    VDP_PLOT
                JP      END20
_VDP_LINE:      EX      AF, AF'
                CALL    VDP_LINE
                JP      END20
_VDP_CIRCLE:    EX      AF, AF'
                CALL    VDP_CIRCLE
                JP      END20

_KB_WAITFORKEY:
                EX      AF, AF'
                ;; DE = timeout in PIT ticks (0 = wait forever); A = char, or 0 on timeout
                CALL    KB_WAITKEY_TMO
                LD      B, A
                JP      END20

_F32_DIR:
                EX      AF, AF'
                CALL    F32DIR
                EX      AF, AF'
                JP      END20

_F32_LOAD:
                EX      AF, AF'
                CALL    F32LOAD
                EX      AF, AF'
                JP      END20

_F32_SAVE:
                EX      AF, AF'
                CALL    F32SAVE
                EX      AF, AF'
                JP      END20

_F32_VRAM:
                EX      AF, AF'
                CALL    F32LVRAM
                EX      AF, AF'
                JP      END20

_F32_DEL:
                EX      AF, AF'
                CALL    F32DEL
                EX      AF, AF'
                JP      END20

_JOY_READ:
                EX      AF, AF'
                CALL    JOY_GETDIR      ; A = direction code
                LD      B,A
                CALL    JOY_TRIGGER     ; A = 1 if fire pressed
                JP      END20

_PSG_TONE:
                EX      AF, AF'
                CALL    PSG_TONE        ; DE = period, HL = ticks (0 = off)
                JP      END20

                ifdef Z80AIO
_PLAY_ARM:
                EX      AF, AF'
                CALL    PLY_ARM    ; HL = mask of channels to (re)start
                JP      END20

_PLAY_STOP:
                EX      AF, AF'
                CALL    PLY_STOP   ; HL = mask of channels to stop
                JP      END20
                endif

_F32_MOUNT:
                EX      AF, AF'
                CALL    CF_INIT
                JR      C, _F32_MOUNT_DONE
                CALL    F32MNT
_F32_MOUNT_DONE:
                EX      AF, AF'
                JP      END20

_CF_INIT:
                EX      AF, AF'
                CALL    CF_INIT
                EX      AF, AF'
                JP      END20

END20:          RET
