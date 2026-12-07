# 024 — First RAM-boot attempt: handoff works, BL31 entry does not

**Date:** 2026-12-07 · **Device writes: none** (fatload to RAM +
bootatf32; recovery = power cycle)

## Why this step, in this order

Experiment 023 produced the RAM-boot recipe; per the plan, stock
components first (known-good images) to validate the recipe before
trying the custom 5.10 payload.

## What was done (live, fastboot# prompt)

```
fatload usb 0:1 0x02000000 zImage-stock     # uImage header address
bootatf32 0x11000000 0x02000000 0x16000000  # -> "bl33 addr error"
```

The `bl33 addr error` was decoded from the binary: the kernel (BL33)
address must satisfy `addr & 0xFFFFF == 0x80000` (ARM64-Image text
offset convention kept in the 32-bit path). Retried with the kernel at
**0x10080000**:

```
fatload usb 0:1 0x10080000 zImage-stock
fatload usb 0:1 0x16000000 fdt.dtb
bootatf32 0x11000000 0x10080000 0x16000000
```

## Result

Accepted: `load_bootatf: 11000000,10080000,16000000`, U-Boot injected
all 13 bootloader carve-outs into our `fdt.dtb` (matches the running
FDT memreserve map — the FDT pipeline works end to end), set
`bl33_ep->spsr = 0x1D3` (correct ARM32 SVC entry state), printed
`Start Warm reseting` — **then total silence and a hung device**
(frozen boot logo on the panel, power button dead, fan at last duty).

Second attempt with a freshly loaded BL31
(`fatload usb 0:1 0x11000000 atf-payload.bin` = raw
atf.img[0x1000:0x64000] per the experiment 023 descriptor table):
**identical hang.** So the resident-BL31-reentry hypothesis is wrong.

## Eliminated hypotheses

- Resident BL31 not re-enterable (fresh copy loaded: same hang).
- Missing SecureOS: `trustedcore.img` backup is all zeros — stock runs
  without one; omitting addr4 matches stock.
- Slave core not parked: log shows it booted and reached
  `Try to enter wfi` before the attempt (its 4 s Wi-Fi power-on delay
  explains why those lines print *after* the fastboot# prompt).

## Surviving hypothesis

The ATF entry/layout is wrong: `atf.img` is a multi-component image
(code at 0x200, payload at 0x1000-0x64000, large blob at
0x9800-0x80000 with data pointers near 0x17d07000), and the descriptor
table interpretation ({size 0x63000, src 0x1000, dst 0x11000000}) may
not match how the hardcoded boot actually loads/enters BL31 (entry may
be base+0x200, and the 0x9800 blob may be needed elsewhere). Under
analysis: trace the hardcoded boot path's `atf` partition handling in
fastboot.img.

## Panel-protection note

Hung with lens lit → unplug immediately (frozen static image = LCD
burn-in risk); rule added to UART-PREP §6.

## Captures

Session logs: `uart-logs/uart-20261207-175405.log`,
`uart-logs/uart-20261207-180305.log` (local, gitignored — promote to
artifacts/captures/ if they prove diagnostic).
