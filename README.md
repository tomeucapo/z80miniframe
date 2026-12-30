# Z80MiniFrame

Z80MiniFrame is a Z80-based microcomputer project. This repository contains its firmware source, hardware schematics and previously built firmware images.

<p align="center"><img src="images/z80allinone_running.jpg" alt="Z80MiniFrame All-in-One running Z80 BASIC" width="620"></p>

*Z80MiniFrame All-in-One (Z80AIO) running Z80 BASIC*

## Hardware

The design includes:

- Z80 CPU
- 32 KiB ROM/EEPROM and 32 KiB RAM
- TMS9918 video display processor (VDP)
- AY-3-8910 programmable sound generator (PSG)
- Serial console
- PPI-based I/O and a keyboard interface

The Z80 All-in-One board inside its case, and the C64-type keyboard fitted to it:

<p align="center"><img src="images/z80allinone_board.jpg" alt="Z80MiniFrame All-in-One board" width="740"></p>

<p align="center"><img src="images/z80allinone_keyboard.jpg" alt="Z80MiniFrame All-in-One with C64-type keyboard" width="740"></p>

## Required tools
This project uses the ZMAC Z80 Macro assembler and LD80 linker from
http://48k.ca/zmac.html, as well as CMake.

## Build software
```
cmake -S . -B build
cmake --build build
```

This produces `build/bin/firmware.hex`. To program an EPROM, install `epromng`
and run `cmake --build build --target burn`.

The firmware system and EPROM programming settings can be changed at configure
time, for example with `-DFIRMWARE_SYSTEM=Z80AIO`,
`-DEPROM_MEMTYPE=27256`, and `-DEPROM_COM_PORT=COM6`.
The firmware build is configured for the `Z80AIO` target. In that configuration it also initializes the 8253 PIT. The source contains conditional code for other hardware configurations.

## Firmware

The firmware provides:

- A Z80 BASIC interpreter with VDP-aware console and graphics support
- A serial monitor for memory inspection, Intel HEX reception, execution at an address and keyboard testing
- VDP, PSG, keyboard, serial, cassette, PPI and PIT routines
- CompactFlash IDE PIO routines for 512-byte LBA28 sector reads and writes
- Interrupt-mode 2 support and firmware service routines at `RST $20`
- A boot log on the serial port and video output, reporting each device as it initializes, followed by a BIOS-style RAM test with a live KB counter

At power-up the firmware prints one log line per device as it is initialized, through the normal console (`CON_PRINT`), so every line goes to the serial port and, from the VDP line onward, also to the video output. The first lines can only be serial: the PPI and UART lines are printed right after the UART is initialized at the DIP-selected baud rate (1200/2400/9600/19200), and the video side stays silent until `VDP_INIT` marks the display ready (at reset `VDP_READY` is cleared explicitly, since RAM content is undefined before that). Two safeguards keep a warm reset (the RESET button, rather than power-off) working: the cursor blink is disabled from reset and interrupts are masked during `VDP_INIT`, because the 8253 PIT keeps running across RESET and its blink IRQ — let through by `CON_PUTC`'s `EI` — would otherwise relocate the VDP address in the middle of the VRAM clear/charset load and scramble the screen until the next power-on). To keep that invariant, the early log lines for VDP, PSG and keyboard are each followed by `DI`, so no interrupt runs until the PIT tick variables have been zeroed:

```text
Z80MiniFrame boot
PPI 82C55 OK
UART 16550 @ 9600 baud OK
VDP TMS9918 OK
PSG AY-3-8910 OK
Keyboard OK
PIT 8253 OK
RAM test: 32 KB OK
```

