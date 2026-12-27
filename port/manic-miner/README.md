# Manic Miner (MSX) en Z80MiniFrame

Port del Manic Miner MSX (Software Projects, 1984; versión MSX de Cameron Else, según el texto del juego) para la Z80MiniFrame All-in-One (Z80AIO).

## Imágenes generadas

`build.py` genera dos artefactos:

- `roms/MANIC_MINER_Z80MF.hex` — imagen runtime directa para cargar con el monitor por UART:
  1. Arrancar la máquina, en el monitor pulsar `R` y enviar el fichero HEX.
  2. Cuando termine, ejecutar `G8564` (el `build.py` imprime la dirección del loader; puede variar si se recompila el shim).

- `roms/MANIC_Z80MF.BIN` — imagen codificada para CompactFlash:
  1. Copiarla a la raíz FAT32 de la CF como `MANIC.BIN`, sustituyendo el binario raw anterior.
  2. En el monitor: `F`, después `L` con dirección `8300` y nombre `MANIC.BIN`.
  3. Ejecutar `GEE00` (el bootstrap decodifica la imagen en RAM y salta al loader `$8564`).

  Desde BASIC también funciona con `BLOAD "MANIC.BIN",&H8300` seguido de `CALL &HEE00`.

No hay que regrabar la EPROM: el juego se ejecuta desde RAM encima del firmware actual.

## Qué son MINER1/MINER2

Son volcados de RAM de un MSX *después* de haber ejecutado el juego: cada fichero empieza con un pequeño stub del programa de volcado (en MINER1: `DISSCR` + subir patrones a VRAM; en MINER2: rellenar de `RET` la tabla de `$FD9A`, `ENASCR`, copiar la fuente de VRAM a `$DAC0`, `INIT32` y saltar a `$98FD`), seguido de los bytes del juego ya modificados en ejecución (~149 bytes difieren de la imagen de carga, por automodificación/datos en vivo).

La imagen limpia de carga (bloque único `BLOAD`, como en la cinta) es:

- Carga: `$8980`, fin: `$EDFF`, ejecución: `$98FB` (25728 bytes)
- El loader BASIC original hace `CLEAR100,&H8500` + `BLOAD"CAS:",R`

Esa imagen limpia es la base del port (`roms/MINER_8980.bin`); coincide con MINER1/MINER2 salvo los bytes de ejecución y los stubs citados.

## Auditoría del juego (desensamblado recursivo desde $98FB)

El juego usa solo **cinco** rutinas de la BIOS MSX:

| BIOS | Dirección | Uso |
|---|---|---|
| `WRTPSG` | $0093 | escribir registros AY-3-8910 (17 sitios) |
| `RDPSG` | $0096 | leer registros PSG (5 sitios: R7 y espera de envolvente) |
| `SNSMAT` | $0141 | matriz de teclado, filas 3-8 (14 sitios) |
| `GTSTCK` | $00D5 | joystick 1/2 (1 sitio) |
| `GTTRIG` | $00D8 | disparadores (1 sitio) |

No usa `LDIRVM`, pantalla de texto BIOS, `CHGET`, cinta, ni salta a BASIC. Nunca ejecuta `EI` (solo `DI` en la entrada): sincroniza con el frame **sondeando el bit 7 del registro de estado del VDP**, sin IRQ. No hay `LD SP` propio: hereda la pila.

El acceso a puertos VDP es indirecto y portátil en origen: lee los bytes de puerto de la BIOS en `$0006/$0007` (VDP.DR/VDP.DW = $98 en MSX1) y una rutina en `$8980` copia un bloque a `$F263` sumándole ese byte a los inmediatos de puerto (`OUT (0)`, `OUT (1)`, `LD C,0/1` → $98/$99).

## Parches aplicados (`build.py`, todos verificados byte a byte)

1. **Puertos (7 sitios):** `LD A,($0006)` / `LD A,($0007)` → `LD A,$4E`. Con `INC A` se obtiene `$4F` (control), y el bucle de automodificación suma `$4E` a los inmediatos del bloque `$F263`, dejando los puertos Z80AIO correctos ($4E/$4F).
2. **BIOS (38 sitios):** cada `CALL`/`JP` a las cinco rutinas pasa a las rutinas shim de `shim.asm` (cargadas en `$8300-$85BE`; loader en `$8564`).

