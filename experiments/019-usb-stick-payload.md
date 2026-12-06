# 019 — USB stick payload assembled (Phase 5a complete)

**Date:** 2026-12-06 · **Device writes: none** (host-only; the physical
stick is written by the user on the PC)

## Why this step, in this order

Step 4 closes the host-side pipeline: everything U-Boot needs for the
first boot attempt (gate G2/G3) on one FAT32 stick. It comes last
because it just packages the previous three steps' outputs.

## Design decisions

- **Initramfs embedded in zImage** (default for the first attempt):
  `bootatf32`'s ramdisk-argument support is unknown (no `bootm`/`bootz`
  in this U-Boot — experiment 012), and embedding removes that unknown
  entirely. Cost: a kernel relink per rootfs change (~2 min
  incremental). `./scripts/build-usbstick.sh embed` does it; the
  standalone `rootfs.cpio.gz` stays on the stick as a spare in case
  `help bootatf32` reveals a ramdisk argument.
- **Load addresses** `0x02000000` (zImage) / `0x03000000` (dtb): inside
  the first 256 MiB, below every reserved carve-out (lowest is
  RuntimePart at `0x10e00000`), so no `fatload` can collide with
  vendor regions.
- **No automated boot script**: the jump command (`bootatf32`
  signature) is confirmed against `help` output during the UART
  session — `boot-commands.txt` on the stick documents the sequence
  and the fallbacks (`go`, mkimage uImage), explicitly marked
  "confirm first, don't guess".
- `SHA256SUMS` on the stick; verify after copying with
  `sha256sum -c SHA256SUMS`.

## Payload (`artifacts/build/usbstick/`)

| file | size | note |
|---|---|---|
| `zImage` | 6.66 MB | 5.10_s5 + embedded initramfs (grew from 5.99 MB — confirms embedding) |
| `yaber-pro-v9.dtb` | 16.7 KB | verified reserved-memory map |
| `rootfs.cpio.gz` | 679 KB | spare standalone initramfs |
| `boot-commands.txt` | — | UART session guide |
| `SHA256SUMS` | — | integrity |

## What this unlocks

- **Phase 5a complete** — the whole host pipeline
  (`build-kernel.sh` → DTS → `build-initramfs.sh` →
  `build-usbstick.sh`) is reproducible end to end.
- Everything from here is gated on **G1 (UART access)**: the first
  hardware session follows `docs/UART-PREP.md` — passive sniff,
  U-Boot `help`, then G2 (`fatload` test) and G3 (kernel boot to
  initramfs shell), all read-only against eMMC.
- G4 prerequisite also queued: harvest hi_pwm/hi_lsadc register
  addresses for `fanregs.conf` (devmem backend).