The `PIT 8253 OK` line only appears on Z80AIO; with `VDP_DISABLE` the log is serial-only, and with `PSG_DISABLE` the PSG/keyboard lines are skipped. After the device lines, `BOOT_RAMTEST` (`source/bootram.asm`) runs a destructive RAM check in the style of old PC BIOS POST screens: it fills and verifies each 1 KiB block with the patterns `$00 $FF $55 $AA` (the same set as hardware test `R`) from `TEMPSTACK+1` to `$FFFF` — the whole 32 KiB RAM except the firmware variables and boot stack below `TEMPSTACK`, including the `$FE00` sector buffer, which is unused this early and is overwritten on first CompactFlash/FAT32 use. After each block passes it rewrites the `NN KB` counter field in place on both outputs (backspaces move back over the field on a serial terminal and erase/move left on the VDP screen, whereas CR would not move the VDP cursor), counting up to `32 KB` for a healthy RAM (the last partial 525-byte block counts as one block); the test takes about a second. On a mismatch it reports `RAM FAIL at $XXXX expected $YY got $ZZ` on both outputs and halts instead of booting BASIC on bad RAM. The full test runs only at boot — never from the monitor or BASIC, where the tested range holds live program and data (hardware test `R` remains the monitor-safe check of the reserved sector buffer alone).

With the C64-type keyboard, `CTRL+1` to `CTRL+8` and `C=+1` to `C=+8` select the global text foreground colour (like BASIC `COLOR`), without typing the digit: `CTRL+1` is black (`BLK`), followed by white, red, cyan, purple, green, blue and yellow; the Commodore key selects the second series, where `C=+1` is orange, approximated with TMS9918 dark yellow (code 10) because the TMS9918 palette has no exact orange. This applies to text modes 0 and 1. `C=` (Commodore) held with an alphabetic key instead types the left-side C64 graphic symbol printed on that keycap, mapped to the closest glyph in the built-in charset (SHIFT still gives uppercase); the resulting graphic codes can be used in BASIC strings and are shown correctly by `LIST`. The CLR/HOME key clears the text screen, homes the cursor and discards the input line being typed.

The two C64 `CRSR` keys move the text cursor around the screen, as on a Commodore: unshifted they move down/right, and with `SHIFT` held they move up/left. At the screen edges, right wraps to the next line, left wraps to the end of the previous line, and down on the last line scrolls the screen up; the character under the cursor is preserved while it moves or blinks over text. This works at the BASIC READY prompt, in the monitor and in its keyboard test (`T`). The same codes can be sent to the screen from BASIC with `PRINT CHR$(1)` (up), `CHR$(2)` (down), `CHR$(4)` (left) and `CHR$(5)` (right) to position text, and `GETKEY` returns them so programs can poll the cursor keys; see `source/tests/cursortest.bas`. These codes act only on the local VDP screen: `CON_PUTC` does not echo them to the serial port, so pressing a cursor key sends nothing over the UART. While a BASIC line is being typed the cursor keys move the screen cursor but are not stored in the line, and characters typed afterwards are still appended to the input buffer (backspace likewise deletes from the end), so this is cursor movement, not the C64 full-screen editor for re-editing listed lines. As with every other key there is no auto-repeat: press repeatedly. Codes 1, 2, 4 and 5 previously printed charset glyphs 1, 2, 4 and 5 when sent with `CHR$()`; the `C=` graphic codes (16–31 and 192–223) are unaffected.

The BASIC function `GETKEY(n)` waits for a key press and returns its ASCII code. `GETKEY(0)` waits forever; `GETKEY(n)` with `n` from 1 to 255 waits at most `n` seconds and returns `0` if no key was pressed in that time. The timeout is measured with the 8253 PIT tick (one tick every 20 ms, 50 per second) on the Z80AIO target; `n` is an integer number of seconds, so fractions are truncated (`GETKEY(0.5)` behaves like `GETKEY(0)`). The BASIC function `TICKS(0)` (the argument is a dummy, as with `POS(0)`) returns the current value of that same PIT tick counter as an unsigned 16-bit number (0 to 65535, wrapping every ~1310.7 seconds); for example, `DT=TICKS(0)-T0: IF DT<0 THEN DT=DT+65536` gives the ticks elapsed since `T0=TICKS(0)`, and seconds are `ticks/50`.

