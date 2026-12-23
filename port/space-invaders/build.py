#!/usr/bin/env python3
"""Build the Z80MiniFrame load image for the MSX Space Invaders binary.

The file roms/SPACEINV.BIN carries the game image at offset 7 (a 7-byte
prefix precedes the "AB" cartridge header that belongs at $8000).  The
16 KiB image at $8000-$BFFF, entry $8010, is staged at $8200 because the
monitor only accepts Intel HEX records at $81CD and above; SI_LOADER in
shim.asm copies it down to $8000 at runtime.

Patches, all taken from a recursive disassembly starting at $8010 plus the
$FD9A hook handlers ($841A/$9897/$98AB/$98C2):
  * CALL/JP sites to MSX BIOS routines -> shims in shim.asm (the PSG and
    joystick/trigger shims are reused from the Manic Miner port, assembled
    at $EA00 via the SI_ORG conditional in that file).
  * The five `LD BC/HL,($0004)` CGTABL reads -> the MSX International font
    (source/include/vdp/font88.inc) placed in the image's $FF padding at
    $AD22.
  * The nine `RST $20` DCOMPR sites -> helper shims (firmware RST $20 is
    the service dispatcher, not DCOMPR).
"""
import pathlib
import re
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
PAYLOAD = ROOT / "roms" / "SPACEINV.BIN"
FONT_SRC = ROOT / "source" / "include" / "vdp" / "font88.inc"
OUT = ROOT / "roms" / "SPACE_INVADERS_Z80MF.hex"

LOAD = 0x8000            # game image runs here after the loader copy
STAGE = 0x8200           # monitor-safe staging address
IMAGE_SIZE = 0x4000
FONT_ADDR = 0xAE00       # inside the image's trailing $FF padding
SHIM_ORG = 0xEA00
SHIM_END = 0xF080

BIOS = {
    "WRTVDP": 0x0047, "RDVRM": 0x004A, "WRTVRM": 0x004D,
    "FILVRM": 0x0056, "LDIRVM": 0x005C, "CHGMOD": 0x005F,
    "CHGCLR": 0x0062, "WRTPSG": 0x0093, "RDPSG": 0x0096,
    "GTSTCK": 0x00D5, "GTTRIG": 0x00D8, "RDVDP": 0x013E,
    # Sound-start routine inside the game image, rerouted through the
    # DI wrapper (no EI restore) in shim.asm (see WRAP_A9E2 there).
    "WRAP_A9E2": 0xA9E2,
    # Pattern-interpreter fetch at $AB55 -> diagnostic trap in shim.asm.
    "DIAGSHIM": 0xAC63,
}

