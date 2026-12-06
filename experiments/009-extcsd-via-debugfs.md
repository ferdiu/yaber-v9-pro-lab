# 009 — EXT_CSD obtained with zero writes (debugfs, not mmc-utils)

Date: 2026-12-06
Device writes: **none**

## Why this step now

The roadmap's EXT_CSD item was marked blocked: the device ships no `mmc`
binary, and pushing one to `/data` would violate the no-write rule (discussed
with the user, who rightly asked "how dangerous would that be?" before
authorizing anything). The plan was a free sysfs check first — and it turned
out to make the push unnecessary entirely.

## The lucky break

Kernel 4.9 predates the `/sys/class/block/mmcblk0/device/ext_csd` sysfs
attribute, **but** the MMC debugfs interface exists and the driver exposes
the raw register there:

```
/sys/kernel/debug/mmc0/mmc0:0001/ext_csd   → 512-byte EXT_CSD, hex-ASCII
```

Captured read-only to `artifacts/captures/ext_csd.bin` (hex form, 1025
bytes incl. newline) and parsed host-side.

## What EXT_CSD says

| Field | Value | Meaning |
|---|---|---|
| `PARTITION_CONFIG` (179) | `0x38` | boot partition enable = **7 (user area)** — the ROM boots from the user area, confirming the empty boot0/boot1 finding from experiment 004 |
| `BOOT_BUS_WIDTH` (177) | `0x02` | 8-bit boot bus |
| `BOOT_SIZE_MULT` (226) | `0x20` | 4 MiB per boot partition (matches sysfs) |
| `RPMB_SIZE_MULT` (168) | `0x04` | 512 KiB RPMB |
| `LIFE_TIME_EST_TYP_A/B` | `0x01`/`0x01` | **0–10% of estimated life used — healthy eMMC** |
| `PRE_EOL_INFO` | `0x01` | normal, no end-of-life warning |
| `BOOT_WP` / `USER_WP` | `0x00` | no hardware write-protection configured (the `force_ro` seen in sysfs is purely the kernel flag) |
| `EXT_CSD_REV` | `0x08` | eMMC 5.x-era register set |

Bonus from the same debugfs dir (`ios`): the link runs **HS400 enhanced
strobe, 8-bit, 120 MHz, 1.8 V** — the eMMC is on the fast bus mode, good
news for any future rootfs-on-eMMC scenario.

## Impact

- Roadmap EXT_CSD item: **closed, no exception to the no-write rule was
  needed.** The rule held, and the information arrived anyway — exactly why
  "free checks first" is the right order.
- Boot chain fully nailed down: ROM → user-area `fastboot` (U-Boot) →
  Android bootimg. There is no hidden second-stage anywhere.
