#!/usr/bin/env bash
# mk-uimage-test.sh — tests for scripts/mk-uimage.sh.
#
# Runs the real wrapper on a synthetic zImage in a temp directory and
# re-verifies the resulting legacy uImage header independently with python
# (magic, sizes, load/entry addresses, both CRCs, name padding, big-endian
# on-disk encoding). No mkimage, no device, no network.
#
# Usage: bash scripts/tests/mk-uimage-test.sh
# Prints "ok - case N" per passing case; exits non-zero on the first failure.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
MK="$REPO/scripts/mk-uimage.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/mk-uimage-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

pass() { echo "ok - case $1"; }
fail() { echo "not ok - case $1: $2" >&2; exit 1; }

# Synthetic payload with a known, deterministic content (5120 bytes).
python3 - "$TMP/zImage.in" <<'PY'
import sys
open(sys.argv[1], "wb").write(bytes(range(256)) * 20)
PY

"$MK" "$TMP/zImage.in" "$TMP/uImage.out" > "$TMP/mk.log" 2>&1 ||
    fail 1 "wrapper exited non-zero: $(cat "$TMP/mk.log")"

# --- case 1: independent re-verification of every header field ------------
python3 - "$TMP/zImage.in" "$TMP/uImage.out" <<'PY' || fail 1 "header verification failed"
import struct
import sys
import zlib

src, img = sys.argv[1], sys.argv[2]
payload = open(src, "rb").read()
blob = open(img, "rb").read()

def die(msg):
    sys.exit("  " + msg)

if len(blob) != 64 + len(payload):
    die("total size %d != 64 + %d" % (len(blob), len(payload)))
hdr, body = blob[:64], blob[64:]
if len(hdr) != 64:
    die("header is not 64 bytes")

# On-disk encoding must be big-endian, not just correct after a LE decode.
if hdr[0:4] != b"\x27\x05\x19\x56":
    die("magic bytes are not big-endian 27 05 19 56: %r" % hdr[0:4])
if hdr[12:16] != struct.pack(">I", len(payload)):
    die("size field is not big-endian")
if hdr[16:20] != struct.pack(">I", 0x00080000):
    die("load field is not big-endian 0x00080000")
if hdr[20:24] != struct.pack(">I", 0x00080040):
    die("ep field is not big-endian 0x00080040")

(magic, hcrc, _time, size, load, ep, dcrc,
 os_, arch, type_, comp) = struct.unpack(">7I4B", hdr[:32])

if magic != 0x27051956:
    die("magic 0x%08x" % magic)
if size != len(payload):
    die("ih_size %d != payload %d" % (size, len(payload)))
if load != 0x00080000:
    die("ih_load 0x%08x" % load)
if ep != 0x00080040:
    die("ih_ep 0x%08x" % ep)
if (os_, arch, type_, comp) != (5, 2, 2, 0):
    die("os/arch/type/comp = %d/%d/%d/%d" % (os_, arch, type_, comp))

# hcrc: recomputed over the header with the hcrc field zeroed.
want = zlib.crc32(hdr[:4] + b"\0" * 4 + hdr[8:]) & 0xFFFFFFFF
if hcrc != want:
    die("hcrc 0x%08x != recomputed 0x%08x" % (hcrc, want))
if hcrc == 0:
    die("hcrc is zero — the field was probably never patched")

# dcrc: CRC32 of the payload, computed here from the source file.
want = zlib.crc32(payload) & 0xFFFFFFFF
if dcrc != want:
    die("dcrc 0x%08x != payload crc 0x%08x" % (dcrc, want))

# Name: exact string, NUL-padded to 32 bytes.
if hdr[32:64] != b"YABER Pro V9 5.10" + b"\0" * 15:
    die("name field %r" % hdr[32:64])

# The wrapper must not alter the payload.
if body != payload:
    die("payload bytes differ from the input zImage")
PY
grep -q 'magic 0x27051956' "$TMP/mk.log" ||
    fail 1 "wrapper did not report the magic: $(cat "$TMP/mk.log")"
grep -q 'hcrc 0x' "$TMP/mk.log" ||
    fail 1 "wrapper did not report the CRCs: $(cat "$TMP/mk.log")"
pass 1

# --- case 2: reproducibility (ih_time is a constant, not the clock) -------
"$MK" "$TMP/zImage.in" "$TMP/uImage.again" > /dev/null 2>&1 ||
    fail 2 "second run exited non-zero"
cmp -s "$TMP/uImage.out" "$TMP/uImage.again" ||
    fail 2 "two runs produced different bytes (ih_time not constant?)"
pass 2

# --- case 3: missing input file -> non-zero exit, nothing written ---------
rc=0
err="$("$MK" "$TMP/does-not-exist" "$TMP/never.out" 2>&1)" || rc=$?
[ "$rc" -ne 0 ] || fail 3 "missing input exited 0"
grep -q 'missing input' <<<"$err" || fail 3 "no 'missing input' message: $err"
[ ! -e "$TMP/never.out" ] || fail 3 "wrote an output for a missing input"
pass 3

# --- case 4: missing arguments -> non-zero exit with usage ----------------
rc=0
err="$("$MK" 2>&1)" || rc=$?
[ "$rc" -ne 0 ] || fail 4 "no-argument run exited 0"
grep -q 'usage' <<<"$err" || fail 4 "no usage line: $err"
pass 4

# --- case 5: empty input -> non-zero exit --------------------------------
: > "$TMP/empty.in"
rc=0
err="$("$MK" "$TMP/empty.in" "$TMP/empty.out" 2>&1)" || rc=$?
[ "$rc" -ne 0 ] || fail 5 "empty input exited 0"
grep -q 'empty' <<<"$err" || fail 5 "no 'empty' message: $err"
pass 5

echo "all cases passed"
