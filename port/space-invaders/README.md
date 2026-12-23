# Space Invaders (MSX) en Z80MiniFrame

Port de la imagen `roms/SPACEINV.BIN` para la Z80MiniFrame All-in-One
(Z80AIO), siguiendo la misma estrategia que `port/manic-miner`: conservar
el código del juego y adaptar mediante parches los puertos de vídeo y las
rutinas BIOS que necesita.

## Imagen generada

`roms/SPACE_INVADERS_Z80MF.hex` — Intel HEX para cargar con el monitor por
UART:

1. Arrancar la máquina, en el monitor pulsar `R` y enviar el fichero HEX.
2. Al terminar la transferencia, ejecutar `G<loader>` con la dirección que
   imprime el `build.py` (puede variar si se recompila el shim).

El juego se ejecuta desde RAM; no hay que regrabar la EPROM.

## Por qué la imagen va en dos direcciones

El fichero trae la imagen de 16 KiB tras un prefijo de 7 bytes: en
`$8000` queda la cabecera `AB` con el puntero de entrada `$8010`, y el
juego ocupa `$8000-$BFFF`. Pero el monitor solo acepta registros HEX desde
`TEMPSTACK+1` (`$81CD`), así que no puede escribir directamente en `$8000`.

Por eso el HEX lleva el juego en `$8200-$C1FF` (staging) y el loader lo
copia a `$8000-$BFFF` antes de saltar a `$8010`. Cuando el monitor rechaza
un registro fuera de rango aborta la recepción: si el arranque vuelve al
prompt sin hacer nada, casi seguro es que el HEX no se cargó entero.

## Adaptación

Desensamblado recursivo desde `$8010` más los handlers del hook `$FD9A`
(`$841A/$9897/$98AB/$98C2`). El juego usa estas rutinas BIOS:

| BIOS | Dirección | Uso |
|---|---|---|
| `WRTVDP` | $0047 | 1 |
| `RDVRM` | $004A | 18 |
| `WRTVRM` | $004D | 93 CALL + 6 JP |
| `FILVRM` | $0056 | 21 |
| `LDIRVM` | $005C | 30 |
| `CHGMOD` | $005F | 1 (modo 2) |
| `CHGCLR` | $0062 | 1 |
| `WRTPSG` | $0093 | 4 CALL + 3 JP |
| `RDPSG` | $0096 | 4 |
| `GTSTCK` | $00D5 | 3 |
| `GTTRIG` | $00D8 | 4 |
| `RDVDP` | $013E | 4 (uno en cada handler de interrupción) |

- PSG, joystick y trigger se reutilizan del shim de Manic Miner, ensamblado
  en `$EA00` gracias al condicional `SI_ORG` de `port/manic-miner/shim.asm`
  (su build normal sigue saliendo en `$8300`).
- Vídeo: shims nuevos en `shim.asm` para puertos TMS9918 `$4E/$4F`.
  `LDIRVM` reproduce el estado de salida que espera el juego
  (`HL`=destino VRAM, `DE`=fuente+longitud).
- Registros SCREEN 2 de `CHGMOD`: siguen la tabla de la BIOS MSX1 para
  el TMS9918A de la placa (R0=`$12` —M3=1, Graphics II en el 9918A, no
  el `$02` de doc. V9938 que usa `VDPMODESCONF` del firmware—, R3=`$FF`
  tabla de colores, R6=`$07` patrones de sprites en `$3800`, R1=`$E2`
  con bit6 de interrupción enmascarado por `WRTVDP`). `CHGMOD(2)`
  además rellena la tabla de nombres en `$1800` con tiles secuenciales
  por sector, como hace la BIOS MSX: el juego nunca escribe la tabla
  de nombres, solo los glifos en los slots de patrones
  correspondientes, y sin ese relleno toda la pantalla queda en negro.
- Fuente: el juego lee la tabla de patrones BIOS en `$0004` (CGTABL) en 5
  sitios; se parchean a la fuente MSX International del firmware
  (`font88.inc`, 2048 bytes) copiada en el relleno `$FF` de la imagen, en
  `$AE00`.
