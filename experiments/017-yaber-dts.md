# 017 — `yaber-pro-v9.dts` authored (Phase 5a, step 2 complete)

**Date:** 2026-12-06 · **Device writes: none** (host-only)

## Why this step, in this order

With the stock phoenix kernel building (experiment 016), step 2 is the
board DTB: the phoenix devicetree describes the same SoC but not our
board's memory carve-outs. Getting the reserved map right *before* any
boot attempt matters because a kernel that scribbles over the
ATF/secure region or the vendor staging areas could crash the
bootloader chain or (worse) confuse the stock system on next boot.

## Method

Node-by-node comparison of the captured running FDT
(`artifacts/captures/fdt.dts`, the authoritative copy — U-Boot
supplies it; no DTB exists in any partition) against the phoenix
`hi3751v350.dtsi`, then authored `kernel-dts/yaber-pro-v9.dts` as a
thin board layer over the phoenix tree.

## Findings

- **SoC nodes are identical**: uart0/uart1, emmc (sdhci), ethernet,
  gpu, hidma, hifmc100, gic, iocfg — same regs, IRQs, clock wiring.
  The phoenix dtsi is a faithful description of our silicon.
- **Memory identical**: 1 GiB @ 0x0, ramoops at 0x1dd00000 (16 KiB)
  in both.
- **The board delta is entirely in `chosen` + `reserved-memory`**:
  - `pdmparam` copied verbatim from the running FDT (vendor libs parse
    it; harmless otherwise).
  - `bootargs` rewritten for a RAM initramfs: `console=ttyAMA0,115200
    loglevel=7 mem=1024M vmalloc=400M mmz=ddr,0,0,8M rdinit=/init
    blkdevparts=...` (partition names kept for read-only inspection).
  - All **17 `/memreserve/` carve-outs** from the running FDT
    replicated as `no-map` reserved regions: RuntimePart (51 MiB),
    GRAPHIC_HIFB_HD (8 MiB), the panel/logo/tcon/deviceinfo param
    copies, the unnamed 2 MiB ATF/secure region at 0x17d00000, and the
    **64 MiB MMZ window at 0x1c400000–0x20400000** (split into two
    regions around the inherited ramoops node to avoid overlap).
- **Discrepancy noted**: stock cmdline says `mmz=ddr,0,0,8M` but the
  running FDT reserves a 64 MiB window at 0x1c400000. We reserve what
  the hardware actually carves out; the `mmz=` parameter is kept as
  stock pending runtime evidence.

## Verification (automated)

The built `artifacts/build/yaber-pro-v9.dtb` (16.7 KB) was decompiled
and every one of the 17 captured carve-outs checked to fall inside a
`no-map` reserved region: **all covered**. `model`, `pdmparam`,
`bootargs`, `stdout-path = uart@f8b00000` verified present.

Gotcha recorded: DTS has no multi-line string concatenation (first
build attempt failed) — bootargs must be a single line.

## What this unlocks

- Phase 5a step 2 ✅. Next: step 3 — Buildroot initramfs with the
  ZYCustom fan-control userspace (the G4 safety gate), then step 4 —
  USB stick image generator.
