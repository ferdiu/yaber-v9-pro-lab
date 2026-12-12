# UART access preparation (Phase 4)

**Goal:** a read-only serial console on the projector's UART — first
passively (sniff boot log), then interactively (U-Boot prompt, recovery
root shell) — without writing anything to the device.

**Why this order:** UART is the hardware gate (G1 in
[USB-BOOT-PLAN.md](USB-BOOT-PLAN.md)) for every boot experiment. It is
also the safest early playground: recovery mode offers a **root shell
on the serial console** (experiment 014), and the U-Boot console —
even with `bootdelay=0` — may accept a Ctrl+C interrupt (experiment
012). All of that is reachable with three wires and zero writes.

**Status source of truth:** `docs/ROADMAP.md` Phase 4. This document is
the *how*; the roadmap tracks the *done*.

---

## 1. What we know about the UART (evidence, not guesses)

| Fact | Source |
|---|---|
| Board family silkscreen `NL-5H000-MAIN-V1` (sibling unit); **our board is `NL-5H045-MAIN`** — sibling layout claims do not transfer | Elektroda thread (ref #13); experiment 021 |
| Our UART header: 3 pads labeled **TX / RX / GND**, midway between the two HDMI ports; 3.3 V logic verified (3.31 V idle on TX) | experiment 021 |
| U-Boot env has `stdin=serial`, `bootdelay=0` | experiment 012 |
| Boot log goes to `ttyAMA0`, **115200 8N1** (HiSilicon standard; to be confirmed on sniff) | experiment 001 cmdline |
| Recovery ramdisk spawns `busybox sh` as **root on `console`** | experiment 014 |
| `adbd` auto-starts in recovery too (userdebug) | experiment 014 |
| FCC photos show **no PCB** — useless for pad location | experiment 013 |
| A sibling unit was **bricked** during flashing experiments (no button-combo recovery) | Elektroda thread (ref #13) |

The pads exist; their exact location on *our* board revision is
unknown. That is what the physical inspection is for.

## 2. Shopping / tool list

- [ ] **USB-to-TTL adapter, 3.3 V logic, with voltage selection or fixed
      3.3 V** (CP2102, CH340G in 3.3 V mode, or FT232RL with 3.3 V VCCIO).
      **Never** use a 5 V-only adapter; never connect its VCC pin.
- [ ] Multimeter (continuity + DC voltage).
- [ ] Dupont wires / needle probes or pogo pins; optionally thin solder
      wire *only if* pads prove accessible and the user approves.
- [ ] Good lighting + phone camera (document everything **before**
      touching).
- [ ] ESD wrist strap / at least discharge discipline.
- [x] `picocom` or `minicom` on the PC; `./scripts/check-tools.sh`
      extended to verify one exists. (done 2026-12-07: picocom present,
      check-tools verifies picocom/minicom)
- [ ] Spare USB power meter (optional, to watch current during first
      power-on with cover off).

## 3. Physical inspection procedure (device off, unplugged)

1. Photograph the full board both sides before any contact.
2. Locate the silkscreen; confirm the revision string (ours:
   `NL-5H045-MAIN`; the Elektroda sibling was `NL-5H000-MAIN-V1` —
   do not assume layout carries over).
3. Find candidate UART pads: typically 2–4 through-hole pads in a row,
   often near the SoC, sometimes labelled `TX`/`RX`/`GND`/`UART`.
4. **Identify pins with the multimeter, never by assumption:**
   - GND: continuity to a known ground (USB shield, screw pad).
   - 3.3 V reference: power the board *briefly*, measure pad voltages;
     a UART idle line sits at ~3.3 V (that's TX), the other floats or
     is pulled (that's RX).
   - **If any pad reads 1.8 V, stop** — that would need a 1.8 V adapter.
5. Record pad coordinates/photos in `artifacts/captures/` (photos of
   our own board contain no personal data).

## 4. First connection — passive sniff only

1. **Three wires max: GND, TX(device)→RX(adapter).** Leave the
   adapter's TX disconnected for the first boot.
2. Adapter on the PC, `./scripts/uart-console.sh` (it picks the first
   `/dev/ttyUSB*` and logs to `uart-logs/`). With the adapter on the Pi
   instead, see "Remote console via SSH" below.
3. Power on the projector. Expect: U-Boot banner → kernel → Android.
4. Confirm: baud correct (readable text), console is `ttyAMA0`,
   U-Boot version/date matches `fastboot.img` strings.
5. If garbage: try 57600 / 38400 / 921600 before touching anything.

### Remote console via SSH (adapter on the Raspberry Pi)

The adapter does not have to sit on the workstation. Ours is on the
Raspberry Pi `dev-pi`, still wired to the same three pads; the
workstation reaches it over SSH and needs only `ssh`/`scp` locally:

    projector UART (3.3 V) → USB-TTL adapter → dev-pi → ssh → workstation

`scripts/uart-console.sh` picks the transport from `.env` (or from the
CLI), runs `picocom` **on the Pi** (`minicom` if that is all the Pi has),
and still leaves the session log in `uart-logs/` here. The three optional
keys:

    UART_SSH=dev-pi           # ssh target: alias or user@host; empty = local mode
    UART_REMOTE_PORT=         # serial device there; empty = probe ttyUSB0,
                              # ttyUSB1, ttyAMA0, serial0
    UART_REMOTE_LOG_DIR=/tmp  # where the remote log waits to be pulled back

- [ ] Precedence, in both scripts: a value already exported in the shell
      wins over `.env` (dotenv convention), and `--ssh <target>` /
      `--local` win over both — a one-off run never edits a shared file.
- [ ] `./scripts/uart-console.sh` prints the remote log path *before* the
      session starts, then `ssh -t` + `picocom -g` writes it on the Pi.
      On exit the file is pulled to `uart-logs/uart-<timestamp>.log`
      (mode 600, receive-only — the same format as the existing captures)
      and the remote copy is deleted; a failed pull leaves it on the Pi
      and prints the exact `scp` command to recover it.
- [ ] `--local` forces an adapter attached to this PC. A positional
      `/dev/ttyUSB*` port applies to local mode only — pin the remote
      device with `UART_REMOTE_PORT` instead.
- [ ] Probes run with `-o BatchMode=yes -o ConnectTimeout=5`, so a
      powered-down Pi fails within seconds instead of waiting for a
      password. BatchMode only covers the probes: the interactive session
      still authenticates normally, so a key (or agent) for `dev-pi` is a
      prerequisite for remote mode.
- [ ] `UART_REMOTE_LOG_DIR` must be a plain path (letters, digits, `/`,
      `.`, `_`, `-`) and is created on the Pi if missing — a path scp
      cannot carry verbatim is rejected up front with a named error.
- [ ] A `.env` that is present but malformed (`UART_SSH = dev-pi`, a
      stray quote, a line that is not `KEY=value`) is reported with
      `file:line` and stops `uart-console.sh` instead of silently
      dropping back to the local adapter. `check-tools.sh` reports it as
      `.env  BAD` but stays exit 0, so an ADB-only workflow is never
      blocked by a UART typo.
- [ ] `./scripts/check-tools.sh` reports `uart@dev-pi picocom OK`, or
      `MISSING (install picocom on the RPi)` /
      `UNREACHABLE (ssh probe failed — is the RPi up?)`. Unreachable is
      reported, not a fatal tool failure. If `ssh` itself is missing
      locally the row says `NOT PROBED (no local ssh)` rather than
      blaming the Pi.
- [ ] **Read-only is unchanged (§6):** SSH access to the Pi grants no
      permission to write to the projector. The U-Boot writes (`saveenv`,
      `setenv`, `mw`, `fatwrite`, `gzwrite`, `otpwrite`) stay forbidden;
      the only bytes written anywhere are the log on the Pi
      (`UART_REMOTE_LOG_DIR`) and `uart-logs/` here.

## 5. Interactive tests (only after a clean sniff capture)

- [x] **Ctrl+C at U-Boot** (works — hold from power-on; 2026-12-07,
      experiment 022). `help` + `printenv` captured. Read-only commands
      only: `saveenv`, `setenv`, `usb` writes remain forbidden.
- [ ] **Recovery root shell**: boot to recovery (via `adb reboot
      recovery` over TCP, which is the sanctioned path), expect the
      `busybox sh` prompt from experiment 014. Read-only exploration
      (`cat`, `ls`, `mount` output — **no mounts of rw filesystems, no
      `dd`, no `echo >` to block devices**).
- [ ] Capture everything to `artifacts/captures/` as text, hashed into
      `SHA256SUMS`.

## 6. Safety rules (non-negotiable)

- The standing mandate applies with no exceptions: **no write
  operations** — that includes U-Boot `saveenv`/`setenv`, `mmc write`,
  `mw`, recovery "apply update", and filesystem mounts rw.
- Never connect the adapter's VCC/power pin to the board.
- Never power the board with the lamp door open beyond what the
  chassis normally allows; keep the optics covered (fan/lamp are
  managed by stock firmware here — we are not changing that path yet).
- One hand rule when probing a powered board; no shorts across
  connectors.
- **Protect the panel: the lamp and a static boot image are ON during every
  lab boot, put there by the bootloader** (`panel_drv_init` /
  `panel_drv_set_intf_power` / `custom_set_gpio` run in the slave-boot log,
  before `fastboot#`) — not by our kernel, and not something any kernel-side
  change can avoid today. Treat every session as burn-in-limited: keep the
  time between "lamp on" and "power off" short, and unplug immediately once
  a test is done or if it hangs (frozen image). All our tests are RAM-only,
  so a power cut is always safe; a burnt-in panel is not recoverable. Wait
  20–30 s before replugging (clean cold reset).
- If anything looks different from the evidence table above (different
  board revision, 1.8 V levels, no pads), **stop and reassess** —
  the Elektroda brick story is the cautionary tale.

## 7. Done criteria for Phase 4

- [x] Boot log captured and archived (text, hashed). (experiment 022)
- [x] U-Boot command surface documented (`help`, `printenv`) — read-only.
      (experiment 022)
- [ ] Recovery serial root shell confirmed and documented.
- [ ] ROADMAP Phase 4 boxes ticked; diary entry written.
