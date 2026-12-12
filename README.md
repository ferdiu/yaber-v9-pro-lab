# YABER Pro V9 Linux Lab

> ⚠️ Experimental research repo. **Nothing has ever been written to the
> projector's flash and nothing should be** — read the safety rules before
> running any script. Use at your own risk.

A reproducible research repository for the YABER Pro V9 projector
(HiSilicon `hi3751` / `bigfish`, Android 9, product ID `NL5H00X`).

## Goal

**Boot Linux from a USB stick on this projector** — without modifying the
internal eMMC — and, further out, evaluate replacing the stock Android
userspace while preserving the projector hardware (display pipeline, light
source, fan/thermal control, keystone, audio).

The projector already runs a vendor Linux kernel (`4.9.127_s5`, 32-bit ARM)
under Android, so the real question is not "can this SoC run Linux" but
"can we boot *our* Linux and drive the projector-specific hardware".

## Current state (2026-12-05)

Phase 0–2 of the [roadmap](docs/ROADMAP.md) are done, all read-only over ADB:

- Device fully identified: Hi3751V350 SoC, 4× Cortex-A53 (32-bit), 1 GiB RAM,
  Mali-450 GPU, AIC8800 Wi-Fi, 3.64 GiB eMMC, Android 9 `userdebug` with a
  working vendor `su 0` root path and permissive SELinux.
- Complete partition map (25 partitions) documented.
- Running device tree captured and decompiled.
- Bootloader identified: **U-Boot 2019.07** with a serial-console
  environment; `boot`/`recovery` are standard Android boot images
  (kernel-only, no ramdisk).
- **Full eMMC backup completed and hash-verified** (every partition + both
  hardware boot areas), kept local-only because it contains personal data.

Key open questions: whether UART pins are reachable and U-Boot listens on
them, and whether U-Boot can read a USB device before Android starts — those
gate the whole project. See [docs/ROADMAP.md](docs/ROADMAP.md).

## Safety rules

1. **No write to the device, ever, until explicitly decided.** No `dd of=`,
   no partition writes, no `force_ro` changes, no bootloader environment
   edits — not even "just to test". Backups existing does not lift this.
2. Every device interaction must be read-only; streaming data **from** the
   device is the only sanctioned transfer direction.
3. Do not flash or write firmware intended for other `NL5H00X` units —
   the public reference project inspected a unit with a different eMMC size
   and partition geometry.
4. Never expose ADB (TCP/5555) outside a trusted LAN.
5. Do not publish personal data: serial numbers, MAC addresses, Wi-Fi
   credentials, LAN addresses. Raw dumps are gitignored for this reason.

## Reproduce from scratch

On a Linux host with the projector on the same LAN:

```bash
git clone <this-repository>
cd yaber-v9-pro-lab
./scripts/check-tools.sh          # adb, dtc, sha256sum, ...
cp .env.example .env              # set DEVICE=<projector-ip>:5555
```

Then:

```bash
./scripts/adb-device.sh 'id'                  # connectivity + shell identity
./scripts/adb-device.sh --root 'su 0 id'      # vendor root path (read-only)
./scripts/backup-partitions.sh                # full verified eMMC backup
./scripts/backup-partitions.sh -s             # boot-chain only (small)
./scripts/uart-console.sh                     # local adapter, or the RPi when UART_SSH is set
./scripts/uart-console.sh --local             # force a locally attached adapter
```

## Repository layout

| Path | Contents |
|---|---|
| `docs/ROADMAP.md` | phased plan toward USB-booted Linux, with status |
| `experiments/` | first-person investigation diary, one file per step, in execution order |
| `scripts/` | tool check, ADB wrapper, verified backup script, UART console (local or over SSH) |
| `scripts/tests/` | stub-based tests for the UART console and tool check |
| `artifacts/captures/` | text evidence from the device (FDT source, module/firmware listings) — sanitized |
| `artifacts/backups/` | raw partition images — **gitignored, contains personal data** |
| `.env.example` | device endpoint and UART transport template |

## Diary

The investigation is narrated step by step, with the reasoning behind each
move, in `experiments/`:

1. [001 — first contact](experiments/001-first-contact.md): ADB, identity,
   root, storage map
2. [002 — device tree and drivers](experiments/002-device-tree-and-modules.md):
   what hardware support exists and where it lives
3. [003 — boot chain and full backup](experiments/003-boot-chain-and-backup.md):
   U-Boot, boot image format, verified full backup
4. [004 — boot-chain leftovers + BSP lineage](experiments/004-bootchain-leftovers-and-bsp-lineage.md):
   empty boot0, slaveboot/ATF, OpenHarmony discovery
5. [005 — OpenHarmony port evaluation](experiments/005-openharmony-port-evaluation.md):
   what's public for hi3751v350, what's still closed
6. [006 — projector-control inventory](experiments/006-projector-control-inventory.md):
   /dev/hi_* nodes, vendor daemons, keystone/autofocus, the fan problem
7. [007 — offline image analysis](experiments/007-offline-image-analysis.md):
   newlink/Rigal ODM layer, motor focus + IMU + camera AF, cmdsrv PWM path
8. [008 — sibling project + ZYCustom.ini](experiments/008-sibling-project-and-zycustom.md):
   Whale OS/LT6XX family docs, our fan/motor/NTC thermal spec
9. [009 — EXT_CSD via debugfs](experiments/009-extcsd-via-debugfs.md):
   full eMMC register dump with zero writes; boot=user area, healthy
10. [010 — BADBOX 2.0 audit](experiments/010-badbox-audit.md):
    stock images clean of known malware IoCs
11. [011 — Local Update mechanism](experiments/011-local-update-mechanism.md):
    root USB hook (`newlink_update.sh`), recovery signature question
12. [012 — U-Boot capability check](experiments/012-uboot-capability-check.md):
    USB boot + TFTP + Ctrl+C interrupt confirmed offline
