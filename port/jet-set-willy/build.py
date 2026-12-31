#!/usr/bin/env python3
"""Build the Z80MiniFrame (Z80AIO) monitor-loadable image for MSX Jet Set Willy.

Why relocation from $4000-$7FFF to $8000-$BFFF is required:
  * On Z80MiniFrame, $0000-$7FFF is the 32 KiB firmware EPROM and $8000-$FFFF
    is the 32 KiB RAM.  An MSX $4000-$7FFF cartridge cannot be copied to
    $4000-$7FFF because that range is read-only EPROM containing BASIC/firmware.
  * Jet Set Willy uses $C000-$CFFF for game state and the $C141 VRAM blitter,
    $D000-$DFFF for the background bitmap buffer, and $E000-$EFFF for the live
    frame bitmap buffer, leaving $8000-$BFFF (16 KiB) and $F000-$FDFF free.
  * Because monitor R accepts $81F3-$FDFF, monitor W/L call CVT83 (which writes
    TMPBFR1..TMPBFR4 at $827D-$8283), and CompactFlash PIO transfers on the
    board can double-strobe on full-swing $FF->$00 bus transitions, staging
    begins at $8300 in a single contiguous $4900-byte block ($8300-$CBFF,
    18,688 bytes) with per-page XOR encoding eliminating all $FF bytes and all
    >=6-bit falling transitions:
      - $8300-$83FF: 256-byte bootstrap + 72-byte page XOR key table
      - $8400-$C3FF: XOR-encoded relocated 16 KiB game ($8000-$BFFF at runtime)
      - $C400-$C7FF: XOR-encoded LOADER + BIOS shims ($F000-$F3FF at runtime)
      - $C800-$CBFF: XOR-encoded ASCII 8x8 font ($F400-$F7FF at runtime)
    Both monitor R and CF load L use $8300, and execution starts with G8300.

Patches applied (all verified against expected original bytes and post-audited
by recursive disassembly of the relocated image):
  1. Cartridge header entry word at $4002 ($4004 -> $8004).
  2. VDP port read at $40AD (`LD A,($0007)` -> `LD A,$4E ; NOP`), which the
     game's own startup stores into the two `OUT (n),A` sites at $C151/$C16D.
  3. All 29 CALL/JP sites to the 12 MSX BIOS routines used by the game
     (WRTVDP, WRTVRM, SETWRT, FILVRM, CHGMOD, CLRSPR, GRPPRT, GICINI, WRTPSG,
     CHSNS, CHGET, GTSTCK, GTTRIG) -> standalone shims in shim.asm ($F000+).
  4. All 138 internal ROM CALL/JP/CALL cc/JP cc targets ($4000-$7FFF -> +$4000).
  5. All 15 immediate 16-bit ROM data pointers ($4000-$7FFF -> +$4000), keeping
     the 3 non-pointer constants ($5040, $6040 pixel coords; $7171 attributes).
  6. Both 8-bit high-byte ROM page loads ($437D `LD D,$6A` -> `$AA`,
     $43CB `LD D,$69` -> `$A9`).
  7. Sprite ROM page byte (+5) in all type-1/2 guardian records at $4DAE-$512D
     ($6A..$7F -> $AA..$BF).
"""
from collections import deque
import pathlib
import re
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
PAYLOAD = ROOT / "roms" / "JET_SET_WILLY.rom"
FONT_SRC = ROOT / "source" / "include" / "vdp" / "font88.inc"
OUT = ROOT / "roms" / "JET_SET_WILLY_Z80MF.hex"
OUT_BIN = ROOT / "roms" / "JSW.BIN"

