# 004 — Boot-chain leftovers analysis + the BSP lineage breakthrough

Date: 2026-12-06
Device writes: **none** (host-side analysis of existing dumps + web research)

## Why this step now

With the full verified backup in hand (003), the cheapest progress is pure
host-side: squeeze the dumps I already have for boot-chain answers, and hunt
for the one thing that decides this project's fate — **source code for the
HiSilicon platform**. No device contact at all, so zero risk and zero wear
on the adbd connection that proved flaky in 003.

## Boot-chain leftovers (from the dumps)

- **`mmcblk0boot0`/`boot1` are completely empty** (all zeros,
  byte-identical). The eMMC hardware boot areas are unused: this board boots
  entirely from the user area, with the boot ROM presumably loading
  `fastboot` (p1) directly. Practical consequence: there is no second,
  hidden copy of the bootloader to worry about — p1 is the only one.
- **`slaveboot` (p4) is a second, full U-Boot-style bootloader** (~0.9 MB of
  code starting with an ARM branch; strings show env handling, mmz
  allocation, AArch64 references). On the Hi3751 "smart TV" architecture
  this is the companion/slave core's boot image, not the main boot path.
- **`atf` (p11)** is an `SDK_VER!` container holding **ARM Trusted Firmware
  ATF-2.0 BL31**, built 2023-09-02, with the build path
  `.../HiDPTSmartSDKV2R1_SampleBack_forSTR/.../hi3751v350/resume_entry_32bit`
  — so ATF owns suspend/resume, and the SDK family name is
  **HiDPTSmartSDK V2R1** (Android product side: `HiDPTAndroidV600R001C00SPC070CP005`).
- **`trustedcore` (p12)** shows no readable strings — presumably a
  signed/encrypted TEE image. Not pursued further; irrelevant to USB boot.

## The BSP lineage breakthrough

Web research into those SDK names landed on the finding that changes the
project's outlook:

**HiSilicon's Hi3751V350/V351 is a publicly supported OpenHarmony platform**
("HiSpark Phoenix" board), with the platform code published across the
official OpenHarmony org repos:

- `openharmony/device_soc_hisilicon` → `hi3751v350/sdk_linux/`: media libs,
  GPU libs, headers, and SDK glue for this exact SoC.
- `openharmony/kernel_linux_config` → a maintained `hi3751v350` defconfig —
  and it explains a mystery from day one: **`CONFIG_LOCALVERSION="_s5"`**,
  i.e. the `4.9.127_s5` suffix is simply the HiSilicon S5-platform tag. Also
  confirms: ARMv7 **32-bit only**, `CONFIG_PREEMPT`, VFP/NEON,
  framebuffer-based display (no DRM) — matching every observation on the
  projector.
- `openharmony/kernel_linux_patches` → board-level kernel patches for
  `hispark_phoenix`.
- `openharmony/kernel_linux_build` → the build framework that assembles
  kernel + patches + config.

### What this does and does not give us

- The OpenHarmony port targets **kernel 5.10**, while the projector runs the
  vendor **4.9.127_s5**. So the exact vendor kernel source is still not
  public, but a *newer, maintained* kernel with hi3751v350 board support is
  a vastly better starting point than a from-scratch mainline port.
- The display path there is the same `hi_fb`/`hi_pq`/`hi_tde` family found
  built into the projector's kernel (experiment 002) — the SDK carries them
  as libraries/drivers for this SoC, so projector hardware reuse has a real
  (if nontrivial) path.
- The projector-specific bits (panel params, light engine, keystone) remain
  vendor/ODM additions on top — still to be inventoried from userspace.

## Where this left me

The two scariest unknowns — "is there any public code for this SoC" and
"what boots before U-Boot" — are both resolved. The realistic strategy is
now: UART confirmation (Phase 4) → attempt booting the **OpenHarmony 5.10
hi3751v350 kernel + captured FDT** from RAM/USB, keeping the stock kernel as
the hardware-support reference. Phase 3's EXT_CSD item remains blocked on
the no-push rule; the projector-control inventory (light/fan/keystone) is
the next cheap read-only device step.
