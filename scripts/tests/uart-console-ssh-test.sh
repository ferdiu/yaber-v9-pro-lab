#!/usr/bin/env bash
# uart-console-ssh-test.sh — transport-selection tests for scripts/uart-console.sh.
#
# Runs the real script from a temp sandbox: the script is copied to
# <sandbox>/scripts/ so its `cd "$(dirname "$0")/.."` makes `.env` and
# `uart-logs/` land inside the sandbox, and <sandbox>/bin holds stub
# `ssh`/`scp` programs that only append their arguments to calls.log.
# No host is contacted and no serial device is opened.
#
# Usage: bash scripts/tests/uart-console-ssh-test.sh
# Prints "ok - case N" per passing case; exits non-zero on the first failure.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/uart-console-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

CALLS="$TMP/calls.log"
: > "$CALLS"

mkdir -p "$TMP/scripts" "$TMP/bin"
cp "$REPO/scripts/uart-console.sh" "$TMP/scripts/uart-console.sh"
mkdir -p "$TMP/scripts/lib"
cp "$REPO/scripts/lib/env.sh" "$TMP/scripts/lib/env.sh"
chmod +x "$TMP/scripts/uart-console.sh"

# --- stubs ----------------------------------------------------------------
# ssh: answer the remote probes, log every invocation, never connect.
# STUB_SESSION_RC simulates the remote picocom session's exit status,
# STUB_SSH_DOWN makes every probe fail like an unreachable host.
cat > "$TMP/bin/ssh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_CALLS"
if [ "${STUB_SSH_DOWN:-0}" = 1 ]; then
    exit 255
fi
case "$1" in
    -t) exit "${STUB_SESSION_RC:-0}" ;;
esac
case "$*" in
    *'command -v picocom'*)
        if [ "${STUB_NO_TERM:-0}" = 1 ]; then
            echo MISSING
        else
            echo "${STUB_TERM:-picocom}"
        fi
        ;;
    *'ttyUSB0'*)
        echo "${STUB_PORT:-/dev/ttyAMA0}"
        ;;
    *'mkdir -p'*)
        exit "${STUB_MKDIR_RC:-0}"
        ;;
esac
exit 0
STUB

# scp: synthesise the pulled file at the destination and log the call.
# STUB_SCP_FAIL makes the pull fail without transferring anything.
cat > "$TMP/bin/scp" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_CALLS"
if [ "${STUB_SCP_FAIL:-0}" = 1 ]; then
    exit 1
fi
printf 'stub remote uart session\n' > "${*: -1}"
STUB

chmod +x "$TMP/bin/ssh" "$TMP/bin/scp"

# Run the sandboxed script with a clean transport environment, stub PATH.
console() {
    env -u UART_SSH -u UART_REMOTE_PORT -u UART_REMOTE_LOG_DIR \
        -u STUB_NO_TERM -u STUB_PORT -u STUB_SESSION_RC \
        -u STUB_SSH_DOWN -u STUB_SCP_FAIL -u STUB_TERM -u STUB_MKDIR_RC \
        PATH="$TMP/bin:$PATH" STUB_CALLS="$CALLS" \
        "$@"
}

SCRIPT="$TMP/scripts/uart-console.sh"

pass() { echo "ok - case $1"; }
fail() { echo "not ok - case $1: $2" >&2; exit 1; }

# --- case 1: UART_SSH set -> remote transport, ssh -t, log pulled ----------
out="$(console env UART_SSH=dev-pi bash "$SCRIPT" 2>&1)" ||
    fail 1 "script exited non-zero: $out"
grep -q -- '^-t ' "$CALLS" ||
    fail 1 "interactive session did not use ssh -t"
grep -q 'picocom -b 115200 -g /tmp/uart-' "$CALLS" ||
    fail 1 "remote picocom command/log path missing from ssh call"
grep -q 'transport: ssh dev-pi' <<<"$out" ||
    fail 1 "no 'transport: ssh' line in output"
grep -q -- '-o BatchMode=yes -o ConnectTimeout=5 dev-pi ' "$CALLS" ||
    fail 1 "the probes did not use BatchMode + ConnectTimeout"
grep -q 'dev-pi .*BatchMode' "$CALLS" && fail 1 "BatchMode leaked into the interactive session"
log="$(ls "$TMP"/uart-logs/uart-*.log 2>/dev/null | head -1)" ||
    fail 1 "log was not pulled into uart-logs/"
[ -n "$log" ] || fail 1 "log was not pulled into uart-logs/"
[ "$(stat -c %a "$log")" = 600 ] ||
    fail 1 "pulled log is not mode 600: $(stat -c %a "$log")"
grep -q 'rm -f /tmp/uart-' "$CALLS" ||
    fail 1 "remote log copy was not removed"
pass 1