ORIG_BASE = 0x4000
NEW_BASE = 0x8000
RELOC_DELTA = NEW_BASE - ORIG_BASE
BOOT_ORG = 0x8300        # above BASIC_WRKSPC/TMPBFR1..5 ($827D-$8285) and STLOOK ($82FC)
BOOT_SIZE = 0x0100       # 256-byte bootstrap + 72-byte per-page XOR key table
KEYTAB_OFF = 0x0030
STAGE_BASE = BOOT_ORG + BOOT_SIZE     # $8400-$C3FF (64 pages)
IMAGE_SIZE = 0x4000
HIGH_STAGE = STAGE_BASE + IMAGE_SIZE  # $C400-$CBFF (8 pages) -> copied to $F000-$F7FF
HIGH_SIZE = 0x0800
PAYLOAD_PAGES = (IMAGE_SIZE + HIGH_SIZE) // 256  # 72 pages

LOADER_ORG = 0xF000
SHIM_LIMIT = 0xF3C0      # below $F3C9 GRPCOL; 512-byte stack sits at $F800-$FA00
STACK_TOP = 0xFA00
FONT_ORG = 0xF400
FONT_SIZE = 0x0400       # ASCII 0..127 (128 * 8 bytes)

MONITOR_MIN = 0x81F3     # TEMPSTACK+1 ($81F2+1) in current firmware; $8300 is safe everywhere
MONITOR_MAX = 0xFDFF

CODE_RANGES = (
    (0x4004, 0x4BE8),    # main game code
    (0x4C1B, 0x4CE3),    # input, clock, VRAM, string helpers
    (0x6A00, 0x6A40),    # room bitstream unpacker
    (0x7046, 0x7080),    # PSG sound effects & music note writer
)

BIOS = {
    "WRTVDP": 0x0047,
    "WRTVRM": 0x004D,
    "SETWRT": 0x0053,
    "FILVRM": 0x0056,
    "CHGMOD": 0x005F,
    "CLRSPR": 0x0069,
    "GRPPRT": 0x008D,
    "GICINI": 0x0090,
    "WRTPSG": 0x0093,
    "CHSNS":  0x009C,
    "CHGET":  0x009F,
    "GTSTCK": 0x00D5,
    "GTTRIG": 0x00D8,
}

# Every MSX BIOS CALL/JP site in the cartridge (including $4BEB/$4C06 in the
# $4BE8->$C141 RAM blitter block).
BIOS_SITES = {
    "CHGMOD": [0x4009],
    "WRTVDP": [0x400F],
    "CLRSPR": [0x4012],
    "GICINI": [0x4015],
    "WRTPSG": [0x4020, 0x4343, 0x47DC, 0x4844, 0x7061, 0x7074, 0x7078, 0x707D],
    "CHSNS":  [0x42A3],
    "CHGET":  [0x42A8],
    "GRPPRT": [0x430D, 0x4314, 0x445D, 0x4463, 0x4C5E],
    "SETWRT": [0x4BEB, 0x4C06],
    "GTSTCK": [0x4C37, 0x4C3E],
    "WRTVRM": [0x4C6C, 0x4C72],
    "GTTRIG": [0x4C86, 0x4C8C],
    "FILVRM": [0x4C94, 0x4CB2],
}

# Audited 16-bit immediate ROM data pointers (orig_instruction_addr: orig_ptr).
ROM_IMM16_PTRS = {
    0x4018: 0x7040,      # 6-byte PSG init table (R7..R12)
    0x4027: 0x5000,      # "Jet Set Willy" title string (step +8)
    0x4053: 0x4BE8,      # $C141 VRAM blitter code block ($33 bytes)
    0x405D: 0x4D0C,      # $C6AD item room table ($47 bytes)
    0x4067: 0x4D53,      # $C7AD item pos + initial clock ($5B bytes)
    0x4071: 0x4CE3,      # $C900 RLE-compressed rope swing table
    0x40D2: 0x5070,      # "Items collected 00 Time" string (step +8)
    0x40E8: 0x7300,      # Willy sprite bitmap for status-bar life icons
    0x4102: 0x512E,      # compressed room definitions base
    0x4105: 0x6943,      # per-room compressed byte-length table
    0x4132: 0x625B,      # 8x8 room tile graphics base
    0x426F: 0x4DAE,      # 8-byte guardian definitions base
    0x4329: 0x4DB0,      # 64-note music table (interleaved at byte +2)
    0x4A40: 0x4FB0,      # "Game Over" string (step +8)
    0x4ABA: 0x7300,      # Willy / flying-pig ($7600) player sprites
}

