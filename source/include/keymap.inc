POS_CODE:
    .DB 01111111b
    .DB 10111111b
    .DB 11011111b
    .DB 11101111b
    .DB 11110111b
    .DB 11111011b
    .DB 11111101b
    .DB 11111110b 
    
; ASCII console map for the C64 matrix. The four function keys in the
; first row (PA0/PB3-PB6) map to FN_F7/FN_F1/FN_F3/FN_F5 unshifted and
; to FN_F8/FN_F2/FN_F4/FN_F6 with SHIFT (see globals.inc). The two
; CRSR keys (PA0/PB2 and PA0/PB7, the rest of the first row below) map
; to CUR_RT/CUR_DN unshifted and to CUR_LF/CUR_UP with SHIFT, as on the
; C64; VDP_PUTCHAR moves the text cursor on those codes (see globals.inc
; for why they are not the PETSCII cursor codes). With C= held the
; CBMGRAPHICS map below wins over SHIFT, as it already did for letters,
; so SHIFT+C=+CRSR still gives right/down.
; CTRL and C= are not characters: they are detected as modifiers in
; keyboard.asm and, combined with keys 1-8, select the text colour.
KEYS_UPCASE:
    .DB  BKSP, CR, CUR_LF, FN_F8, FN_F2, FN_F4, FN_F6, CUR_UP
    .DB '#', 'W', 'A', '$', 'Z', 'S', 'E', 0
    .DB '%', 'R', 'D', '&', 'C', 'F', 'T', 'X'
    .DB 39, 'Y', 'G', '(', 'B', 'H', 'U', 'V'
    .DB ')', 'I', 'J', '0', 'M', 'K', 'O', 'N'
    .DB '+', 'P', 'L', '-', '>', '[', '@', '<'
    .DB '|', '*', ']',  CS,   0, '=', '~', '?'
    .DB '!',   0,   0, '"', ' ',   0, 'Q',  CTRLC

KEYS_LOWCASE:
    .DB  BKSP, CR, CUR_RT, FN_F7, FN_F1, FN_F3, FN_F5, CUR_DN
    .DB '3', 'w', 'a', '4', 'z', 's', 'e', 0
    .DB '5', 'r', 'd', '6', 'c', 'f', 't', 'x'
    .DB '7', 'y', 'g', '8', 'b', 'h', 'u', 'v'
    .DB '9', 'i', 'j', '0', 'm', 'k', 'o', 'n'
    .DB '+', 'p', 'l', '-', '.', ':', '@', ','
    .DB '|', '*', ';',  CS,   0, '=', '~', '/'
    .DB '1',   0,   0, '2', ' ',   0, 'q',  CTRLC

; C= (Commodore) + alphabetic key: left-side PETSCII graphic of the C64
; keycap, mapped to the closest glyph in the built-in charset. Same layout
; as KEYS_LOWCASE except the A-Z entries. Corners/tees use the centre-line
; semigraphics 17-27; blocks/quadrants use 192-223. PETSCII eighth/quarter
; bars that have no exact width here use the nearest available width
; (192/195, 198/201, 220-223), see keyboard.asm KB_SCANKEYS.
KEYS_CBMGRAPHICS:
    .DB  BKSP, CR, CUR_RT, FN_F7, FN_F1, FN_F3, FN_F5, CUR_DN
    .DB '3',  19,  24,  '4', 26,  25,  18, 0
    .DB '5',  17, 212,  '6', 213, 214, 195, 27
    .DB '7', 195, 198,  '8', 193, 198, 223, 211
    .DB '9', 220, 221,  '0', 201, 221, 220, 201
    .DB '+', 192, 222,  '-', '.', ':', '@', ','
    .DB '|', '*', ';',  CS,   0, '=', '~', '/'
    .DB '1',   0,   0, '2', ' ',   0,  20,  CTRLC

; Text colour tables for CTRL+1..8 and C=+1..8 (global foreground colour,
; TMS9918 colour codes). The TMS9918 palette differs from the C64 palette,
; so some colours are approximations (there is no exact orange, brown or
; three-step grey scale in the TMS9918 palette):
;   CTRL: blk wht red cyn pur grn blu yel
;   C=  : orange(approx. dark yellow) brown lt.red grey1 grey2 lt.green
;         lt.blue lt.grey
KB_COLORS_CTRL:
    .DB 1, 15, 6, 7, 13, 2, 4, 11
KB_COLORS_CBM:
    .DB 10, 6, 9, 1, 14, 3, 5, 15

; Digit characters produced by the upcase map (SHIFT+1..8), in key order,
; so colour-key detection also works if SHIFT is held at the same time.
KB_SHIFTED_DIGITS:
    .DB '!', '"', '#', '$', '%', '&', 39, '('
