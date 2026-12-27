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
Outputs:
  * roms/MANIC_MINER_Z80MF.hex - raw runtime image for monitor R,
    then G<loader> (printed by this script).
  * roms/MANIC_Z80MF.BIN - CF-safe encoded image for monitor L:
    the runtime image XOR-encoded per 256-byte page (zero $FF bytes
    and zero >=6-bit falling bus transitions), plus a bootstrap page
    at $EE00 that decodes it in place and jumps to the loader.
"""
import pathlib
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
PAYLOAD = ROOT / "roms" / "MINER_8980.bin"
OUT = ROOT / "roms" / "MANIC_MINER_Z80MF.hex"
OUT_BIN = ROOT / "roms" / "MANIC_Z80MF.BIN"
LOAD = 0x8980
RUNTIME_ORG = 0x8300
RUNTIME_END = 0xEDFF
RUNTIME_SIZE = RUNTIME_END - RUNTIME_ORG + 1
BOOT_ORG = 0xEE00
BOOT_SIZE = 0x0100
KEYTAB_OFF = 0x0030
PAYLOAD_PAGES = RUNTIME_SIZE // 256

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


def falling_bits(prev_byte, next_byte):
    return bin(prev_byte & (~next_byte & 0xFF)).count("1")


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

    # CF-safe encoded BIN: contiguous raw runtime payload ($8300-$EDFF),
    # XOR-encoded one 256-byte page at a time, followed by a bootstrap page
    # at $EE00-$EEFF.  The keys are chosen so the complete file contains no
    # $FF byte and no >=6-bit falling data-bus transition (the pattern that
    # makes CompactFlash PIO transfers lose bytes through ground bounce).
    assert RUNTIME_SIZE % 256 == 0
    plain_payload = bytearray(RUNTIME_SIZE)
    for addr, value in image.items():
        plain_payload[addr - RUNTIME_ORG] = value

    boot_code = bytes((
        0xF3,                                       # DI
        0x31, RUNTIME_ORG & 0xFF, RUNTIME_ORG >> 8, # LD SP,$8300
        0x21, RUNTIME_ORG & 0xFF, RUNTIME_ORG >> 8, # LD HL,$8300
        0x11, (BOOT_ORG + KEYTAB_OFF) & 0xFF,
        (BOOT_ORG + KEYTAB_OFF) >> 8,               # LD DE,keytab
        0x0E, PAYLOAD_PAGES,                        # LD C,pages
        0x06, 0x00,                                 # LD B,0 (256)
        0x1A,                                       # LD A,(DE)
        0xAE,                                       # XOR (HL)
        0x77,                                       # LD (HL),A
        0x23,                                       # INC HL
        0x10, 0xFA,                                 # DJNZ .-6
        0x13,                                       # INC DE
        0x0D,                                       # DEC C
        0x20, 0xF4,                                 # JR NZ,page loop
        0xC3, loader & 0xFF, loader >> 8,           # JP loader
    ))
    assert len(boot_code) <= KEYTAB_OFF

    encoded_payload = bytearray()
    keys = []
    prev_encoded = 0x55
    prev_key = 0x55
    for page_index in range(PAYLOAD_PAGES):
        page = plain_payload[page_index * 256:(page_index + 1) * 256]
        is_last = page_index == PAYLOAD_PAGES - 1

        def score_key(k, page=page, prev_encoded=prev_encoded,
                      prev_key=prev_key, is_last=is_last):
            ff_count = 0
            bad_transitions = 0
            max_fall = 0
            prev = prev_encoded
            for raw_byte in page:
                encoded_byte = raw_byte ^ k
                if encoded_byte == 0xFF:
                    ff_count += 1
                fall = falling_bits(prev, encoded_byte)
                max_fall = max(max_fall, fall)
                if fall >= 6:
                    bad_transitions += 1
                prev = encoded_byte
            if is_last:
                fall = falling_bits(prev, boot_code[0])
                max_fall = max(max_fall, fall)
                if fall >= 6:
                    bad_transitions += 1
            key_fall = falling_bits(prev_key, k)
            key_bad = key_fall >= 6
            if is_last:
                tail_fall = falling_bits(k, 0x55)
                key_fall = max(key_fall, tail_fall)
                key_bad = key_bad or tail_fall >= 6
            return (ff_count, bad_transitions, 1 if key_bad else 0,
                    max_fall, key_fall, bin(k).count("1"))

        best_key = min(range(255), key=score_key)
        keys.append(best_key)
        encoded_page = bytes(b ^ best_key for b in page)
        encoded_payload.extend(encoded_page)
        prev_encoded = encoded_page[-1]
        prev_key = best_key

    boot_block = bytearray([0x55] * BOOT_SIZE)
    boot_block[:len(boot_code)] = boot_code
    boot_block[KEYTAB_OFF:KEYTAB_OFF + len(keys)] = bytes(keys)

    raw_bin = bytes(encoded_payload) + bytes(boot_block)
    assert len(raw_bin) == RUNTIME_SIZE + BOOT_SIZE == 0x6C00
    assert 0xFF not in raw_bin, "0xFF byte remained in encoded CF image"
    max_fall_all = max(
        falling_bits(raw_bin[i], raw_bin[i + 1])
        for i in range(len(raw_bin) - 1)
    )
    assert max_fall_all <= 5, f"excessive falling transition: {max_fall_all}"
    OUT_BIN.write_bytes(raw_bin)

    print(f"patched {nport} port sites, {nbios} BIOS sites")
    print(f"shim/loader $8300-${hi:04X} ({len(shim)} bytes), "
          f"game $8980-$EDFF ({len(game)} bytes)")
    print(f"loader entry (UART HEX): G{loader:04X}")
    print(f"CF-safe encoded BIN $8300-${BOOT_ORG + BOOT_SIZE - 1:04X} "
          f"({len(raw_bin)} bytes; 0xFF count=0, max falling bits={max_fall_all})")
    print(f"CF entry: G{BOOT_ORG:04X} -> JP ${loader:04X}")
    print(f"wrote {OUT} ({OUT.stat().st_size} bytes) and "
          f"{OUT_BIN} ({OUT_BIN.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