## Shim y loader (`shim.asm`)

- `WRTPSG`/`RDPSG`: puertos AY `$60/$61` (en la Z80AIO el `$60` selecciona y también lee, como hace `AYREGREAD` del firmware). Al escribir R7 se fuerzan los bits de dirección del teclado C64 (bit6=1 salida columna, bit7=0 entrada filas) y se ignoran escrituras a R14/R15, para que el juego no rompa el escaneo. Lecturas de R14/R15 devuelven `$FF`.
- `SNSMAT`: escanea la matriz C64 del teclado (puertos AY A/B, como `KB_READ_ROWS`) y traduce la fila MSX pedida. Mapa completo en la tabla `ROWTAB` de `shim.asm`. Filas 9-10 (teclado numérico) devuelven «nada pulsado».
- `GTSTCK`: sin joystick en esta máquina; devuelve la dirección de las teclas cursor para cualquier stick (0-2). `GTTRIG`: SPACE para trigger 0/1/2, nada para 3/4.
- Loader (`$8564`): pone pila en `$8300`, `IM 1`, llama al servicio de firmware `VDMODE` (RST $20) con modo 1 para dejar la fuente MSX International en VRAM $0000 (la fuente que el juego copia de VRAM a su área), inicializa las variables espejo que lee el juego (`$F3C1` = base de patrones SCREEN 1, `$F3E0` RG1SAV, resto de RG$sav) y salta a `$98FB`.

## Controles resultantes

| Acción en el juego | En Z80MiniFrame |
|---|---|
| Izquierda | `S`, `F`, `H`, `K`, o CRSR← (`SHIFT`+CRSR→) |
| Derecha | `D`, `G`, `J`, `L`, o CRSR→ |
| Saltar | `SHIFT`, `SHIFT`+CRSR↓ (↑), o SPACE |
| Esperar (W) | `W` |
| STOP (reiniciar) | tecla RUN/STOP |
| Pausa + códigos (p. ej. XRAYTUBE) | `W` y letras, igual que en MSX |

Las teclas de cursor C64 no tienen repetición automática (como el resto del teclado): hay que mantenerlas pulsadas, el escaneo lee estado mantenido, así que funcionan mientras se mantengan.

## Diferencias y límites

- CPU a 4 MHz frente a 3,58 MHz del MSX: el juego va ~12 % más rápido y la música suena algo más aguda.
- Sin joystick: las direcciones vienen de las teclas cursor; el disparador es SPACE.
- Fuente: se usa el charset MSX International del firmware (`font88.inc`) en VRAM $0000, que es el mismo que cargaría el BIOS en SCREEN 1.
- Teclas F1-F5, CODE, GRAPH, CAPS, TAB, ESC, SELECT y el teclado numérico no tienen equivalente físico; quedan sin pulsar (el juego no las necesita según la auditoría).
- Verificación realizada: trazado recursivo completo loader→juego→shim sin llamadas BIOS residuales, checksums y rangos del HEX dentro de lo que acepta el monitor (`$81CD-$FDFF`). **No probado aún en hardware real** — si al arrancar la pantalla queda negra o se cuelga, comprobar primero que la transferencia HEX terminó bien (volcar memoria con `D` en `$8980` y `$8564`) y decir qué se ve.

## Rebuild

```
python3 port/manic-miner/build.py   # necesita zmac en PATH
```

Lee `roms/MINER_8980.bin`, ensambla `shim.asm`, aplica los parches y escribe `roms/MANIC_MINER_Z80MF.hex` (runtime directo, entrada `G8564`) y `roms/MANIC_Z80MF.BIN` (codificado para CF, entrada `GEE00`). El BIN codifica cada página de 256 bytes con XOR para eliminar bytes `$FF` y transiciones descendentes de ≥6 bits en el bus PIO de la CompactFlash (0 bytes `$FF`, máximo 5 bits cayendo).
