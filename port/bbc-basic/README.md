# BBC BASIC (Z80) v3.00 en Z80MiniFrame — fase 1

Port del BBC BASIC de R.T. Russell (versión 3.00, 1987) en la
forma distribuida por J.B. Langston
([github.com/jblang/bbcbasic-z80](https://github.com/jblang/bbcbasic-z80),
commit `1bd95c9`, licencia zlib — ver `src/COPYING`), cargable
desde CompactFlash como un binario más. **No se toca la EPROM**:
el firmware y el BASIC actual quedan intactos.

El núcleo (`src/main.asm`, `exec.asm`, `eval.asm`, `fpp.asm`,
`ram.asm`, sin modificar salvo el origen de ensamblado) solo
necesitaba una nueva implementación de su interfaz de sistema
(OS*). Esa es `src/z80mf.asm`, que sustituye a `cpm.asm`
(CP/M BDOS) y `hardware.asm` (ANSI/VDP de RC2014) usando los
servicios del firmware: `RST $08`/`$10`/`$18` para consola y
`RST $20` (VDMODE, VDPLOT, VDLINE, VDSETCOL, FAT32 mount/dir/
load/save/delete) para el resto. Verificado por emulación
Z80 con los servicios simulados (arranque, PRINT, LOAD/RUN,
SAVE, `*DIR`, `*TYPE`, OPENIN/OPENOUT/BGET#/BPUT#/EXT#/PTR#,
MODE, TIME, `*BYE`); **pendiente de probar en hardware real**.

## Imágenes generadas

`port/bbc-basic/build.py` genera en `roms/`:

- `BBCBASIC_Z80MF.hex` — imagen runtime directa por UART:
  monitor `R`, enviar el HEX, ejecutar `G8300`.
- `BBCZ80.BIN` — imagen para CompactFlash codificada por
  páginas (sin bytes `$FF` ni transiciones de ≥6 bits en el
  bus PIO, como en los ports de Manic Miner / Jet Set Willy),
  más una página bootstrap que decodifica en RAM y salta a
  `$8300`. Uso: `F`, `L` con dirección `8300` y nombre
  `BBCZ80.BIN`, después `G<bootstrap>` (la dirección la
  imprime el build; en esta compilación es `GC100`). Desde
  BASIC: `BLOAD "BBCZ80.BIN",&H8300` + `CALL &HC100`.

## Mapa de memoria

| Zona | Uso |
|---|---|
| `$8300-$C0xx` | BBC BASIC (código + backend) |
| `$C400` (`PAGE`) | programa BASIC del usuario |
| `$DA00` (`HIMEM`) | caché de fichero del backend (8 KiB) |
| `$FA00-$FDFF` | buffers PLAY del firmware (no usados por BBC) |
| `$FE00-$FFFF` | buffer de sector FAT32 del firmware |

El backend solo *lee* globales del firmware (`PIT_TICKS`,
cursor, `FNAME/FSIZE/FPTR/FLEN/FDIRFOUND`); las direcciones se
inyectan en tiempo de build por probe sobre
`source/include/globals.inc`, así que siguen al mapa si este
se mueve. El espacio de programa inicial es `PAGE..HIMEM`
(~5,6 KiB): la caché de fichero de 8 KiB resta espacio hasta
que exista acceso streaming en el firmware (fase 2).

Ojo ABI: `RST $20` restaura AF/B/HL del llamante, así que el
carry/A de error de los servicios FAT32 **no llega** al
llamante. El backend detecta el resultado por
`FDIRFOUND`/`FSIZE`/`FLEN` (igual que hace `DKILL` en el BASIC
actual); en SAVE verifica además la entrada comprometida con
una sonda de carga de capacidad 0.

## Fase 1: qué funciona

- Consola teclado+serie (los vectores `RST $10/$18` ya unen
  ambas fuentes), prompt `>`, editor de línea simple
  (CR, BKSP/DEL, Ctrl-U; ESC aborta), `GET`/`INKEY(n)` con
  timeout por `PIT_TICKS`, pausa Ctrl-S y detección de ESC.
- `LOAD`/`SAVE`/`CHAIN`/`RUN` de programas tokenizados
  (`.BBC` por defecto), `*LOAD`/`*SAVE` con direcciones.
- Ficheros aleatorios `OPENIN`/`OPENOUT`/`OPENUP`, `BGET#`,
  `BPUT#`, `PTR#`, `EXT#`, `EOF#`, `CLOSE#` (nombres 8.3 en
  raíz FAT32, extensión `.BBC` por defecto; canal con caché
  compartida de 8 KiB, conmutación entre canales con guarda;
  ficheros mayores de 8 KiB dan "File too big").
- `*DIR`, `*TYPE`, `*ERA`/`*ERASE`, `*ESC`, `*OPT`, `*RESET`,
  `*BYE`/`*CPM` (vuelve al monitor). `*EXEC`/`*SPOOL`/
  `*DRIVE`/`*REN`: "Bad command".
- Texto y gráfico básico: `MODE 0-3` (mapeados a los modos
  de firmware 0/1/2/2), `COLOUR`, `GCOL`, `PLOT x,y` (sin
  argumento de operación, como el genérico de Langston),
  `DRAW`, `MOVE` (origen guardado, no aplicado aún), `CLG`,
  `CLS`, `TAB`/`POS`/`VPOS`. `TIME`/`TIME=` en centisegundos
  desde el tick del PIT.
- Stubs "Not implemented" (paridad con el genérico):
  `POINT(`, `SOUND`, `ENVELOPE`, `ADVAL(`, `TIME$`.

## Límites conocidos

- Sin probar en hardware real; el primer arranque en la
  placa puede descubrir detalles (lectura CF de ficheros
  `.BBC` con bytes `$FF` por el problema PIO ya conocido).
- `PLOT` no acepta el argumento de modo de BBC Micro;
  `VDU 25` y el resto del driver VDU no están implementados
  (los códigos de control pasan a la consola del firmware).
- `Z80FRAME` no tiene PIT: los timeouts finitos de
  `GET`/`INKEY` se degradan a espera infinita.

## Build

```sh
python3 port/bbc-basic/build.py   # necesita zmac en PATH
```

El build convierte las fuentes upstream (sintaxis
z88dk-z80asm, varios módulos) a una sola unidad zmac:
elimina `PUBLIC/EXTERN/SECTION`, mapea `DEFB/DEFW/DEFM/DEFS`,
renombra los locales que colisionan entre módulos
(`__main_*`, `__exec_*`…), y ensambla en `$8300` con la
alineación a página que `ram.asm` exige
(`ACCS`/`BUFFER`/`STAVAR`). Alcanzar el mismo resultado con
`z80asm` upstream sería equivalente; aquí se reutiliza la
toolchain que el firmware ya requiere.
