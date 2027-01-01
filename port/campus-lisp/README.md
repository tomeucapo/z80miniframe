# Campus LISP en Z80MiniFrame

Port de [Campus LISP](https://github.com/z88dk/z88dk/tree/master/examples/clisp)
(Lemon version de Hirotsugu Kakugawa, variante z88dk de Stefano Bodrato,
GPL-2, ver `COPYING.txt`) para la Z80MiniFrame All-in-One.

Es un binario que se carga en RAM desde el monitor, como los ports de
juegos de `port/`: no ocupa EPROM y no hay que regrabar el firmware.
El EPROM actual ya llega hasta `$7E1C` de los 32K.

## Estado

Primer hito: compila y enlaza. El REPL no está probado todavía en
hardware/emulador (verificación hecha: build en host con la misma
fuente parcheada y revisión del mapa/asm generado).

- `src/clisp.c` — fuente upstream vendorizada con tres parches mínimos
  marcados `Z80MF`: inclusión de `z80mf.h`, `gchar()` usa la rama Z80
  también con SDCC, y `(quit)` vuelve al monitor.
- `src/z80mf_console.c` + `src/z80mf_asm.s` — consola sobre la ABI RST
  del firmware (`RST $08` print, `RST $10` read, `RST $18` ready,
  `RST $20` servicios): `getchar`/`gets` con eco, `putchar` y un
  `printf` mínimo (`%c %s %d %ld`, todo lo que usa Campus LISP).
- `src/crt0.s` — arranque propio: copia los datos inicializados,
  cero el resto de la RAM de datos, pila en `$FA00`, mantiene el modo
  IM2 del firmware (los IRQ de UART/teclado alimentan la entrada por
  `RST $10`, por eso la imagen va en `$9000+`, sin tocar los globales
  del firmware en `$8000-$81F2`).

Configuración de memoria (`-DSHORT -DLARGEMEM=1200`): átomos de 16 bits,
1200 cons, 180 símbolos, pila Lisp de 133. Ojo: con `SHORT` el rango
numérico válido es −2047…2048.

Mapa resultante: código `$9000-$BC68`, datos `$BC69-$DB40`, imagen
cargada hasta `$DE94` (DATA + copia de inicialización), pila desde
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

- Probar en hardware o emulador: `-DSHORT` está marcado upstream como
  "untested" y SDCC avisó de comparaciones degeneradas (`< 0` sobre
  tipos de 16 bits / `char`), a revisar si algo se comporta raro.
- `(load ...)` con ficheros: requiere la opción `FILES` upstream; en
  esta placa sería leer el `.l` de la raíz FAT32 con el servicio
  `F32LOAD` del firmware (nombres 8.3) en vez de stdio de CP/M.
- `library.l`, `hanoi.l`, `eliza.l` están en esta carpeta como tests
  para cuando exista `load`.
- Variante z88dk (`zcc +z80`) equivalente a esta de SDCC, con CRT de
  z88dk en vez del crt0 propio.
