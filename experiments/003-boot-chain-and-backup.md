# 003 — Boot chain dissection and the full verified backup

Date: 2026-12-05
Device writes: **none**

## Why this step comes third

"Boot Linux from USB" is decided entirely in the boot chain: which
bootloader, which version, what it can read, in what format it expects
images. So this was always the next target after identity (001) and drivers
(002).

And there was a discipline reason to do it *now*: up to this point I had
only read files and sysfs. Dissecting the boot chain means pulling whole
partitions — and the rule I set is **never analyze what you haven't
backed up and verified**. So the backup wasn't a separate chore; it *was*
the experiment, and the analysis fell out of the dumps.

Order inside the step: boot-chain partitions first (`fastboot`, `bootargs`,
`boot`, `recovery`, `dtbo`, …), because they're small and answer the big
questions; the multi-GB data partitions came after, to complete the set.

## How the backup works

`scripts/backup-partitions.sh` streams each partition with
`adb exec-out 'su 0 cat …'` (read-only by construction — there is no write
verb involved), then hashes every image twice: once with `sha256sum` **on
the device**, once on the host, and refuses to call the backup done unless
they match. Both hash lists are stored next to the images.

One honest bug from this session: my first verification compared hashes
with scrambled field order (my `awk` fault, not a transfer error) and
reported a mismatch. Re-checking properly confirmed **all hashes
identical** — a good reminder that a verification script is only
trustworthy if you sanity-check its failures before believing them.

## What the dumps revealed

### The bootloader

`fastboot.img` starts with a raw ARM branch and `strings` gives it away:

- **U-Boot 2019.07** (built Sep 02 2023), HiSilicon SDK
  `HiDPTAndroidV600R001C00SPC070CP005`, preceded by DDR-training data
  (`DDR Training V2.1.8`, `hi3751v350` register files).
- `bootargs.img` is a **U-Boot environment partition**: `bootdelay=0`,
  `baudrate=115200`, `stdin/stdout/stderr=serial`, plus the full
  `bootargs`/`recoverybootargs` strings that end up in `/proc/cmdline`.
  `bootargsbak.img` is byte-identical to `bootargs.img` — an intact spare.

Two consequences: (a) `stdin=serial` makes a U-Boot prompt on the UART
plausible — the strongest USB-boot lead so far; (b) `bootdelay=0` means
there's no countdown, so interrupting boot needs input extremely early,
if it's honored at all. UART work stays gated on finding board docs/photos
of this exact revision first.

### Boot and recovery images

`file` says it immediately: both are **standard Android boot images**
(`ANDROID!`, page 2048, kernel at `0x10008000`), each with **no ramdisk** —
consistent with `skip_initramfs`. The 9.44 MB boot kernel is a zImage whose
piggy gzip decompresses to an 18.1 MB vmlinux carrying the exact version
string of the running kernel. That's a green light for offline tooling:
`mkbootimg`-style tools can unpack/repack these formats.

### The FDT mystery

The running FDT (27 KiB, experiment 002) appears **nowhere** as a blob: not
appended to either boot image, not inside `fastboot.img`, not in
`mmcblk0boot0/1`. The `dtbo` partition is a HiSilicon `SDK_VER!` container
holding a *different*, small DTB (for a SPI-NOR/jffs2 rescue-style Linux).
Conclusion: U-Boot supplies the FDT from compiled-in/generated data. It
doesn't matter practically — the sysfs capture is authoritative — but it's
recorded so nobody wastes time hunting for a `dtb` partition again.

### The rest

- `versioninfo`: unit serial, casting names, calibration data (kept
  local-only; not committed).
- `misc`: all zeros.
- `mmcblk0boot0` == `mmcblk0boot1` (4 MiB each, preloader/ATF candidates —
  analysis pending, Phase 3).

## The complete set

After the boot-chain answers were in, I extended the same verified pipeline
to **all 25 partitions + both boot areas** (~3.5 GB streamed): the full
stock firmware, including `system`, `vendor`, and the rw data partitions,
now exists hash-verified (all 27 images, device vs host SHA-256) in
`artifacts/backups/2026-12-05/`.

⚠️ That directory contains personal data (serial numbers, calibration,
whatever the stock system stored) — it's gitignored on purpose and must
stay off any public remote. A compressed copy for off-machine safekeeping
is produced separately.

## Transfer pitfalls (worth their own section)

Completing the large partitions taught me three device-specific lessons, all
now baked into `scripts/backup-partitions.sh`:

1. **`adb exec-out` streams stall on this device during long sessions** —
   reproducibly around ~320 MiB into a big partition, and once for 50+
   minutes with no error. The fix is per-chunk reads (64 MiB) wrapped in
   `timeout`, with an adb disconnect/reconnect between retries: the same
   chunk that hung forever finished in ~6 s after a reconnect.
2. **The device busybox `dd` is picky:** it rejects `bs=1M`-style suffixes
   (use byte counts), and its transfer summary is emitted into the stream
   because `su 0` merges remote stderr into `exec-out` — the remote command
   needs its own `2>/dev/null`.
3. **`userdata` is a moving target.** It's mounted rw and Android writes to
   it, so its hash mismatched on the first full pass (changed between dump
   and device-side hashing — exactly the race the verification exists to
   catch). Re-dumping it and re-hashing *immediately* produced a verified
   match. The block image of a live rw filesystem is inherently slightly
   racy; the boot-critical partitions are static and unaffected.
4. And from the first session: `su 0` takes a single simple command — a
   compound `while read …; do …; done` must go through `su 0 sh -c '…'`.

## Where this left me

The boot chain is now understood at the image level — standard bootimg +
known U-Boot + serial environment — and there's a full verified safety net.
Everything from here is reconnaissance for Phase 3/4 (EXT_CSD, BSP lineage,
UART). Still true: not a single byte has been written to the device, and
nothing will be without an explicit go-ahead.
