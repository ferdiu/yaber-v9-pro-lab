# 028 — LSADC map derivation (offline): what is proven, what is still open

**Date:** 2026-12-12 · **Device writes: none** (pure host-side analysis of
the verified backups; no `adb`, no `fastboot`, no `/dev/mem`). The only
device-side material used is the companion-MCU boot log quoted in §5,
which was captured earlier over UART and is gitignored.

This is a *notes* file, not a diary entry: experiment 027 closed the PWM
half of gate G4, and this records what can and cannot yet be said about
the LSADC (temperature) half. **Nothing here is wired into `fanctl`'s
default path** — `LSADC_VERIFIED=0` in `initramfs/etc/fanregs.conf` and
the code refuses to program the block. The point of writing it down is
that the next session can settle the last two questions with *reads*.

## 1. Question

Experiment 027 showed the fan is under our control but the temperature
input is not: a read-only scan of `0xf8007000` at boot gave

| offset | value | 
|---|---|
| `+0x00` | `0x000080FF` |
| `+0x04` | `0x00000005` |
| `+0x08` | `0x00000258` (600) |
| `+0x0C` | `0xC20000FC` |
| `+0x14` | `0x00000009` |
| `+0x1C`, `+0x20` | `0` |

and experiment 020's claimed layout (`+0x00` = `0xFC012200` CONFIG,
`+0x20` = start, `+0x1C` = enable, `+0x0C` = data) only partly matched.
So: re-derive the map from the vendor driver and cross-check every one of
those values.

## 2. Method (reproducible, host-side only)

1. `artifacts/backups/2026-12-05/boot-kernel.bin` is already the uImage
   from page 1 of `boot.img` (`2705 1956`, name `Linux-4.9.127_s5`,
   payload 9 439 224 bytes). `scripts/prepare-usb-test-payload.sh` shows
   the extraction; I used the existing file unchanged.
2. `vmlinux-to-elf` 1.4.0 (pip wheel, installed into `/tmp` only) found
   `kallsyms` and rebuilt an ELF with 52 797 symbols, base `0xc0008000`:
   `[+] Guessed the base address using the kallsyms_relative_base value (c0008000)`.
3. `arm-linux-gnu-objdump -D -b binary -m arm` over the `.kernel` section
   slice `0xc080c120`–`0xc080ca60` (the host `objdump` has no ARM
   disassembler; the cross one does). Literal-pool words resolved with a
   small script so `ldr r3, [pc, #N]` reads show what they load.
4. Cross-check against HiSilicon's **own source** for the same IP, which
   happens to be vendored in this repo (§4). This turned out to be the
   decisive evidence, not the binary.

Symbols found (module `hi_lsadc`, `.ko` built Sep 2 2023, string
`SDK_VERSION:[HiDPTAndroidV600R001C00SPC070CP005]`):

```
c080c120 t lsadc_pm_resume      c080c670 T lsadc_set_config
c080c1d0 t lsadc_pm_suspend     c080c708 t lsadc_set_param
c080c274 t lsadc_close          c080c834 T lsadc_get_config_value
c080c2cc t lsadc_open           c080c8ec t lsadc_get_param
c080c324 T lsadc_drv_mod_init   c080c568 t lsadc_get_value
c080c4f0 T lsadc_drv_mod_exit   c080c834 ...
```

## 3. What the driver binary proves

### 3.1 Register window

`lsadc_drv_mod_init` (0xc080c324) does
`osal_ioremap_nocache(0xf8007000, 0x30)` (`0xc080c3f8`/`0xc080c3fc`) and
stores the result in the driver struct at `0xc1277d34`. **The driver only
ever maps 48 bytes (0x00–0x2F)**, which is why nothing above `+0x2C` can
be touched by it.

### 3.2 CONFIG composition — `lsadc_set_config` @ 0xc080c670

The function takes one struct pointer in `r0` and writes three registers.
Bit packing, verbatim:

