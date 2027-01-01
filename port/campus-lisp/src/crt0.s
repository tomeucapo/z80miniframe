; Minimal SDCC crt0 for Campus LISP on Z80MiniFrame.
; Loaded in RAM at $9000 (see link script in the Makefile): copies the
; initialized data image over _DATA, zeroes the rest of _DATA, sets the
; stack below the PLAY reserve at $FA00, keeps the firmware IM2 setup
; (UART/keyboard IRQs feed the RST $10 console input) and calls _main.
; On return, hands control back to the monitor (RST $20, service 0).
        .module startup
        .globl _main
        .globl s__INITIALIZED
        .globl l__INITIALIZED
        .globl s__DATA
        .globl l__DATA
        .area _CODE
__start::
        ld sp, #0xFA00
        ld hl, #s__INITIALIZED
        ld de, #s__DATA
        ld bc, #l__INITIALIZED
        ldir
        ld hl, #s__DATA
        ld bc, #l__INITIALIZED
        add hl, bc
        ex de, hl
        ld hl, #s__DATA
        ld bc, #l__DATA
        add hl, bc
        xor a
        sbc hl, de
        ld b, h
        ld c, l
        ld a, b
        or c
        jr z, start2
        ld h, d
        ld l, e
        ld d, h
        ld e, l
        inc de
        ld (hl), #0
        dec bc
        ldir
start2:
        ei
        call _main
        ld b, #0
        rst 0x20
        halt