# Audited CALL/JP sites per BIOS routine (recursive disassembly).
SITES = {
    "CHGCLR": [0x803E],
    "CHGMOD": [0x8027],
    "FILVRM": [0x806B, 0x80FA, 0x82D6, 0x831D, 0x8839, 0x88CF, 0x91BF, 0x92B3,
               0x9320, 0x93FC, 0x950D, 0x9653, 0x9676, 0x96A9, 0x97D1, 0x9882,
               0x9923, 0x992C, 0x99B3, 0x9A7E, 0x9A96],
    "GTSTCK": [0x8666, 0x8676, 0x9904],
    "GTTRIG": [0x86A1, 0x86A6, 0x86B7, 0x994E],
    "LDIRVM": [0x8033, 0x81A7, 0x81DF, 0x829D, 0x8A84, 0x8A93, 0x8FA5, 0x9064,
               0x914E, 0x91ED, 0x92A8, 0x9416, 0x94CE, 0x95C2, 0x95EA, 0x9620,
               0x9643, 0x9709, 0x9715, 0x976A, 0x9776, 0x9822, 0x9841, 0x9946,
               0x99CE, 0x9A73, 0x9AC2, 0x9BAC, 0x9BB8, 0x9BC4],
    "RDPSG": [0xAA1B, 0xAAA3, 0xAAA9, 0xAAD0, 0xAC38],
    "RDVDP": [0x841A, 0x9897, 0x98AB, 0x98C2],
    "RDVRM": [0x899B, 0x89A0, 0x932F, 0x94F9, 0x9527, 0x954C, 0x9578, 0x957F,
              0x95AF, 0x9967, 0x9974, 0x998C, 0x999A, 0x99FA, 0x9A0C, 0x9A28,
              0x9A4E, 0x9A5A],
    "WRTPSG": [0xAA25, 0xAA4D, 0xAAC6, 0xAACB, 0xAAED, 0xABA7, 0xABAC,
               # Pattern-command handlers reached only via the $AC9B jump
               # table (missed by the first recursive-disassembly audit;
               # left unpatched they called the firmware at $0093/$0096).
               0xABF4, 0xABFC, 0xAC01, 0xAC43, 0xAC5D],
    "WRAP_A9E2": [0x82BE, 0x85DA, 0x86D0, 0x888B, 0x8D6A, 0x8E1D, 0x9085,
                 0x919C, 0x94C2],
    "WRTVDP": [0x801F],
    "DIAGSHIM": [0xAB55],
    "WRTVRM": [0x8195, 0x82DE, 0x82EE, 0x848D, 0x84B0, 0x84C4, 0x84CB, 0x84D1,
               0x84E3, 0x84F8, 0x8501, 0x8519, 0x8522, 0x855E, 0x8566, 0x8684,
               0x86E3, 0x8707, 0x8729, 0x8849, 0x884F, 0x88D7, 0x88DD, 0x88F9,
               0x8901, 0x898D, 0x8995, 0x89AD, 0x89B6, 0x89D2, 0x89DB, 0x89E1,
               0x89E7, 0x8C51, 0x8C58, 0x8C6A, 0x8C87, 0x8D26, 0x8D2F, 0x8D35,
               0x8D3B, 0x8D92, 0x8D9D, 0x8DBF, 0x8DDF, 0x8DFA, 0x8E0E, 0x8ECC,
               0x8ED2, 0x8ED8, 0x8F21, 0x8F2A, 0x8F58, 0x8F60, 0x9070, 0x9079,
               0x9181, 0x9188, 0x918E, 0x9194, 0x9334, 0x94DD, 0x952F, 0x953A,
               0x9546, 0x955F, 0x9569, 0x9572, 0x9583, 0x959B, 0x982A, 0x9970,
               0x997F, 0x9988, 0x9995, 0x99A3, 0x99A9, 0x9A08, 0x9A17, 0x9A1D,
               0x9A31, 0x9A38, 0x9A54, 0x9A60, 0x9A66, 0x9ACA, 0x9AD0, 0x9AD8,
               0x9AE1, 0x9AE9, 0x9B13, 0x9B30, 0x9B36, 0x9B3C, 0x9B5E, 0x9B6A,
               0x9B70, 0x9B76, 0x9B87],
}

# CGTABL ($0004) reads: address -> register loaded (HL or BC).
CGTABL_SITES = {0x8293: "HL", 0x9146: "BC", 0x91E5: "BC",
                0x993E: "BC", 0x99C6: "BC"}

# RST $20 (DCOMPR) sites: address -> (original bytes, kind, shim label).
# kind JP = 3-byte jump, CALL = 3-byte call, CALLN = call + NOP padding.
RST_PATCHES = [
    (0x9163, bytes([0xE7, 0xD8, 0x3A]), "JP", "DC9163"),
    (0x91A6, bytes([0xE7, 0xD8, 0x3A]), "JP", "DC91A0"),
    (0x92E2, bytes([0xE7, 0x38, 0x0B]), "CALL", "DC92E2"),
    (0x8967, bytes([0xE7, 0xE1, 0x20, 0x01]), "CALLN", "DC8967"),
    (0x8B7B, bytes([0xE7, 0xD1, 0x38, 0x13]), "CALLN", "DC8B7B"),
    (0x90F3, bytes([0xE7, 0x30, 0x01, 0xEB]), "CALLN", "DCSWAP"),
    (0x90FB, bytes([0xE7, 0x30, 0x01, 0xEB]), "CALLN", "DCSWAP"),
    (0x944B, bytes([0xE7, 0x28, 0x13]), "CALL", "DCEQ9461"),
    (0x9451, bytes([0xE7, 0x28, 0x1A]), "CALL", "DCEQ946E"),
]

