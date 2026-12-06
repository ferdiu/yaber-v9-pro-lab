# 016 — First 5.10 kernel build (Phase 5a, step 1 complete)

**Date:** 2026-12-06 · **Device writes: none** (host-only build)

## Why this step, in this order

Phase 5a step 1: prove the OpenHarmony 5.10 hi3751v350 kernel builds
standalone on our host, before investing in the `yaber-pro-v9.dts`
diff (step 2) and the initramfs (step 3). A build that doesn't compile
tells us nothing about the boot path, so it comes first.

## What it took (all reproducible via `scripts/build-kernel.sh`)

1. **Source:** `kernel_linux_5.10` @ `OpenHarmony-3.1-Release` (depth-1
   clone; GitHub mirror).
2. **Patch:** `hispark_phoenix.patch` applied with `patch --fuzz=3`
   (848 files). Exactly two rejects on this branch:
   - `drivers/dma-buf/dma-buf.c` — the hunk references
     `dma_buf_process_info_init_debugfs()`, absent on 3.1-Release;
     adapted manually → `patches/dma-buf-debugfs-fixup-3.1-release.patch`.
   - `scripts/Makefile.build` — cosmetic (`-fverbose-asm` removal);
     intentionally dropped.
3. **Defconfig:** `hispark_phoenix_standard_defconfig` — confirms
   `ARCH_S5=y`, `MMC_SDHCI_HISI=y`, `USB_EHCI/OHCI_HCD_PLATFORM=y`,
   `PHY_HISI_USB=y`, `HISI_IOMMU=y`, `CONFIG_LOCALVERSION="_s5"`
   (matches the vendor kernel tag).
4. **Toolchain:** Fedora `gcc-arm-linux-gnu` 16.2.1 (arm-linux-gnu-).

### Build fixes needed beyond the patch (committed under `patches/`)

- `patches/securec-shim.h` — OH's `dma-buf.c` includes Huawei's
  `securec.h` (separate OH repo, wired by the OH build framework we
  don't use). Only `memset_s`/`memcpy_s`/`EOK` are needed; shim
  provides them over kernel fortified helpers.
- `patches/hisilicon-makefile-no-sdk-gpu.patch` — drops
  `drivers/hisilicon/gpu/` from the build: its Makefile requires the
  HiSilicon SDK `base.mak`. GPU unneeded for headless bring-up
  (mainline `lima` is the later option for Mali-450).

### Upstream bugs noticed (warnings, not blockers) — filed for later

- `drivers/clk/hisilicon/pll.c:80`: `fvco *= fbdiv * (2^24) + frac;`
  — `2^24` is XOR (26), not `1<<24`. Breaks fractional PLL recalc on
  any 3.1-Release build. **Must fix before trusting clock rates on
  hardware.**
- `drivers/dma-buf/dma-buf.c:678`: `return ERR_PTR(dmabuf);` passing a
  pointer to `ERR_PTR` — upstream bug in `hi_dma_buf_alloc` error path.
- Vendor RTK BT driver uses a stale `kernel_read()` prototype
  (compiles with warnings; BT not needed).
- `drivers/net/phy/phy.c` linkmode u32/ulong mismatches (OH 32-bit
  quirks; warnings only).

## Result

```
artifacts/build/zImage            5,986,520 bytes  (arm, 5.10_s5)
artifacts/build/hi3751v350.dtb     14,788 bytes
artifacts/build/kernel.config     full .config
artifacts/build/build.log
```

## What this unlocks

- Phase 5a step 1 ✅. Next: step 2 — `yaber-pro-v9.dts` from
  phoenix dtsi + captured FDT (memory map already verified identical:
  1 GiB @ 0x0; the 17 U-Boot `/memreserve/` carve-outs to replicate),
  then step 3: Buildroot initramfs with the ZYCustom fan-control
  userspace, step 4: USB stick image generator.
- Nothing here has touched the device; first real use of the zImage is
  gate G2/G3, after UART (G1).
