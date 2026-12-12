# Roadmap

Guiding rule: **nothing is written to the device until the user explicitly
allows it** — and even then only with a tested recovery path. Every phase
below except the last ones is achievable read-only.

## Phase 0 — first contact (DONE 2026-12-05)

- [x] Find open network services; identify ADB on TCP/5555.
- [x] Confirm shell access and the vendor `su 0` root path (not an exploit,
      stock `userdebug` firmware; SELinux permissive).
- [x] Establish device identity: HiSilicon `hi3751`/`bigfish`, Android 9,
      product ID `NL5H00X`, 4× Cortex-A53 (32-bit userspace), 1 GiB RAM.
- [x] Map storage: 3.64 GiB eMMC user area, 25 by-name partitions, two 4 MiB
      hardware boot areas (`force_ro`).
- [x] Record the kernel command line and its clues (`console=ttyAMA0,115200`,
      `skip_initramfs`, `blkdevparts`).

## Phase 1 — hardware support inventory (DONE 2026-12-05)

- [x] Capture the running device tree (`/sys/firmware/fdt`), decompile, archive.
- [x] Inventory loadable modules and firmware: only AIC8800 Wi-Fi + Tuxera
      NTFS are modules; Wi-Fi is AIC8800 with firmware in `/vendor/firmware`.
- [x] Establish that the projector-critical drivers (`hi_fb`, `hi_pq`,
      `hi_tde`, `hi_demux`, `hi_mmz`, `hi_gpio_i2c`, `hi_ir`, `mali`, `snd`)
      are **built into the kernel** — no `.ko` to carry over, so a custom
      Linux needs the HiSilicon BSP source or ports of these.
- [x] Note `/proc/config.gz` is not exposed.

## Phase 2 — boot chain + verified backup (DONE 2026-12-05)

- [x] Back up boot-chain partitions and both eMMC boot areas; verify every
      SHA-256 against on-device hashes.
- [x] Identify the bootloader: **U-Boot 2019.07** in the `fastboot` partition,
      serial-console environment (`bootdelay=0`, `stdin=serial`).
- [x] Identify image formats: `boot`/`recovery` = standard Android bootimg,
      kernel-only (matches `skip_initramfs`); boot kernel decompresses to the
      exact running `4.9.127_s5` build.
- [x] Establish the FDT is supplied by the bootloader (not a blob in any
      partition); the sysfs capture is authoritative.
- [x] Complete the backup to **all** 25 partitions + boot areas, verified.
- [x] Store a second copy of the backup set off-machine (done 2026-12-06).

## Phase 3 — remaining read-only intel

- [x] Read eMMC EXT_CSD — done 2026-12-06 (experiment 009) **without any
      push**: the 4.9 kernel exposes the raw register at
      `/sys/kernel/debug/mmc0/mmc0:0001/ext_csd`. Boot = user area
      (PARTITION_CONFIG 0x38), no write-protect configured, eMMC healthy
      (0-10% life used), HS400 8-bit @120 MHz.
- [x] Research the HiSilicon BSP lineage — **breakthrough 2026-12-06**
      (experiment 004): Hi3751V350 is a publicly supported OpenHarmony
      platform ("HiSpark Phoenix"): public defconfig, kernel patches, build
      framework, and SoC SDK; `_s5` = HiSilicon S5 platform tag. OpenHarmony
      targets kernel 5.10 (vendor runs 4.9.127_s5).
- [x] Analyze `mmcblk0boot0/1` (empty — board boots from user area only) and
      `slaveboot` (second U-Boot-style bootloader for the companion core),
      `atf` (ATF-2.0 BL31, HiDPTSmartSDK V2R1) — 2026-12-06, experiment 004.
- [x] Evaluate the OpenHarmony hi3751v350 port completeness — 2026-12-06,
      experiment 005: base platform + GPU + DT public on kernel 5.10;
      display pipeline (`hi_fb`/`hi_pq`/`hi_tde`) is binary-lib-only,
      kernel-side drivers not in the public patch set.