CALL_OPS = {0xCD, 0xC3, 0xC2, 0xCA, 0xD2, 0xDA, 0xE2, 0xEA, 0xF2, 0xFA,
            0xC4, 0xCC, 0xD4, 0xDC, 0xE4, 0xEC, 0xF4, 0xFC}


def hex_record(addr, data):
    n = len(data)
    cks = (-(n + (addr >> 8) + (addr & 0xFF) + sum(data))) & 0xFF
    return ":%02X%04X00%s%02X" % (n, addr, data.hex().upper(), cks)


def parse_hex(text):
    out = {}
    base = 0
    for line in text.splitlines():
        line = line.strip()
        if not line.startswith(":"):
            continue
        n = int(line[1:3], 16)
        addr = int(line[3:7], 16)
        typ = int(line[7:9], 16)
        data = bytes.fromhex(line[9:9 + 2 * n])
        checksum = int(line[9 + 2 * n:11 + 2 * n], 16)
        assert (n + (addr >> 8) + (addr & 0xFF) + typ
                + sum(data) + checksum) & 0xFF == 0, line
        if typ == 0:
            for i, b in enumerate(data):
                a = base + addr + i
                if a in out and out[a] != b:
                    raise ValueError(f"overlapping HEX records at {a:#x}")
                out[a] = b
        elif typ == 2:
            base = (data[0] << 8 | data[1]) << 4
        elif typ == 4:
            base = (data[0] << 8 | data[1]) << 16
        elif typ == 1:
            break
    return out


def emit_hex(image):
    lines = []
    addrs = sorted(image)
    start = prev = addrs[0]
    chunk = bytearray()
    for addr in addrs:
        if addr != prev or len(chunk) == 16:
            lines.append(hex_record(start, bytes(chunk)))
            start, chunk = addr, bytearray()
        chunk.append(image[addr])
        prev = addr + 1
    if chunk:
        lines.append(hex_record(start, bytes(chunk)))
    lines.append(":00000001FF")
    return "\n".join(lines) + "\n"


def load_font():
    text = FONT_SRC.read_text()
    body = text.split("CHARSET88:", 1)[1]
    values = [int(x, 16) for x in re.findall(r"\$([0-9A-Fa-f]{2})", body)]
    assert len(values) == 2048, f"font88 has {len(values)} bytes, want 2048"
    return bytes(values)


def assemble_shim():
    with tempfile.TemporaryDirectory(prefix="space-invaders-") as tmp:
        hexpath = pathlib.Path(tmp) / "shim.hex"
        result = subprocess.run(
            ["zmac", "shim.asm", "-DSI_ORG", "-l", "-o", str(hexpath)],
            cwd=HERE, capture_output=True, text=True,
        )
        if result.returncode or not hexpath.exists():
            print(result.stdout[-4000:], result.stderr[-4000:], file=sys.stderr)
            sys.exit("zmac failed")
        labels = {}
        wanted = ("WRTPSG", "RDPSG", "GTSTCK", "GTTRIG", "WRTVDP", "RDVRM",
                  "WRTVRM", "FILVRM", "LDIRVM", "LDIRMV", "CHGMOD", "CHGCLR",
                  "RDVDP", "SI_LOADER", "DCSWAP", "DCEQ9461", "DCEQ946E",
                  "DC92E2", "DC91A0", "DC9163", "DC8967", "DC8B7B",
                  "VDP_ISR", "PIT_ISR", "DUMMY_ISR", "WRAP_A9E2",
                  "DIAGSHIM")
        for line in result.stdout.splitlines():
            tokens = line.split()
            for label in wanted:
                if label + ":" in tokens:
                    for token in tokens:
                        if len(token) == 4 and all(
                            c in "0123456789ABCDEFabcdef" for c in token
                        ):
                            labels[label] = int(token, 16)
                            break
        missing = [label for label in wanted if label not in labels]
        assert not missing, f"labels not found in listing: {missing}"
        image = parse_hex(hexpath.read_text())
        return labels, {a: b for a, b in image.items()
                        if SHIM_ORG <= a < SHIM_END}


