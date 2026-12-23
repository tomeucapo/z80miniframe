;;
;; joystick.inc
;; Atari-style joystick port (74LS244 buffer on the Z80 data bus).
;;
;; The 74138 decodes A5-A7, so the buffer is enabled for $E0-$FF.
;; JP4 must be in position 1-2 (/MREQ to the 74138 enable): position
;; 2-3 feeds NOT A8 instead and breaks I/O decoding whenever A8 = 1.
;; All five joystick lines are pulled up and closed to ground when
;; active: a bit is 0 when the direction/fire is pressed.
;;
;; D0 = up, D1 = down, D2 = left, D3 = right, D4 = fire.
;; D5-D7 are hardwired to ground at the buffer inputs and read as 0.

JOY_PORT        .EQU    $E0             ; Any address $E0-$FF selects the port

JOY_UP          .EQU    00000001b       ; D0, active low
JOY_DOWN        .EQU    00000010b       ; D1, active low
JOY_LEFT        .EQU    00000100b       ; D2, active low
JOY_RIGHT       .EQU    00001000b       ; D3, active low
JOY_FIRE        .EQU    00010000b       ; D4, active low

;; Direction codes returned by JOY_GETDIR (MSX GTSTCK compatible).

JOY_CENTER      .EQU    0
JOY_UPRIGHT     .EQU    2
JOY_RIGHTDIR    .EQU    3
JOY_DOWNRIGHT   .EQU    4
JOY_DOWNDIR     .EQU    5
JOY_DOWNLEFT    .EQU    6
JOY_LEFTDIR     .EQU    7
JOY_UPLEFT      .EQU    8
