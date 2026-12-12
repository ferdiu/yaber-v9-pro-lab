#!/usr/bin/env bash
# init-rescount-test.sh — tests for the reserved-memory counting in
# initramfs/init.
#
# The first lab boot printed "wc: not found" for the old one-liner (the tiny
# busybox has no `wc` applet). The counting is now pure shell and lives in
# count_reserved(), which is sourced here (LAB_INIT_SOURCE_ONLY=1) against a
# fake device-tree reserved-memory tree.
#
# Usage: bash scripts/tests/init-rescount-test.sh
# Prints "ok - case N" per passing case; exits non-zero on the first failure.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
INIT="$REPO/initramfs/init"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/init-rescount-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

pass() { echo "ok - case $1"; }
fail() { echo "not ok - case $1: $2" >&2; exit 1; }

# The image's shell must be able to parse it, and it must not need wc.
sh -n "$INIT" || fail 0 "initramfs/init does not parse"
if grep -qE '\|[[:space:]]*wc([[:space:]]|$)' "$INIT"; then
    fail 0 "initramfs/init still pipes into wc"
fi

export LAB_INIT_SOURCE_ONLY=1
# shellcheck source=/dev/null
. "$INIT"
command -v count_reserved >/dev/null ||
    fail 0 "sourcing initramfs/init did not define count_reserved"

mk_region() {  # $1 = tree, $2 = node name, $3 = 1 to give it a no-map prop
    mkdir -p "$1/$2"
    [ "${3:-0}" = 1 ] && : > "$1/$2/no-map"
    :   # true: a trailing test must not decide the function's status
}

# --- case 1: only nodes with a no-map property are counted --------------
T1="$TMP/dt1"
mkdir -p "$T1"
for i in 1 2 3 4 5; do mk_region "$T1" "region-$i" 1; done
for i in 6 7; do mk_region "$T1" "region-$i" 0; done
[ "$(count_reserved "$T1")" = 5 ] ||
    fail 1 "counted $(count_reserved "$T1"), expected 5"
pass 1

# --- case 2: the real board's shape (17 carve-outs) ---------------------
T2="$TMP/dt2"
mkdir -p "$T2"
for i in $(seq 1 17); do mk_region "$T2" "carveout@$(printf %x $((0x10000000 + i * 0x100000)))" 1; done
mk_region "$T2" "plain-node" 0
[ "$(count_reserved "$T2")" = 17 ] ||
    fail 2 "counted $(count_reserved "$T2"), expected 17"
pass 2

# --- case 3: empty tree and missing tree both count 0, never fail -------
T3="$TMP/dt3"
mkdir -p "$T3"
[ "$(count_reserved "$T3")" = 0 ] || fail 3 "empty tree counted $(count_reserved "$T3")"
rc=0
out=$(count_reserved "$TMP/does-not-exist") || rc=$?
[ "$rc" -eq 0 ] || fail 3 "missing tree exited $rc"
[ "$out" = 0 ] || fail 3 "missing tree counted '$out'"
pass 3

# --- case 4: a no-map file *inside* a region dir is not a region --------
T4="$TMP/dt4"
mkdir -p "$T4/sub"
: > "$T4/sub/no-map"
: > "$T4/no-map"                    # property of the parent, not a region
[ "$(count_reserved "$T4")" = 1 ] ||
    fail 4 "counted $(count_reserved "$T4"), expected 1"
pass 4

# --- case 5: the boot message goes through the helper -------------------
grep -q 'reserved regions: $(count_reserved' "$INIT" ||
    fail 5 "the boot message no longer calls count_reserved"
grep -q 'DT_RESERVED:-/proc/device-tree/reserved-memory' "$INIT" ||
    fail 5 "the device-tree path is no longer the default argument"
pass 5

echo "all cases passed"
