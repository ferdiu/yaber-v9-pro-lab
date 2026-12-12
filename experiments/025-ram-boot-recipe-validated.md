# 025 — RAM-boot recipe validated: stock Android boots from USB-loaded images

**Date:** 2026-12-12 · **Device writes: none** (fatload to RAM + bootatf32;
the images never touched eMMC. Stock Android then mounted `system`/`vendor`/
`userdata` exactly as it does on every normal boot — that is Android's own
behaviour, not a write performed by this experiment.)

## Why this step, in this order

Experiment 024 hung twice with the old recipe; the same day, the hardcoded
vendor boot path (`auto_load` @ 0x10c0f3f8) was fully reverse-engineered and
the addresses corrected — but the corrected recipe had **never been run**.
Per the plan's stock-first rule: prove the handoff with known-good vendor
images before introducing the custom 5.10 kernel as a second unknown. Any
failure after this point is a kernel/DT problem, not a boot-path problem.

## Pre-flight re-derivation (host-side, before touching the device)

Re-disassembled `do_bootatf32` in `fastboot.img` (runtime base 0x10C00000) to
settle the entry-offset question that experiment 024 could only infer from the
vendor path. `do_bootatf32` (flag r2=0) tail-calls 0x10c189f8, whose body is:

```
10c18a38:  adds  r2, r4, #0x40      @ r4 = kernel address argument
10c18a4c:  str   r2, [r3, #8]       @ struct+8 = BL33 entry = kernel + 0x40
10c18a68:  movw  r1, #467           @ 0x1d3
10c18a78:  str   r1, [r3, #16]      @ SPSR = ARM32 SVC entry state
```

So **the `bootatf32` command itself skips the 64-byte uImage header** — the
kernel argument must be the *start* of a complete uImage, not the bare zImage.
The alignment validator (`ubfx r3, r0, #0, #20; cmp r3, #0x80000`) requires
`(addr & 0xFFFFF) == 0x80000`, so 0x00080000 is the load address. The flag=1
(64-bit) sibling at 0x10c18970 stores the address verbatim with SPSR 0x3c5 —
kept in mind as a fallback, unused here.

## Stale-stick incident (worth recording)

The first live attempt used a stick still carrying the **experiment-023
payloads** (`atf-payload.bin` of 405504 B = the bogus `atf.img[0x1000:+0x63000]`
slice, `zImage-stock` without the uImage header, and no dtbo payload at all).

The tell: `fatload` printed **nothing at all** for the two missing files — no
error line, no byte count — and `md.b` then showed `ff ff ff ff` at both
destinations. Rule for the future: **a silent `fatload` means "file not
found"**; every load must print `N bytes read`, and `md.b` magic checks are
mandatory before `bootatf32`.

## Commands and transcript (live, `fastboot#` prompt)

```
usb start
fatls usb 0:1 /                     -> 38984 atf-payload.bin, 9439288 uImage-stock.bin, 14714 dtbo-payload.dtb
fatload usb 0:1 0x17d00000 atf-payload.bin
fatload usb 0:1 0x80000    uImage-stock.bin
fatload usb 0:1 0xa000000  dtbo-payload.dtb
md.b 0x17d00000 8                   -> 00 01 80 d2 01 02 80 d2   (BL31 entry)
md.b 0x80000 8                      -> 27 05 19 56               (uImage magic)
md.b 0xa000000 4                    -> d0 0d fe ed               (FDT magic)
bootatf32 0x17d00000 0x80000 0xa000000
```

Result:

```
load_bootatf: 17d00000,80000,a000000
INFO:set pdmparam version=1.0.0.2 bootargsPart=0x17bcf000,... RuntimePart=0x10e00000,0x32e3000 .
INFO: fdt_add_mem  base = 17bcf000,len = 10000
...                                    (13 carve-outs, all injected)
error phygio args,ignore              (x2, vendor warning, harmless)
bl33_ep->spsr = 0x1D3
Start Warm reseting
NOTICE:  BL31: v2.0(release):8eb3196-dirty
NOTICE:  BL31: Built : 11:32:24, Sep  2 2023
Uncompressing Linux... done, booting the kernel.
console:/ $                            (stock Android userspace, adbd shell on ttyAMA0)
```

`uname -a` -> `Linux localhost 4.9.127_s5 #4 SMP PREEMPT Sat Sep 2 11:38:53 CST
2023 armv7l` — the stock kernel, as intended for this run.

## Findings

- **The corrected recipe works.** exp 024's hang was purely the wrong
  addresses; the "resident BL31 is not re-enterable" hypothesis is now
  definitively dead — BL31 was re-loaded to 0x17d00000 and re-entered
  successfully (its own banner printed after `Start Warm reseting`).
- `fdt_add_mem` works on a **pristine `dtbo` payload** — the 13 `/memreserve/`
  entries were injected into our loaded copy in place, matching the running
  FDT's map. A DTB used this way needs free space in the blob.
- The whole chain is RAM-only and recoverable by power cycle: fatload to RAM
  -> `bootatf32` -> BL31 -> uImage entry at +0x40.
- `bootatf32` usage printed by the device itself confirms the argument order
  documented in experiment 024: `bootatf32 [addr1 addr2 addr3 [addr4]]`,
  "start atf at addr1, Image at addr2, fdt at addr3, optional secureos at
  addr4". No secureos is passed — matching stock (its `trustedcore` backup is
  all zeros).

## Requirements this hands to the custom 5.10 payload

| Requirement | Value / reason |
|---|---|
| Kernel container | legacy uImage, 64-byte header, load 0x00080000, entry field 0x00080040 (booter adds +0x40 itself) |
| ATF | unchanged stock payload, `atf.img[0x200:+0x9848]`, loaded/entered at 0x17d00000 |
| FDT | loaded at 0xa000000, patched in place; root `compatible` must match `mach-s5`'s `.dt_compat` = `"hisilicon,hi3751"` (ours: `"yaber,pro-v9","hisilicon,hi3751"` ✓); needs >= 13*16 bytes of slack |
| Initramfs | must be **embedded** in the kernel image (the boot path has no ramdisk argument, and `mach-s5` `initrd_phys` is not used) |
| Panel | our 5.10 payload has no display driver, so the lens stays dark — no burn-in risk during this test; lamp remains off |

## What this unlocked

The custom 5.10 kernel is now the **single remaining variable**. Payload
preparation (initramfs embed, uImage wrapping without `mkimage`,
`artifacts/usb-custom-payload/` + verification tests) is the next step, then
the first custom-Linux boot attempt with the identical `bootatf32` invocation.

## Panel-protection note

Reconfirmed: the only hazard in this phase is a hang with the lens lit. The
stock run lit the panel normally and was powered off from Android; any future
hang with a frozen image on the lens -> unplug immediately (UART-PREP §6).
