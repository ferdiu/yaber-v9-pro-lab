#!/usr/bin/env bash
# fanctl-test.sh — tests for initramfs/bin/fanctl with the devmem backend.
#
# Runs fanctl's helper functions in this shell (FANCTL_SOURCE_ONLY=1) and the
# daemon as a subprocess, with a stub `devmem` on PATH that records argv.
# No device, no real /dev/mem, no hardware. Asserts the register encoding,
# the decimal addressing rule and the fail-safe behaviour.
#
# Usage: bash scripts/tests/fanctl-test.sh
# Prints "ok - case N" per passing case; exits non-zero on the first failure.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
FANCTL="$REPO/initramfs/bin/fanctl"
SRC_CONF="$REPO/initramfs/etc/fanregs.conf"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/fanctl-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

pass() { echo "ok - case $1"; }
fail() { echo "not ok - case $1: $2" >&2; exit 1; }

# --- stub devmem ---------------------------------------------------------
# Records "addr [size [value]]" per call. Write mode (3 args) stays silent
# like busybox; read mode (2 args) answers with a fixed value.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/devmem" <<'EOS'
#!/bin/sh
printf '%s\n' "$*" >> "$DEVMEM_LOG"
[ -e "$DEVMEM_FAIL" ] && { echo "devmem: simulated failure" >&2; exit 1; }
[ $# -eq 2 ] && echo 0x00002841
exit 0
EOS
chmod +x "$TMP/bin/devmem"

export DEVMEM_LOG="$TMP/devmem.log"
export DEVMEM_FAIL="$TMP/devmem.fail"
export PATH="$TMP/bin:$PATH"
: > "$DEVMEM_LOG"

# The conf ships BACKEND=stub; the tests flip it to devmem.
CONF="$TMP/fanregs.conf"
sed 's/^BACKEND=stub$/BACKEND=devmem/' "$SRC_CONF" > "$CONF"
grep -qx 'BACKEND=devmem' "$CONF" || fail 0 "could not flip BACKEND in the test conf"

# Decimal addresses for channel 2 (0xf8b30000 + 0x40 / 0x44). Checked
# against the shell's own arithmetic in case 1.
PERIOD_ADDR=4172480576
DUTY_ADDR=4172480580

# Export the conf, but keep FANCTL_SOURCE_ONLY a plain shell variable: the
# daemon subprocess tests below must run the real dispatcher.
export FANCTL_CONF="$CONF"
FANCTL_SOURCE_ONLY=1
# shellcheck source=/dev/null
. "$FANCTL"
[ "$BACKEND" = devmem ] || fail 0 "BACKEND=$BACKEND, expected devmem"

duty_writes() {  # duty-register write values, in order
    awk -v a="$DUTY_ADDR" 'NF==3 && $1==a {print $3}' "$DEVMEM_LOG"
}
period_writes() {
    awk -v a="$PERIOD_ADDR" 'NF==3 && $1==a {print $3}' "$DEVMEM_LOG"
}

# --- case 1: decimal addressing, duty 570 -> 10305, period 23984 ---------
: > "$DEVMEM_LOG"
apply_duty 570 || fail 1 "apply_duty 570 failed"
[ "$(duty_writes)" = "10305" ] || fail 1 "duty write was '$(duty_writes)', expected 10305"
[ "$(period_writes)" = "23984" ] || fail 1 "period write was '$(period_writes)', expected 23984"
# The whole point: decimals, never "0x"-prefixed addresses.
if grep -q '0x' "$DEVMEM_LOG"; then
    fail 1 "a hex address was passed to devmem: $(cat "$DEVMEM_LOG")"
fi
if grep -vqE '^[0-9]+ [0-9]+( [0-9]+)?$' "$DEVMEM_LOG"; then
    fail 1 "argv is not all-decimal: $(cat "$DEVMEM_LOG")"
fi
# Cross-check the constants against the shell's arithmetic.
[ "$PERIOD_ADDR" = "$((PWM_CH2_PERIOD_REG))" ] || fail 1 "period address mismatch"
[ "$DUTY_ADDR" = "$((PWM_CH2_DUTY_REG))" ] || fail 1 "duty address mismatch"
# Period must be written before duty (period holds no enable bit).
[ "$(awk 'NF==3 {print $1}' "$DEVMEM_LOG" | tr '\n' ' ')" = "$PERIOD_ADDR $DUTY_ADDR " ] ||
    fail 1 "register order was $(cat "$DEVMEM_LOG")"
pass 1

# --- case 2: duty 900 -> 2385 (inverted count 149) ----------------------
: > "$DEVMEM_LOG"
apply_duty 900 || fail 2 "apply_duty 900 failed"
[ "$(duty_writes)" = "2385" ] || fail 2 "duty write was '$(duty_writes)', expected 2385"
pass 2

# --- case 3: duty 1000 -> clamped to 999 -> count 1 -> 17 ---------------
: > "$DEVMEM_LOG"
apply_duty 1000 || fail 3 "apply_duty 1000 failed"
[ "$(duty_writes)" = "17" ] || fail 3 "duty write was '$(duty_writes)', expected 17 (999 per-mille)"
[ "$(pwm_clamp_duty 1000)" = 999 ] || fail 3 "clamp gave $(pwm_clamp_duty 1000), expected 999"
[ "$(pwm_duty_count 1000)" = 1 ] || fail 3 "count for 1000 was $(pwm_duty_count 1000), expected 1"
pass 3

# --- case 4: stock -> 900 -> stock round-trip (experiment 027 replay) ---
: > "$DEVMEM_LOG"
apply_duty 570 || fail 4 "apply_duty 570 failed"
apply_duty 900 || fail 4 "apply_duty 900 failed"
apply_duty 570 || fail 4 "apply_duty 570 (restore) failed"
[ "$(duty_writes | tr '\n' ' ')" = "10305 2385 10305 " ] ||
    fail 4 "write sequence was '$(duty_writes | tr '\n' ' ')'"
pass 4

# --- case 5: `fanctl set` prints the register value it reads back -------
out=$(sh "$FANCTL" set 570 2>&1) || fail 5 "fanctl set 570 exited non-zero: $out"
grep -q 'reg=0x2841 (10305)' <<<"$out" || fail 5 "no planned register value: $out"
grep -q 'read back 0xf8b30044 = 0x00002841' <<<"$out" ||
    fail 5 "no read-back line: $out"
pass 5

# --- case 6: a failing devmem does not end the daemon loop --------------
: > "$DEVMEM_LOG"
: > "$DEVMEM_FAIL"
rc=0
out=$(FANCTL_MAX_LOOPS=2 FANCTL_LOOP_SLEEP=0 sh "$FANCTL" daemon 2>&1) || rc=$?
[ "$rc" -eq 0 ] || fail 6 "daemon exited $rc on devmem failure: $out"
[ "$(grep -c 'temperature read failed' <<<"$out")" -eq 2 ] ||
    fail 6 "expected two loop iterations, got: $out"
grep -q 'ERROR: devmem write failed' <<<"$out" ||
    fail 6 "write failure was not logged: $out"
grep -q 'register left alone' <<<"$out" ||
    fail 6 "fail-safe message missing: $out"
rm -f "$DEVMEM_FAIL"
pass 6

# --- case 7: non-numeric duty is rejected, nothing written --------------
: > "$DEVMEM_LOG"
rc=0
out=$(sh "$FANCTL" set nope 2>&1) || rc=$?
[ "$rc" -ne 0 ] || fail 7 "fanctl set nope exited 0"
[ -s "$DEVMEM_LOG" ] && fail 7 "wrote to the register on bad input: $(cat "$DEVMEM_LOG")"
pass 7

# --- case 8: LSADC path is gated while the map is unverified ------------
: > "$DEVMEM_LOG"
lsadc_warned=0
lsadc_init_done=0
# shellcheck disable=SC2015  # rc capture: $(...) runs in a subshell
out=$(read_temp_mc 2>&1) && rc=0 || rc=$?
[ "$rc" -ne 0 ] || fail 8 "read_temp_mc succeeded with LSADC_VERIFIED=0"
if grep -qv '^\[fanctl\]' <<<"$out"; then
    fail 8 "non-log output from a failed read (a temperature?): $out"
fi
grep -q 'LSADC map unverified' <<<"$out" || fail 8 "no unverified warning: $out"
[ -s "$DEVMEM_LOG" ] && fail 8 "programmed the LSADC block while unverified: $(cat "$DEVMEM_LOG")"
# The warning is printed once, not on every loop iteration.
out2=$( { read_temp_mc || true; read_temp_mc || true; } 2>&1 )
[ "$(grep -c 'LSADC map unverified' <<<"$out2")" -eq 1 ] ||
    fail 8 "warning not rate-limited: $out2"
pass 8

# --- case 9: no hex literal ever reaches devmem in the source -----------
if grep -nE 'devmem[[:space:]]+0x' "$FANCTL"; then
    fail 9 "fanctl passes a hex address to devmem"
fi
grep -q 'devmem \$((PWM_CH2_DUTY_REG))' "$FANCTL" ||
    fail 9 "duty write does not convert the address to decimal"
pass 9

echo "all cases passed"
