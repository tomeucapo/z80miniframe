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
F32LOADSVC       .EQU        34                ; FAT32 load file (globals FNAME/FPTR/FLEN); carry + A=error on failure
F32SAVESVC       .EQU        35                ; FAT32 save file (globals FNAME/FPTR/FLEN); carry + A=error on failure
F32DELSVC        .EQU        36                ; FAT32 delete file (globals FNAME); FDIRFOUND=2 on success (RST $20 restores AF, so BASIC checks FDIRFOUND)
F32MOUNTSVC      .EQU        37                ; Initialize CF and mount FAT32; carry + A=error on failure
CFINITSVC        .EQU        38                ; Initialize CompactFlash; carry + A=error on failure
PLAYARM          .EQU        39                ; In: HL = channel mask (bit n = channel n+1) to (re)start from PLYBUF1..3 copies
PLAYSTOP         .EQU        40                ; In: HL = channel mask (bit n = channel n+1) to stop (volume 0, inactive)
F32VRAMSVC       .EQU        41                ; FAT32 load Graphic-2 bitmap to VRAM (FNAME; FLEN>=12288); FDIRFOUND=2 on success (RST $20 restores AF)