# --- case 2: --local overrides UART_SSH -> no ssh call at all --------------
: > "$CALLS"
rc=0
console env UART_SSH=dev-pi bash "$SCRIPT" --local </dev/null >/dev/null 2>&1 || rc=$?
[ ! -s "$CALLS" ] ||
    fail 2 "ssh/scp was invoked in --local mode"
[ "$rc" -ne 0 ] ||
    fail 2 "expected the local-mode error without a /dev/ttyUSB* adapter, got rc=$rc"
pass 2

# --- case 3: UART_REMOTE_PORT and UART_REMOTE_LOG_DIR honoured -------------
: > "$CALLS"
console env UART_SSH=dev-pi UART_REMOTE_PORT=/dev/ttyAMA0 \
    UART_REMOTE_LOG_DIR=/run/uart bash "$SCRIPT" >/dev/null ||
    fail 3 "script exited non-zero"
grep -q -- '-g /run/uart/uart-' "$CALLS" ||
    fail 3 "UART_REMOTE_LOG_DIR not used for the remote log"
grep -q '/dev/ttyAMA0' "$CALLS" ||
    fail 3 "UART_REMOTE_PORT not used for the remote device"
pass 3

# --- case 4: --ssh <target> overrides UART_SSH ----------------------------
: > "$CALLS"
console env UART_SSH=ignored bash "$SCRIPT" --ssh other-host >/dev/null ||
    fail 4 "script exited non-zero"
grep -q 'other-host' "$CALLS" ||
    fail 4 "--ssh target not used"
grep -q 'ignored' "$CALLS" &&
    fail 4 "UART_SSH was used despite --ssh"
pass 4

# --- case 5: remote picocom missing -> exit 1, no session -----------------
: > "$CALLS"
rc=0
err="$(console env STUB_NO_TERM=1 UART_SSH=dev-pi bash "$SCRIPT" 2>&1 >/dev/null)" ||
    rc=$?
[ "$rc" -eq 1 ] ||
    fail 5 "expected exit 1 when the remote has no picocom, got rc=$rc"
grep -q 'picocom' <<<"$err" ||
    fail 5 "error message does not name picocom: $err"
grep -q -- '^-t ' "$CALLS" &&
    fail 5 "a session was started despite the missing remote terminal"
pass 5

# --- case 6: .env present without UART_SSH -> local mode, no ssh call -----
printf 'DEVICE=placeholder:5555\n' > "$TMP/.env"
: > "$CALLS"
console bash "$SCRIPT" </dev/null >/dev/null 2>&1 || true
[ ! -s "$CALLS" ] ||
    fail 6 "ssh/scp was invoked although .env has no UART_SSH"
rm -f "$TMP/.env"
pass 6

# --- case 7: failed pull -> warning names remote path + recovery, rc kept --
: > "$CALLS"
rc=0
err="$(console env STUB_SCP_FAIL=1 STUB_SESSION_RC=3 UART_SSH=dev-pi \
    bash "$SCRIPT" 2>&1 >/dev/null)" || rc=$?
[ "$rc" -eq 3 ] ||
    fail 7 "session exit status was not preserved: rc=$rc"
grep -q 'could not pull /tmp/uart-' <<<"$err" ||
    fail 7 "warning does not name the remote log path: $err"
grep -qF "recover with: scp 'dev-pi:/tmp/uart-" <<<"$err" ||
    fail 7 "warning does not give the recovery scp command: $err"
pass 7

# --- case 8: unreachable host -> fast, actionable failure, no session -----
: > "$CALLS"
rc=0
err="$(console env STUB_SSH_DOWN=1 UART_SSH=dev-pi bash "$SCRIPT" 2>&1 >/dev/null)" ||
    rc=$?
[ "$rc" -eq 1 ] ||
    fail 8 "expected exit 1 when the host is unreachable, got rc=$rc"
grep -q 'cannot reach dev-pi over ssh' <<<"$err" ||
    fail 8 "error message is not actionable: $err"
grep -q -- '^-t ' "$CALLS" &&
    fail 8 "a session was started despite the unreachable host"
pass 8

# --- case 9: exported UART_SSH wins over .env (dotenv convention) ----------
printf 'DEVICE=placeholder:5555\nUART_SSH=from-file\n' > "$TMP/.env"
: > "$CALLS"
out="$(console env UART_SSH=from-env bash "$SCRIPT" 2>&1)" ||
    fail 9 "script exited non-zero: $out"
grep -q 'transport: ssh from-env' <<<"$out" ||
    fail 9 "an exported UART_SSH did not override .env: $out"
grep -q 'from-file' "$CALLS" &&
    fail 9 "the .env value was used despite an exported UART_SSH"
rm -f "$TMP/.env"
pass 9

