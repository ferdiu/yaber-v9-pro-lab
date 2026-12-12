# Deferred items (parked, not forgotten)

Things we decided **not** to chase now, with enough context to pick them up
cold. Each entry says what it is, why it is parked, and what "start here"
means. Nothing here is a commitment to act; the standing no-write mandate
applies to every entry that would touch the device.

Status values: `parked` · `ready when wanted` · `blocked on <x>`.

---

## D-001 — UART standby wake key (remote power-on)

**Status:** parked (2026-12-12) — deliberately not needed yet.

**What:** the companion standby MCU can wake the ARM on a byte received on the
console UART. Its parameter dump prints `UART wakeup key: 0xff`, and `0xff` is
the same "unused slot" sentinel the dump uses for `LSADC ZERO` and the unused
`LSADC POWERKEY1/2` entries, so the key is almost certainly **disabled**
(`auto wakeup flag: 0x0`; `TIMER WAKEUP: 0xffffffff`). The configured wake
sources today are the power key and the **4 IR keys** (`IR KEY: 0xf40bf708`,
`0xeb14fd02`, `0x639cff00`, `0xbf40fe01`); the last resume in the logs was
`====== [wake up by IR] ======`.

**Why it is plausible at all:** the MCU keeps the console UART alive while the
ARM domain is off — after `[ARM power down]` it keeps printing `stb gpio
states` / `waiting for powerkey` on the same line it would have to listen on.

**Why parked:** pointless until we are confident with the hardware, and
*enabling* it means writing MCU standby configuration whose storage location
and format we do not know (MCU firmware config? `misc`?). A device write,
therefore gated.

**Start here (all read-only / non-persistent):**
1. While in standby (`[waiting for powerkey]`), send single bytes over the
   console UART and watch. Not a storage write: if the key is disabled nothing
   happens; if it is live the device simply powers on.
2. If it does wake, note which byte and whether it is a plain byte or part of a
   framed protocol.
3. Only then consider *enabling* a key — and that is an MCU-config write,
   requiring explicit approval plus a restore plan.

**Value if it works:** remote power-on for test cycles (no walking to the
projector), which also shortens lamp-on exposure per session.

---

## D-002 — Turn the lamp off from Linux (MCU mailbox / IPC)

**Status:** blocked on MCU protocol research (same family as D-001).

**What:** PSCI `SYSTEM_OFF` works (`reboot: Power down` → `SUSPENDTYPE:
shutdown` → `[ARM power down]`) but the **lamp and fan keep running**: the MCU
owns the light engine, the fan and the standby rails, and only stock
`hwsysmanager` sends the deeper power-off request before the SoC dies
(experiment 027).

**Why it matters:** every lab session is burn-in-limited because the
bootloader lights the lamp and nobody can put it out from our Linux. A
driver-less kernel cannot fix this by register pokes — it needs the MCU
protocol.

**Start here:** identify the ARM↔MCU channel (mailbox? which of the vendor
`/dev/hi_*` nodes?), then find where a "lamp on/off" request is expressed. The
vendor userspace is already archived and analysed in experiments 006/007
(`cmdsrv` → `HI_UNF_PWM_*`, `hwsysmanager`); start from the ODM binaries, not
from speculation.

---

## D-003 — Kernel bootargs are overridden by BL31

**Status:** parked — documented constraint, no action available without a
device write.

**What:** `chosen/bootargs` in `yaber-pro-v9.dts` is ignored: BL31 supplies the
contents of the `bootargs` partition (`bootargsPart=0x17bcf000`) instead, which
is why `earlycon`/`keep_bootcon`/`loglevel` from our DT never took effect and
why `/proc/cmdline` shows the stock Android line (experiment 026).

**Why parked:** changing it means writing the `bootargs` partition — a device
write requiring explicit approval and a tested restore, and we currently get
everything we need (`console=ttyAMA0`, `mem=1024M`, `vmalloc=400M`,
`init=/init`) from the stock line by luck rather than by design.

**Start here if it ever matters:** determine whether BL31 can be handed
different bootargs non-persistently (e.g. whether the address it reads is
reachable from the U-Boot prompt and can be populated in RAM instead of being
read from eMMC). Read-only experiment first: dump 0x17bcf000 after the booter
loads it and compare with the partition contents.

---

## D-004 — busybox devmem rejects high hex addresses

**Status:** ready when wanted — workaround in place.

**What:** `busybox devmem 0xf8b30000 32` prints `devmem: invalid number
'0xf8b30000'`; decimal works (busybox v1.31.0). All MMIO access in the lab
initramfs therefore passes decimal addresses computed with `$((0x...))`.

**Why parked:** worked around inside `fanctl` and documented; a custom
freestanding `devmem` would need `-nostdlib` syscall stubs (no static ARM libc
on the build host), which is not worth it yet.

**Start here if it becomes annoying:** either build a syscall-only
`devmem2` (open/mmap/write/exit via `svc`) or extend `scripts/check-tools.sh`
to assert the busybox behaviour so it can never regress silently.
