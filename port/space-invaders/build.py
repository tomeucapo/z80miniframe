#!/usr/bin/env python3
"""Build the Z80MiniFrame load image for the MSX Space Invaders binary."""
import pathlib
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
PAYLOAD = ROOT / "roms" / "SPACEINV.BIN"
OUT = ROOT / "roms" / "SPACE_INVADERS_Z80MF.hex"

LOAD = 0x8000
IMAGE_SIZE = 0x4000
SHIM_LIMIT = 0x8700
GAME_END = 0xBFFF
PORT_SITES = (0x9984, 0x9A1C)
BIOS = {
    "WRTPSG": 0x0093,
    "RDPSG": 0x0096,
    "GTSTCK": 0x00D5,
    "GTTRIG": 0x00D8,
}
SITES = {
    "WRTPSG": [0xAA2C, 0xAA54, 0xAACD, 0xAAD2, 0xAAF4, 0xABAE,
               0xABB3, 0xABFB, 0xAC03, 0xAC08, 0xAC4A, 0xAC64],
    "RDPSG": [0xAA22, 0xAAAA, 0xAAB0, 0xAAD7, 0xAC3F],
    "GTSTCK": [0x866D, 0x867D, 0x990B],
    "GTTRIG": [0x86A8, 0x86AD, 0x86BE, 0x9955],
}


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


def assemble_shim():
    with tempfile.TemporaryDirectory(prefix="space-invaders-") as tmp:
        hexpath = pathlib.Path(tmp) / "shim.hex"
        result = subprocess.run(
            ["zmac", "shim.asm", "-l", "-o", str(hexpath)],
            cwd=HERE, capture_output=True, text=True,
        )
        if result.returncode or not hexpath.exists():
            print(result.stdout[-3000:], result.stderr[-3000:], file=sys.stderr)
            sys.exit("zmac failed")
        labels = {}
        wanted = ("WRTPSG", "RDPSG", "SNSMAT", "GTSTCK", "GTTRIG",
                  "SI_LOADER")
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
        return labels, {a: b for a, b in image.items() if 0x8300 <= a < 0x8800}


def main():
    payload = PAYLOAD.read_bytes()
    if len(payload) < IMAGE_SIZE:
        sys.exit(f"{PAYLOAD} is too small: {len(payload)} bytes")
    game = bytearray(payload[:IMAGE_SIZE])

    labels, shim = assemble_shim()
    shims = {name: labels[name] for name in BIOS}

    # Redirect the MSX VDP ports used by the game to the Z80AIO ports.
    for address in PORT_SITES:
        offset = address - LOAD
        expected = bytes((0x3E, 0x98))
        assert game[offset:offset + 2] == expected, (
            f"VDP port site {address:#06x}: "
            f"{game[offset:offset + 2].hex()} != {expected.hex()}"
        )
        game[offset + 1] = 0x4E

    # Redirect audited BIOS calls to the reused Manic Miner shims.
    patched = 0
    for name, sites in SITES.items():
        old = BIOS[name]
        new = shims[name]
        for address in sites:
            offset = address - LOAD
            assert game[offset] in (0xCD, 0xC3), (
                f"{name} site {address:#06x}: unexpected opcode "
                f"{game[offset]:#04x}"
            )
            target = game[offset + 1] | game[offset + 2] << 8
            assert target == old, (
                f"{name} site {address:#06x}: target {target:#06x} "
                f"!= {old:#06x}"
            )
            game[offset + 1] = new & 0xFF
            game[offset + 2] = new >> 8
            patched += 1

    # Drop the ROM's 16 KiB padding; only the load image belongs in RAM.
    assert GAME_END - LOAD + 1 == len(game)
    lo, hi = min(shim), max(shim)
    assert 0x8300 <= lo and hi < SHIM_LIMIT, (
        f"shim range {lo:#06x}-{hi:#06x} collides with game"
    )
    assert len(shim) <= 0x400, (
        f"shim grew beyond backup area: {len(shim)} bytes"
    )
    assert labels["SI_LOADER"] in shim

    image = {LOAD + i: byte for i, byte in enumerate(game)}
    image.update(shim)
    # The shim workspace shares the game's initial block. The loader restores
    # those 768 original bytes from a private copy appended by shim.asm.
    OUT.write_text(emit_hex(image))
    print(f"patched {len(PORT_SITES)} VDP port sites, {patched} BIOS sites")
    print(f"shim/loader ${lo:04X}-${hi:04X} ({len(shim)} bytes)")
    print(f"game ${LOAD:04X}-${LOAD + len(game) - 1:04X}")
    print(f"loader entry: G{labels['SI_LOADER']:04X}")
    print(f"wrote {OUT} ({OUT.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
