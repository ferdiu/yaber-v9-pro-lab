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
6. **YABER model-difference declaration (FCC ID 2A4K9-U5)** — manufacturer
   statement that listed models share the V5 reference PCB layout; a
   declaration, not verified photos of this unit's board.
7. **FCC internal photos (U5 reference)** — [fccid.io](https://fccid.io/2A4K9-U5/Internal-Photos/Internal-photos-5709829);
   unverified for this exact board revision, candidate lead for UART pad
   location (Phase 4).
