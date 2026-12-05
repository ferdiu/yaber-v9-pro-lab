# 001 — First contact: ADB, identity, root, storage map

Date: 2026-12-05
Device writes: **none**

## Why this step comes first

Before I touch anything on this projector I need to know, in order:

1. **Can I talk to it at all?** (network services)
2. **How much can I see?** (privilege level)
3. **What is it, exactly?** (SoC, build, memory) — because every later
   decision (which kernel, which drivers, 32 vs 64 bit) depends on this.
4. **What could I break?** (storage layout) — so I know which device nodes
   to never point a write at.

Skipping ahead to storage before identity is how people dump the wrong
partition table onto the wrong unit — the public NL5H00X repo turned out to
describe a *different* storage size, so verifying everything on this exact
unit was non-negotiable from the start.

## What I did and found

### Probing the network

A quick `nmap -sV` against the projector's LAN address showed three open
ports: 80 (Boa HTTPd — the projector's web UI), 4321 (`tcpwrapped`), and
5555. Nmap guessed `freeciv?` for 5555, but the banner starts with the ADB
`CNXN` message advertising `ro.product.name=NL5H00X` — it's ADB over TCP.

**Note:** ADB on 5555 with the root path found below means this port must
never leave the trusted LAN.

### Shell and root

`adb connect $DEVICE`, then `id` → `uid=2000(shell)`. The interesting part:
`su 0 id` → `uid=0(root)`, and `getenforce` → `Permissive`.

This is not an exploit and **not** a bootloader unlock: the stock firmware
is a `userdebug` build that ships a working `su`. It gives me read access to
all the hardware/sysfs nodes I need for the investigation, which is exactly
why the whole Phase 0–2 could stay read-only.

### Identity

From `getprop`, `/proc/cpuinfo`, and the device tree:

- Android 9 (API 28), fingerprint
  `HiDPT/Hi3751V351_DMO/Hi3751V350:9/PPR1.180610.011/eng.hudson.20230902.111730:userdebug/dev-keys`
- Board `bigfish`, SoC `hi3751` (DT model `Hi3751`, compatible
  `hisilicon,hi3751`)
- 4× Cortex-A53 (MIDR `0x41`/`0xd03`) — but `uname -m` is `armv7l` and the
  ABI list is `armeabi-v7a,armeabi`: **the whole system is 32-bit** despite
  the 64-bit-capable cores. Any Linux experiment must assume 32-bit unless
  the boot chain proves otherwise.
- `MemTotal: 1005092 kB` (~982 MiB usable of 1 GiB).
- Kernel: `Linux 4.9.127_s5 #4 SMP PREEMPT Sat Sep 2 11:38:53 CST 2023`,
  built with Linaro gcc 7.4.1 — a vendor 4.9 fork; the `_s5` suffix lineage
  is still unknown.
- The MAC OUI prefix on the unit maps to Guangzhou Shiyuan Electronic
  Technology — a hint about the ODM, not proof of who made the SoC or board.
  (Full addresses deliberately not recorded in this repo.)

### Kernel command line

`su 0 cat /proc/cmdline` — the important clues:

- `console=ttyAMA0,115200` → a UART lead worth pursuing later (doesn't
  prove U-Boot listens there).
- `skip_initramfs init=/init root=/dev/mmcblk0p20` → Android system-as-root,
  no ramdisk.
- `blkdevparts=mmcblk0:8M(fastboot),1M(bootargs),...` → the full vendor
  partition map, which I cross-checked against
  `/dev/block/platform/soc/f9830000.emmc/by-name/` and `/proc/partitions`.

### Storage

- `/sys/block/mmcblk0/size` = 7,634,944 **512-byte sectors** →
  3,909,091,328 bytes = **3.64 GiB** user area. (I initially misread the
  sector count as KiB and got "7.28 GiB" — wrong, corrected and worth
  remembering: that sysfs attribute is always sectors.)
- eMMC is a Samsung (`manfid 0x15`, name `4FTE4R`, dated 01/2024).
- Two 4 MiB hardware boot areas (`mmcblk0boot0/1`) with `force_ro=1` —
  treated as untouchable.
- 25 partitions, p1 `fastboot` … p25 `userdata`. **Traps flagged on day
  one:** `fastboot` is just the vendor's name for p1 (no evidence of the
  Android fastboot protocol), and the mounts show `/` and `/vendor` are
  read-only ext4 while `userdata`, `cache`, `atv`, `securestore` are rw.

### Comparison with the public NL5H00X project

[kolezka/NL5H00X](https://github.com/kolezka/NL5H00X) documents the same
platform (Android 9, `bigfish`, `hi3751`, same kernel string, same `su 0`
trick) — a valuable reference. But its unit has a ~7.65 GB eMMC and larger
system/vendor partitions vs my 3.91 GB. Conclusion: same platform family,
**different storage geometry** — its scripts and offsets must never be run
blindly on this unit.

## Where this left me

A complete, verified picture of "what is this thing" with zero writes. The
unknowns that matter next: what hardware support lives where (drivers), and
what the boot chain looks like (because "boot Linux from USB" lives or dies
there). That's exactly the order of experiments 002 and 003.