# Immediate 16-bit values in $4000-$7FFF that are NOT ROM addresses:
#   $402A: LD DE,$5040 -> (X=80, Y=64) pixel coords for "Jet Set Willy"
#   $4388: LD HL,$7171 -> two TMS9918 cyan-on-black attribute bytes
#   $4A43: LD DE,$6040 -> (X=96, Y=64) pixel coords for "Game Over"
NON_PTR_IMM16 = {
    0x402A: 0x5040,
    0x4388: 0x7171,
    0x4A43: 0x6040,
}

# Audited 8-bit ROM page high-byte loads (`LD D, page`).
ROM_PAGE_LOADS = {
    0x437D: 0x6A,        # room $23 special graphics at $6A80..$6AEF
    0x43CB: 0x69,        # Master Bedroom Maria/toilet graphics at $6980..$69FF
}

CTRL_OPCODES = {
    0xC3, 0xCD,
    0xC2, 0xCA, 0xD2, 0xDA, 0xE2, 0xEA, 0xF2, 0xFA,
    0xC4, 0xCC, 0xD4, 0xDC, 0xE4, 0xEC, 0xF4, 0xFC,
}


def disasm_len_and_refs(buf, pc, base):
    """Decode one Z80 instruction at `pc` in `buf` (loaded at `base`).

    Returns (length, operand_offset_or_None, kind, target_or_val, fallthrough).
    """
    off = pc - base
    b0 = buf[off]

    def b(k):
        return buf[off + k]

    def w(k):
        return b(k) | (b(k + 1) << 8)

    def rel(k):
        d = b(k)
        return pc + k + 1 + (d - 256 if d >= 128 else d)

    if b0 in (0xDD, 0xFD):
        b1 = b(1)
        if b1 == 0xCB:
            return (4, None, "ixcb", None, True)
        if b1 == 0x21:
            return (4, 2, "imm16", w(2), True)
        if b1 in (0x22, 0x2A):
            return (4, 2, "mem16", w(2), True)
        if b1 == 0x36:
            return (4, None, "ix", None, True)
        if b1 in (0x09, 0x19, 0x29, 0x39, 0x23, 0x2B, 0xE1, 0xE3, 0xE5, 0xF9,
                  0x24, 0x25, 0x2C, 0x2D):
            return (2, None, "ix", None, True)
        if b1 == 0xE9:
            return (2, None, "jp_ix", None, False)
        if b1 in (0x26, 0x2E, 0x34, 0x35):
            return (3, None, "ix", None, True)
        if 0x40 <= b1 <= 0x7F and b1 != 0x76:
            dst, src = (b1 >> 3) & 7, b1 & 7
            return (3 if (dst == 6 or src == 6) else 2, None, "ix", None, True)
        if 0x80 <= b1 <= 0xBF:
            z = b1 & 7
            if z == 6:
                return (3, None, "ix", None, True)
            if z in (4, 5):
                return (2, None, "ix", None, True)
        raise AssertionError(f"unsupported DD/FD opcode at ${pc:04X}: {b0:02X} {b1:02X}")

    if b0 == 0xCB:
        return (2, None, "cb", None, True)

    if b0 == 0xED:
        b1 = b(1)
        if (b1 & 0xCF) == 0x43:
            return (4, 2, "mem16", w(2), True)
        if b1 in (0x45, 0x4D):
            return (2, None, "ed_ret", None, False)
        return (2, None, "ed", None, True)

    if b0 in (0x00, 0x07, 0x08, 0x0F, 0x17, 0x1F, 0x27, 0x2F, 0x37, 0x3F,
              0x76, 0xD9, 0xE3, 0xEB, 0xF3, 0xF9, 0x02, 0x12, 0x0A, 0x1A):
        return (1, None, "op", None, True)
    if b0 == 0xFB:
        return (1, 0, "ei", None, True)
    if b0 in (0xC9, 0xE9):
        return (1, None, "ret" if b0 == 0xC9 else "jp_hl", None, False)
    if b0 == 0x10 or b0 in (0x20, 0x28, 0x30, 0x38):
        return (2, 1, "jr_cc", rel(1), True)
    if b0 == 0x18:
        return (2, 1, "jr", rel(1), False)
    if (b0 & 0xCF) == 0x01:
        return (3, 1, "imm16", w(1), True)
    if (b0 & 0xCF) in (0x09, 0x03, 0x0B):
        return (1, None, "rp", None, True)
    if (b0 & 0xC7) in (0x04, 0x05):
        return (1, None, "r8", None, True)
    if (b0 & 0xC7) == 0x06:
        return (2, 1, "imm8", b(1), True)
    if b0 in (0x22, 0x2A, 0x32, 0x3A):
        return (3, 1, "mem16", w(1), True)
    if 0x40 <= b0 <= 0xBF:
        return (1, None, "alu", None, True)
    if (b0 & 0xC7) == 0xC0 or (b0 & 0xCF) in (0xC1, 0xC5):
        return (1, None, "stk", None, True)
    if b0 in CTRL_OPCODES:
        return (3, 1, "ctrl", w(1), b0 != 0xC3)
    if (b0 & 0xC7) == 0xC6:
        return (2, 1, "alu8", b(1), True)
    if (b0 & 0xC7) == 0xC7:
        return (1, 0, "rst", b0 & 0x38, True)
    if b0 in (0xD3, 0xDB):
        return (2, 1, "io", b(1), True)
    raise AssertionError(f"unsupported opcode at ${pc:04X}: {b0:02X}")


