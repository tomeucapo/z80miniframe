/* Console replacements for Campus LISP on Z80MiniFrame.
 *
 * clisp.c (Z80 path) reads lines with gets() and writes with printf().
 * The embedded SDCC library has no console target, so this file provides
 * getchar/gets/putchar/printf on top of the firmware RST ABI
 * (see z80mf.h). Only %c, %s, %d and %ld are used by clisp.c.
 *
 * Built only for the target (Z80MF). On the host, clisp.c uses libc.
 * The LARGEMEM/SHORT configuration is assumed: under -DSHORT a Lisp
 * "long" is a 16-bit int, and %ld arguments arrive as int.
 */
#include <stdio.h>
#include <stdarg.h>
#include "z80mf.h"

static int pushback = -1;

int getchar(void)
{
    if (pushback >= 0) {
        int c = pushback;
        pushback = -1;
        return c;
    }
    return z80mf_raw_getchar();
}

int putchar(int c)
{
    c &= 0xFF;
    if (c == '\n')
        z80mf_out_char('\r');
    z80mf_out_char(c);
    return c;
}

/* Line read with echo. clisp.c calls this with buf[180] and rejects
 * empty lines, so CR (keyboard) and LF (serial) both terminate, a CRLF
 * pair is consumed as one terminator, and input past 160 chars is
 * refused with a beep. Backspace erases one char on both outputs
 * (the VDP console handles BKSP, see VDP_PUTCHAR). */
char *gets(char *s)
{
    int len = 0;
    for (;;) {
        int c = getchar();
        if (c == '\r' || c == '\n') {
            if (c == '\r' && z80mf_char_ready()) {
                int c2 = getchar();
                if (c2 != '\n')
                    pushback = c2;
            }
            putchar('\n');
            break;
        }
        if (c == 8 || c == 127) {
            if (len > 0) {
                len--;
                s[len] = 0;
                putchar(8);
                putchar(' ');
                putchar(8);
            }
            continue;
        }
        if (c < 0x20 || c > 0x7E)
            continue;
        if (len >= 160) {
            putchar(7);
            continue;
        }
        s[len++] = (char)c;
        s[len] = 0;
        putchar(c);
    }
    s[len] = 0;
    return s;
}

static int print_long(long v)
{
    char tmp[12];
    int i = 0, n = 0;
    unsigned long u;
    if (v < 0) {
        putchar('-');
        n++;
        u = (unsigned long)(-(v + 1)) + 1;
    } else {
        u = (unsigned long)v;
    }
    if (u == 0) {
        tmp[i++] = '0';
    } else {
        while (u) {
            tmp[i++] = (char)('0' + (u % 10));
            u /= 10;
        }
    }
    while (i > 0) {
        putchar(tmp[--i]);
        n++;
    }
    return n;
}

int printf(const char *fmt, ...)
{
    va_list ap;
    int n = 0;
    va_start(ap, fmt);
    while (*fmt) {
        if (*fmt != '%') {
            putchar((unsigned char)*fmt++);
            n++;
            continue;
        }
        fmt++;
        if (*fmt == 'l') {
            long v;
            fmt++;
#ifdef SHORT
            v = (long)va_arg(ap, int);
#else
            v = va_arg(ap, long);
#endif
            n += print_long(v);
        } else if (*fmt == 'd' || *fmt == 'i') {
            n += print_long((long)va_arg(ap, int));
        } else if (*fmt == 'c') {
            putchar(va_arg(ap, int));
            n++;
        } else if (*fmt == 's') {
            char *s = va_arg(ap, char *);
            while (*s) {
                putchar((unsigned char)*s++);
                n++;
            }
        } else if (*fmt == '%') {
            putchar('%');
            n++;
        } else {
            putchar('%');
            n++;
            if (*fmt) {
                putchar((unsigned char)*fmt);
                n++;
            }
        }
        if (*fmt)
            fmt++;
    }
    va_end(ap);
    return n;
}