The four C64 function keys are quick keys while typing a line in BASIC: unshifted they are `F1`, `F3`, `F5` and `F7`, and with `SHIFT` they give `F2`, `F4`, `F6` and `F8`. Pressing one feeds its string as if typed: `F1` is `RUN` plus Enter, `F2` is `LIST` plus Enter, `F3` is `LOAD "` and `F4` is `SAVE "` (type the file name and Enter next), `F5` is `FILES` plus Enter, `F6` is `CONT` plus Enter, `F7` is `CLS` plus Enter and `F8` is `NEW` plus Enter (note that `NEW` discards the current program). A program can also poll them with `GETKEY`, which returns 128 to 135 for `F1` to `F8`; no on-screen function-key bar is shown.

The BASIC statement `SOUND freq,duration` starts a tone on AY-3-8910 channel A without blocking: `freq` is the frequency in Hz and `duration` is in seconds, with fractions allowed (`SOUND 440,0.5` plays A4 for half a second), rounded to the nearest 20 ms PIT tick (a non-zero duration lasts at least one tick). The PSG generates the tone in hardware while BASIC keeps running; the PIT interrupt counts the duration down and silences the PSG when it expires. `duration=0` turns all sound off immediately and ignores `freq`, so `SOUND 440,0` (or `SOUND 0,0`) cuts a tone that is still playing. The AY period is `125000/freq` (PSG clock 2 MHz, `f = CLK/(16*period)`), clamped to 1–4095, so the lowest tone is about 31 Hz. Negative values, `freq=0` with a non-zero duration, and durations over about 655 seconds raise `?FC`. On `Z80FRAME` there is no PIT tick, so a tone plays until stopped with `SOUND freq,0`. See `source/tests/soundtest.bas`.

The CompactFlash routines use the `$A0-$A7` I/O ports. Call `CF_INIT` before
transfers, then set the four-byte little-endian `CF_LBA` and two-byte
little-endian `CF_BUFFER` values and call `CF_READ_SECTOR` or
`CF_WRITE_SECTOR`. These routines provide raw sector access; they do not
implement a filesystem.

The FAT32 support validates a FAT32 superfloppy or a primary MBR partition
(`0x0B`/`0x0C`/`0x1B`/`0x1C`) and lists its root directory in BASIC with `FILES`. The BASIC
statement invokes the directory routine through the firmware `RST $20`
service dispatcher. Names are displayed in 8.3 format, followed by the file size in bytes. BASIC `LOAD "name"`
loads a tokenised BASIC program from the root directory without executing
it (run it with `RUN`), `SAVE "name"` writes the current program
(overwriting any existing file of the same 8.3 name), and
`BLOAD "name",address` loads an arbitrary binary file into RAM at
`address` so it can be started with `CALL address`, and `KILL "name"`
deletes a root-directory file (freeing its cluster chain). Monitor command `F`
initializes the CF and mounts the volume, `M` lists the root directory,
`L` loads a CF binary file into RAM at an address (the monitor counterpart
of BASIC `BLOAD`; prompts for address and filename, capacity up to the
`$FE00` sector buffer), and `W` writes a RAM range to a CF file (for
binaries loaded with `R`).

The Atari-style joystick is read from I/O port `$E0` (the 74LS244 is selected
for `$E0-$FF`, so `$E1-$FF` are aliases). Inputs are active low: bit 0 is up,
bit 1 down, bit 2 left, bit 3 right and bit 4 fire; a bit is `0` while the
corresponding switch is pressed. Bits 5-7 read as `0`. Jumper `JP4` must be
in position 1-2 (it connects `/MREQ` to the 74138 enable); position 2-3
connects `NOT A8` instead and makes I/O decoding depend on the accumulator,
which hangs the boot.