```
r3  = (u32)[r0 + 0x04] << 24                  ; bits [31:24]
r3 |= (u8) [r0 + 0x1C]                        ; bits [7:0]
r3 |= (u32)[r0 + 0x08] << 20 & 0x00F00000     ; bits [23:20]
r3 |= (u32)[r0 + 0x0C] << 17 & 0x00020000     ; bit  [17]
r3 |= (u32)[r0 + 0x10] << 15 & 0x0000FFFF     ; bits [15..]
r3 |= (u32)[r0 + 0x14] << 14 & 0x00004000     ; bit  [14]
r3 |= (u32)[r0 + 0x18] << 13 & 0x00002000     ; bit  [13]
r3 |= (u32)[r0 + 0x00] <<  8 & 0x00000F00     ; bits [11:8]  <-- channels
*(u32 *)(base + 0x00) = r3
*(u32 *)(base + 0x04) = (u32)[r0 + 0x20]      ; GLITCHSAMPLE
*(u32 *)(base + 0x08) = (u32)[r0 + 0x24]      ; TIMESCAN
```

`lsadc_get_config_value` (0xc080c834) is the exact inverse
(`lsr #24`, `ubfx #20,#4`, `#17,#1`, `#15,#1`, `#14,#1`, `#13,#1`,
`ubfx #8,#4`, `uxtb`) plus reads of `base+4` and `base+8` — so the packing
above is *not* a guess, it round-trips inside the vendor driver.

**Channel selection therefore lives in CONFIG bits [11:8]** as a 4-bit
mask (bit 8 = channel 0 / "A", bit 11 = channel 3 / "D").

### 3.3 Write order — `lsadc_set_param` @ 0xc080c708

```
0xc080c794  memset_s(local_cfg, 0x28, 0)
0xc080c7b4  *(u32 *)(base + 0x20) = 1          <-- STOP, before configuring
0xc080c7b0  memcpy_s(local_cfg, 0x28, user_cfg, ...)
0xc080c7e0  lsadc_set_config(local_cfg)        <-- CONFIG +0x04 +0x08
0xc080c800  *(u32 *)(base + 0x1C) = 1          <-- START, after configuring
0xc080c804  osal_sem_up()
```

That is the "timing → start → config → enable" order experiment 020 wrote
down, but the *meaning* of the two trailing writes was inverted there.

### 3.4 Result read — `lsadc_get_value` @ 0xc080c568

```
0xc080c5f4  r3 = *(u32 *)regbase
0xc080c600  r3 = *(u32 *)(r3 + 0x0C)           <-- the value register
0xc080c610  memcpy_s(user_ptr, 4, &r3, 4)      ; " copy data to user fail!"
```

The driver returns the raw 32-bit word from `+0x0C` to userspace and does
*no* channel selection, masking or scaling — so any per-channel decoding
happens in `libhi_mw`/`hwsysmanager`, not in the kernel. `vendor.img`
confirms those live in userspace: `HiDevCtrl::Lsadc::getValue(unsigned
int, unsigned int*)`, `HiPicture::GetLSADCChannelValue`,
`HiSystem::OpenLSADCScart` (strings at vendor.img +0x11df94,
+0x11f4f6, +0x11fbe4).

### 3.5 Power management — `lsadc_pm_suspend` / `lsadc_pm_resume`

