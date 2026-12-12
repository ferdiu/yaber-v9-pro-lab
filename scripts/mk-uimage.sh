#!/usr/bin/env bash
# mk-uimage.sh — wrap a raw ARM zImage in a legacy 64-byte uImage header.
# HOST-SIDE ONLY: reads a local file, writes a local file.
#
# Why the wrapper is needed (experiments 024/025, do_bootatf32 disassembly):
#   `bootatf32 <atf> <kernel> <fdt>` tail-calls 0x10c189f8, whose body does
#   `adds r2, r4, #0x40  /  str r2, [r3, #8]` — BL33 entry = kernel_address
#   + 0x40, i.e. the booter skips the uImage header itself. The kernel
#   argument must therefore be the START of a complete legacy uImage, not a
#   bare zImage. The alignment validator in the same path
#   (`ubfx r3, r0, #0, #20; cmp r3, #0x80000`) accepts only addresses with
#   (addr & 0xFFFFF) == 0x80000, so the load address is 0x00080000.
#
# `mkimage` is not installed on this workstation and pulling in u-boot-tools
# for a 64-byte header buys nothing, so the header and both CRCs are built
# here with python3's zlib.crc32 (no new dependency).
#
# Header layout (struct image_header, every multi-byte field BIG-endian):
#   0x00 ih_magic  0x27051956
#   0x04 ih_hcrc   CRC32 over the 64-byte header with this field set to 0
#   0x08 ih_time   0 — constant on purpose: the output is then byte-for-byte
#                  reproducible (independent of wall clock and of
#                  SOURCE_DATE_EPOCH); nothing on this boot path reads it.
#   0x0c ih_size   payload size (header NOT included)
#   0x10 ih_load   0x00080000
#   0x14 ih_ep     0x00080040  (the booter adds its own +0x40 to ih_load;
#                               this field is informational for our path)
#   0x18 ih_dcrc   CRC32 of the payload
#   0x1c os=5 (Linux) arch=2 (ARM) type=2 (kernel) comp=0 (none)
#   0x20 ih_name   "YABER Pro V9 5.10", NUL-padded to 32 bytes
#
# Usage:
#   ./scripts/mk-uimage.sh <in-zImage> <out-uImage>
#
# Sanity check on the device after `fatload usb 0:1 0x80000 uImage-5.10.bin`:
#   md.b 0x80000 8   ->  27 05 19 56 ...

set -euo pipefail

IN="${1:-}"
OUT="${2:-}"
[ -n "$IN" ] && [ -n "$OUT" ] ||
    { echo "usage: $0 <in-zImage> <out-uImage>" >&2; exit 2; }
[ -f "$IN" ] || { echo "error: missing input $IN" >&2; exit 1; }
[ -s "$IN" ] || { echo "error: input $IN is empty" >&2; exit 1; }

python3 - "$IN" "$OUT" <<'PY'
import struct
import sys
import zlib

IN, OUT = sys.argv[1], sys.argv[2]

IH_MAGIC = 0x27051956
IH_LOAD = 0x00080000
IH_EP = 0x00080040          # load + 0x40, the offset do_bootatf32 adds
IH_OS_LINUX = 5
IH_ARCH_ARM = 2
IH_TYPE_KERNEL = 2
IH_COMP_NONE = 0
NAME = b"YABER Pro V9 5.10"

payload = open(IN, "rb").read()
if not payload:
    sys.exit("error: input %s is empty" % IN)

# hcrc must be computed over the header with the hcrc field itself zeroed;
# build it as 0, then patch the real value in at offset 4.
hdr = struct.pack(
    ">7I4B32s",
    IH_MAGIC,
    0,                       # ih_hcrc, patched below
    0,                       # ih_time: constant -> reproducible output
    len(payload),
    IH_LOAD,
    IH_EP,
    zlib.crc32(payload) & 0xFFFFFFFF,
    IH_OS_LINUX, IH_ARCH_ARM, IH_TYPE_KERNEL, IH_COMP_NONE,
    NAME.ljust(32, b"\0"),
)
assert len(hdr) == 64, len(hdr)
hcrc = zlib.crc32(hdr) & 0xFFFFFFFF
hdr = hdr[:4] + struct.pack(">I", hcrc) + hdr[8:]

with open(OUT, "wb") as f:
    f.write(hdr)
    f.write(payload)

magic, hcrc_out, _t, size, load, ep, dcrc = struct.unpack(">7I", hdr[:28])
print("wrote %s: %d bytes (64 header + %d payload)"
      % (OUT, 64 + size, size))
print("  magic 0x%08x  load 0x%08x  ep 0x%08x  size %d"
      % (magic, load, ep, size))
print("  hcrc 0x%08x  dcrc 0x%08x" % (hcrc_out, dcrc))
PY
