# Campus LISP en Z80MiniFrame

Port de [Campus LISP](https://github.com/z88dk/z88dk/tree/master/examples/clisp)
(Lemon version de Hirotsugu Kakugawa, variante z88dk de Stefano Bodrato,
GPL-2, ver `COPYING.txt`) para la Z80MiniFrame All-in-One.

Es un binario que se carga en RAM desde el monitor, como los ports de
juegos de `port/`: no ocupa EPROM y no hay que regrabar el firmware.
El EPROM actual ya llega hasta `$7E1C` de los 32K.

## Estado

Funciona en hardware (probado 2027-01-02 por teclado y por serie):
`(+ 2 2)` → `4`, `(car '(1 2 3 4))` → `1`, `(cdr '(1 2 3 4))` →
`(2 3 4)`, `(1 2 3)` → `ERROR. ILLEGAL FUNCTION CALL: (1 2 3)` limpio.
También verificado en host (gcc) y en el emulador `sz80` de ucsim.

Ojo, fallo dependiente del layout ya visto en HW: un build anterior
(20.027 bytes) compilaba idéntico en lógica pero en la placa los
resultados salían como `cond`/en blanco, mientras que el actual
(20.124 bytes, md5 `1da08ed4443e6d65e99d2e8471f3b4e1`) va bien; el
build de diagnóstico (`make diag`, vuelca `;s=`/`;v=`) también iba
bien. Sospecha: lectura de un local sin inicializar cuyo residuo de
pila en HW (interrupciones IM2 + rutinas del firmware) depende de
las direcciones. Cada cambio de layout/código debe re-probarse en
hardware, no solo en emulador.

- `src/clisp.c` — fuente upstream vendorizada con tres parches mínimos
  marcados `Z80MF`: inclusión de `z80mf.h`, `gchar()` usa la rama Z80
  también con SDCC, y `(quit)` vuelve al monitor.
- `src/z80mf_console.c` + `src/z80mf_asm.s` — consola sobre la ABI RST
  del firmware (`RST $08` print, `RST $10` read, `RST $18` ready,
  `RST $20` servicios): `getchar`/`gets` con eco, `putchar` y un
  `printf` mínimo (`%c %s %d %ld`, todo lo que usa Campus LISP) que
  recorre la pila a mano — las macros `va_arg` de SDCC 3.8 cargan el
  puntero de `%s` de slots equivocados. El build usa
  `--fsigned-char`: Campus asume `char` con signo (sccz80/host) y
  SDCC en Z80 lo tiene unsigned por defecto, lo que rompía el
  `-1` de `err_msg` (se imprimía `nil` tras cada error).
- `src/crt0.s` — arranque propio: copia `_INITIALIZER` sobre
  `_INITIALIZED` (el BIN no trae bytes en las direcciones runtime de
  las variables inicializadas; sin esta copia `funcs[]` sale como
  basura y `init()` aborta con "Function install error"), cero
  `_DATA`, pila en `$FA00`, mantiene el modo
  IM2 del firmware (los IRQ de UART/teclado alimentan la entrada por
  `RST $10`, por eso la imagen va en `$9000+`, sin tocar los globales
  del firmware en `$8000-$81F2`).

Configuración de memoria (`-DSHORT -DLARGEMEM=1200`): átomos de 16 bits,
1200 cons, 180 símbolos, pila Lisp de 133. Ojo: con `SHORT` el rango
numérico válido es −2047…2048.

Mapa resultante: código `$9000-$BC6F`, datos `$BC70-$DB47`, imagen
cargada hasta `$DE9B` (DATA + copia de inicialización), pila desde
`$FA00` hacia abajo. Entrada: `$9000` (`__start` en el mapa).

## Build

Necesita SDCC con backend Z80 (`apt install sdcc` en Debian/Ubuntu);
en esta máquina solo se ha usado el paquete extraído en local.

```sh
make -C port/campus-lisp          # build/campus.ihx + campus.bin
make -C port/campus-lisp host     # REPL en el host, para probar la fuente
printf '(+ 1 2)\n(quit)\n' | port/campus-lisp/build/clisp_host
```

## Uso en la máquina

1. Con el monitor en marcha, cargar `build/campus.ihx` con `R` (HEX por
   UART), o `build/campus.bin` desde CF con el comando de carga binaria
   a `$9000`.
2. Ejecutar `G9000`. Al salir con `(quit)` se vuelve al monitor.

La entrada de línea acepta CR o LF, eco con borrado (BKSP), y el
formfeed inicial (`%c` con 12) limpia la pantalla VDP. Las letras se
leen por `CON_GETCHAR`; en modo `FORCE_LOWER` la rama Z80 pasa la
entrada a minúsculas, como en los targets pequeños upstream.

## Pendiente

- `-DSHORT` está marcado upstream como "untested"; SDCC avisó de
  comparaciones degeneradas (`< 0` sobre tipos de 16 bits), a revisar
  si algo se comporta raro en programas más grandes (recursión
  profunda, GC con muchos cons).
- `(load ...)` con ficheros: requiere la opción `FILES` upstream; en
  esta placa sería leer el `.l` de la raíz FAT32 con el servicio
  `F32LOAD` del firmware (nombres 8.3) en vez de stdio de CP/M.
- `library.l`, `hanoi.l`, `eliza.l` están en esta carpeta como tests
  para cuando exista `load`.
- Variante z88dk (`zcc +z80`) equivalente a esta de SDCC, con CRT de
  z88dk en vez del crt0 propio.