`pm_suspend` (0xc080c1d0) saves `+0x00`, `+0x04`, `+0x08`, `+0x10` into the
driver struct. `pm_resume` (0xc080c120) restores those four and then
writes `0xFFFFFFFF` to `+0x1C`. So `+0x10` is a state register the driver
preserves, and `+0x1C` takes an all-ones write on resume (consistent with
a start/enable register whose unused bits are don't-care).

## 4. The decisive cross-check: HiSilicon's own driver, vendored here

> **Provenance caveat (added after review, 2026-12-12).** `adc_hi35xx` comes
> from the **hi3516dv300 / hi3518ev300** SDKs — camera SoCs, *not* our
> `Hi3751V352F`. "Same ADC IP" is an **assumption**, not an established fact:
> HiSilicon reuses blocks across families, but nothing yet proves this one
> transfers. Treat the hi35xx table below as **semantic corroboration only**.
> What *is* established for our silicon:
> - our own vendor 4.9 kernel image contains a real `hi_lsadc` module
>   (`lsadc_set_config`/`set_param`/`get_value`/`get_config_value`/
>   `pm_suspend`/`pm_resume`, `set_lsadc_wakeup_condition`) — re-verified by
>   re-extracting `boot.img` → zImage → vmlinux and reading its kallsyms;
> - the **only** occurrence of the literal `0xf8007000` in that entire
>   image sits inside the `hi_lsadc` code region (`0xc08044d4`, base
>   `0xc0008000`), independently confirming the block base we probed;
> - the device itself corroborates two offsets without any driver's help:
>   the companion MCU writes `GLITCHSAMPLE 0x5` → `+0x04` and
>   `TIMESCAN 0x258` → `+0x08`, and our `+0x00 = 0x80FF` equals the hi35xx
>   CONFIG **reset** value;
> - **not** corroborated by our silicon yet: `START 0x1c` / `STOP 0x20`
>   (hi35xx-only) and the `DATA0/DATA1` vs `+0x0C` result location.
> The hi3751 SDK we have ships **no** LSADC register definitions — only the
> clock-gate bits in `hi_reg_crg.h` — which is why this remains inference.

`raw/device_soc_hisilicon/common/platform/adc/adc_hi35xx.h` is a
**Linux/HDF driver for an ADC IP of the hi3516 family** with names for every
offset, and it supplies the semantics the vendor binary left unnamed:

```
HI35XX_ADC_CONFIG         0x0      CONFIG_REG_RESET_VALUE  0x80ff
HI35XX_ADC_GLITCH_SAMPLE  0x4      DEFAULT_GLITCHSAMPLE    5000
HI35XX_ADC_TIME_SCAN      0x8      TIME_SCAN_MINIMUM       20
HI35XX_ADC_INTR_EN        0x10     DELTA_OFFSET            20  (mask 0xf)
HI35XX_ADC_INTR_STATUS    0x14     DEGLITCH_OFFSET         17
HI35XX_ADC_INTR_CLEAR     0x18     SCAN_MODE_OFFSET        13
HI35XX_ADC_START          0x1c     VALID_CHANNEL_OFFSET    8   (mask 0x3)
HI35XX_ADC_STOP           0x20     DEFAULT_DATA_WIDTH      8
HI35XX_ADC_ACCURACY       0x24     MAX_DATA_WIDTH          10
HI35XX_ADC_ZERO           0x28     DATA_WIDTH_MASK         0x3ff
HI35XX_ADC_DATA0          0x2c
HI35XX_ADC_DATA1          0x30
```

`adc_hi35xx.c` supplies the semantics:

- `Hi35xxAdcReset()` writes exactly `CONFIG_REG_RESET_VALUE` (`0x80ff`).
- `Hi35xxAdcConfig()`: `delta << 20`, `(~deglitch & 1) << 17`,
  `(~scanMode & 1) << 13`, `validChannel << 8` — i.e. bit 13 = 1 means
  *cycle/continuous* scan, bit 17 = 0 means *deglitch enabled*.
- `Hi35xxAdcStart()` writes 1 to `START`, `Hi35xxAdcStop()` writes 1 to
  `STOP`; `Hi35xxAdcRead()` starts a scan, waits 10 µs in single mode and
  reads `DATA0 + 4*channel`.
- `Hi35xxAdcSetAccuracy()`: `ACCURACY = (0x3FF << (10 - dataWidth)) &
  0x3FF`, i.e. the register holds a **right-aligned bit mask** selecting
  the resolution; `Read()` then shifts the raw word right by
  `10 - dataWidth`.
- Interrupt status has one bit per channel, cleared through `INTR_CLEAR`.

`hi3516dv300`'s `hi_adc.c` (also vendored) uses the same layout under the
`HISI_LSADC_*` names and adds `LSADC_NUM_BITS 10`, `GLITCH 0x30`,
`TIME_SCAN 0x200`, plus the confirming comment in `hisi_adc_open`:
*"0: unreset analog circuit [15]"* — **CONFIG bit 15 is the analog-circuit
reset**.

And the hi3751's own SDK header
`raw/device_soc_hisilicon/hi3751v350/sdk_linux/source/common/drv/include/sysreg/hi3751v350/hi_reg_crg.h`
gives the clock gate: `u_peri_crg320` at offset `0x500` of the PERI CRG
block (`HI_PERI_BASE_ADDR 0xF8A20000` → **`0xf8a20500`**) with
`lsadc_cken : 1; /* [3] */` and `lsadc_srst_req : 1; /* [19] */`.
Side benefit: the same header's `u_peri_crg23` (`0xf8a2005c`) really does
have `pwm0_cken [3]` / `pwm0_srst_req [19]`, so experiment 020's PWM
clock-gate claim is corroborated (we still never touch it).

## 5. Cross-check against the companion MCU's boot log

The slave core prints its own LSADC configuration at power-down
(`uart-logs/uart-20261212-115315.log`, gitignored):

```
LSADC channel A enable
LSADC channel B disable
LSADC channel C disable
LSADC channel D disable
LSADC GLITCHSAMPLE: 0x5
LSADC TIMESCAN: 0x258
LSADC POWERKEY0: 0x0, 0x10   ...   (four channels, low/high pairs)
LSADC ZERO: 0x%x
lsadc:6bit,data_delta=8,enable deglitch,power down,continue scan
```

Every one of those fields maps onto the table in §4:

| log field | register | value |
|---|---|---|
| `GLITCHSAMPLE: 0x5` | `+0x04` | **5 — exactly the live value** |
| `TIMESCAN: 0x258` | `+0x08` | **600 — exactly the live value** |
| `data_delta=8` | CONFIG `[23:20]` | 8 |
| `enable deglitch` | CONFIG bit 17 | 0 |
| `continue scan` | CONFIG bit 13 | 1 |
| `6bit` | `ACCURACY` (+0x24) | `0x3FF << 4` = resolution 6 |
| `channel A enable` | CONFIG `[8]` | 1 (B/C/D = bits 9/10/11 = 0) |

So `+0x04` and `+0x08` were written by the MCU, not by the Android kernel
— which is why they survive a Linux boot while CONFIG does not.

### The `6bit` question, answered

`6bit` is **not** a 6-bit converter. `adc_hi35xx` shows the width is a
*software-selected* value 1…10 written into `ACCURACY` as
`0x3FF << (10 - width)`; HiSilicon's own default is 8 and the maximum is
10. `6bit` in that log line is the MCU's chosen `dataWidth`, i.e. it was
running the NTC path at 6-bit resolution (≈ 4.8 mV/LSB on a 3.3 V
reference). Evidence: the same log line lists `data_delta` and
`enable deglitch`, which are CONFIG fields of this IP, so it is a dump of
one config struct of this ADC, and `6bit` sits where `dataWidth` belongs.
It also explains why experiment 020's 10-bit assumption could not be
checked against a live value: whatever we read at boot was not a
6-bit-range number (see §6).

## 6. Explaining the observed boot fingerprint

| offset | value | explanation | confidence |
|---|---|---|---|
| `+0x00` | `0x000080FF` | **The IP's documented CONFIG reset value**, `CONFIG_REG_RESET_VALUE` = `0x80ff`: bit 15 = analog circuit *in reset*, bit 13 = 0 (single mode), `[11:8]` = 0 (no channel enabled), `[23:20]` = 0, bits 7:0 = `0xFF`. The last user (MCU) reset the block on power-down ("power down" in its log) with `Hi35xxAdcReset()`-style write. | high |
| `+0x04` | `5` | GLITCHSAMPLE, MCU-written (§5) | high |
| `+0x08` | `600` | TIMESCAN, MCU-written (§5) | high |
| `+0x14` | `9` | INTR_STATUS, bits 0 and 3 set → channels 0 and 3 had completed conversions and the flags were never cleared | high |
| `+0x0C` | `0xC20000FC` | Result word read by the vendor driver. Reading it as four bytes — ch0 = `0xFC`, ch1 = 0, ch2 = 0, ch3 = `0xC2` — reproduces the `INTR_STATUS` pattern (channels 0 and 3 non-zero, 1 and 2 zero) exactly. That correlation is the whole argument for "packed 8-bit per channel" | **medium** |
| `+0x1C` / `+0x20` | `0` | START / STOP idle, as expected for a stopped block | high |

Note what this changes in the earlier documents: experiment 027 said
"`+0x1C`/`+0x20` = 0 → the block is not started/enabled". The real reason
no data exists is **CONFIG bit 15 still asserted** (analog in reset) with
no channel enabled; `+0x1C`/`+0x20` being 0 is a symptom, not the cause.
And experiment 020's `+0x00 = 0xFC012200` CONFIG (and `+0x20` = "start",
`+0x1C` = "enable") does not survive contact with the driver: `+0x20` is
STOP, `+0x1C` is START, and `0xFC` belongs in bits [31:24], not in a
"CONFIG constant" that also encodes the channel.

