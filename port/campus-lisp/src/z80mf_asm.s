; Z80MiniFrame firmware ABI stubs for Campus LISP (SDCC/sdasz80 syntax).
; SDCC passes the first int argument on the stack: at entry SP points to
; the return address, the argument low byte is at (SP+2). int returns
; come back in HL.
        .module z80mf_asm
        .area _CODE
_z80mf_out_char::
        ld hl, #0
        add hl, sp
        inc hl
        inc hl
        ld a, (hl)
        rst 8
        ret
_z80mf_raw_getchar::
        rst 0x10
        ld l, a
        ld h, #0
        ret
_z80mf_char_ready::
        rst 0x18
        ld l, a
        ld h, #0
        ret
_z80mf_quit::
        ld b, #0
        rst 0x20
        halt
