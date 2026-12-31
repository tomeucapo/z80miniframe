# Jet Set Willy (MSX) en Z80MiniFrame

Port del cartucho MSX de 16 KiB `roms/JET_SET_WILLY.rom` (Software Projects,
1985) para la Z80MiniFrame All-in-One (`Z80AIO`), con su propio `shim.asm` y
`build.py` independientes.

## Imágenes generadas

`build.py` genera dos artefactos equivalentes cargados en **`$8300-$CBFF`**
(`$4900` = 18 688 bytes contiguos, codificados por página con XOR para eliminar
todos los bytes `$FF` y todas las transiciones descendentes de ≥6 bits en el bus
PIO de la CompactFlash):

- `roms/JET_SET_WILLY_Z80MF.hex` — Intel HEX para cargar con `R` por UART.
- `roms/JSW.BIN` — binario directo para CompactFlash (`L` en el monitor o
  `BLOAD` en BASIC).

### Ejecución por UART (`R`)

1. En el monitor pulsar **`R`** y enviar `roms/JET_SET_WILLY_Z80MF.hex`.
2. Ejecutar **`G8300`**.
3. En la pantalla `Jet Set Willy`, pulsar **`SPACE`** (o `M`) para empezar.

### Grabación y carga en CompactFlash (`W` / `L`)

Para grabarlo desde el monitor tras subir el HEX con `R` (antes de `G8300`):

1. **`F`** *(monta el volumen FAT32)*
2. **`W`** → dirección **`8300`**, longitud **`4900`**, nombre **`JETSET.BIN`**
   *(también puedes copiar directamente `roms/JSW.BIN` a la raíz FAT32 de la CF desde un PC)*.

Para cargarlo y arrancarlo desde la CF en cualquier encendido:

1. **`F`**
2. **`L`** → dirección **`8300`**, nombre **`JETSET.BIN`**
3. **`G8300`**

*(O desde BASIC en frío: `BLOAD "JETSET.BIN",&H8300` seguido de `CALL &H8300`).*

## Mapa de memoria y reubicación

En Z80MiniFrame el mapa físico es:

- `$0000-$7FFF`: 32 KiB de EPROM (firmware y BASIC, solo lectura).
- `$8000-$FFFF`: 32 KiB de RAM (`R` acepta `$81F3-$FDFF`, y `CVT83` en `W`/`L`
  usa `TMPBFR1..TMPBFR4` en `$827D-$8283`, por lo que el *staging* empieza en
  **`$8300`**, por encima de todo el *workspace* del firmware y BASIC).

El cartucho MSX original está ensamblado para `$4000-$7FFF` y usa `$C000-$CFFF`
como área de variables y *blitter* (`$C141`), `$D000-$DFFF` como buffer de fondo
(4 KiB) y `$E000-$EFFF` como buffer de fotograma (4 KiB):

1. `build.py` reubica todas las referencias internas de `$4000-$7FFF` a
   **`$8000-$BFFF`** (`+$4000`): 138 `CALL`/`JP`, 15 punteros inmediatos de 16
   bits, 2 cargas de página (`$69/$6A` → `$A9/$AA`) y 107 páginas de sprites de
   guardianes (`$6A..$7F` → `$AA..$BF`).
2. La imagen de carga contigua en `$8300-$CBFF` contiene:
   - `$8300-$83FF`: *bootstrap* + tabla de 72 claves XOR por página (decodifica
     `$8400-$CBFF`, copia `$C400-$CBFF` a `$F000-$F7FF` y salta a `LOADER`).
   - `$8400-$C3FF`: cartucho reubicado de 16 KiB (`LOADER` lo copia a
     `$8000-$BFFF` y salta a `$8004`).
   - `$C400-$C7FF`: `LOADER` + *shims* BIOS (`$F000-$F339` en ejecución).
   - `$C800-$CBFF`: fuente ASCII 8×8 `CHARSET88` (`$F400-$F7FF` en ejecución).
3. La pila en ejecución queda en `$F800-$FA00` y las variables espejo MSX
   (`GRPCOL`, `GRPCGP`, `SCRMOD`, `GRPACX`, `GRPACY`) en
   `$F3C9/$F3CB/$FCAF/$FCB7/$FCB9`.

## Adaptación de puertos y BIOS (`shim.asm`)

- **Vídeo TMS9918A (`$4E` datos / `$4F` control):** parcheo de `LD A,($0007)` en
  `$40AD` → `LD A,$4E ; NOP` y reemplazo de `CHGMOD`, `WRTVDP`, `SETWRT`,
  `WRTVRM`, `FILVRM`, `CLRSPR` y `GRPPRT`.
- **Sonido AY-3-8910 (`$60` selección/lectura / `$61` escritura) y teclado C64:**
  `WRTPSG` y `GICINI` preservan `AF/BC/DE/HL`, fuerzan en `R7` `bit 6 = 1`
  (Puerto A salida de columnas) y `bit 7 = 0` (Puerto B entrada de filas) e
  ignoran escrituras a `R14/R15`.
- **Joystick Atari opcional (`$E0`):** sondeado en el arranque (`$1F` en reposo).

## Controles

| Acción | Teclado C64 (PSG) | Joystick Atari (`$E0`, opcional) |
|---|---|---|
| Izquierda | `O`, `Q`, `A`, `Z` o `SHIFT` + `CRSR →` | Izquierda |
| Derecha | `P`, `W`, `D`, `X` o `CRSR →` | Derecha |
| Saltar / Empezar | `SPACE` o `M` | Botón de disparo |
| Silenciar música | `RETURN` | — |
| Reactivar música | `F1` o `RUN/STOP` | — |

## Recompilación

```sh
python3 port/jet-set-willy/build.py   # requiere zmac en PATH
```