- [~] Look for the full HiDPTSmartSDK V2R1 drop — partially addressed
      2026-12-06 (experiment 008): SDK build config for our exact silicon
      variant (hi3751v352F/32-bit/1024M) confirmed to exist via a CSDN build
      log, but no public source drop found. Sibling-project docs
      (Vibhav-Aggarwal/hi3751v350-projector) cover the ODM layer
      (fan/stepper/IMU/thermal/IR) — our own ZYCustom.ini extracted and
      archived. **Re-checked 2026-12-06:** OpenHarmony
      `device_soc_hisilicon` still ships the same 104 kernel-source files
      on every branch (master, 3.1, 4.0, 5.0): mmz/osal/himedia, gpio, i2c,
      hiirq, hiproc, devfreq, regulator, gt911, fm11nt081d, hidev — **no
      fb/pq/tde/vo/hdmi/demux kernel sources** (DeepWiki's claims of
      gpu-utgard/wifi sources under hi3751v350 are inaccurate). Other SDKs
      found are for different silicon (Hi3751V320/Android 4.4 via whycan
      forum; HiSTBLinux for Hi3798Mx). Status: exhausted public channels;
      keep as background item.
- [x] Inventory projector-control paths — 2026-12-06, experiment 006:
      ~50 `/dev/hi_*` nodes (full MSP surface), keystone is property-driven
      (software PQ op), autofocus via `newlink` ODM services; fan/lamp have
      no generic kernel interface — driven by `hwsysmanager` via
      `hi_pwm`/`hi_lsadc` (flagged as the safety-critical item).
- [x] Analyze `system`/`vendor` images offline from the backup —
      2026-12-06, experiment 007: ODM is newlink/Rigal; motorized focus,
      6-axis IMU auto-keystone, camera AF confirmed; fan/lamp path is
      `cmdsrv` → `HI_UNF_PWM_*` → `/dev/hi_pwm` (replicable, documented API).
- [x] Understand the stock `Local Update` mechanism — 2026-12-06,
      experiment 011: ODM path is `/vendor/bin/nl_usb_update.sh`, run as
      root at every boot, sourcing `newlink_update.sh` from any USB stick
      (unsigned root hook — noted, not used). Recovery `update.zip`
      policy resolved 2026-12-06 (experiment 014): signature
      **enforced** (RSA-2048, dev-keys build); force-update path scans
      USB `/dev/block/sda`; recovery also auto-starts adbd and offers a
      root serial console shell (userdebug).
- [x] BADBOX 2.0 IoC audit of stock images (sibling P63 unit shipped
      ad-fraud malware) — 2026-12-06, experiment 010: **clean**, no known
      IoCs; `Service2.apk` individually verified benign-looking.

## Phase 4 — UART access (gated on board documentation)

**Procedure documented: [docs/UART-PREP.md](UART-PREP.md)** (2026-12-06)

- [x] Obtain board photos/schematics of **this exact** revision before
      connecting anything; never guess pinout or voltage. (2026-12-06,
      experiment 013: FCC test report archived — Pro V9 confirmed
      identical-in-design to the filed V5/U5 unit; its photos are
      test-setup evidence with no PCB, so pad location still needs
      physical inspection.) **2026-12-07, experiment 021: board opened;
      actual silkscreen is `NL-5H045-MAIN` (sibling was `NL-5H000-MAIN-V1`
      — layout claims do not transfer). UART header found, silkscreen-
      labeled TX/RX/GND, 3.3 V logic verified by measurement (3.31 V
      idle on TX). Photos taken, pending user review before commit.**
- [x] Passively sniff `ttyAMA0` during boot (115200 8N1): confirm U-Boot
      banner and whether the prompt can be reached (`bootdelay=0` means
      input must arrive very early, if accepted at all). (2026-12-07,
      experiment 022: clean capture; Ctrl+C from power-on reaches the
      `fastboot#` prompt.)
- [x] Document U-Boot's command set (`help`), especially `usb`, `fatload`,
      `bootm`, `env` handling — **reading only**. (2026-12-07,
      experiment 022: `usb`/`fatload`/`ext4load`/`bootatf32`/`tftpboot`
      present; no `bootcmd` in env — boot sequence is hardcoded.)
- [ ] Confirm the recovery serial root shell (experiment 014 predicted
      it; not yet exercised over UART). **Still open, and it matters as a
      safety net**: recovery is the only stock code path that can write eMMC
      from removable media and it auto-starts adbd plus a root serial console
      (userdebug build) — i.e. the escape hatch if a future G6 write goes
      wrong. Two routes, neither exercised:
      (a) **read-only via RAM boot** — `recovery.img` is a standard bootimg
      whose *ramdisk* is appended inside the kernel image (exp 014), but our
      `bootatf32` path takes no ramdisk argument, so this needs research into
      whether BL31's parameter block accepts an initrd pointer;
      (b) **the stock path** — a `misc` BCB / key combination, which would be
      a device write and is therefore gated on explicit approval.
      Do not mark this done by inference from exp 014: it was a static
      analysis of the ramdisk, not an observed console.

