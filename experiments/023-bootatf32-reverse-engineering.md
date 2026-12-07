# 023 — `bootatf32` reverse-engineered (host-side, from backups)

**Date:** 2026-12-07 · **Device writes: none** (host-side binary
analysis of `artifacts/backups/2026-12-05/fastboot.img` + bootimg
headers; on-device input limited to `help bootatf32`/`help bootatf`)

## Why this step, in this order

Phase 5 strategy A needs a RAM-only boot recipe. This U-Boot has no
`bootm`; `bootatf32` is the HiSilicon replacement. Public HiSilicon
U-Boot source for `bootatf32` was not findable (OpenHarmony trees and
web search turned up nothing), so the usage semantics were extracted
from our own verified `fastboot.img` backup before risking a live jump.

## Method

1. On-device `help bootatf32` gave the exact usage:
   `bootatf32 addr1 addr2 addr3 [addr4]` — ATF at addr1, kernel Image
   at addr2, FDT at addr3, optional secureos at addr4.
2. `fastboot.img` is raw 32-bit ARM U-Boot (first word is an ARM
   branch instruction), runtime base **0x10C00000** — confirmed by
   matching the `bootatf32` `cmd_tbl` name pointer and the "bl31 addr
   error" string address.
3. Disassembly (`arm-linux-gnu-objdump -D -b binary -m arm
   --adjust-vma=0x10C00000`) of `do_bootatf32` (file 0x18ce0) and the
   shared `do_bootatf` body (file 0x18c14, flag r2: 0=32-bit, 1=64-bit).

## Findings

- **argc must be exactly 4 or 5** (cmd + 3 or 4 args). ATF address must
  be nonzero ("bl31 addr error"). Validation strings present:
  "bl32 align error", "## Succeed to load SecureOS".
- Prints `load_bootatf: %x,%x,%x` with the parsed addresses — live
  feedback on what was understood.
- Builds an ATF-parameter struct in bss (0x10c940e8/0x10c94180), then
  **hands off via system-controller register 0xf8a80000** (stores the
  ATF entry at +0x34, sets +0x30 |= 0xf, CPUs park in wfi) — a warm
  handoff to BL31, which then boots the kernel. This is the same path
  the hardcoded boot sequence uses (the stock boot log shows
  `BL31: v2.0` immediately before "Uncompressing Linux...").
- **Stock bootimg headers** (from backups): kernel_addr **0x10008000**,
  tags 0x10000100, page 2048 — the addresses the stock chain uses for
  the kernel. Stock boot kernel is ~9.4 MB, recovery ~18.5 MB.
- **`atf.img` starts with a HiSilicon `SDK_VER!` header**
  (magic `53444b5f56455221`); raw BL31 follows it. U-Boot contains a
  `bootatf_normalize` routine — possibly the header stripper; whether
  `bootatf32` expects the raw BL31 or the SDK_VER!-wrapped image is
  the one open question, along with BL31's expected load address.

## What this unlocks

Live RAM-boot test plan (all RAM, zero writes, recoverable by power
cycle), incremental:

1. **Stock-first validation**: fatload stock BL31 (header-stripped),
   stock kernel from `boot` backup, and the captured `fdt.dtb` into
   RAM; `bootatf32 <atf> 0x10008000-ish <fdt>`; success = stock
   Android boots from a RAM-loaded kernel.
2. Only then: swap in the Phase 5a payload (5.10 zImage +
   `yaber-pro-v9.dtb` + initramfs, experiment 019).

Open items before the live test: determine BL31's expected load
address and whether `bootatf_normalize` handles the SDK_VER! header
(continue disassembly around file 0x4ef99 reference, or probe live —
a wrong address just hangs, no writes involved).

## ~~Resolution~~ — SUPERSEDED (wrong; see experiment 024 follow-up)

> **Correction (2026-12-07, later the same day):** the conclusion below
> is WRONG and caused two hung boot attempts (experiment 024). Full
> reverse-engineering of the hardcoded boot path (`auto_load` @
> 0x10c0f3f8) proved:
> - BL31 = `atf.img[0x200 : 0x200+len]` (SDK_VER! header carries
>   len=u64@+8=0x9848, off=u64@+16=0x200), loaded and entered at
>   **0x17D00000** — the `/memreserve/ 0x17d00000 0x200000` entry in the
>   running FDT is added by the booter itself, proving the address.
> - The {1, 0x63000, 0x1000, 0x11000000} table at file 0x1fe0 has **no
>   code references** — bootrom-level metadata, never used by U-Boot.
>   The "0x11008xxx pointers" in atf.img were AArch64 `add`-immediate
>   instruction encodings (0x11xxxxxx), misread as pointers.
> - The kernel is loaded as the **complete uImage** at **0x00080000**;
>   the booter enters at addr+0x40 (skipping the 64-byte header).
> - The FDT passed to the kernel is the **dtbo partition payload**
>   (`dtbo.img[0x200:+len]`, pristine) at **0x0A000000**, patched in
>   place with the memreserves — not the sysfs-captured fdt.dtb.
> The corrected live recipe is in experiment 024 and
> `scripts/prepare-usb-test-payload.sh`.

<details><summary>Original (incorrect) resolution, kept for the record</summary>

- `bootatf_normalize` is merely the internal name of the `bootatf`
  body (printed in usage errors) — no header stripping happens; the
  caller supplies ATF at its linked address.
- **BL31 loads/runs at 0x11000000**, found three ways: a descriptor
  table in U-Boot (file 0x1fe0: `{1, size 0x63000, src_offset 0x1000,
  dst 0x11000000}`); pointer clusters inside `atf.img` (code pointers
  at 0x11008xxx, stacks near 0x18000000, tables in the 0x17d00000
  reserved region); and consistency with the FDT memreserve map
  (0x10e00000-0x140e3000 covers BL31, U-Boot stack and text).
- **ATF payload = `atf.img[0x1000 : 0x64000]`** (AArch64 code starts
  at offset 0x1000, matching the table's src_offset).
- **BL31 is already resident at 0x11000000** in the running system —
  the first live test can skip loading ATF entirely and pass
  0x11000000 as addr1.
- Live test recipe (stock-first): `fatload usb 0:1 0x10008000
  zImage-stock` + `fatload usb 0:1 0x16000000 fdt.dtb` (free RAM,
  below the 0x16dd6000 reserve), then `bootatf32 0x11000000
  0x10080000 0x16000000`.

</details>
