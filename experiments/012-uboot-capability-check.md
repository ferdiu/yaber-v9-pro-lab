# 012 — Offline U-Boot capability check (before any soldering)

Date: 2026-12-06
Device writes: **none** (strings analysis of the backed-up `fastboot.img`)

## Why this step

The USB-boot plan (docs/USB-BOOT-PLAN.md) gated everything on unknowns that
need hardware: "does U-Boot listen on UART", "can it read USB", "can it
netboot". Two of those three can be answered *offline* — the U-Boot binary
is already in the verified backup, and command support is visible in its
strings. Hardware time is expensive; strings are free.

## Capability findings (from `fastboot.img`, U-Boot 2019.07)

### ✅ USB storage — supported

`starting USB...`, `scanning usb for storage devices...`, `usb dev [dev]`,
plus explicit strings `boot from USB device` and `usbboot`. Filesystem
loaders present: **`fatload`/`fatls`** (FAT12/16/32) and
**`ext4load`/`ext4ls`/`ext4size`**.

### ✅ Network boot — supported

`tftpboot`, `bootp`, `ping`, plus env integration
(`ipaddr`/`serverip`/`bootfile=uImage` callbacks) and FEPHY handling
(`chiptrim_fephy`). TFTP is a fully viable fallback transport.

### ✅ UART interrupt — the mechanism exists

`Autobooting in %d seconds, Press Ctrl+C to stop autoboot` and a
`bootdelaykey` mechanism are compiled in, with a `bootdelay=1` default
string present. The active environment sets `bootdelay=0`, but the Ctrl+C
handler appears to exist regardless — whether it gates on bootdelay=0 is
exactly what the UART test (Phase 4) will answer. Note the HiSilicon env
uses `stdin=console` mapping to serial (from the env callback string).

### ✅ Serial payload delivery — present

`loadb`/`loady` (kermit/Y-modem over serial) — worst case, payloads can be
pushed over the UART itself.

### ⚠️ Caveat: no `bootm`/`bootz` strings

HiSilicon's U-Boot boots Android images through its own loader (`Find SDK
head.`, `bootmode` command) rather than stock `bootm`. Loading a raw
zImage+FDT may need `go`, a wrapped uImage, or repurposing the vendor
loader. Resolved during the first UART session (`help` listing will settle
the command set).

## Impact on the plan

Unknowns #2 and #3 from the USB-boot plan: **resolved — USB and TFTP boot
transports both exist.** The only hardware-gated unknown left is whether the
prompt is reachable (G1). Strategy A (RAM-only `fatload usb` + boot) remains
the primary plan; TFTP confirmed as fallback; `loady` as last resort.

Phase 4 (UART) is now the single critical-path item.
