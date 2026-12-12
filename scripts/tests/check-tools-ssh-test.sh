#!/usr/bin/env bash
# check-tools-ssh-test.sh — remote-probe tests for scripts/check-tools.sh.
#
# Runs the real script from a temp sandbox: the script is copied to
# <sandbox>/scripts/ so its `cd "$(dirname "$0")/.."` makes `.env` land inside
# the sandbox, and <sandbox>/bin holds stub programs for every tool the check
# looks for. The `ssh` stub records its argv and never connects, so no host is
# contacted. PATH is reduced to the sandbox, which makes the local checks
# deterministic instead of depending on what this machine happens to have.
#
# Usage: bash scripts/tests/check-tools-ssh-test.sh
# Prints "ok - case N" per passing case; exits non-zero on the first failure.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/check-tools-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

BASH_BIN="$(command -v bash)"
CALLS="$TMP/calls.log"
: > "$CALLS"

mkdir -p "$TMP/scripts" "$TMP/bin" "$TMP/bin-nossh"
cp "$REPO/scripts/check-tools.sh" "$TMP/scripts/check-tools.sh"
mkdir -p "$TMP/scripts/lib"
cp "$REPO/scripts/lib/env.sh" "$TMP/scripts/lib/env.sh"
chmod +x "$TMP/scripts/check-tools.sh"

# Every tool the check probes, so the local section is all-OK by construction.
for tool in adb git sha256sum gzip tar dtc file strings xxd \
            make gcc bc bison flex openssl arm-linux-gnu-gcc picocom; do
    printf '#!/usr/bin/env bash\nexit 0\n' > "$TMP/bin/$tool"
    printf '#!/usr/bin/env bash\nexit 0\n' > "$TMP/bin-nossh/$tool"
    chmod +x "$TMP/bin/$tool" "$TMP/bin-nossh/$tool"
done

# --- stubs ----------------------------------------------------------------
# ssh: answer the remote probe, log every invocation, never connect.
# STUB_SSH_DOWN makes the probe fail like an unreachable host,
# STUB_NO_TERM makes the remote report no terminal program.
cat > "$TMP/bin/ssh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_CALLS"
if [ "${STUB_SSH_DOWN:-0}" = 1 ]; then
    exit 255
fi
case "$*" in
    *'command -v picocom'*)
        if [ "${STUB_NO_TERM:-0}" = 1 ]; then
            echo MISSING
        else
            echo /usr/bin/picocom
        fi
        ;;
esac
exit 0
STUB

cat > "$TMP/bin/scp" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_CALLS"
exit 0
STUB

chmod +x "$TMP/bin/ssh" "$TMP/bin/scp"
# bin-nossh deliberately has no ssh/scp: the "workstation without an ssh
# client, but UART_SSH is set" case.

# dirname/readlink are the utilities the script itself calls (cd to the repo
# root, symlink-resolved $0); forward them to the real ones so the sandbox PATH
# stays self-contained.
# The `bash` symlink lets the stubs' `#!/usr/bin/env bash` shebang resolve
# inside a PATH that contains nothing but these directories.
for dir in "$TMP/bin" "$TMP/bin-nossh"; do
    ln -s "$BASH_BIN" "$dir/bash"
    for util in dirname readlink; do
        cat > "$dir/$util" <<STUB
#!/usr/bin/env bash
exec $(command -v "$util") "\$@"
STUB
        chmod +x "$dir/$util"
    done
done

# Run the sandboxed script with a clean transport environment, the given stub
# directory as the whole PATH, and any extra VAR=value arguments.
check() {
    local path="$1"
    shift
    env -u UART_SSH -u UART_REMOTE_PORT -u UART_REMOTE_LOG_DIR \
        -u STUB_SSH_DOWN -u STUB_NO_TERM \
        PATH="$path" STUB_CALLS="$CALLS" "$@" "$BASH_BIN" "$SCRIPT"
}

SCRIPT="$TMP/scripts/check-tools.sh"

pass() { echo "ok - case $1"; }
fail() { echo "not ok - case $1: $2" >&2; exit 1; }