def main():
    payload = PAYLOAD.read_bytes()
    # 7-byte prefix, then the "AB" header at $8000 with INIT=$8010 at +2.
    assert payload[7:9] == b"AB", payload[7:9]
    entry = payload[9] | payload[10] << 8
    assert entry == 0x8010, f"header entry {entry:#06x} != $8010"
    game = bytearray(payload[7:7 + IMAGE_SIZE])
    assert len(game) == IMAGE_SIZE

    def off(addr):
        return addr - LOAD

    labels, shim = assemble_shim()

    # Font into the trailing $FF padding (must currently be all $FF).
    font = load_font()
    foff = off(FONT_ADDR)
    assert set(game[foff:foff + len(font)]) == {0xFF}, \
        f"font area ${FONT_ADDR:04X} is not $FF padding"
    game[foff:foff + len(font)] = font

    # CGTABL reads -> LD HL/BC,<font>
    for addr, reg in CGTABL_SITES.items():
        i = off(addr)
        if reg == "HL":
            assert bytes(game[i:i + 3]) == b"\x2A\x04\x00", hex(addr)
            game[i:i + 3] = bytes([0x21, FONT_ADDR & 0xFF, FONT_ADDR >> 8])
        else:
            assert bytes(game[i:i + 4]) == b"\xED\x4B\x04\x00", hex(addr)
            game[i:i + 4] = bytes([0x01, FONT_ADDR & 0xFF, FONT_ADDR >> 8, 0x00])

    # BIOS CALL/JP sites -> shim entries (operand only, opcode preserved).
    patched = 0
    for name, sites in SITES.items():
        old, new = BIOS[name], labels[name]
        for addr in sites:
            i = off(addr)
            assert game[i] in CALL_OPS, \
                f"{name} site {addr:#06x}: opcode {game[i]:#04x}"
            target = game[i + 1] | game[i + 2] << 8
            assert target == old, \
                f"{name} site {addr:#06x}: target {target:#06x} != {old:#06x}"
            game[i + 1] = new & 0xFF
            game[i + 2] = new >> 8
            patched += 1

    # RST $20 / DCOMPR sites -> helper shims.
    for addr, old_bytes, kind, label in RST_PATCHES:
        i = off(addr)
        assert bytes(game[i:i + len(old_bytes)]) == old_bytes, \
            f"RST site {addr:#06x}: {bytes(game[i:i+len(old_bytes)]).hex()}"
        new = labels[label]
        if kind == "JP":
            repl = bytes([0xC3, new & 0xFF, new >> 8])
        elif kind == "CALL":
            repl = bytes([0xCD, new & 0xFF, new >> 8])
        else:
            repl = bytes([0xCD, new & 0xFF, new >> 8, 0x00])
        assert len(repl) == len(old_bytes)
        game[i:i + len(old_bytes)] = repl

    lo, hi = min(shim), max(shim)
    assert SHIM_ORG <= lo and hi < SHIM_END, \
        f"shim range {lo:#06x}-{hi:#06x} outside ${SHIM_ORG:04X}-${SHIM_END-1:04X}"
    assert labels["SI_LOADER"] in shim
    assert STAGE >= 0x81CD, "staging must be inside monitor-accepted RAM"

    image = {STAGE + i: byte for i, byte in enumerate(game)}
    image.update(shim)
    # Zeroed diagnostic snapshot buffer used by DIAGSHIM ($F080-$F08D).
    for i in range(14):
        image[0xF080 + i] = 0
    OUT.write_text(emit_hex(image))
    print(f"patched {patched} BIOS sites, {len(CGTABL_SITES)} CGTABL sites, "
          f"{len(RST_PATCHES)} RST $20 sites")
    print(f"game staged ${STAGE:04X}-${STAGE + len(game) - 1:04X}, "
          f"runs at ${LOAD:04X}-${LOAD + len(game) - 1:04X}, entry ${entry:04X}")
    print(f"shim/loader ${lo:04X}-${hi:04X} ({len(shim)} bytes)")
    print(f"font at ${FONT_ADDR:04X} ({len(font)} bytes)")
    print(f"loader entry: G{labels['SI_LOADER']:04X}")
    print(f"wrote {OUT} ({OUT.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
