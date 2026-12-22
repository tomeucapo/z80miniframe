MONMAIN          .EQU        0

VDSETCOL         .EQU        10
VDSETPOS         .EQU        12
VDMODE           .EQU        13
VDPOKE           .EQU        14
VDPEEK           .EQU        15
VDCURSOR         .EQU        16
VDPLOT           .EQU        17
VDLINE           .EQU        18
VDCIRCLE         .EQU        19

KBWAITKEY        .EQU        30                ; In: DE = timeout in PIT ticks (0 = forever). Out: B = char, or 0 on timeout
F32DIRSVC        .EQU        31
JOYREAD          .EQU        32                ; Out: B = direction code (0-8), A = 1 if fire pressed, else 0
PSGSND           .EQU        33                ; In: DE = AY period (1-4095), HL = duration in PIT ticks (0 = sound off)