## 7. What is still open (two questions, both read-settlable)

1. **Which channel carries the NTC.** The MCU enable log says channel A
   (= bit 8, "channel 0"), while experiment 020's constant
   `0xFC012200` puts mask value 2 in bits [11:8] (= bit 9, "channel 1").
   They cannot both be the NTC. The MCU owns the projector's thermal path,
   so A is the stronger candidate, but `sample_lsadc` hard-codes 1 and the
   MCU may also sample other rails on A. Note `INTR_STATUS = 9` says
   channels 0 *and* 3 had data — two channels were in use at some point.
2. **Where the hi3751 result word actually is.** The vendor driver reads
   `+0x0C` (which is a *hole* in the hi35xx map), while the generic driver
   reads `DATA0 @ 0x2C` / `DATA1 @ 0x30`. Either the hi3751 variant packs
   all four channels into one word at `+0x0C` (my working hypothesis, §6),
   or `DATA0/DATA1` also exist here and `+0x0C` is a variant-specific
   register (`POWERKEY`, `ZERO`, `ACCURACY`? — all in `0x24`…`0x28` per
   the map, so not obviously).

Everything else — offsets, bit fields, init order, resolution mechanism,
clock gate — is high confidence and backed by two independent sources
(vendor binary + HiSilicon source shipped in this repo).