- `RST $20` como `DCOMPR` (9 sitios): en el firmware `RST $20` es el
  despachador de servicios, no la comparación MSX. Cada sitio se reescribe
  a un helper que compara `HL`/`DE` y, según el caso, devuelve con flags,
  intercambia `DE`/`HL` o redirige el retorno al destino del salto original.
- Interrupciones: el juego instala el hook `$FD9A/$FD9B` y hace `EI`
  esperando el `KEYINT` de la BIOS MSX. En hardware real el handler no
  llegaba a ejecutarse de forma fiable por esa vía, así que el loader
  instala una tabla IM2 propia (página `$E9`, toda rellena de `RETI` excepto
  `$7A` y `$7E`), mantiene apagada la interrupción de frame del TMS9918
  (R1 bit6 = 0 en `WRTVDP`/`CHGMOD`) y el ISR del PIT hace polling del flag
  de frame del VDP en cada tick del PIT (ritmo derivado del reloj de 4 MHz
  por el valor de recarga del 8253, no sincronizado a red): si está activo,
  llama al handler apuntado por `$FD9B` (con guarda de rango
  `$8000-$BFFF`). Toda la página de vectores se rellena con ese mismo
  handler de polling (excepto el PIT, que además recarga el contador), para
  que ningún byte de vector inesperado salte a la basura. Las interrupciones
  del 16C550 se deshabilitan, para que ningún handler del firmware toque
  `PIT_TICKS` ni el buffer serie (la imagen del juego cubre esas variables
  en `$8000-$81CC`).
- Concurrencia sonido/juego (verificado en hardware): las transiciones
  de fin de ronda (`$82B1` explosión, `$9438` bonus) llaman a la rutina
  de inicio de sonido `$A9E2` con interrupciones activadas, mientras el
  handler procesa los mismos canales en `$AA50`; una interrupción en
  mitad de la inicialización del canal producía un patrón corrupto y un
  salto a `$0000` (arranque en frío de BASIC). Las 9 llamadas a `$A9E2`
  se redirigen a una envoltura que la ejecuta con `DI` preservando el
  estado de interrupciones del llamante. Además, los ISR guardan ambos
  bancos de registros (`$910C` del juego hace `EXX` sin deshacerlo) y
  los pares de escritura de dirección/registro al VDP en los shims son
  atómicos frente al polling del PIT, que lee el puerto de estado.
  La causa raíz del reset resultó ser otra: la auditoría recursiva
  inicial no siguió la tabla de saltos `$AC9B` del intérprete de
  patrones de sonido, así que 6 sitios `WRTPSG`/`RDPSG` en los handlers
  de comando (`$ABF4/$ABFC/$AC01/$AC43/$AC5D/$AC38`) quedaron sin
  parchear y llamaban al firmware en `$0093/$0096`. Localizados con una
  trampa de diagnóstico sobre el fetch de patrones (`$AB55`, instantánea
  en `$F080`) y con un escaneo completo de operandos BIOS del binario:
  ya no existe ninguna llamada a la BIOS MSX sin parchear.

## Controles

Movimiento y disparo pasan por `GTSTCK`/`GTTRIG`, con el mismo mapeo físico
del port de Manic Miner: cursor →/← (con SHIFT para la dirección opuesta) y
SPACE para disparar. En la pantalla de título, las teclas cursor arriba
(SHIFT+cursor abajo) y abajo seleccionan 1 o 2 jugadores en la rutina
interna de selección.

## Rebuild

```sh
python3 port/space-invaders/build.py   # necesita zmac en PATH
```

La compilación valida la cabecera `AB`, los bytes originales en cada
parche, que la fuente cabe en el relleno `$FF` y que el shim no pisa la
tabla de vectores ni la pila. Si tras cargar el HEX completo `GEEAA`
vuelve al prompt, revisar con `M` que `$8200` contiene
`F3 31 00 F2...` y que `$EA00` contiene el shim (primer byte `C5`).
