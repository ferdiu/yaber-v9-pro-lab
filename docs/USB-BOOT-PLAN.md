# USB-boot plan (Phase 5 design)

Status: **design only** — nothing here has been executed on the device.
The no-write rule applies in full; every step below is designed to avoid
any eMMC write. UART access (Phase 4) is the gate for all of it.

## Objective

Boot a custom Linux (OpenHarmony kernel 5.10 + hi3751v350 support) **from a
USB stick**, leaving the stock Android system 100% intact — power off,
unplug the stick, and the projector boots Android exactly as before.

## What we already have (inputs)

| Asset | Source |
|---|---|
| Bootloader: U-Boot 2019.07, serial console env (`stdin=serial`, 115200 8N1) | exp. 003 |
| Authoritative FDT (27 KiB, decompiled) | `artifacts/captures/fdt.dtb/.dts` |
| Kernel 5.10 base + SoC patch + defconfig + SoC DTs | OpenHarmony repos (exp. 005), `raw/` |
| Boot image format: standard Android bootimg, kernel-only | exp. 003 |
| Fan/thermal spec (PWM table, NTC constants, limits) | `artifacts/captures/vendor-etc-ZYCustom.ini` |
| Full verified stock backup (on + off machine) | exp. 003 |
| eMMC: boots from user area, healthy, HS400 | exp. 009 |

## Open unknowns this plan must resolve, in order

1. **Does U-Boot listen on the UART?** (`bootdelay=0` — input must arrive
   early; HiSilicon U-Boot often still accepts a keypress or `ctrl-c`
   window.) → Phase 4, hardware.
2. ~~**Does this U-Boot build support USB storage?**~~ **YES** — resolved
   offline 2026-12-06 (experiment 012): `fatload`/`ext4load`, USB storage
   stack, explicit `usbboot`/"boot from USB device" strings.
3. ~~**Does it support network boot as a fallback?**~~ **YES** —
   `tftpboot`/`bootp`/`ping` confirmed in the binary (experiment 012).
   Also confirmed: Ctrl+C autoboot interrupt exists, `loadb`/`loady`
   serial download available; caveat: no `bootm`/`bootz` strings (HiSilicon
   uses its own image loader — settle the command set at first UART
   session).

## Boot strategy (preferred order)

### A. RAM-only boot via U-Boot (zero persistence)

1. UART console access → interrupt boot (or post-boot `reboot` into a
   U-Boot shell if the vendor left a recovery path).
2. Load kernel+FDT+initramfs via `fatload usb 0:1 …` or `tftpboot`.
3. `bootm`/`bootz` from RAM. Nothing touches eMMC.
4. Kernel: OpenHarmony linux-5.10 + `hispark_phoenix` patch +
   `hispark_phoenix_standard_defconfig`, with our captured FDT (or a
   minimal custom DT derived from it + the patch's `hi3751v350.dtsi`).
5. Rootfs: static armv7 Buildroot initramfs (busybox + dropbear + fan
   control script implementing the ZYCustom PWM/NTC curve).

**Hard requirement baked into the initramfs:** fan control up **before**
the lamp driver may be enabled. Until our fan stack is verified, the lamp
stays off — experiments run with the projector's light engine disabled
(pure compute boot), which is sufficient to validate kernel/USB/eMMC/network.

### B. USB stick as rootfs, kernel still from RAM

If the initramfs is too cramped, keep loading the kernel from RAM but mount
root from the USB stick (`root=/dev/sda1 rootwait`). Still zero eMMC writes.

### C. Fallback if U-Boot can't read USB

- **TFTP boot** over Ethernet (env defaults hint at support).
- **chroot/proot under stock Android** as a consolation milestone: a full
  armv7 Debian userland on the vendor 4.9 kernel. No boot risk at all, and
  it validates what userspace can do (needs only /data writes — still a
  user-approved exception).

### Explicitly rejected

- Flashing anything to `boot`/`recovery`/any partition — requires explicit
  user approval AND a tested restore procedure; neither exists.
- Using `kexec` from Android — unknown whether the vendor kernel has
  `CONFIG_KEXEC`; check first (read-only: `grep KEXEC /proc/config.gz` is
  unavailable, so test via `/proc/kallsyms` symbol presence). If present,
  `kexec -l` + `kexec -e` from root shell would boot a new kernel without
  UART at all — but a failure mid-kexec with the lamp on is a thermal risk,
  so this stays behind the fan-control milestone too.

## Build pipeline (host-side, Phase 5a — can start any time)

1. Fetch OpenHarmony `linux-5.10` kernel source + apply
   `hispark_phoenix_patch` + defconfig (scripts TBD under `scripts/`).
2. Diff the patch's `hi3751v350.dtsi` against our captured `fdt.dts`;
   produce `yaber-pro-v9.dts` (memory map from `chosen/pdmparam`, panel
   reserved regions, ramoops).
3. Build kernel + DTB, pack with the Buildroot initramfs.
4. Prepare the USB stick image generator script.
5. Dry-run everything in QEMU `-M virt` where possible (sanity, not
   fidelity).

### Phase 5c (optional, later): forward-port to 6.12 LTS

5.10 LTS is EOL Dec 2026; OpenHarmony ships no phoenix patch for 6.6+.
A forward-port is feasible (experiment 015): core SoC support is ~35
self-contained files (mach-s5, clk, DTS, `phy-hisi-usb` — USB host is
`generic-ehci`); risk concentrates in `sdhci-hi3751v350` + 5 mmc-core
hook files. Vendor Wi-Fi/BT (544 files) and GPU utgard (171 files,
mainline `lima` as alternative) can be dropped. Deferred until 5.10
has identified the actually-needed driver set.

## Decision gates

| Gate | Go condition |
|---|---|
| G1 UART | U-Boot banner + prompt observed, read-only |
| G2 USB/TFTP load | `fatload`/`tftpboot` of a test payload succeeds |
| G3 kernel boot | 5.10 reaches initramfs shell from RAM; Android still boots after power cycle |
| G4 fan control | our PWM/NTC curve drives the fan and reads temps correctly |
| G5 lamp on | only after G4; until then the lamp stays off |
| G6 persistence | any eMMC write — **explicit user approval required, always** |