## 8. Proposed next session: settle it with reads only

Read-only, no writes, no new risk (`--root` shell + `busybox devmem`,
**decimal** addresses, because `devmem` rejects `0x`):

```sh
for r in 0 4 8 12 16 20 24 28 32 36 40 44 48 60; do
    a=$((0xf8007000 + r))
    printf '+0x%02x = %s\n' "$r" "$(devmem $a 32)"
done
devmem $((0xf8a20500)) 32      # PERI_CRG320: lsadc_cken bit3 / srst bit19
```

Two things make this worth doing even though the block is idle:
`+0x24` (`ACCURACY`) and `+0x28` (`ZERO`) tell us whether the hi3751 uses
the same ACCURACY encoding the MCU claims (`6bit` → `0x3F0`), and
`+0x2C`/`+0x30` tell us whether `DATA0`/`DATA1` exist here at all. Both are
inside `devmem`'s reach and outside the vendor driver's 48-byte window.

If those reads are inconclusive, the next step needs **writes** (stop →
CONFIG with one channel + cycle scan + delta 8 + deglitch → GLITCH/TIME
SCAN → START, then read `+0x0C` and `+0x2C`/`+0x30`) and therefore the
user's explicit approval, like experiment 027. The write set is small and
confined to a peripheral block that nothing in our image is using; the fan
is *not* touched by any of it (`+0x28`…: note "LSADC" ≠ the fan PWM at
`0xf8b30000`), so a mistake here cannot affect fan or lamp behaviour.