def hex_record(addr, data):
    n = len(data)
    checksum = (-(n + (addr >> 8) + (addr & 0xFF) + sum(data))) & 0xFF
    return f":{n:02X}{addr:04X}00{data.hex().upper()}{checksum:02X}"


def emit_hex(image):
    lines = []
    addresses = sorted(image)
    start = previous = addresses[0]
    chunk = bytearray()
    for addr in addresses:
        if addr != previous or len(chunk) == 16:
            lines.append(hex_record(start, bytes(chunk)))
            start, chunk = addr, bytearray()
        chunk.append(image[addr])
        previous = addr + 1
    if chunk:
        lines.append(hex_record(start, bytes(chunk)))
    lines.append(":00000001FF")
    return "\n".join(lines) + "\n"


def parse_hex(text):
    result = {}
    for line in text.splitlines():
        line = line.strip()
        if not line.startswith(":"):
            continue
        raw = bytes.fromhex(line[1:])
        count, addr, kind = raw[0], (raw[1] << 8) | raw[2], raw[3]
        assert len(raw) == count + 5, f"malformed HEX record: {line}"
        assert sum(raw) & 0xFF == 0, f"HEX checksum error: {line}"
        if kind == 0:
            for i, value in enumerate(raw[4:4 + count]):
                absolute = addr + i
                if absolute in result and result[absolute] != value:
                    raise ValueError(f"overlapping HEX data at ${absolute:04X}")
                result[absolute] = value
        elif kind == 1:
            break
        else:
            raise AssertionError(f"unexpected HEX record type {kind}")
    return result


def validate_hex(text, expected):
    seen = {}
    eof = False
    for line in text.splitlines():
        if not line.startswith(":"):
            continue
        raw = bytes.fromhex(line[1:])
        count, addr, kind = raw[0], (raw[1] << 8) | raw[2], raw[3]
        assert len(raw) == count + 5, f"malformed Intel HEX record: {line}"
        assert sum(raw) & 0xFF == 0, f"checksum mismatch: {line}"
        if kind == 0:
            assert MONITOR_MIN <= addr and addr + count - 1 <= MONITOR_MAX, (
                f"monitor rejects record ${addr:04X}-${addr + count - 1:04X}"
            )
            for offset, value in enumerate(raw[4:4 + count]):
                absolute = addr + offset
                assert absolute not in seen, f"overlap at ${absolute:04X}"
                seen[absolute] = value
        elif kind == 1:
            assert count == 0
            eof = True
            break
        else:
            raise AssertionError(f"unsupported HEX record type {kind}")
    assert eof, "missing Intel HEX EOF record"
    assert seen == expected, "Intel HEX output does not match built image"


