#!/usr/bin/env bash
# Build the OpenHarmony 5.10 hi3751v350 (HiSpark Phoenix) kernel for the
# YABER Pro V9 USB-boot experiments. HOST-SIDE ONLY — this script never
# touches the device.
#
# Layout it expects (all gitignored, reproducible):
#   raw/kernel_linux_5.10/     kernel source (clone script below)
#   raw/kernel_linux_patches/  hispark_phoenix patch set
#   raw/kernel_linux_config/   hispark_phoenix_standard_defconfig
# Output:
#   artifacts/build/           zImage, DTBs, .config, build log
#
# Toolchain: Fedora `gcc-arm-linux-gnu` (CROSS_COMPILE=arm-linux-gnu-).
#
# Usage:
#   ./scripts/build-kernel.sh fetch    # clone kernel source (only once)
#   ./scripts/build-kernel.sh prepare  # apply patch + defconfig
#   ./scripts/build-kernel.sh build    # compile zImage + DTBs
#   ./scripts/build-kernel.sh all      # fetch+prepare+build
set -euo pipefail
cd "$(dirname "$0")/.."

KDIR=raw/kernel_linux_5.10
PATCH=raw/kernel_linux_patches/linux-5.10/hispark_phoenix_patch/hispark_phoenix.patch
DEFCONFIG=../kernel_linux_config/linux-5.10/arch/arm/configs/hispark_phoenix_standard_defconfig
OUT=artifacts/build
export ARCH=arm
export CROSS_COMPILE=arm-linux-gnu-

cmd_fetch() {
    if [ -d "$KDIR/.git" ]; then
        echo "kernel source already present ($KDIR)"
    else
        git clone --depth 1 -b OpenHarmony-3.1-Release \
            https://github.com/openharmony/kernel_linux_5.10.git "$KDIR"
    fi
}

cmd_prepare() {
    [ -d "$KDIR" ] || { echo "run: $0 fetch first"; exit 1; }
    cd "$KDIR"
    if [ -f arch/arm/mach-s5/core.c ]; then
        echo "hispark_phoenix patch already applied — skipping"
    else
        echo "applying hispark_phoenix patch (with fuzz; 2 known rejects)..."
        # The patch was generated against OpenHarmony master; on the
        # 3.1-Release branch exactly 2 hunks reject:
        #  - drivers/dma-buf/dma-buf.c  -> fixed by our fixup patch below
        #  - scripts/Makefile.build     -> cosmetic (-fverbose-asm), ignored
        patch -p1 --fuzz=3 --no-backup-if-mismatch -s < "../../$PATCH" || true
        git apply ../../patches/dma-buf-debugfs-fixup-3.1-release.patch
        git apply ../../patches/hisilicon-makefile-no-sdk-gpu.patch
        rm -f drivers/dma-buf/dma-buf.c.rej scripts/Makefile.build.rej
        if [ -n "$(find . -name '*.rej' -print -quit)" ]; then
            echo "ERROR: unexpected rejects remain"; find . -name '*.rej'; exit 1
        fi
    fi
    # OH's dma-buf.c includes "securec.h" from a separate OH repo;
    # install our minimal shim (see patches/securec-shim.h header comment).
    cp ../../patches/securec-shim.h drivers/dma-buf/securec.h
    # YABER Pro V9 board DTS (Phase 5a step 2)
    cp ../../kernel-dts/yaber-pro-v9.dts arch/arm/boot/dts/
    grep -q 'yaber-pro-v9.dtb' arch/arm/boot/dts/Makefile || \
        echo 'dtb-$(CONFIG_ARCH_S5) += yaber-pro-v9.dtb' >> arch/arm/boot/dts/Makefile
    cp "$DEFCONFIG" arch/arm/configs/
    make hispark_phoenix_standard_defconfig
    # Lab config fixups the defconfig lacks. DEVTMPFS is not optional for
    # us: without it /init cannot mount /dev, PID 1 inherits dead stdio
    # and exits -> "Attempted to kill init" panic (experiment 026).
    scripts/config --enable CONFIG_DEVTMPFS --enable CONFIG_DEVTMPFS_MOUNT
    make olddefconfig
    cd - >/dev/null
}

cmd_build() {
    mkdir -p "$OUT"
    cd "$KDIR"
    nproc_count=$(nproc)
    echo "building with -j$nproc_count ..."
    make -j"$nproc_count" zImage dtbs 2>&1 | tee "../../$OUT/build.log"
    cp arch/arm/boot/zImage "../../$OUT/"
    cp arch/arm/boot/dts/hi3751v350*.dtb "../../$OUT/" 2>/dev/null || true
    cp arch/arm/boot/dts/yaber-pro-v9.dtb "../../$OUT/"
    cp .config "../../$OUT/kernel.config"
    echo "artifacts in $OUT:"
    ls -la "../../$OUT"
}

case "${1:-all}" in
    fetch)   cmd_fetch ;;
    prepare) cmd_prepare ;;
    build)   cmd_build ;;
    all)     cmd_fetch; cmd_prepare; cmd_build ;;
    *) echo "usage: $0 {fetch|prepare|build|all}"; exit 1 ;;
esac
