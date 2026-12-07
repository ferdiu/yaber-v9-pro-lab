# 022 — UART console live: U-Boot prompt reached, USB storage confirmed

**Date:** 2026-12-07 · **Device writes: none** (passive sniff + read-only
U-Boot commands: `help`, `printenv`, `usb start`, `fatls`)

## Why this step, in this order

Phase 4 gate G1: everything in Phase 5 depends on a serial console.
With the pads identified and level-checked (experiment 021), the order
per UART-PREP was: passive sniff first (adapter TXD disconnected),
then interactive (TXD attached), then U-Boot interrupt, then USB
storage verification — each step read-only and each one unlocking the
next.

## Wiring

Wedged Dupont wires (no soldering): adapter GND→GND, adapter RXD←device
TX, adapter TXD→device RX (attached after the passive sniff; GND was
connected first, making live-attach safe). CP2102 adapter, 3.3 V logic.
Host: `picocom -b 115200 -g <logfile> /dev/ttyUSB0`.

## Findings

1. **Passive sniff clean on first try** (115200 8N1): full boot log —
   U-Boot 2019.07 (Sep 02 2023 build, matches the `fastboot` partition
   backup), Hi3751v352F, eMMC `4FTE4` 3728 MB HS400ES, then the slave
   core's own U-Boot copy, panel/GPIO init, and an Android
   `console:/ $` shell prompt on ttyAMA0.
2. **U-Boot console reached via Ctrl+C** despite `bootdelay=0` (hold
   from power-on). Prompt is `fastboot#` — the partition name, not the
   Android fastboot protocol.
3. **Command surface** (`help`): `usb`, `usbboot`, `fatload`/`fatls`,
   `ext4load`/`ext4ls`, `bootatf32` ("boot atf, kernel[32bit] and
   secureos from memory"), `tftpboot`/`tftpput`, `loadb`/`loadx`/`loady`
   (serial kermit/xmodem/ymodem), `md`, `crc32`, `mmc`, `mmcinfo`,
   `printenv`. Write-capable commands present but forbidden by the
   mandate: `saveenv`, `setenv`, `mw`, `fatwrite`, `gzwrite`,
   `otpwrite`, `i2c_write`, `cu`/`loader_upgrade`, `ddr`.
4. **`printenv` captured.** No `bootcmd` — the boot sequence is
   hardcoded in this HiSilicon build, so a RAM-boot recipe must
   replicate it (`bootatf32` is the prime candidate) rather than
   override a variable. `bootargs` and `recoverybootargs` match the
   running cmdline (experiment 001). TFTP preconfigured
   (`ipaddr=192.168.1.10`, `serverip=192.168.1.1`, defaults — not LAN
   values). `ethaddr` present in env; **redacted from the archived
   log** per repo policy.
5. **USB storage works pre-boot**: `usb start` enumerates the internal
   hub devices plus the stick; `fatls usb 0:1 /` lists files.
   **GPT partition tables are NOT understood by this build**
   ("Unrecognized filesystem type") — MBR + FAT32 is required. The
   stick must be inserted at power-on or after `usb stop`/`usb start`;
   `usb reset` fails because `usbkbd` holds the bus.
6. Bonus: boot log shows U-Boot itself driving the fan
   (`fan0 freq=36000 duty=570` via `pwm_set_enable`) — independent
   confirmation of the hi_pwm map from experiment 020.

## Captures

`artifacts/captures/uart-boot-20261207-*.log` (three sessions: passive
sniff, standby/power-down sequence, interactive U-Boot session), all
hashed into `SHA256SUMS`. MAC redacted from the third log; no other
personal data present (serialno is the dummy `0123456789`).

## What this unlocks

- ROADMAP Phase 4: sniff done, U-Boot command surface documented.
  Remaining: recovery serial root shell confirmation.
- ROADMAP Phase 5 question "does U-Boot initialize USB storage
  pre-boot" → **yes**. Strategy A (RAM-only boot via `fatload` +
  `bootatf32`) has no U-Boot-side blocker; TFTP (strategy C) also
  viable. Next experiment: `fatload` the Phase 5a payload (experiment
  019) into RAM and attempt a RAM-only boot — still zero eMMC writes.
