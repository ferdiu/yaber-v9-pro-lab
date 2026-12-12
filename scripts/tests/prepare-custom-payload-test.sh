#!/usr/bin/env bash
# prepare-custom-payload-test.sh — tests for
# scripts/prepare-usb-custom-payload.sh.
#
# Runs the real script inside a temp sandbox: it is copied to
# <sandbox>/scripts/ so its `cd "$(dirname "$0")/.."` resolves inside the
# sandbox, and the inputs it reads (atf.img, zImage, board dtb) are
# generated there with dd/python — no device, no network, no real backups.
# The happy path is checked against the produced files, then the dtb
# validations are exercised with deliberately broken blobs.
#
# Usage: bash scripts/tests/prepare-custom-payload-test.sh
# Prints "ok - case N" per passing case; exits non-zero on the first failure.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/prep-payload-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

pass() { echo "ok - case $1"; }
fail() { echo "not ok - case $1: $2" >&2; exit 1; }

# Layout the script expects below its repo root. mktemp-d per case so each
# case starts from a clean artifacts/ tree.
new_sandbox() {  # $1=name
    local d="$TMP/$1"
    mkdir -p "$d/scripts" "$d/artifacts/backups/2026-12-05" "$d/artifacts/build"
    cp "$REPO/scripts/prepare-usb-custom-payload.sh" "$d/scripts/"
    cp "$REPO/scripts/mk-uimage.sh" "$d/scripts/"
    chmod +x "$d/scripts/"*.sh
    echo "$d"
}

# Fake atf.img: SDK_VER! magic(8), len(u64 LE @8), data_off(u64 LE @16),
# data at that offset starting with the BL31 entry pair. The leading NULs
# plus a non-zero data offset prove the slice is taken at data_off.
make_atf() {  # $1=path $2=payload bytes
    python3 - "$1" "$2" <<'PY'
import struct
import sys

path, n = sys.argv[1], int(sys.argv[2])
off = 0x200
payload = bytes.fromhex("000180d2010280d2") + bytes(range(n - 8))
with open(path, "wb") as f:
    f.write(b"SDK_VER!")
    f.write(struct.pack("<Q", len(payload)))
    f.write(struct.pack("<Q", off))
    f.write(b"\0" * (off - 24))       # gap: wrong offsets give wrong bytes
    f.write(payload)
PY
}

# Fake dtb: real FDT header fields, magic 0xd00dfeed.
# $1=path $2=size_struct $3=size_strings $4=slack (bytes after the strings)
# $5=magic override
make_dtb() {
    python3 - "$@" <<'PY'
import struct
import sys

path, size_struct, size_strings, slack = sys.argv[1:5]
size_struct, size_strings, slack = int(size_struct), int(size_strings), int(slack)
magic = int(sys.argv[5], 16) if len(sys.argv) > 5 else 0xD00DFEED
off_struct = 88
off_strings = off_struct + size_struct
used = off_strings + size_strings
totalsize = used + slack
hdr = struct.pack(
    ">10I", magic, totalsize, off_struct, off_strings, 40, 17, 16, 0,
    size_strings, size_struct)
open(path, "wb").write(hdr + b"\0" * (totalsize - 40))
PY
}

# --- case 1: happy path — the exact recipe that booted stock -------------
S="$(new_sandbox ok)"
make_atf "$S/artifacts/backups/2026-12-05/atf.img" 64
python3 -c 'import sys; open(sys.argv[1],"wb").write(bytes(range(256))*20)' \
    "$S/artifacts/build/zImage"
# 1024 bytes free after the structure block (>= 512) and 1024 after strings.
make_dtb "$S/artifacts/build/yaber-pro-v9.dtb" 100 200 1024

out="$("$S/scripts/prepare-usb-custom-payload.sh" 2>&1)" ||
    fail 1 "script exited non-zero: $out"

OUT="$S/artifacts/usb-custom-payload"
for f in atf-payload.bin uImage-5.10.bin yaber-pro-v9.dtb \
         boot-commands.txt SHA256SUMS; do
    [ -s "$OUT/$f" ] || fail 1 "missing or empty output $f: $(ls -A "$OUT")"
done

# atf slice: exactly the payload from the SDK_VER! header, not the gap.
python3 - "$OUT/atf-payload.bin" <<'PY' || fail 1 "atf slice is wrong"
import sys
got = open(sys.argv[1], "rb").read()
want = bytes.fromhex("000180d2010280d2") + bytes(range(56))
if got != want:
    sys.exit("  got %d bytes %s..., want %d bytes" % (len(got), got[:8].hex(), len(want)))
PY

# uImage container: magic present, size field == zImage size, ep == +0x40.
python3 - "$OUT/uImage-5.10.bin" "$S/artifacts/build/zImage" <<'PY' || fail 1 "uImage wrapper is wrong"
import struct
import sys

img = open(sys.argv[1], "rb").read()
zimage = open(sys.argv[2], "rb").read()
magic, _hcrc, _t, size, load, ep = struct.unpack(">6I", img[:24])
if magic != 0x27051956:
    sys.exit("  magic 0x%08x" % magic)
if len(img) != 64 + len(zimage) or size != len(zimage):
    sys.exit("  size %d payload %d, file %d" % (size, len(zimage), len(img)))
if (load, ep) != (0x00080000, 0x00080040):
    sys.exit("  load 0x%08x ep 0x%08x" % (load, ep))
if img[64:] != zimage:
    sys.exit("  payload differs from the input zImage")
PY

# dtb copy is byte-identical to the built one.
cmp -s "$S/artifacts/build/yaber-pro-v9.dtb" "$OUT/yaber-pro-v9.dtb" ||
    fail 1 "dtb was not copied verbatim"

