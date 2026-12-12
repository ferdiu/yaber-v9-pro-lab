# 026 — Linux 5.10 boots on the projector from RAM

**Date:** 2026-12-12 · **Device writes: none** (fatload to RAM + bootatf32;
the kernel never mounts an eMMC partition — the initramfs is embedded and
`/init` only mounts proc/sys/devtmpfs/debugfs)

Session log: `uart-logs/uart-20261212-112952.log` (local, gitignored).

## Why this step, in this order

Experiment 025 proved the boot handoff with known-good stock images, leaving
the custom 5.10 kernel as the only variable. This run swapped it in with the
**identical** `bootatf32` invocation. It took two attempts: the first reached
userspace and panicked on a missing `/dev` (fixed and re-run in the same
session; both are recorded here because the failure mode is instructive).

## Attempt 1 — boots to userspace, then "Attempted to kill init"

```
load_bootatf: 17d00000,80000,a000000
INFO: fdt_add_mem ... (13 carve-outs)
bl33_ep->spsr = 0x1D3
Start Warm reseting
NOTICE:  BL31: v2.0(release):8eb3196-dirty
Uncompressing Linux... done, booting the kernel.
[    0.668312] Kernel panic - not syncing: Attempted to kill init! exitcode=0x00000000
[    0.675992] CPU: 2 PID: 1 Comm: sh Tainted: G  W  5.10.79_s5+ #4
[    0.683122] Hardware name: hi3751
```

The kernel itself was healthy: 4 CPUs came up, IPIs flowed, secondaries parked
in `arch_cpu_idle` (the per-CPU dumps are the panic's "stopping secondary
CPUs", not faults). `Comm: sh` = busybox `sh` from our initramfs.

**Root cause:** `CONFIG_DEVTMPFS` is **not set** in the
`hispark_phoenix_standard_defconfig`. So

1. `/init`'s `mount -t devtmpfs dev /dev 2>/dev/null || true` failed — silently,
   because of the `|| true`;
2. the kernel could not open `/dev/console` for PID 1, so `sh` inherited dead
   stdio, read EOF and exited;
3. PID 1 exiting = kernel panic, with exit code 0 (a *clean* exit, which is why
   the message looks odd).

The panel was untouched **by the kernel** — but note the correction below: the
bootloader lights the lamp and leaves a static image up, so the screen is
**not** evidence of anything our payload did. The log, not the screen, is the
source of truth.

> **Correction (same day, operator observation):** the lamp is ON, showing the
> stock boot image, for every RAM-boot test — the slave-boot stage powers the
> panel (`panel_drv_init`, `panel_drv_set_intf_power`, `custom_set_gpio` in the
> boot log) before `fastboot#` is ever printed. Our earlier assumption that a
> driver-less kernel keeps the panel dark was wrong. Consequence: every session
> is burn-in-limited (see UART-PREP §6) and must be kept short with a prompt
> power-off.

**Fixes (both, belt and braces):**

- `scripts/build-kernel.sh prepare`: `CONFIG_DEVTMPFS=y` +
  `CONFIG_DEVTMPFS_MOUNT=y` (the kernel mounts devtmpfs on `/dev` before init
  runs) — now part of the reproducible build, not a one-off edit.
- `initramfs/init`: explicit `exec </dev/console >/dev/console 2>&1`, a
  visible `console: /dev/console ok|MISSING` line, and a **respawn loop** so
  PID 1 can never exit again (a dead shell now prints
  `shell exited (status N) — respawning`).

## Attempt 2 — success

```
=== yaber-v9-pro-lab initramfs ===
Linux (none) 5.10.79_s5+ #5 SMP PREEMPT Sat Dec 12 11:26:19 CET 2026 armv7l GNU/Linux
console: /dev/console ok
fanctl: started (pid 806)
--- drop to shell (read-only lab environment) ---
/ #
```

Probed from the shell (`/proc/cpuinfo` -> 4 processors, `dmesg`, `/proc/interrupts`):

| Subsystem | Evidence |
|---|---|
| Console | `f8b00000.uart: ttyAMA0 ... is a PL011 rev2`, IRQ 30 |
| Interrupts | `GICv3`; arch_timer ticking on all 4 CPUs; `Err: 0` |
| eMMC | `mmc0: SDHCI controller ... ADMA 64-bit`, `new HS400 Enhanced strobe MMC card`, `3.64 GiB`, **all 25 partitions** enumerated with the `blkdevparts` names |
| USB | `ehci_hcd:usb1` (IRQ 98) + `ohci_hcd:usb2` (IRQ 99) both servicing |
| Ethernet | `hi_eth: attached port 0 PHY 3 to driver Generic PHY` (port 1 fails — unused) |
| PMU | `arm-pmu` registered (GICv3 IRQ 23) |

**G3 closed:** 5.10 reaches an initramfs shell from RAM, and the stock Android
still boots after a power cycle (demonstrated in experiment 025).

## Discovery: BL31 overrides `chosen/bootargs`

`cat /proc/cmdline` shows the **vendor** command line
(`androidboot.hardware=bigfish ... skip_initramfs init=/init
root=/dev/mmcblk0p20 ... mem=1024M ...`), not the `bootargs = "earlycon
keep_bootcon console=ttyAMA0,115200 rdinit=/init ..."` we put in
`yaber-pro-v9.dts`. The bootloader loads the `bootargs` partition to
0x17bcf000 and BL31 passes that instead. Consequences:

- `earlycon` and `keep_bootcon` never take effect, and `loglevel=3` explains
  the sparse kernel log; our DT's `mem=`/`vmalloc=`/`mmz=` are ignored (the
  vendor cmdline happens to carry equivalents).
- `init=/init` (vendor) is what starts our initramfs `/init`; `rdinit=` was
  irrelevant.
- Changing bootargs would require writing the `bootargs` partition — a device
  write, gated on explicit approval. Design around it instead.

## Fan: still the bootloader's duty, NOT fanctl

`fanctl` reported `backend=stub` and only logs decisions
(`stub: temp=25000mC duty=375/1000`). The spinning fan is U-Boot's doing:
`custom_set_pwm ... pwmNo(0x2) freq(36000) duty(570)` from the boot log. So
G4 remains **open** — the daemon runs, the policy loop works, but no register
is driven yet. `BACKEND=stub` is the deliberate safe default until the
read-only validation of the experiment-020 register map is done on real
hardware, and any actuation needs explicit user approval (hardware write).

## Fixes still queued

- `/init` uses `wc`, which the tiny busybox lacks (`/init: line 30: wc: not
  found`), so the reserved-region count prints empty. Rewrite in pure shell.
- `/bin/sh: can't access tty; job control turned off` is cosmetic (no
  controlling tty); harmless with the respawn loop.

## What this unlocked

Everything above the display pipeline now works on our own kernel with zero
eMMC interaction: console, SMP, GIC, timers, eMMC (read-only), USB host,
Ethernet, PMU. Next: validate the fan register map read-only, then (with
approval) actuate it; and start on USB-storage-as-rootfs / network.
