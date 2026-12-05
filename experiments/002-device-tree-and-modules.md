# 002 — Device tree and driver inventory: what hardware support exists, and where

Date: 2026-12-05
Device writes: **none**

## Why this step comes second

The end goal is booting a *different* Linux while keeping the projector
hardware alive. That plan has two fatal-unknowns I can resolve read-only,
right now:

1. **What does the kernel think the hardware is?** → the device tree. It
   tells me the exact SoC peripherals, GPU, memory map — and it's the single
   most important file to preserve for any future kernel build.
2. **Is the projector magic (display pipeline, picture engine) carried in
   loadable modules I could reuse, or baked into the kernel?** If it's
   modules, a custom userspace could plausibly load them. If it's built-in,
   I need the vendor BSP source or I'm writing drivers.

Doing this *before* the backup step is deliberate: the FDT and module list
are tiny, high-value, and they shape what I look for when I dissect the boot
images afterwards.

## What I did and found

### Kernel config

First I checked `/proc/config.gz` — **absent**. So kernel configuration must
be inferred from the DTB, `/sys/module`, and (later) the extracted vmlinux.

### Device tree capture

`/sys/firmware/fdt` exists, so I streamed the live FDT to the host
(`adb exec-out 'su 0 cat /sys/firmware/fdt'`) and decompiled it with `dtc`.
Artifacts: `artifacts/captures/fdt.dtb`, `fdt.dts` (hashes in
`SHA256SUMS`). Highlights:

- 1 GiB RAM at address 0; GIC-v3; PL011 UART (matches `ttyAMA0,115200`).
- **GPU: Mali-450 (Utgard) @ 500 MHz** — interesting because the open Lima
  driver targets Utgard, though the HiSilicon integration is vendor-specific.
- SoC compatibles: `hi3751v350.clock`, `hi3751v350-ehci/ohci/volt`,
  `hi3751v600-eth`, `hisilicon.hifmc100` (SPI-NOR), `hisi-dma-1.0`.
- A `ramoops` pstore region at `0x1dd00000` — kernel panics persist across
  reboots, which will be precious when a test kernel inevitably dies.
- `chosen/pdmparam` encodes the vendor's memory map for panel/display data
  (`panelparam`, `tconparam`, `GRAPHIC_HIFB_HD`, …) — preserved verbatim in
  the .dts for future reuse.
- The DTB's `chosen/bootargs` is byte-identical to `/proc/cmdline`, so this
  capture is the authoritative source of the kernel command line too.
- Quirk: the PMU node claims `arm,cortex-a7-pmu` although the cores are
  A53 — vendor sloppiness, not a different CPU.

### Modules and firmware

`lsmod` shows exactly **three** loaded modules: `aic8800_fdrv` (+ its
`aic_load_fw` loader — AIC8800 Wi-Fi) and `tntfs` (Tuxera NTFS, for USB
media playback). `/vendor/lib/modules` ships a pile of *unused* Realtek and
Altobeam drivers — one BSP image serving multiple board variants; only the
AIC8800 is actually present on this unit, with firmware in
`/vendor/firmware/` (`fmacfw*.bin`, `fw_patch*.bin`).

There is **no `/lib/modules`**: everything else is built into the kernel.

`/sys/module` then names the built-ins, and here's the answer to the big
question — the projector-critical drivers are **all monolithic**:

`hi_fb` (framebuffer), `hi_pq` (picture quality), `hi_tde` (2D engine),
`hi_demux`, `hi_mmz` (media memory), `hi_gpio_i2c`, `hi_ir`, `mali`, `snd`.

**Implication:** no redistributable `.ko` exists for the display/pipeline
hardware. A custom Linux needs the HiSilicon BSP source matching
`4.9.127_s5`/`hi3751`, or ports of these subsystems. This is the project's
long pole, and now it's documented with names instead of hand-waving.

## Where this left me

I know exactly what the hardware is and that reusing it requires the vendor
kernel, not just its modules. Next: the boot chain itself (who loads what,
in which format) — and since I was about to start pulling whole partitions
off the device, that was the moment to set up verified backups.
