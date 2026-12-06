# 005 — Evaluating the OpenHarmony hi3751v350 port: what's actually usable

Date: 2026-12-06
Device writes: **none** (host-side; upstream clones live in gitignored `raw/`)

## Why this step now

Experiment 004 established that OpenHarmony publicly supports this exact SoC.
Before betting the project on it, I needed to know *how complete* that
support is — public repos love to look complete until you diff them against
reality. So: clone the three relevant repos and inventory what they actually
contain versus what the projector needs (the list from experiment 002).

## What's in the repos

### `kernel_linux_config` → `hispark_phoenix_standard_defconfig` (linux-5.10)

A complete, maintained 4,434-line defconfig for this SoC:
`CONFIG_ARCH_S5=y`, `CONFIG_CHIP_HI3751V350=y`, `CONFIG_LOCALVERSION="_s5"`,
`CONFIG_PREEMPT=y`, `CONFIG_NR_CPUS=4`, `CONFIG_MMC_SDHCI_HISI=y` (eMMC),
USB host + UVC + gadget drivers, full wireless stack, and notably
`CONFIG_HISI_SLAVEBOOT_SUPPORT=y` — confirming the companion-core boot
architecture found in experiment 004. Also `CONFIG_MMZ_PARAM="ddr,0,0,320M"`.

### `kernel_linux_patches` → `linux-5.10/hispark_phoenix_patch` (16 MB, 848 files)

A single board patch adding:

- **Full SoC device trees**: `hi3751v350.dts/.dtsi` (+clocks, FPGA, AVB
  variants) — an upstream-format DT for our exact SoC to compare against the
  captured vendor FDT.
- **Mali Utgard kernel driver** (171 files under `drivers/hisilicon/gpu/`) —
  the GPU kernel side, matching the projector's Mali-450.
- Platform clk, soc, MMC/SDHCI-HiSi, IOMMU, Ethernet, and ~544 files of
  vendor wireless drivers (Realtek etc. — the same BSP grab-bag style seen
  in `/vendor/lib/modules`).

**Not in the kernel patch:** `hi_fb`, `hi_pq`, `hi_tde`, `hi_demux`,
`hi_mmz` — the projector-critical display/media drivers are NOT there.

### `device_soc_hisilicon` → `hi3751v350/sdk_linux/` (~1.3 GB)

- `source/`: kernel-space driver sources for peripheral infrastructure only
  (`mmz`, `himedia`, `gpio_i2c`, `hiirq`, `hiproc`, `regulator`, touchscreen
  drivers) — 44 C files.
- `lib/`: the entire media/display middleware as **prebuilt `.z.so` binary
  libraries** — `libfb`/`libhifb`, `libdrv_tde`, `libpq`, `libvo`,
  `libhidrv_vdec/vfmw/avplay/aiao/...`, and `gpu/lib/libmali.z.so`.
- So: **the display pipeline source remains closed**, but there are
  maintained binaries built for this SoC on kernel 5.10.

## The verdict

| Projector need (from exp. 002) | Public status |
|---|---|
| Base platform (clk, eMMC, USB, UART, ETH, IOMMU) | ✅ kernel 5.10 patch + defconfig |
| Mali-450 GPU | ✅ kernel driver source + `libmali.z.so` |
| Wi-Fi | ✅ AIC8800 not in patch, but Realtek-family drivers are; AIC8800 firmware already archived from the projector |
| Display pipeline (`hi_fb`/`hi_pq`/`hi_tde`) | ⚠️ binary libs only (`libhifb`/`libpq`/`libdrv_tde`), no kernel source in the patch — those kernel drivers must come from the vendor 4.9 kernel or another SDK leak |
| Projector-specific (panel, light engine, keystone, fan) | ❌ ODM additions, nowhere public |

**Honest assessment:** OpenHarmony gives a bootable 5.10 base with GPU and a
real DT for this SoC — that alone de-risks "our own kernel" enormously. The
display pipeline is the gap: the userspace libs are public, but the matching
kernel-side `hi_fb`/`hi_pq` drivers were not in this patch set. Two ways
forward, not mutually exclusive: (a) check whether the SDK's kernel-driver
sources cover more than a first listing suggests / look for the full
HiDPTSmartSDK drop; (b) plan for a hybrid — boot 5.10 for control-plane
Linux, and treat panel output as a later milestone (HDMI-input-only or
fb-only minimal UI first).

## Where this left me

The kernel question has a concrete, buildable answer. Remaining recon before
any boot attempt: projector-control paths (light/fan/keystone — how does
stock Android drive them?), and UART access (Phase 4) as the actual USB-boot
gate. Also still open: finding the complete HiDPTSmartSDK V2R1 drop, which
would close the display-driver gap.
