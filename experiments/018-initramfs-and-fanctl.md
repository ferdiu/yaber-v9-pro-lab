# 018 — Lab initramfs + fanctl daemon (Phase 5a, step 3 complete)

**Date:** 2026-12-06 · **Device writes: none** (host-only)

## Why this step, in this order

Step 3 of the build pipeline: the rootfs our 5.10 kernel will boot
into. Its one hard requirement (USB-BOOT-PLAN gate G4) is **fan control
before the lamp is ever enabled**, so the image is designed around the
fan daemon, not around convenience tools.

## Composition (`scripts/build-initramfs.sh`, fully reproducible)

- **busybox 1.31.0 armv7l static** (official busybox.net multiarch-musl
  build; sha256 `cd04052b…eda064`, verified in the script). Reason for
  the prebuilt binary: Fedora's `gcc-arm-linux-gnu` ships no target
  libc headers (kernel builds fine, userland doesn't), and no
  musl/uClibc ARM cross packages exist in the repos. A from-source
  busybox build was attempted first and failed exactly there; the
  prebuilt official binary with a pinned hash is the pragmatic choice.
- `/init` (repo `initramfs/init`): mounts proc/sys/dev/debugfs, starts
  **fanctl first**, prints identity, drops to a shell. No eMMC mounts,
  no vendor daemons, no lamp GPIO.
- `/bin/fanctl` (repo `initramfs/bin/fanctl`): thermal daemon
  implementing the stock ZYCustom policy — STANDARD curve
  (60/62/64/66/68/70 °C → 375/475/575/775/975/1000 per-mille PWM duty,
  36 kHz), warning ≥75 °C, emergency ≥80 °C → 100 % + console alarm.
  NTC math from `[Thermistor_0]` (ZL103SAF: B=3345.646939,
  ln a=-8.964791936, LSADC ch 1, Vref 3.3 V, 4.7 kΩ divider).
- `/etc/fanregs.conf`: backend selector — **stub** (default: logs
  decisions, drives nothing), **devmem** (register pokes; addresses
  blank, to be filled from hwsysmanager RE during G4 — *never
  guessed*), **sysfs** (future ported drivers).
- `/etc/ZYCustom.ini`: the captured vendor spec, for reference on target.

## Findings / decisions

- **No PWM or LSADC driver exists in the 5.10 phoenix patch** (they're
  vendor 4.9 SDK-only, with no DT nodes either — addresses come from
  SDK headers). Hence the devmem backend design; the register harvest
  from `hwsysmanager`/vendor kernel is now an explicit G4 prerequisite.
- **Curve semantics**: thresholds pair index-wise with speeds
  (t ≥ th[i] → speed[i]); verified at every boundary value with the
  host awk. Two wrong interpretations were caught by boundary tests —
  recorded so nobody "simplifies" it later.
- NTC sanity: formula reproduces 9.55 kΩ @ 25 °C (≈10 kΩ nominal) and
  plausible LSADC voltages across 0–80 °C.
- Output: `artifacts/build/rootfs.cpio.gz` (679 KB).

## What this unlocks

- Phase 5a step 3 ✅. Remaining host work: step 4 (USB stick image
  generator — zImage + yaber-pro-v9.dtb + rootfs.cpio.gz into a
  FAT layout U-Boot can `fatload`).
- G4 sub-task now explicit: harvest hi_pwm/hi_lsadc register addresses
  from the stock system (read-only: `hwsysmanager` strings/strace via
  adb, vendor kernel binary analysis) into `fanregs.conf`.