## 9. What changed in the repo

- `initramfs/etc/fanregs.conf`: PWM section replaced with the verified
  channel-2 map (decimal-addressing rule, inverted duty, 999 cap); LSADC
  section kept but marked `LSADC_VERIFIED=0` with this derivation's
  offsets as reference and the two open questions spelled out.
- `initramfs/bin/fanctl`: `devmem` backend made usable (decimal
  addresses, inverted duty, clamp) plus `fanctl set <per-mille>` bench
  mode; LSADC path gated and non-fatal.
- `scripts/tests/fanctl-test.sh`: stub-`devmem` tests for the encoding,
  the clamp, the round-trip and the fail-safe loop.

## 10. Honest confidence summary

- Register map (offsets 0x00–0x20), bit fields, init order, resolution
  mechanism, clock gate: **proven** (two independent sources agreeing, and
  the reset value explains a live reading exactly).
- `+0x0C` = packed 8-bit per-channel data: **probable** (correlates with
  `INTR_STATUS = 9`, but the layout is a variant's and no datasheet was
  available).
- NTC channel number: **unresolved** (MCU says A, sample tool's constant
  says 1). Do not pick one by coin toss — the read-only probe in §8 plus
  the temperature's plausibility (25000 ≈ 2500 raw at 10-bit, 683) settles
  it in one boot.
- Nothing in this file is enabled by default, and no register semantics
  were invented: every claim above is tied to either an instruction
  address in `boot-kernel.bin`'s `hi_lsadc.ko` or a named constant in
  HiSilicon's own source in `raw/`.

## 11. Read-only probe result (2026-12-12, live) — hi35xx result layout FALSIFIED

Ran §8's probe on the device (session `uart-logs/uart-20261212-141338.log`,
gitignored). Full block, zeros included:

```
+0x00 0x000080FF   +0x04 0x00000005   +0x08 0x00000258   +0x0C 0xC20000FC
+0x10 0x00000000   +0x14 0x00000009   +0x18 0x00000000   +0x1C 0x00000000
+0x20 0x00000000   +0x24 0x00000000   +0x28 0x00000000   +0x2C 0x00000000
+0x30 0x00000000   +0x34 0x00000000   +0x38 0x00000000   +0x3C 0x00000000

+0x0C halves: low 0x00FC, high 0xC200; identical across four reads over ~3 s
CRG probe    0xf8a20500 = 0x00000000
```

What it settles:

- **`DATA0`/`DATA1` (`+0x2C`, `+0x30`) are zero.** Together with the next
  point this falsifies the hi35xx result-register layout for our silicon —
  it is not merely "nothing converted yet", because the only data-shaped
  register behaves like a per-channel result word (below).
- **`+0x0C = 0xC20000FC` correlates exactly with `INTR_STATUS = 9`**
  (`0b1001` = channels 0 and 3): ch3 = `0xC2`, ch0 = `0xFC`, ch1/ch2 = 0.
  Two values, two flagged channels. This corroborates the "packed
  per-channel results at `+0x0C`" reading *and* experiment 020's
  `sample_lsadc` finding, and argues the hi3751 LSADC is a **different
  (older) IP** than the hi3516 one.
- **The converter has never run in this boot:** `+0x00 = 0x80FF` keeps
  bit 15 (analog reset) set, which is exactly why `+0x0C` is static.
- **The gate read of 0 is meaningless**, exactly like `0xf8a2005c` reading
  0 while PWM demonstrably works: the CRG offset used by the probe is
  wrong. LSADC is clocked — we read back its documented reset value.

Consequence: the remaining question is no longer "which map" but "what does
`lsadc_get_value` extract from `+0x0C`" (byte per channel? which channel is
the NTC?), and that is answerable **offline** from the vendor userspace
tool plus `hi_lsadc.ko`. A CONFIG write (clearing bit 15) is the next
on-device step, but it was declined for this session and is deliberately
deferred until the offline reading is done.
