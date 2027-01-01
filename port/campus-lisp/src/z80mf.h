/* Z80MiniFrame glue for Campus LISP (see ../README.md).
 *
 * The firmware resident in ROM exposes a stable console ABI through the
 * RST vectors in source/main.asm:
 *   RST $08  CON_PUTC     A = char to print (VDP + serial)
 *   RST $10  CON_GETCHAR  A = char read (keyboard + serial, blocking)
 *   RST $18  CON_CKINCHAR A = nonzero if a char is waiting
 *   RST $20  SVC_ROUTINE  B = service id (0 = monitor main)
 * Input relies on the firmware IM2 interrupt handlers (UART RX buffer in
 * RAM $8000, keyboard scan) staying alive, so Campus LISP is loaded at
 * $9000 or above and never touches interrupt mode.
 */
#ifndef Z80MF_H
#define Z80MF_H

/* Print one char through RST $08 (no CR/LF expansion). */
void z80mf_out_char(int c);
/* Blocking read through RST $10. */
int z80mf_raw_getchar(void);
/* Nonzero if RST $18 reports a char waiting. */
int z80mf_char_ready(void);
/* Return to the monitor via the RST $20 dispatcher (service 0).
 * Does not return. */
void z80mf_quit(void);

/* Console replacements implemented in z80mf_console.c. gets() is not
 * declared by SDCC's stdio.h, and clisp.c's Z80 reader reads lines
 * with it (echo included, see z80mf_console.c). */
int getchar(void);
int putchar(int c);
char *gets(char *s);

#endif
