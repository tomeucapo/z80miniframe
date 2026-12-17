#!/usr/bin/env python3
"""Build the Z80MiniFrame load image for MSX Manic Miner.

Reads the clean BLOAD image of the game (load $8980, end $EDFF,
exec $98FB - see README.md), patches:

  * every ``LD A,($0006)`` / ``LD A,($0007)`` (MSX BIOS VDP port
    bytes) to ``LD A,$4E`` - the Z80AIO VDP data port.  Code that
    then does INC A gets $4F (control), and the self-patching
    loop in the game's $8980 routine adds $4E to the port
    immediates of its $F263 block.
  * every CALL/JP to the five BIOS routines the game uses
    (WRTPSG $0093, RDPSG $0096, SNSMAT $0141, GTSTCK $00D5,
    GTTRIG $00D8) to the shims in shim.asm.

Sites were enumerated by recursive disassembly from the entry
point $98FB; every patch asserts the original bytes first.
Output: roms/MANIC_MINER_Z80MF.hex (Intel HEX for monitor R,
then G<loader>, printed by this script).
"""
import pathlib
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
PAYLOAD = ROOT / "roms" / "MINER_8980.bin"
OUT = ROOT / "roms" / "MANIC_MINER_Z80MF.hex"
LOAD = 0x8980

SH_M = {}  # filled from the zmac listing (see assemble_shim)
BIOS = {"WRTPSG": 0x0093, "RDPSG": 0x0096, "SNSMAT": 0x0141,
        "GTSTCK": 0x00D5, "GTTRIG": 0x00D8}
SITES = {
    "WRTPSG": [0x9584, 0x958A, 0x95D8, 0x95DD, 0x9809, 0x9834, 0x9839,
               0x9873, 0x987F, 0x990E, 0x9A7F, 0x9DE2, 0x9DF2, 0x9EAC,
               0x9EB6, 0x9FF1, 0xA002],
    "RDPSG":  [0x97FD, 0x986B, 0x9877, 0x9904, 0x9A70],
    "SNSMAT": [0x96ED, 0x96FA, 0x9709, 0x9712, 0x9ADA, 0x9C9B, 0x9D15,
               0x9D25, 0x9D36, 0x9D4E, 0x9D70, 0x9D8B, 0x9DA0, 0x9F7C],
    "GTSTCK": [0x96CF],
    "GTTRIG": [0x96DF],
}
PORT_SITES = {0x0006: [0x89CF, 0x8AFC, 0x8BC9, 0x9896],
              0x0007: [0x8998, 0x89B4, 0x98D9]}


def hex_record(addr, data):
    n = len(data)
    cks = (-(n + (addr >> 8) + (addr & 0xFF) + sum(data))) & 0xFF
    return ":%02X%04X00%s%02X" % (n, addr, data.hex().upper(), cks)


def parse_hex(text):
    """Return {address: byte} for a simple Intel HEX file."""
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
        if typ == 0x00:
            for i, b in enumerate(data):
                a = base + addr + i
                if a in out and out[a] != b:
                    raise ValueError(f"overlapping HEX records at {a:#x}")
                out[a] = b
        elif typ == 0x02:
            base = (data[0] << 8 | data[1]) << 4
        elif typ == 0x04:
            base = (data[0] << 8 | data[1]) << 16
        elif typ == 0x01:
            break
    return out


def emit_hex(image):
    lines = []
    addrs = sorted(image)
    start = prev = addrs[0]
    chunk = bytearray()
    for a in addrs:
        if a != prev or len(chunk) == 16:
            lines.append(hex_record(start, bytes(chunk)))
            start, chunk = a, bytearray()
        chunk.append(image[a])
        prev = a + 1
    if chunk:
        lines.append(hex_record(start, bytes(chunk)))
    lines.append(":00000001FF")
    return "\n".join(lines) + "\n"


def assemble_shim():
    """Assemble shim.asm; return ({label: addr}, {addr: byte})."""
    import tempfile
    hexpath = pathlib.Path(tempfile.mkdtemp()) / "shim.hex"
    r = subprocess.run(["zmac", "shim.asm", "-l", "-o", str(hexpath)],
                       cwd=HERE, capture_output=True, text=True)
    if r.returncode != 0 or not hexpath.exists():
        print(r.stdout[-3000:], r.stderr[-3000:], file=sys.stderr)
        sys.exit("zmac failed")
    addrs = {}
    want = ["WRTPSG", "RDPSG", "SNSMAT", "GTSTCK", "GTTRIG", "LOADER"]
    for line in r.stdout.splitlines():
        toks = line.split()
        for lab in want:
            if lab + ":" in toks:
                for tok in toks:
                    if len(tok) == 4 and all(c in "0123456789ABCDEFabcdef"
                                             for c in tok):
                        addrs[lab] = int(tok, 16)
                        break
    missing = [w for w in want if w not in addrs]
    assert not missing, f"labels not found in listing: {missing}"
    return addrs, parse_hex(hexpath.read_text())


def main():
    labels, shim = assemble_shim()
    loader = labels["LOADER"]
    SH_M.update({k: labels[k] for k in
                 ("WRTPSG", "RDPSG", "SNSMAT", "GTSTCK", "GTTRIG")})
    game = bytearray(PAYLOAD.read_bytes())
    assert len(game) == 0xEDFF - LOAD + 1, len(game)

    def off(addr):
        return addr - LOAD

    # VDP port byte reads -> LD A,$4E ; NOP
    for var, sites in PORT_SITES.items():
        expect = bytes([0x3A, var & 0xFF, var >> 8])
        for site in sites:
            i = off(site)
            assert bytes(game[i:i + 3]) == expect, \
                f"port site {site:#x}: {game[i:i+3].hex()} != {expect.hex()}"
            game[i:i + 3] = bytes([0x3E, 0x4E, 0x00])
    nport = sum(len(v) for v in PORT_SITES.values())

    # BIOS CALL/JP sites -> shim entries
    nbios = 0
    for name, sites in SITES.items():
        old, new = BIOS[name], SH_M[name]
        for site in sites:
            i = off(site)
            assert game[i] in (0xCD, 0xC3), f"{name} site {site:#x}: opcode {game[i]:#x}"
            assert (game[i + 1] | game[i + 2] << 8) == old, \
                f"{name} site {site:#x}: target {game[i+1] | game[i+2]<<8:#x}"
            game[i + 1] = new & 0xFF
            game[i + 2] = new >> 8
            nbios += 1

    assert shim, "empty shim hex"
    lo, hi = min(shim), max(shim)
    assert 0x8300 <= lo and hi < LOAD, f"shim range {lo:#x}-{hi:#x} collides"
    assert loader in shim, "loader entry missing"

    image = {LOAD + i: b for i, b in enumerate(game)}
    image.update(shim)
    OUT.write_text(emit_hex(image))
    print(f"patched {nport} port sites, {nbios} BIOS sites")
    print(f"shim/loader $8300-${hi:04X} ({len(shim)} bytes), "
          f"game $8980-$EDFF ({len(game)} bytes)")
    print(f"loader entry: G{loader:04X}")
    print(f"wrote {OUT} ({OUT.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
