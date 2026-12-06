# External references

External material consulted during the investigation. Device-observed
evidence (see `experiments/` and `artifacts/captures/`) always takes
precedence over anything listed here.

1. **NL5H00X reverse-engineering project** —
   [repo](https://github.com/kolezka/NL5H00X) and
   [technical notes](https://github.com/kolezka/NL5H00X/blob/main/docs/TECHNICAL_NOTES.md).
   Same platform family (Android 9, `bigfish`, `hi3751`, same `su 0` path),
   but the inspected unit has a **different eMMC size and partition
   geometry** — reference only, never run its procedures on this unit.
2. **Linux MMC manufacturer IDs** —
   [`drivers/mmc/core/card.h`](https://github.com/torvalds/linux/blob/master/drivers/mmc/core/card.h):
   `0x15` = Samsung (this unit's eMMC).
3. **ARM Cortex-A53 MIDR** — Cortex-A53 TRM and Linux
   [`arch/arm64/include/asm/cputype.h`](https://github.com/torvalds/linux/blob/master/arch/arm64/include/asm/cputype.h):
   part `0xD03`.
4. **Linux block-device sector accounting** — `block/genhd.c`:
   `/sys/block/*/size` counts 512-byte sectors; `/proc/partitions` reports
   1 KiB blocks. Basis for the corrected capacity math (experiment 001).
5. **YABER Pro V9 manual** — documents USB *media playback*, `Local Update`,
   and an HDMI/AV `Boot Source Option`; **no** USB OS boot, no unlocked
   bootloader procedure.
6. **FCC test report 2A4K9-U5 (archived primary source)** —
   `artifacts/reference/fcc-2A4K9-U5-test-report.pdf` (Anbotek report
   18220WC20023803, 60 pp.; experiment 013). Pro V9 is in the certified
   model list; the report states all samples "are the same except the
   model number" (V5 tested). Confirms BT PCB antenna + Wi-Fi FPC
   antennas, 50 W input. Its photos are test-setup evidence (proof of
   measurement, no PCB) — no help for pad location.
7. **FCC internal photos (U5 reference)** — [fccid.io](https://fccid.io/2A4K9-U5/Internal-Photos/Internal-photos-5709829);
   likely the same test-setup-only shots as the archived report (#6) —
   no longer a UART-pad lead. Phase 4 pad location rests on the
   Elektroda thread (#13) plus physical inspection of our board.
8. **OpenHarmony Hi3751V350 platform support** (found 2026-12-06,
   experiment 004):
   [`device_soc_hisilicon`](https://github.com/openharmony/device_soc_hisilicon)
   (`hi3751v350/sdk_linux/` — media/GPU libs, headers),
   [`kernel_linux_config`](https://github.com/openharmony/kernel_linux_config)
   (hi3751v350 defconfig, `CONFIG_LOCALVERSION="_s5"`),
   [`kernel_linux_patches`](https://gitee.com/openharmony/kernel_linux_patches)
   (`hispark_phoenix` board patches),
   [`kernel_linux_build`](https://github.com/openharmony/kernel_linux_build)
   (build framework). Targets kernel 5.10; vendor kernel is 4.9.127_s5.
9. **DeviceInfo HW entry for HiDPTAndroid Hi3751V350** —
   [deviceinfohw.ru](http://www.deviceinfohw.ru/devices/item.php?item=102746):
   independent unit with matching platform/fingerprint family (different
   flash size — 8GTF4R vs this unit's 4FTE4R).

10. **Vibhav-Aggarwal/hi3751v350-projector** —
    [repo](https://github.com/Vibhav-Aggarwal/hi3751v350-projector)
    (found 2026-12-06, experiment 008): teardown-grade docs of Whale OS
    projectors on the same Hi3751V350 + Newlink ODM board family (LT6XX /
    KJM_LT603_K240; EGate Atom 4X, WIMIUS P62). Same boot chain and access
    path; different eMMC size (8 GB vs our 4 GiB). Their `ZYCustom.ini`
    decode and IR code map are directly applicable references.
11. **Hi3751V352 SDK build commands (CSDN blog)** —
    [post](https://blog.csdn.net/xiangzi10/article/details/140608281):
    proves the full HiDPTSmartSDK exists in the wild, with the exact build
    config for our silicon variant
    (`hi3751demo_hi3751v352F_android_32bit_1024M_cfg_e1.mak`).
12. **WiMiUS P63 BADBOX 2.0 analysis** —
    [builtbyfood/projector-reclaim](https://github.com/builtbyfood/projector-reclaim):
    same platform family (Kystar firmware, Zeasn launcher); preinstalled
    ad-fraud malware found on that unit — worth auditing our stock apps
    against its IoC list if the stock system is ever analyzed further.

13. **Elektroda thread: bricked Surewheel SW10 (Hi3751V350)** —
    [topic4112733](https://www.elektroda.pl/rtvforum/topic4112733.html)
    (found 2026-12-06): same platform; board silkscreen reads
    **"NL-5H000-MAIN-V1"** — direct match to our `NL5H00X` product family.
    Documents: 2 UART pads + USB pads present on board, a factory-desoldered
    USB connector (suspected flashing port), and a failed-update brick with
    no working button-combo recovery. Phase 4 evidence + cautionary tale.
