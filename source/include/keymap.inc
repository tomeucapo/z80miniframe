POS_CODE:
    .DB 01111111b
    .DB 10111111b
    .DB 11011111b
    .DB 11101111b
    .DB 11110111b
    .DB 11111011b
    .DB 11111101b
    .DB 11111110b 
    
; ASCII console map for the C64 matrix. Function, cursor, CTRL and C= keys
; without a single-byte ASCII equivalent are ignored (mapped to zero).
; CTRL and C= are not characters: they are detected as modifiers in
; keyboard.asm and, combined with keys 1-8, select the text colour.
KEYS_UPCASE:
    .DB  BKSP, CR, 0,   0,   0,   0,   0, 0
    .DB '#', 'W', 'A', '$', 'Z', 'S', 'E', 0
    .DB '%', 'R', 'D', '&', 'C', 'F', 'T', 'X'
    .DB 39, 'Y', 'G', '(', 'B', 'H', 'U', 'V'
    .DB ')', 'I', 'J', '0', 'M', 'K', 'O', 'N'
    .DB '+', 'P', 'L', '-', '>', '[', '@', '<'
    .DB '|', '*', ']',  CS,   0, '=', '~', '?'
    .DB '!',   0,   0, '"', ' ',   0, 'Q',  CTRLC

KEYS_LOWCASE:
    .DB  BKSP, CR, 0,   0,   0,   0,   0, 0
    .DB '3', 'w', 'a', '4', 'z', 's', 'e', 0
    .DB '5', 'r', 'd', '6', 'c', 'f', 't', 'x'
    .DB '7', 'y', 'g', '8', 'b', 'h', 'u', 'v'
    .DB '9', 'i', 'j', '0', 'm', 'k', 'o', 'n'
    .DB '+', 'p', 'l', '-', '.', ':', '@', ','
    .DB '|', '*', ';',  CS,   0, '=', '~', '/'
    .DB '1',   0,   0, '2', ' ',   0, 'q',  CTRLC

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