def load_ascii_font():
    text = FONT_SRC.read_text()
    body = text.split("CHARSET88:", 1)[1]
    values = [int(x, 16) for x in re.findall(r"\$([0-9A-Fa-f]{2})", body)]
    assert len(values) == 2048, f"font88 has {len(values)} bytes, expected 2048"
    return bytes(values[:FONT_SIZE])


def assemble_shim():
    wanted = ("LOADER",) + tuple(BIOS.keys())
    with tempfile.TemporaryDirectory(prefix="jsw-") as tmp:
        hexpath = pathlib.Path(tmp) / "shim.hex"
        result = subprocess.run(
            ["zmac", "shim.asm", "-l", "-o", str(hexpath)],
            cwd=HERE, capture_output=True, text=True,
        )
        if result.returncode or not hexpath.exists():
            print(result.stdout[-4000:], result.stderr[-4000:], file=sys.stderr)
            raise SystemExit("zmac failed")
        labels = {}
        for line in result.stdout.splitlines():
            tokens = line.split()
            for name in wanted:
                if name + ":" in tokens:
                    for token in tokens:
                        if len(token) == 4 and all(
                            ch in "0123456789ABCDEFabcdef" for ch in token
                        ):
                            labels[name] = int(token, 16)
                            break
        missing = [name for name in wanted if name not in labels]
        assert not missing, f"missing labels in shim.asm: {missing}"
        return labels, parse_hex(hexpath.read_text())


def audit_relocated_image(relocated, shim_addrs):
    """Recursively disassemble relocated $8000-$BFFF image and $C141 blitter."""
    q = deque([NEW_BASE + 4])
    visited = {}
    while q:
        pc = q.popleft()
        while NEW_BASE <= pc < NEW_BASE + IMAGE_SIZE and pc not in visited:
            ln, _, kind, val, ft = disasm_len_and_refs(relocated, pc, NEW_BASE)
            visited[pc] = (ln, kind, val)
            assert kind not in ("ei", "rst", "jp_hl", "jp_ix"), (
                f"unexpected {kind} at relocated ${pc:04X}"
            )
            if kind == "ctrl":
                assert val >= NEW_BASE, (
                    f"unpatched low-ROM CALL/JP at ${pc:04X} -> ${val:04X}"
                )
                if NEW_BASE <= val < NEW_BASE + IMAGE_SIZE and val not in visited:
                    q.append(val)
            elif kind in ("jr", "jr_cc"):
                assert NEW_BASE <= val < NEW_BASE + IMAGE_SIZE
                if val not in visited:
                    q.append(val)
            elif kind == "mem16":
                assert val >= 0xC000, (
                    f"unexpected low-memory access at ${pc:04X} -> ${val:04X}"
                )
            elif kind == "imm16":
                orig_pc = pc - RELOC_DELTA
                if 0x4000 <= val < 0x8000:
                    assert orig_pc in NON_PTR_IMM16 and NON_PTR_IMM16[orig_pc] == val, (
                        f"unrelocated $4000-$7FFF immediate at ${pc:04X}: ${val:04X}"
                    )
            if not ft:
                break
            pc += ln

    # Also audit the $C141 VRAM blitter block copied from $8BE8 ($33 bytes).
    blitter = relocated[0x4BE8 - ORIG_BASE:0x4BE8 - ORIG_BASE + 0x33]
    pc = 0xC141
    while pc < 0xC141 + 0x33:
        ln, _, kind, val, _ = disasm_len_and_refs(blitter, pc, 0xC141)
        if kind == "ctrl":
            assert val in shim_addrs or 0xC141 <= val < 0xC141 + 0x33, (
                f"unpatched CALL/JP in $C141 blitter at ${pc:04X} -> ${val:04X}"
            )
        pc += ln

    return len(visited)


