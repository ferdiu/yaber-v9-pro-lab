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
2. Adapter in PC, `picocom -b 115200 /dev/ttyUSB0`, log to file.
3. Power on the projector. Expect: U-Boot banner → kernel → Android.
4. Confirm: baud correct (readable text), console is `ttyAMA0`,
   U-Boot version/date matches `fastboot.img` strings.
5. If garbage: try 57600 / 38400 / 921600 before touching anything.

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
- **Protect the panel: if a test hangs with the lens lit (frozen boot
  logo), unplug power immediately — do not leave a static image on the
  LCD.** All our tests are RAM-only, so a power cut is always safe;
  a burnt-in panel is not recoverable. Wait 20–30 s before replugging
  (clean cold reset).
- If anything looks different from the evidence table above (different
  board revision, 1.8 V levels, no pads), **stop and reassess** —
  the Elektroda brick story is the cautionary tale.

## 7. Done criteria for Phase 4

- [x] Boot log captured and archived (text, hashed). (experiment 022)
- [x] U-Boot command surface documented (`help`, `printenv`) — read-only.
      (experiment 022)
- [ ] Recovery serial root shell confirmed and documented.
- [ ] ROADMAP Phase 4 boxes ticked; diary entry written.