# boot-commands.txt carries the validated invocation.
grep -q 'fatload usb 0:1 0x17d00000 atf-payload.bin' "$OUT/boot-commands.txt" ||
    fail 1 "boot-commands.txt lacks the atf fatload"
grep -q 'fatload usb 0:1 0x80000    uImage-5.10.bin' "$OUT/boot-commands.txt" ||
    fail 1 "boot-commands.txt lacks the kernel fatload"
grep -q 'fatload usb 0:1 0xa000000  yaber-pro-v9.dtb' "$OUT/boot-commands.txt" ||
    fail 1 "boot-commands.txt lacks the dtb fatload"
grep -q 'bootatf32 0x17d00000 0x80000 0xa000000' "$OUT/boot-commands.txt" ||
    fail 1 "boot-commands.txt lacks the bootatf32 line"
grep -q '27 05 19 56' "$OUT/boot-commands.txt" ||
    fail 1 "boot-commands.txt lacks the uImage magic check"

# SHA256SUMS verifies against the files it names.
(cd "$OUT" && sha256sum -c --status SHA256SUMS) ||
    fail 1 "SHA256SUMS does not verify"
grep -q 'uImage-5.10.bin' "$OUT/SHA256SUMS" ||
    fail 1 "SHA256SUMS does not cover the uImage"
pass 1

# --- case 2: dtb with too little slack -> fails, says why ----------------
S="$(new_sandbox low-slack)"
make_atf "$S/artifacts/backups/2026-12-05/atf.img" 64
python3 -c 'import sys; open(sys.argv[1],"wb").write(b"z"*4096)' \
    "$S/artifacts/build/zImage"
make_dtb "$S/artifacts/build/yaber-pro-v9.dtb" 300 40 0   # 40 B after struct

rc=0
out="$("$S/scripts/prepare-usb-custom-payload.sh" 2>&1)" || rc=$?
[ "$rc" -ne 0 ] || fail 2 "a zero-slack dtb was accepted"
grep -q 'only 40 bytes of slack' <<<"$out" ||
    fail 2 "no slack complaint: $out"
grep -q 'memreserve' <<<"$out" || fail 2 "no memreserve explanation: $out"
[ ! -e "$S/artifacts/usb-custom-payload/uImage-5.10.bin" ] ||
    fail 2 "wrote a payload despite the slack failure"
pass 2

# --- case 3: dtb without the FDT magic -> fails --------------------------
S="$(new_sandbox bad-magic)"
make_atf "$S/artifacts/backups/2026-12-05/atf.img" 64
python3 -c 'import sys; open(sys.argv[1],"wb").write(b"z"*4096)' \
    "$S/artifacts/build/zImage"
make_dtb "$S/artifacts/build/yaber-pro-v9.dtb" 100 200 1024 0xdeadbeef

rc=0
out="$("$S/scripts/prepare-usb-custom-payload.sh" 2>&1)" || rc=$?
[ "$rc" -ne 0 ] || fail 3 "a dtb with a bad magic was accepted"
grep -q 'FDT magic' <<<"$out" || fail 3 "no FDT magic complaint: $out"
pass 3

# --- case 4: atf.img without SDK_VER! -> fails ---------------------------
S="$(new_sandbox bad-atf)"
python3 -c 'import sys; open(sys.argv[1],"wb").write(b"NOTSDK!!" + b"\0"*512)' \
    "$S/artifacts/backups/2026-12-05/atf.img"
python3 -c 'import sys; open(sys.argv[1],"wb").write(b"z"*4096)' \
    "$S/artifacts/build/zImage"
make_dtb "$S/artifacts/build/yaber-pro-v9.dtb" 100 200 1024

rc=0
out="$("$S/scripts/prepare-usb-custom-payload.sh" 2>&1)" || rc=$?
[ "$rc" -ne 0 ] || fail 4 "an atf image without SDK_VER! was accepted"
grep -q 'SDK_VER' <<<"$out" || fail 4 "no SDK_VER! complaint: $out"
pass 4

# --- case 5: empty zImage -> fails --------------------------------------
S="$(new_sandbox empty-zimage)"
make_atf "$S/artifacts/backups/2026-12-05/atf.img" 64
: > "$S/artifacts/build/zImage"
make_dtb "$S/artifacts/build/yaber-pro-v9.dtb" 100 200 1024

rc=0
out="$("$S/scripts/prepare-usb-custom-payload.sh" 2>&1)" || rc=$?
[ "$rc" -ne 0 ] || fail 5 "an empty zImage was accepted"
grep -q 'empty' <<<"$out" || fail 5 "no empty-zImage complaint: $out"
pass 5

# --- case 6: atf slice with the wrong entry -> fails --------------------
S="$(new_sandbox bad-entry)"
python3 - "$S/artifacts/backups/2026-12-05/atf.img" <<'PY'
import struct
import sys

off = 0x200
payload = bytes.fromhex("0707070707070707") + bytes(56)   # not BL31's entry
with open(sys.argv[1], "wb") as f:
    f.write(b"SDK_VER!")
    f.write(struct.pack("<Q", len(payload)))
    f.write(struct.pack("<Q", off))
    f.write(b"\0" * (off - 24))
    f.write(payload)
PY
python3 -c 'import sys; open(sys.argv[1],"wb").write(b"z"*4096)' \
    "$S/artifacts/build/zImage"
make_dtb "$S/artifacts/build/yaber-pro-v9.dtb" 100 200 1024

rc=0
out="$("$S/scripts/prepare-usb-custom-payload.sh" 2>&1)" || rc=$?
[ "$rc" -ne 0 ] || fail 6 "an atf slice without the BL31 entry was accepted"
grep -q 'BL31 entry' <<<"$out" || fail 6 "no BL31 entry complaint: $out"
pass 6

echo "all cases passed"