# --- case 1: no UART_SSH, no .env -> unchanged local table, no ssh probe ---
out="$(check "$TMP/bin")" || fail 1 "local-only run exited non-zero"
[ ! -s "$CALLS" ] || fail 1 "ssh/scp was invoked without UART_SSH"
grep -q 'uart@' <<<"$out" && fail 1 "a remote row appeared without UART_SSH"
grep -q '^picocom *OK$' <<<"$out" || fail 1 "local picocom row missing: $out"
grep -q '^adb *OK$' <<<"$out" || fail 1 "local adb row missing: $out"
pass 1

# --- case 2: UART_SSH set -> ssh/scp rows, one probe, picocom OK -----------
: > "$CALLS"
out="$(check "$TMP/bin" UART_SSH=dev-pi)" ||
    fail 2 "exit non-zero with a reachable UART_SSH"
grep -q '^ssh *OK$' <<<"$out" || fail 2 "ssh not reported OK: $out"
grep -q '^scp *OK$' <<<"$out" || fail 2 "scp not reported OK: $out"
grep -Eq '^uart@dev-pi +picocom OK$' <<<"$out" ||
    fail 2 "remote picocom row wrong: $out"
grep -q -- '-o BatchMode=yes -o ConnectTimeout=5 dev-pi ' "$CALLS" ||
    fail 2 "probe did not use BatchMode + ConnectTimeout against dev-pi"
[ "$(wc -l < "$CALLS")" -eq 1 ] ||
    fail 2 "expected exactly one probe, got: $(cat "$CALLS")"
pass 2

# --- case 3: remote has no picocom/minicom -> reported, still exit 0 ------
: > "$CALLS"
out="$(check "$TMP/bin" UART_SSH=dev-pi STUB_NO_TERM=1)" ||
    fail 3 "a remote without picocom must not fail the local tool check"
grep -Fq 'uart@dev-pi    MISSING (install picocom on the RPi)' <<<"$out" ||
    fail 3 "missing-remote-terminal row wrong: $out"
pass 3

# --- case 4: probe fails -> UNREACHABLE, reported not fatal ---------------
: > "$CALLS"
rc=0
out="$(check "$TMP/bin" UART_SSH=dev-pi STUB_SSH_DOWN=1)" || rc=$?
[ "$rc" -eq 0 ] ||
    fail 4 "an unreachable RPi must not change the exit status, got rc=$rc"
grep -Fq 'uart@dev-pi    UNREACHABLE (ssh probe failed — is the RPi up?)' <<<"$out" ||
    fail 4 "unreachable row wrong: $out"
grep -q 'MISSING' <<<"$out" && fail 4 "unreachable host reported as MISSING: $out"
pass 4

# --- case 5: no ssh/scp locally -> MISSING (needed for UART_SSH), exit 1 --
: > "$CALLS"
rc=0
out="$(check "$TMP/bin-nossh" UART_SSH=dev-pi)" || rc=$?
[ "$rc" -eq 1 ] ||
    fail 5 "missing local ssh/scp must exit 1, got rc=$rc"
grep -Fq 'ssh            MISSING (needed for UART_SSH)' <<<"$out" ||
    fail 5 "ssh row wrong: $out"
grep -Fq 'scp            MISSING (needed for UART_SSH)' <<<"$out" ||
    fail 5 "scp row wrong: $out"
pass 5

# --- case 6: .env supplies UART_SSH -> probed without any env var ---------
printf 'DEVICE=placeholder:5555\nUART_SSH=dev-pi\n' > "$TMP/.env"
: > "$CALLS"
out="$(check "$TMP/bin")" || fail 6 "run with UART_SSH from .env exited non-zero"
grep -Eq '^uart@dev-pi +picocom OK$' <<<"$out" ||
    fail 6 "UART_SSH from .env was not probed: $out"
grep -q ' dev-pi ' "$CALLS" || fail 6 "no probe against dev-pi"
rm -f "$TMP/.env"
pass 6

# --- case 7: .env present without UART_SSH -> local mode, no probe --------
printf 'DEVICE=placeholder:5555\n' > "$TMP/.env"
: > "$CALLS"
out="$(check "$TMP/bin")" || fail 7 "run with a UART-less .env exited non-zero"
[ ! -s "$CALLS" ] || fail 7 "ssh was invoked although .env has no UART_SSH"
grep -q 'uart@' <<<"$out" && fail 7 "a remote row appeared without UART_SSH"
rm -f "$TMP/.env"
pass 7

