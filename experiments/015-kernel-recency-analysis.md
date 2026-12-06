# 015 — Can we use a more recent kernel than 5.10?

**Date:** 2026-12-06 · **Device writes: none** (offline analysis of the
already-cloned OpenHarmony patch sets)

## Why this step, in this order

Before starting the Phase 5a build pipeline, the question came up
whether to target a newer kernel than OpenHarmony's 5.10. 5.10 LTS
goes EOL **this month** (Dec 2026), so building a long-lived lab on it
deserves scrutiny. The answer determines what Phase 5a fetches and
builds.

## Method

Analyzed the 16 MB, 848-file `hispark_phoenix.patch` (the complete
hi3751v350 delta over Linux 5.10) and extracted its DTS, to see what
the SoC actually needs and how much of it is version-sensitive.

## What the hi3751v350 port consists of (by file count)

| Area | Files | Notes |
|---|---|---|
| `drivers/net/wireless` | 544 | RTL8723DU Wi-Fi + RTK BT vendor drops — irrelevant for first boot |
| `drivers/hisilicon/gpu` | 171 | Mali-450 utgard **kernel driver source** (public after all) |
| SoC core: `arch/arm/mach-s5`, clk, soc, iocfg, DTS | ~30 | small, mostly self-contained |
| eMMC: `sdhci-hi3751v350.c`, `sdhci-hisi.c` + **mmc-core hooks** | ~13 | the riskiest part for a forward-port |
| USB: `phy-hisi-usb.c` | 1 | host side is `generic-ehci` — **mainline-compatible** |
| `drivers/net/ethernet` + phy | ~19 | `hi3751v600-eth` MAC |
| misc (dma-buf, iommu, clk, include) | ~40 | |

## Key architecture findings

- **Standard ARM blocks:** GIC-v3, PL011 UART, SP804 timer, PSCI,
  arch timer, Cortex-A53 — all mainline, no HiSilicon code needed.
- **USB host = generic EHCI** (`"hisilicon,hi3751v350-ehci",
  "generic-ehci"`) + a single-file PHY driver → USB boot path has no
  exotic dependencies. **Good news for USB-BOOT-PLAN strategy A/B.**
- **Mali-450:** utgard kernel driver is in the patch, and mainline has
  the `lima` driver for Mali-4x0 — so graphics is not a
  forward-port blocker (framebuffer/console doesn't need it at all).
- **Display pipeline (`hi_fb`/`hi_pq`/`hi_tde`):** not kernel code on
  any version — user-space `.z.so` only (experiments 002/005, roadmap
  re-check). Kernel version choice has **zero effect** on this gap.
- **eMMC:** the patch *modifies* `drivers/mmc/core/*` (5 files), not
  just adds a host driver — forward-porting must rebase those hooks.

## Can we use a newer kernel?

**OpenHarmony does not offer one for this SoC.** The 6.6 patch dir
covers only p7885 / rk3568 / qemu — no phoenix. Every release branch
(3.1 → 5.0) ships the same 5.10 hi3751v350 set. So "newer kernel"
means **forward-porting ourselves**.

Effort estimate for a minimal headless/USB-boot config:

- Trivial: mach-s5, clk, soc, DTS, phy-hisi-usb (~35 files, mostly new
  files with no upstream conflicts).
- Moderate: sdhci-hi3751v350 + sdhci-hisi against a newer SDHCI core.
- Risky: the 5 mmc-core hook files; dma-buf/iommu glue.
- Optional/likely-drop: vendor Wi-Fi/BT (mainline `rtw88` now covers
  some 8723 variants — revisit), GPU utgard (use `lima` later or skip).

**Verdict:** feasible but a project of its own. The right sequence is:

1. **Phase 5a (now): build the stock 5.10 OH kernel** — known-good
   defconfig + patch, zero porting risk. Its only job is to prove the
   boot path (G2–G4 gates) and give us a working DTB baseline to diff
   against the captured FDT.
2. **Phase 5c (later, optional): forward-port to 6.12 LTS** (EOL Dec
   2027) with the minimal subsystem list above, once 5.10 has told us
   exactly which drivers the hardware actually needs. 5.10 EOL matters
   little for a boot-from-USB lab kernel; 6.12 is the longevity target.

## What this updates

- USB-BOOT-PLAN: Phase 5a stays on 5.10; added Phase 5c as an optional
  forward-port track with the subsystem breakdown above.
- No device interaction needed for either step until G1 (UART) passes.
