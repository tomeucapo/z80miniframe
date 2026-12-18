# Space Invaders (MSX) en Z80MiniFrame

Port de la imagen `roms/SPACEINV.BIN` para la Z80MiniFrame All-in-One
(Z80AIO), siguiendo la misma estrategia que `port/manic-miner`: conservar
el código del juego y adaptar mediante parches los puertos de vídeo y las
rutinas BIOS que necesita.

## Imagen generada

`roms/SPACE_INVADERS_Z80MF.hex` — Intel HEX para cargar con el monitor por
UART:

1. Arrancar la máquina, en el monitor pulsar `R` y enviar el fichero HEX.
2. Al terminar la transferencia, ejecutar `G<dirección>` con la dirección
   de loader que imprime `build.py`.

El juego se ejecuta desde RAM; no hay que regrabar la EPROM.

## Adaptación

- La imagen ocupa `$8000-$BFFF`; los 16 KiB finales de relleno del fichero no
  se envían. El shim compartido ocupa temporalmente `$8300-$860B`; el loader
  restaura esos bytes de juego desde una copia privada antes de saltar a él.
- Se conserva el shim de Manic Miner para PSG, teclado y joystick/trigger.
  Los cuatro puntos BIOS de `GTSTCK` y los cinco de `GTTRIG` se redirigen a
  ese shim, igual que las doce llamadas `WRTPSG` y cinco `RDPSG`.
- El juego accede al VDP mediante su rutina BIOS propia en `$1B00`; dos
  inmediatos `$98` de sus selectores de puerto se cambian a `$4E`. Esa rutina
  calcula el puerto de control como puerto de datos + 1 (`$4F`).
- La selección inicial de partida se fuerza a un jugador (`1`), porque la
  rutina interna de selección del original espera la matriz MSX; durante el
  juego, movimiento y disparo sí pasan por las rutinas BIOS redirigidas.
- El loader de origen configura el VDP, copia recursos y prepara el juego.
  Se entra directamente en su inicializador `$9697`, que realiza esa
  preparación y acaba en el bucle principal `$98C2`. El loader nuevo configura
  la pantalla mediante el servicio `VDMODE` del firmware, inicializa las
  variables BIOS que necesita el juego y conserva una pila segura.

## Controles

El movimiento se lee con `GTSTCK` y el disparo con `GTTRIG`, por lo que se
aplican los mismos controles físicos del port Manic Miner: cursores (SHIFT
para dirección opuesta) y SPACE para disparar. La selección de uno o dos
jugadores usa las teclas `1` y `2` del teclado C64.

## Rebuild

```sh
python3 port/space-invaders/build.py   # necesita zmac en PATH
```

La compilación valida los bytes originales en cada parche. La imagen HEX se
puede generar y revisar en el host, pero falta probar el arranque y el juego
en hardware real.