## Phase 5 — USB boot feasibility (the goal)

**Design documented: [docs/USB-BOOT-PLAN.md](USB-BOOT-PLAN.md)**
(2026-12-06) — strategies A (RAM-only via U-Boot), B (USB rootfs),
C (TFTP / chroot fallbacks), decision gates G1–G6, fan-control as a hard
pre-lamp requirement.

- [x] Phase 5a step 1: standalone 5.10 kernel build — done 2026-12-06
      (experiment 016): `scripts/build-kernel.sh` produces
      `artifacts/build/zImage` (5.10_s5) + `hi3751v350.dtb` with two
      small committed fixup patches. Step 2 done 2026-12-06
      (experiment 017): `kernel-dts/yaber-pro-v9.dts` builds to a
      verified `yaber-pro-v9.dtb` (all 17 bootloader carve-outs
      reserved, phoenix SoC nodes confirmed identical to our unit).
      Steps 3-4 done 2026-12-06 (experiments 018-019): initramfs with fanctl daemon (stock ZYCustom thermal policy); USB stick payload assembled with embedded initramfs. **Phase 5a COMPLETE**. ~~G4 prerequisite: exp 020's register map~~ — **superseded**: experiment 020's PWM map was wrong (wrong channel, no inversion, enable bit in the wrong register) and its "devmem backend armed" claim was false (hex addresses that busybox `devmem` rejects); the PWM map was re-derived and proved on silicon in experiment 027, and the LSADC half is still open (see G4 below).
- [x] Determine whether U-Boot initializes USB storage pre-boot
      (`usb start` support in this build, from Phase 3/4 evidence).
      (2026-12-07, experiment 022: **yes** — `usb start`, `fatload`,
      `ext4load` all present; FAT32 stick readable. GPT partition
      tables unsupported: stick must be MBR + FAT32.)
- [x] Validate the corrected RAM-boot recipe with known-good stock images —
      2026-12-12, experiment 025: `bootatf32 0x17d00000 0x80000 0xa000000`
      (uImage at 0x80000, dtbo payload at 0xa000000, stock BL31 at
      0x17d00000) re-entered BL31 and booted stock Android **from RAM**.
      `bootatf32` itself adds the uImage-header skip (entry = addr+0x40,
      SPSR 0x1D3), confirmed by disassembly. exp 024's hang was purely the
      wrong addresses. **G2 and the RAM-handoff half of G3 cleared.**
- [x] Prepare the custom USB payload: 5.10 zImage with the initramfs
      embedded, wrapped in a 64-byte uImage header (no `mkimage` on the
      host), plus our `yaber-pro-v9.dtb` (root compatible must keep
      `"hisilicon,hi3751"`; needs slack for the 13 injected memreserves).
      **DONE 2026-12-12** (`scripts/mk-uimage.sh`,
      `scripts/prepare-usb-custom-payload.sh`, tests).
- [x] **First custom-Linux boot — 2026-12-12, experiment 026: Linux 5.10.79_s5
      runs on the projector from RAM.** First attempt panicked at PID 1
      (`CONFIG_DEVTMPFS` missing in the defconfig → no `/dev/console` → sh
      exited); with devtmpfs enabled and `/init` hardened it reaches a shell.
      Working under our kernel with **zero eMMC writes**: PL011 console,
      4-CPU SMP, GICv3 + arch timer, eMMC (HS400, all 25 partitions
      enumerated, nothing mounted), EHCI/OHCI USB host, Ethernet (port 0),
      PMU. Also learned: BL31 overrides `chosen/bootargs` with the `bootargs`
      partition contents. **G3 closed.**
