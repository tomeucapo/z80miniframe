; Minimal SDCC crt0 for Campus LISP on Z80MiniFrame.
; Loaded in RAM at $9000 (see link script in the Makefile).
;
; SDCC Z80 memory model: initialized variables live at runtime in the
; _INITIALIZED area, but their initial values travel in the load image
; in the _INITIALIZER area (the HEX/BIN has no bytes at the runtime
; addresses). So: copy _INITIALIZER -> _INITIALIZED, zero _DATA (all
; uninitialized globals; there is no _BSS area), set the stack below
; the PLAY reserve at $FA00, keep the firmware IM2 setup (UART/keyboard
; IRQs feed the RST $10 console input) and call _main. On return, hand
; control back to the monitor (RST $20, service 0).
        .module startup
        .globl _main
        .globl s__INITIALIZER
        .globl l__INITIALIZER
        .globl s__INITIALIZED
        .globl s__DATA
        .globl l__DATA
        .area _CODE
__start::
        ld sp, #0xFA00
        ld hl, #s__INITIALIZER
        ld de, #s__INITIALIZED
        ld bc, #l__INITIALIZER
        ldir
        ld hl, #s__DATA
        ld bc, #l__DATA
        ld a, b
        or c
        jr z, start2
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