def main():
    rom = bytearray(PAYLOAD.read_bytes())
    assert len(rom) == IMAGE_SIZE, f"expected 16 KiB ROM, got {len(rom)}"
    assert rom[:4] == bytes((0x41, 0x42, 0x04, 0x40)), (
        f"unexpected cartridge header: {rom[:4].hex()}"
    )

    labels, shim = assemble_shim()
    assert labels["LOADER"] == LOADER_ORG
    assert min(shim) == LOADER_ORG and max(shim) < SHIM_LIMIT, (
        f"shim ${min(shim):04X}-${max(shim):04X} exceeds stack guard ${SHIM_LIMIT:04X}"
    )

    patched = bytearray(rom)

    def put_u16(orig_addr, value):
        off = orig_addr - ORIG_BASE
        patched[off] = value & 0xFF
        patched[off + 1] = (value >> 8) & 0xFF

    def get_u16(orig_addr):
        off = orig_addr - ORIG_BASE
        return patched[off] | (patched[off + 1] << 8)

    # 1. Update cartridge header entry pointer ($4004 -> $8004).
    put_u16(0x4002, 0x8004)

    # 2. Patch VDP data-write port read at $40AD: LD A,($0007) -> LD A,$4E ; NOP
    port_off = 0x40AD - ORIG_BASE
    assert bytes(patched[port_off:port_off + 3]) == bytes((0x3A, 0x07, 0x00)), (
        f"unexpected bytes at $40AD: {patched[port_off:port_off + 3].hex()}"
    )
    patched[port_off:port_off + 3] = bytes((0x3E, 0x4E, 0x00))

    # 3. Patch all 29 MSX BIOS CALL/JP sites to shim.asm entry points.
    bios_site_set = set()
    n_bios = 0
    for name, sites in BIOS_SITES.items():
        expected_target = BIOS[name]
        new_target = labels[name]
        for site in sites:
            assert site not in bios_site_set, f"duplicate BIOS site ${site:04X}"
            bios_site_set.add(site)
            off = site - ORIG_BASE
            assert patched[off] in (0xCD, 0xC3), (
                f"{name} at ${site:04X}: unexpected opcode ${patched[off]:02X}"
            )
            actual_target = get_u16(site + 1)
            assert actual_target == expected_target, (
                f"{name} at ${site:04X}: target ${actual_target:04X} != ${expected_target:04X}"
            )
            put_u16(site + 1, new_target)
            n_bios += 1

    # 4 & 5. Walk all code ranges to relocate internal $4000-$7FFF CALL/JP
    # targets and audited immediate 16-bit ROM data pointers.
    n_ctrl_reloc = 0
    n_imm_reloc = 0
    seen_imm_ptrs = set()
    for lo, hi in CODE_RANGES:
        pc = lo
        while pc < hi:
            ln, op_off, kind, val, _ = disasm_len_and_refs(rom, pc, ORIG_BASE)
            if kind == "ctrl" and pc not in bios_site_set:
                if ORIG_BASE <= val < ORIG_BASE + IMAGE_SIZE:
                    put_u16(pc + op_off, val + RELOC_DELTA)
                    n_ctrl_reloc += 1
                else:
                    assert val == 0xC141, (
                        f"unexpected external CALL/JP at ${pc:04X} -> ${val:04X}"
                    )
            elif kind == "imm16":
                if pc in ROM_IMM16_PTRS:
                    assert val == ROM_IMM16_PTRS[pc], (
                        f"imm16 mismatch at ${pc:04X}: ${val:04X}"
                    )
                    put_u16(pc + op_off, val + RELOC_DELTA)
                    seen_imm_ptrs.add(pc)
                    n_imm_reloc += 1
                elif ORIG_BASE <= val < ORIG_BASE + IMAGE_SIZE:
                    assert pc in NON_PTR_IMM16 and NON_PTR_IMM16[pc] == val, (
                        f"unaudited $4000-$7FFF imm16 at ${pc:04X}: ${val:04X}"
                    )
            pc += ln
        assert pc == hi, f"code range ${lo:04X}-${hi:04X} misaligned at ${pc:04X}"

    assert seen_imm_ptrs == set(ROM_IMM16_PTRS), (
        f"missed ROM_IMM16_PTRS: {set(ROM_IMM16_PTRS) - seen_imm_ptrs}"
    )

    # 6. Relocate 8-bit high-byte ROM page loads (`LD D, page`).
    for site, orig_page in ROM_PAGE_LOADS.items():
        off = site - ORIG_BASE
        assert bytes(patched[off:off + 2]) == bytes((0x16, orig_page)), (
            f"unexpected LD D,n at ${site:04X}: {patched[off:off + 2].hex()}"
        )
        patched[off + 1] = orig_page + (RELOC_DELTA >> 8)

    # 7. Relocate guardian sprite ROM page bytes (+5) in $4DAE-$512D.
    n_guard_reloc = 0
    for rec_addr in range(0x4DAE, 0x512E, 8):
        off = rec_addr - ORIG_BASE
        gtype = patched[off] & 0x07
        page = patched[off + 5]
        if gtype in (1, 2):
            assert 0x6A <= page <= 0x7F, (
                f"unexpected guardian sprite page at ${rec_addr:04X}: ${page:02X}"
            )
            patched[off + 5] = page + (RELOC_DELTA >> 8)
            n_guard_reloc += 1
        else:
            assert page == 0x00, (
                f"unexpected non-zero byte +5 in type-{gtype} record ${rec_addr:04X}: ${page:02X}"
            )

    # 8. Audit the relocated image via recursive disassembly before staging.
    n_audited = audit_relocated_image(patched, set(labels.values()))

    # 9. Assemble final contiguous monitor/CF-loadable image at $8300-$CBFF.
    #    Each 256-byte page of the $4800-byte payload ($8400-$CBFF) is XORed
    #    with an optimal byte key in KEYTAB ($8330-$8377) so that the entire
    #    binary contains ZERO $FF bytes and ZERO >=6-bit falling transitions
    #    (preventing CF PIO ground-bounce byte loss on $FF->$00 transitions).
    font = load_ascii_font()
    high_block = bytearray(HIGH_SIZE)
    for addr, val in shim.items():
        high_block[addr - LOADER_ORG] = val
    high_block[FONT_ORG - LOADER_ORG:FONT_ORG - LOADER_ORG + FONT_SIZE] = font

    plain_payload = bytes(patched) + bytes(high_block)
    assert len(plain_payload) == PAYLOAD_PAGES * 256 == 0x4800

    keytab_addr = BOOT_ORG + KEYTAB_OFF
    boot_code = bytes((
        0xF3,                                       # DI
        0x31, STACK_TOP & 0xFF, STACK_TOP >> 8,     # LD SP, $FA00
        0x21, STAGE_BASE & 0xFF, STAGE_BASE >> 8,   # LD HL, $8400
        0x11, keytab_addr & 0xFF, keytab_addr >> 8, # LD DE, $8330
        0x0E, PAYLOAD_PAGES,                        # LD C, 72
        # DEC_PG:
        0x06, 0x00,                                 # LD B, 0 (256 bytes)
        # DEC_BY:
        0x1A,                                       # LD A, (DE)
        0xAE,                                       # XOR (HL)
        0x77,                                       # LD (HL), A
        0x23,                                       # INC HL
        0x10, 0xFA,                                 # DJNZ DEC_BY (-6)
        0x13,                                       # INC DE
        0x0D,                                       # DEC C
        0x20, 0xF4,                                 # JR NZ, DEC_PG (-12)
        0x21, HIGH_STAGE & 0xFF, HIGH_STAGE >> 8,   # LD HL, $C400
        0x11, LOADER_ORG & 0xFF, LOADER_ORG >> 8,   # LD DE, $F000
        0x01, HIGH_SIZE & 0xFF, HIGH_SIZE >> 8,     # LD BC, $0800
        0xED, 0xB0,                                 # LDIR
        0xC3, LOADER_ORG & 0xFF, LOADER_ORG >> 8,   # JP $F000
    ))
    assert len(boot_code) <= KEYTAB_OFF

    def falling_bits(prev_b, next_b):
        return bin(prev_b & (~next_b & 0xFF)).count("1")

    encoded_payload = bytearray()
    keys = []
    prev_byte = 0x55
    for pg in range(PAYLOAD_PAGES):
        page = plain_payload[pg * 256:(pg + 1) * 256]
        is_last = (pg == PAYLOAD_PAGES - 1)

        def score_key(k):
            if k == 0xFF:
                return (999, 999, 999, 999)
            enc0 = page[0] ^ k
            max_f = falling_bits(prev_byte, enc0)
            c6 = 1 if max_f >= 6 else 0
            cff = 1 if enc0 == 0xFF else 0
            prev = enc0
            for raw_b in page[1:]:
                eb = raw_b ^ k
                if eb == 0xFF:
                    cff += 1
                fb = falling_bits(prev, eb)
                if fb > max_f:
                    max_f = fb
                if fb >= 6:
                    c6 += 1
                prev = eb
            if is_last:
                # F32FILLSEC pads the remainder of the last CF sector with $00
                fb_end = falling_bits(prev, 0x00)
                if fb_end > max_f:
                    max_f = fb_end
                if fb_end >= 6:
                    c6 += 1
            return (cff, c6, max_f, bin(k).count("1"))

        best_k = min(range(1, 255), key=score_key)
        keys.append(best_k)
        enc_page = bytes(b ^ best_k for b in page)
        encoded_payload.extend(enc_page)
        prev_byte = enc_page[-1]

    boot_block = bytearray([0x55] * BOOT_SIZE)
    boot_block[:len(boot_code)] = boot_code
    boot_block[KEYTAB_OFF:KEYTAB_OFF + len(keys)] = bytes(keys)

    raw_bin = bytes(boot_block) + bytes(encoded_payload)
    total_len = len(raw_bin)
    assert total_len == BOOT_SIZE + IMAGE_SIZE + HIGH_SIZE == 0x4900
    assert 0xFF not in raw_bin, "0xFF byte remained in encoded CF image"
    max_fall_all = max(
        falling_bits(raw_bin[i], raw_bin[i + 1]) for i in range(len(raw_bin) - 1)
    )
    assert max_fall_all <= 5, f"excessive falling transition in image: {max_fall_all}"

    image = {BOOT_ORG + i: b for i, b in enumerate(raw_bin)}
    assert min(image) == BOOT_ORG and max(image) == BOOT_ORG + total_len - 1
    assert min(image) >= MONITOR_MIN and max(image) <= MONITOR_MAX, (
        f"image range ${min(image):04X}-${max(image):04X} outside monitor limits"
    )

    hex_text = emit_hex(image)
    validate_hex(hex_text, image)
    OUT.write_text(hex_text)
    OUT_BIN.write_bytes(raw_bin)

    print(
        f"relocated $4000-$7FFF -> $8000-$BFFF: "
        f"{n_ctrl_reloc} internal CALL/JP, {n_imm_reloc} imm16 ptrs, "
        f"{len(ROM_PAGE_LOADS)} page loads, {n_guard_reloc} guardian sprite pages"
    )
    print(f"patched 1 VDP port read + {n_bios} BIOS sites ({n_audited} instructions audited)")
    print(
        f"CF-safe encoded image: ${BOOT_ORG:04X}-${BOOT_ORG + total_len - 1:04X} "
        f"(len=${total_len:04X}, {total_len} bytes; 0xFF count=0, max falling bits={max_fall_all})"
    )
    print(f"entry: G{BOOT_ORG:04X}  (CF W: addr {BOOT_ORG:04X}, len {total_len:04X} / CF L: addr {BOOT_ORG:04X})")
    print(f"wrote {OUT} ({OUT.stat().st_size} bytes) and {OUT_BIN} ({OUT_BIN.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