- [~] Gate G4 for real: **PWM actuation DONE 2026-12-12** (experiment 027:
      fan driven from our kernel with the corrected channel-2/inverted-duty
      map; root cause of the old map's failure found — wrong channel, wrong
      enable bit, no inversion). Still open: **temperature sensing**.
      The LSADC derivation (experiment 028 notes) gives offsets, bit fields
      and init order from our own `hi_lsadc.ko`, **corroborated** (not
      proved) by HiSilicon's hi3516 `adc_hi35xx` driver vendored in `raw/` —
      that driver is a different SoC family, so its `START`/`STOP` offsets
      are not established for us. The read-only probe ran 2026-12-12
      (028 §11) and **falsified the hi35xx result layout**: `DATA0/DATA1`
      (`+0x2C`/`+0x30`) are empty while `+0x0C` holds two values matching
      `INTR_STATUS` exactly (ch0 = `0xFC`, ch3 = `0xC2`), and `+0x00` keeps
      bit 15 set (analog in reset) which is why nothing ever converts.
      Remaining: (a) what `lsadc_get_value` extracts from `+0x0C`, (b) which
      channel is the NTC (bit 0 = "channel A" vs exp 020's channel 1).
      Next step is **offline** — disassemble the vendor `sample_lsadc` tool
      and `lsadc_get_value` (experiment 029) — then a single approved
      CONFIG write (clear bit 15) to watch `+0x0C` move. Until then `fanctl`
      stays `BACKEND=stub` (fan at U-Boot's 570/1000) with
      `LSADC_VERIFIED=0`.
- [x] `fanctl`: corrected PWM constants + decimal addresses + inverted duty;
      **DONE 2026-12-12** with a `fanctl set <per-mille>` bench mode and
      stub-`devmem` tests (`scripts/tests/fanctl-test.sh`). The LSADC
      init/read sequence is implemented but gated behind `LSADC_VERIFIED=0`
      until the two questions above are answered — the map must not be
      guessed into the default path.
- [ ] USB-storage rootfs / network / dropbear on top of the booted kernel.
- [ ] If no USB boot: evaluate booting via recovery partition image swap
      (**write operation — requires explicit user approval and a tested
      restore procedure first**) or a chroot/proot Linux userspace under the
      stock kernel as a fallback milestone.

## Phase 6 — projector hardware under custom Linux

- [ ] Display pipeline (`hi_fb`, `hi_pq`, `hi_tde`) — needs BSP source;
      without it, HDMI-in/panel output may be unattainable.
- [ ] Light source, fan, thermal, keystone/autofocus drivers.
- [ ] Audio, IR remote, AIC8800 Wi-Fi (firmware already archived).

## Parked / deferred

Deliberately parked, with provenance and resumption steps:
**[docs/developer/deferred-tickets.md](developer/deferred-tickets.md)** —
`BUG-1` inert DT bootargs, `DEBT-1` busybox devmem hex addresses,
`DEC-1` UART standby wake key (remote power-on), `DEC-2` lamp/fan owned by
the standby MCU, `DEC-3` LSADC open questions (channel + result word).

## Won't-assume list (verified traps)

- `fastboot` partition ≠ Android fastboot protocol.
- Vendor `su 0` ≠ unlocked bootloader.
- `Boot Source Option` in the menu = HDMI/AV input selection, not a boot
  device menu.
- **PSCI `SYSTEM_OFF` powers down the ARM domain only** — the lamp, the fan
  and the standby rails belong to the companion MCU (`SUSPENDTYPE: shutdown`
  → `[ARM power down]` → `[waiting for powerkey]`, lamp still lit). Lab
  sessions end with the switch, an unplug, or a boot into Android.
- **The lamp is lit by the bootloader, not by our kernel** — a driver-less
  Linux does *not* leave the panel dark; every session is burn-in-limited
  (UART-PREP §6).
- **`chosen/bootargs` in our DTS is inert**: BL31 supplies the contents of
  the `bootargs` partition, so `earlycon`/`keep_bootcon`/`loglevel` never
  applied (BUG-1).
- **`busybox devmem` rejects `0x`-prefixed high addresses** — pass decimal
  (`$((0x...))`); a silently rejected address reads back as `0x00000000`
  and looks like a hardware answer (DEBT-1).
- The public `kolezka/NL5H00X` repo is a related platform, **not** this
  unit: different eMMC size and partition geometry — never run its scripts.
- A driver for a *neighbouring* HiSilicon SoC is **corroboration, never
  proof**: `adc_hi35xx` is a hi3516/hi3518 camera-SoC driver, not our
  hi3751 one (experiment 028 caveat).