# --- case 10: broken .env (space before =) -> reported, fatal, no session ---
printf 'UART_SSH = dev-pi\nDEVICE=placeholder:5555\n' > "$TMP/.env"
: > "$CALLS"
rc=0
err="$(console bash "$SCRIPT" </dev/null 2>&1 >/dev/null)" || rc=$?
[ "$rc" -eq 1 ] || fail 10 "a broken .env must be fatal, got rc=$rc"
grep -q 'not a variable name' <<<"$err" || fail 10 "the .env error was not reported: $err"
grep -q '\.env:1' <<<"$err" || fail 10 "the error does not name file:line: $err"
[ ! -s "$CALLS" ] || fail 10 "a session was started despite the broken .env"
rm -f "$TMP/.env"
pass 10

# --- case 11: exported EMPTY UART_SSH wins over .env -> local mode --------
printf 'DEVICE=placeholder:5555\nUART_SSH=from-file\n' > "$TMP/.env"
: > "$CALLS"
out="$(console env UART_SSH= bash "$SCRIPT" </dev/null 2>&1 || true)"
grep -q 'transport: ssh' <<<"$out" && fail 11 "an exported empty UART_SSH did not win over .env"
[ ! -s "$CALLS" ] || fail 11 "remote mode was used despite an exported empty UART_SSH"
rm -f "$TMP/.env"
pass 11

# --- case 12: unusable UART_REMOTE_LOG_DIR is rejected, not passed to scp --
: > "$CALLS"
rc=0
err="$(console env UART_SSH=dev-pi UART_REMOTE_LOG_DIR='/tmp/a b' \
    bash "$SCRIPT" </dev/null 2>&1 >/dev/null)" || rc=$?
[ "$rc" -eq 1 ] || fail 12 "a log dir with a space must be rejected, got rc=$rc"
grep -q 'UART_REMOTE_LOG_DIR must be a plain path' <<<"$err" ||
    fail 12 "no actionable error for the bad log dir: $err"
grep -q -- '^-t ' "$CALLS" && fail 12 "a session was started with an unquotable log path"
pass 12

# --- case 13: --baud reaches the remote picocom command --------------------
: > "$CALLS"
console env UART_SSH=dev-pi bash "$SCRIPT" --baud 57600 </dev/null >/dev/null 2>&1 ||
    fail 13 "script failed with --baud 57600"
grep -q 'picocom -b 57600' "$CALLS" || fail 13 "--baud was not propagated: $(cat "$CALLS")"
pass 13

# --- case 14: remote minicom branch ---------------------------------------
: > "$CALLS"
console env UART_SSH=dev-pi STUB_TERM=minicom bash "$SCRIPT" </dev/null >/dev/null 2>&1 ||
    fail 14 "script failed on a minicom-only host"
grep -q 'minicom -D /dev/ttyAMA0' "$CALLS" ||
    fail 14 "the minicom branch was not used: $(cat "$CALLS")"
pass 14

# --- case 15: an uncreatable remote log dir fails by name, before session --
: > "$CALLS"
rc=0
err="$(console env UART_SSH=dev-pi STUB_MKDIR_RC=1 \
    bash "$SCRIPT" </dev/null 2>&1 >/dev/null)" || rc=$?
[ "$rc" -eq 1 ] || fail 15 "expected exit 1 when the log dir cannot be created, got rc=$rc"
grep -q 'cannot create /tmp on dev-pi' <<<"$err" ||
    fail 15 "no actionable error for the uncreatable log dir: $err"
grep -q -- '^-t ' "$CALLS" && fail 15 "a session was started without a writable log dir"
pass 15

# --- case 16: invoked through a symlink -> still finds lib/env.sh ---------
ln -s "$SCRIPT" "$TMP/bin/uart-console-link"
: > "$CALLS"
out="$(console bash "$TMP/bin/uart-console-link" UART_SSH= 2>&1 || true)"
grep -q 'lib/env.sh: No such file' <<<"$out" &&
    fail 16 "a symlinked invocation could not find the shared loader: $out"
ln -s "$SCRIPT" "$TMP/bin/uc2"
out="$(console env UART_SSH=dev-pi bash "$TMP/bin/uc2" 2>&1)" ||
    fail 16 "a symlinked invocation failed: $out"
grep -q 'transport: ssh dev-pi' <<<"$out" ||
    fail 16 "a symlinked invocation did not reach remote mode: $out"
pass 16

# --- case 17: unquoted space in a .env value -> named error, not local mode --
printf 'UART_SSH=dev pi\nDEVICE=placeholder:5555\n' > "$TMP/.env"
: > "$CALLS"
rc=0
err="$(console bash "$SCRIPT" </dev/null 2>&1 >/dev/null)" || rc=$?
[ "$rc" -eq 1 ] || fail 17 "an unquoted value must be fatal, got rc=$rc"
grep -q '\.env:1: unquoted whitespace' <<<"$err" ||
    fail 17 "no file:line diagnosis for the unquoted value: $err"
[ ! -s "$CALLS" ] || fail 17 "a session was started despite the malformed .env"
rm -f "$TMP/.env"
pass 17

echo "all cases passed"