# --- case 8: UART_SSH in the environment wins over .env -------------------
printf 'UART_SSH=dev-pi\n' > "$TMP/.env"
: > "$CALLS"
out="$(check "$TMP/bin" UART_SSH=other-host)" ||
    fail 8 "run with an environment UART_SSH exited non-zero"
grep -q ' other-host ' "$CALLS" || fail 8 "environment target was not probed"
grep -q ' dev-pi' "$CALLS" && fail 8 ".env target was probed despite the override"
grep -Eq '^uart@other-host +picocom OK$' <<<"$out" ||
    fail 8 "label does not show the environment target: $out"
rm -f "$TMP/.env"
pass 8

# --- case 9: broken .env -> reported, but exit 0 (not a missing tool) ----
printf 'UART_SSH = dev-pi\nDEVICE=placeholder:5555\n' > "$TMP/.env"
: > "$CALLS"
rc=0
out="$(check "$TMP/bin" 2>&1)" || rc=$?
[ "$rc" -eq 0 ] ||
    fail 9 "a broken .env must not fail the tool check, got rc=$rc"
grep -Eq '^\.env +BAD' <<<"$out" || fail 9 "no .env BAD row: $out"
grep -q 'not a variable name' <<<"$out" || fail 9 "the .env error was not shown: $out"
rm -f "$TMP/.env"
pass 9
# --- case 10: exported EMPTY UART_SSH wins over .env (parity with the console)
printf 'UART_SSH=dev-pi\n' > "$TMP/.env"
: > "$CALLS"
out="$(check "$TMP/bin" UART_SSH=)" || fail 10 "run with an empty exported UART_SSH failed"
grep -q 'uart@' <<<"$out" && fail 10 "an exported empty UART_SSH did not win over .env: $out"
[ ! -s "$CALLS" ] || fail 10 "probed a host despite an exported empty UART_SSH"
rm -f "$TMP/.env"
pass 10
# --- case 11: no local ssh -> NOT PROBED, never a bogus UNREACHABLE -------
: > "$CALLS"
rc=0
out="$(check "$TMP/bin-nossh" UART_SSH=dev-pi)" || rc=$?
[ "$rc" -eq 1 ] || fail 11 "missing local ssh must still exit 1, got rc=$rc"
grep -Fq 'uart@dev-pi    NOT PROBED (no local ssh)' <<<"$out" ||
    fail 11 "expected a NOT PROBED row: $out"
grep -q 'UNREACHABLE' <<<"$out" &&
    fail 11 "blamed the RPi for a missing local ssh client: $out"
[ ! -s "$CALLS" ] || fail 11 "ran a probe without a local ssh client"
pass 11
# --- case 12: odd invocation shapes must still find lib/env.sh and .env ----
printf 'UART_SSH=dev-pi\n' > "$TMP/.env"
mkdir -p "$TMP/sub"
for shape in rel symlink; do
    : > "$CALLS"
    if [ "$shape" = rel ]; then
        out="$( cd "$TMP/sub" && env -u UART_SSH PATH="$TMP/bin" STUB_CALLS="$CALLS" \
            "$BASH_BIN" ../scripts/check-tools.sh 2>&1 )" ||
            fail 12 "relative invocation ($shape) exited non-zero"
    else
        ln -sf "$SCRIPT" "$TMP/bin/ct-link"
        out="$(env -u UART_SSH PATH="$TMP/bin" STUB_CALLS="$CALLS" \
            "$BASH_BIN" "$TMP/bin/ct-link" 2>&1)" ||
            fail 12 "symlinked invocation ($shape) exited non-zero"
    fi
    grep -q '\.env *BAD' <<<"$out" && fail 12 "false .env BAD on $shape: $out"
    grep -q 'No such file' <<<"$out" && fail 12 "loader not found on $shape: $out"
    grep -Eq '^uart@dev-pi +picocom OK$' <<<"$out" ||
        fail 12 "$shape did not probe the .env host: $out"
done
rm -f "$TMP/.env"
pass 12
echo "all cases passed"
