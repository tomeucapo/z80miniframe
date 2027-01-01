# Z80MiniFrame

Z80MiniFrame is a Z80-based microcomputer project. This repository contains firmware source, hardware schematics, and prebuilt firmware images.

<p align="center"><img src="images/z80allinone_running.jpg" alt="Z80MiniFrame All-in-One running Z80 BASIC" width="620"></p>

<p align="center"><em>Z80MiniFrame All-in-One (Z80AIO) running Z80 BASIC</em></p>

## Sponsor

This project is sponsored by [PCBWay](https://www.pcbway.com/).

<p align="center">
  <a href="https://www.pcbway.com/">
    <img src="images/pcbway_logo.svg" alt="PCBWay" width="260">
  </a>
</p>

## Hardware variants

The same firmware codebase supports two hardware variants:

| Variant | Description | Status / target |
| --- | --- | --- |
| **Z80AIO (All-in-One)** | Single-board computer integrating CPU, memory, VDP, PSG, UART, PPI, PIT, CompactFlash, and joystick interface on one PCB. | Default build target (`FIRMWARE_SYSTEM=Z80AIO`) |
| **Z80MiniFrame modular** | Modular/bus-based design built from separate boards (CPU/memory and peripheral boards such as video/sound). | Supported in source as `Z80FRAME` port mapping; hardware material is in `schematics/Z80Mini/` |

See the documentation for details:

- [Z80AIO (All-in-One)](https://github.com/tomeucapo/z80miniframe/wiki/Z80AIO)
- [Z80MiniFrame modular](https://github.com/tomeucapo/z80miniframe/wiki/Z80MiniFrame-Modular)

## Highlights

- Z80 BASIC interpreter with VDP-aware console and graphics support
- Serial monitor (memory dump, Intel HEX load, run, CF/FAT32 tools, hardware tests)
- TMS9918 video, AY-3-8910 sound, C64-style keyboard, joystick input
- CompactFlash raw sector access and FAT32 root-directory file commands (`FILES`, `LOAD`, `SAVE`, `BLOAD`, `KILL`)
- Boot log and BIOS-style RAM test

## Quick start

### Requirements

- [ZMAC](http://48k.ca/zmac.html) and [LD80](http://48k.ca/zmac.html)
- CMake
- Optional: `epromng` or `minipro` (for ROM/EEPROM programming)

### Build

```sh
cmake -S . -B build
cmake --build build
```

This produces `build/bin/firmware.hex`.

To build for the modular port map:

```sh
cmake -S . -B build -DFIRMWARE_SYSTEM=Z80FRAME
```

To program an EPROM with `epromng`:

```sh
cmake --build build --target burn
```

To program an AT28C256 EEPROM with `minipro` on Linux:

```sh
minipro -p AT28C256 -w build/bin/firmware.hex
```

More details: [Building and Programming](https://github.com/tomeucapo/z80miniframe/wiki/Building-and-Programming) in the wiki.

## Documentation

Full documentation lives in the [project wiki](https://github.com/tomeucapo/z80miniframe/wiki):

- [Home / index](https://github.com/tomeucapo/z80miniframe/wiki)
- [Hardware](https://github.com/tomeucapo/z80miniframe/wiki/Hardware)
- [Z80AIO (All-in-One)](https://github.com/tomeucapo/z80miniframe/wiki/Z80AIO)
- [Z80MiniFrame modular](https://github.com/tomeucapo/z80miniframe/wiki/Z80MiniFrame-Modular)
- [Building and Programming](https://github.com/tomeucapo/z80miniframe/wiki/Building-and-Programming) (`epromng`, minipro + AT28C256)
- [Monitor and BASIC](https://github.com/tomeucapo/z80miniframe/wiki/Monitor-and-BASIC)
- [Hardware test menu](https://github.com/tomeucapo/z80miniframe/wiki/Tests-and-Examples)

## Repository layout

| Path | Contents |
| --- | --- |
| `source/` | Assembly firmware source and tests |
| `source/include/` | Hardware/firmware definitions |
| `schematics/` | Hardware schematics, PCB files, and libraries |
| `images/` | Board photos and assets |
| `firmware/` | Checked-in firmware images from earlier releases |
| `build/bin/` | CMake build output (generated) |

The BBC BASIC (Z80) port now lives in its own fork,
[tomeucapo/bbcbasic-z80](https://github.com/tomeucapo/bbcbasic-z80/tree/z80miniframe)
(branch `z80miniframe`): build it there with `make z80mf`; the
generated `BBCZ80.BIN` / `BBCBASIC_Z80MF.hex` are the images to
load on the machine and are no longer kept in this repository.

## Hardware documentation

- PDF schematics: [`schematics/`](schematics/) (`CPU_IO_Board.pdf`, `VDP.pdf`, `PSG.pdf`, `SIO_PIO.pdf`)
- Z80AIO KiCad project: [`schematics/Z80Allinone/Z80AllInOne/`](schematics/Z80Allinone/Z80AllInOne/)
- Modular Z80MiniFrame schematics/boards: [`schematics/Z80Mini/`](schematics/Z80Mini/)
