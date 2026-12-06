# 014 — Recovery ramdisk: update.zip signature policy resolved

**Date:** 2026-12-06 · **Device writes: none** (offline analysis of the
2026-12-05 backup; projector off, not needed)

## Why this step, in this order

Phase 3 closed with one open sub-item: the recovery's `update.zip`
signature policy. The `newlink_update.sh` USB hook (experiment 011) and
the recovery force-update path are the only stock code paths that write
to eMMC from removable media, so knowing whether recovery enforces
signatures tells us how locked-down the stock update channel is —
background knowledge for USB-BOOT-PLAN strategy evaluation, and it
closes the roadmap's Phase 3 checkbox. All of it is answerable offline
from `recovery.img`.

## Method (all local, reproducible)

1. `recovery.img` is a standard Android bootimg (page 2048), but its
   header reports `ramdisk_size=0` — the 18.4 MB "kernel" blob
   (`recovery-kernel.bin`) has the initramfs appended inside.
2. The kernel zImage's gzip stream at `0x4133` decompresses to a 27 MB
   piggy containing **kernel + squashfs-ish blobs + the initramfs**;
   the ramdisk is the gzip stream at piggy offset `0xf12a50`
   (20.5 MB decompressed, newc cpio, 199 files).
3. Extracted to a scratch root and inspected: `etc/recovery.fstab`,
   `default.prop`, `init.rc`, `res/keys`, and `strings`/disassembly of
   `sbin/recovery` (32-bit ARM Thumb, statically linked, stripped;
   analysis with capstone 5.0.7).

## Findings

### 1. update.zip signature policy: **enforced (RSA-2048)**

- `res/keys` contains a single RSA-2048 public key (AOSP `keys` format).
- `sbin/recovery` carries the full AOSP verification path:
  "failed to verify whole-file signature", "Failed to verify package",
  "failed to verify against RSA key", `/res/keys`. No skip/toggle
  strings exist ("skip verification", "unverified", etc. — all absent).
- Build is `userdebug` signed with **dev-keys**
  (`eng.hudson.20230902.111730:userdebug/dev-keys`) — i.e. zips must be
  signed with the *private* AOSP test key matching the baked-in public
  key. The public key in `res/keys` is not the public AOSP testkey
  (worth a byte-compare if a candidate zip ever appears, but nothing to
  act on now).

### 2. Force-update path scans USB (`/dev/block/sda`)

Distinct Hisilicon-added flow: "find update.zip in", "there is no
update.zip in", `/dev/block/sda`, "Go to force update", "force-update",
"Force update failed". This is the recovery-side counterpart of the
Local Update feature: it hunts `update.zip` on the USB stick.

**Whether the force-update path also runs signature verification could
not be proven statically.** Quick capstone-based xref analysis found no
direct references from the force-update strings to the verify strings,
but linear-sweep Thumb disassembly of a stripped 1.4 MB `.text` is
unreliable, and stock AOSP `install_package()` always verifies. Working
assumption: **signed zips required everywhere**. Not to be tested on
the device (writes).

### 3. Recovery exposes two root shells (userdebug build)

- `default.prop`: `ro.debuggable=1`, `ro.secure=1`,
  `service.adb.tcp.port=5555`; `init.rc` auto-starts **adbd** on boot
  when `ro.debuggable=1`. Recovery is therefore ADB-reachable.
- **Hisilicon-added service:**
  ```
  service console /vendor/bin/busybox sh
      console
      user root
  ```
  i.e. a **root shell on the serial console in recovery mode**. This is
  a major Phase 4 data point: if we can reach the UART and boot into
  recovery, we get a root prompt without any exploit. (Reads only, per
  the standing no-write mandate.)
- `recovery.fstab` confirms the full by-name partition map (matches our
  backup list) and maps USB storage `/dev/block/sda1` → `/sdcard`
  (vfat).

## What this unlocks / updates

- Roadmap Phase 3 open sub-item (update.zip signature policy) →
  **resolved: verification enforced, RSA-2048, dev-keys build**.
- Phase 4 motivation strengthened: recovery's serial root shell makes
  UART access even more valuable as a safe read-only environment.
- No changes to USB-BOOT-PLAN gates; strategy C (custom boot path) is
  unaffected since we never planned to use stock update channels.