`source/joystick.asm` provides `JOY_READ` (raw port byte), `JOY_GETDIR`
(MSX `GTSTCK`-compatible code in A: 0 centre, 1 up, 2 up-right, 3 right,
4 down-right, 5 down, 6 down-left, 7 left, 8 up-left) and `JOY_TRIGGER`
(A = 1 when fire is pressed). Opposing directions cancel out. The same pair
is exposed through the firmware service dispatcher at `RST $20` with
`B = JOYREAD` (32): on return `B` is the direction code and `A` is the fire
state. In BASIC, `OUT` is not available, so use a short assembly routine or
`CALL` a loaded binary that reads the port directly. In the hardware
test menu (monitor `T`), option `J` polls the joystick continuously and
prints the raw byte, direction and fire state whenever they change
(ESC/Q returns to the menu).

At startup, the monitor offers these commands:

| Key | Function |
| --- | --- |
| `B` | Start BASIC |
| `D` | Dump memory |
| `R` | Receive Intel HEX records |
| `G` | Jump to an address |
| `T` | Hardware test menu (see below) |
| `C` | Initialize the CompactFlash card |
| `F` | Initialize the CF and mount a FAT32 volume |
| `M` | Initialize the CF and list the FAT32 root directory |
| `L` | Load a CF binary file into RAM (prompts for address and filename) |
| `W` | Write a RAM range to a FAT32 CF file (prompts for address, length and filename) |
| `?` | Show help |

Monitor command `R` receives Intel HEX over the UART. It validates each
record checksum, accepts data, EOF, extended-segment and extended-linear
records within the 16-bit Z80 address space, and ignores start-address
records. Data is written only to free RAM (`TEMPSTACK+1` through `$FDFF` in
the current memory map); the upper 512 bytes are reserved for the FAT32
sector buffer.

Monitor command `T` opens a hardware test menu (ESC or `Q` returns to the
monitor prompt). The tests live in their own module, `source/hwtest.asm`,
entered through the `MON_TEST` entry point:

- `V` video VRAM write/read round-trip at a scratch cell (original byte restored)
- `G` graphics mode 2 demo (borders, diagonal and concentric circles); the previous text
  mode and colours are restored on exit
- `S` PSG sound sweep plus a mixer-register read-back check
- `K` keyboard test showing character, hex code, modifiers and matrix row/column
- `P` PIT test: ticks elapsed during a nominal 1-second `PAUSE` (expect ~50)
- `U` UART/PPI info (DIP switch values, divisor/baud read back, scratch register,
  LED blink) followed by a keyboard/serial echo test
- `C` CompactFlash test, read-only: init, sector 0 read with boot signature,
  and FAT32 mount attempt
- `M` cassette motor on with the PA4 comparator level shown live (ESC stops)
- `R` RAM pattern test (`00 FF 55 AA`) over the reserved sector buffer at `$FE00`
- `J` joystick test: continuously polls the port and shows the raw byte, direction and fire state whenever they change (ESC/Q returns to the menu)
- `A` automatic run of the non-interactive tests (`R`, `V`, `P`, `U` info, `C`, `S`)

## Repository layout

| Path | Contents |
| --- | --- |
| `source/` | Assembly source, includes, Makefile and tests |
| `source/include/` | Hardware and firmware definitions |
| `source/tests/` | Assembly and BASIC test programs |
| `source/bin/` | Build output (`firmware.hex`, linker symbols and intermediate files) |
| `firmware/` | Checked-in firmware images from earlier releases |
| `schematics/` | Hardware schematics, PCB files and component libraries |
| `images/` | Photographs of the Z80 All-in-One hardware (web-ready JPG versions) |


## Programming the ROM

The Makefile has a `burn` target that invokes `epromng`. Its defaults are `MEMTYPE=27256` and `COMEPROM=COM6`; change these in `source/Makefile` to match your programmer and port before using the target. You can also program `source/bin/firmware.hex` with a compatible programmer configured for the ROM fitted to your board.

## Hardware documentation

PDF schematics are available in `schematics/`, including `CPU_IO_Board.pdf`, `VDP.pdf`, `PSG.pdf` and `SIO_PIO.pdf`. The KiCad project for the Z80 All-in-One board is in `schematics/Z80Allinone/Z80AllInOne/`.
