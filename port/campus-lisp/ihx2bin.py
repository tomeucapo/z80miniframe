#!/usr/bin/env python3
"""Convert an Intel HEX image to a flat binary, checking the load range.

Usage: ihx2bin.py input.ihx output.bin [max_addr_hex]

Gaps are filled with 0xFF. Exits nonzero if the highest loaded address
exceeds max_addr (the Campus LISP image must stay below the stack at
$FA00; see README.md).
"""
import sys


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return 1
    limit = int(sys.argv[3], 16) if len(sys.argv) > 3 else 0xFFFF
    data = {}
    base = 0
    for line in open(sys.argv[1]):
        line = line.strip()
        if not line.startswith(":"):
            continue
        count = int(line[1:3], 16)
        addr = int(line[3:7], 16)
        rtype = int(line[7:9], 16)
        if rtype == 0:
            start = base + addr
            for i in range(count):
                data[start + i] = int(line[9 + 2 * i:11 + 2 * i], 16)
        elif rtype == 1:
            break
        elif rtype == 2:
            base = int(line[9:13], 16) << 4
        elif rtype == 4:
            base = int(line[9:13], 16) << 16
    if not data:
        print("ihx2bin: no data records")
        return 1
    lo, hi = min(data), max(data)
    if hi > limit:
        print(f"ihx2bin: image end ${hi:04X} exceeds limit ${limit:04X}")
        return 1
    out = bytearray([0xFF]) * (hi - lo + 1)
    for addr, byte in data.items():
        out[addr - lo] = byte
    open(sys.argv[2], "wb").write(out)
    print(f"ihx2bin: ${lo:04X}-${hi:04X} ({len(out)} bytes) -> {sys.argv[2]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
