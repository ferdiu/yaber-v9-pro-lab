# 020 — PWM/LSADC register map reverse-engineered (G4 prerequisite)

> **Correction (2026-12-12, experiment 027) — the PWM half of this map is
> WRONG in three ways, proven read-only on silicon and then by actuation:**
> the fan is **channel 2** (`base + 2*0x20` = `0xf8b30040`), the enable bit
> lives in the **duty** register (`+0x04` bit 0) not the period register, and
> the duty is stored **inverted** (`count = 1499 - 1500*duty/1000`). The
> LSADC half is unverified and its observed layout only partly matches
> (`+0x08` = 600 confirmed; `+0x00`/`+0x0C` do not), and the block is
> uninitialised at boot (`+0x1C`/`+0x20` = 0). Do not arm the `devmem`
> backend from this document — use experiment 027.

**Date:** 2026-12-06 · **Device writes: none** (see mknod note below)

## Why this step, in this order

Gate G4 (fan control verified before the lamp may ever be enabled)
needs the `fanctl` devmem backend filled with *real* register
addresses — never guessed (USB-BOOT-PLAN). The 5.10 phoenix patch has
no PWM/LSADC drivers and the FDT has no nodes, so the truth lives in
the vendor 4.9.127_s5 kernel binary. This is offline RE work, done now
so the first UART boot can flip `BACKEND=devmem` immediately.

## Method

1. Extracted the piggy (gzip at `0x4133`) from the backed-up
   `boot-kernel.bin` → `vmlinux-piggy`.
2. `/proc/kallsyms` on the device is zeroed (`kptr_restrict=2`), so:
   **`vmlinux-to-elf`** recovered the full kallsyms table from the
   token stream (base `0xc0008000`) → analyzable ELF with symbols.
3. Disassembled `pwm_drv_init`, `pwm_get_regs`,
   `pwm_set_attr_ioctl`, `pwm_set_enable`, `pwm_get_attr`,
   `lsadc_drv_mod_init`, `lsadc_set_param`, `lsadc_set_config`,
   `lsadc_get_value`, `lsadc_get_config_value`.
4. Cross-checked the LSADC user config against the vendor's own
   `sample_lsadc` binary (constants extracted from its `.text`).

## Findings — the register map

### PWM engine (fan) — base `0xf8b30000`, 4 KiB

| offset | meaning |
|---|---|
| `+0x00` | PERIOD\|ENABLE: bits[31:4] = `(54 MHz / freq) − 1`, **bit0 = enable** |
| `+0x04` | DUTY: bits[31:4] = `period_count × duty‰ / 1000` |

- Input clock **54 MHz** (literal `0x0337f980` in `pwm_set_attr_ioctl`).
- 36 kHz (stock fan freq): period_count = 1500 →
  `PERIOD = (1499<<4)|1 = 0x5DB1`; duty 570‰ → `DUTY = 855<<4 = 0x3570`.
- Chip version gate: this encoding is the `0x110` (hi3751v350) path;
  group/channel are validated (group 0-1, ch 0-7) but the register
  selection ignores them — single engine.
- Clock gate: CRG `0xf8a2005c` bit3 `pwm0_cken`, bit19 `pwm0_srst_req`
  (CRG base from the FDT `hisilicon_clock` node). The fan spins at
  power-on, so the gate is already open; **we never touch it or reset**.
- `pwm_set_enable` is RMW on bit0 of the PERIOD register.

### LSADC (NTC, channel 1) — base `0xf8007000`

| offset | meaning |
|---|---|
| `+0x00` | CONFIG: `0xFC012000 \| (ch-mask << 8)`; ch1 → `0xFC012200` |
| `+0x04` | 0 |
| `+0x08` | 600 (vendor sample timing value) |
| `+0x20` | write 1 **before** config (vendor order) |
| `+0x1C` | write 1 **after** config |
| `+0x0C` | **DATA** — latest conversion (this is what `lsadc_get_value` reads) |

- CONFIG bit-fields (from `lsadc_set_config`): struct fields map to
  bits [7:0] glitch filter, [8:11] channel mask, [13][14][15][17]
  flags, [20:23] + [24:31] timing; constants `1,1,0,0,0xFC,0,1,0` and
  timing 600 harvested from `sample_lsadc`.
- **ADC full-scale unverified**: assumed 10-bit (1023) like other
  HiSilicon LSADC IP. Validation step on first lab boot: at ~25 °C
  the divider gives ~2.21 V → raw ≈ 683 (10-bit) vs ≈ 2731 (12-bit).

## Device interaction notes (all read-only, as mandated)

- Powered on with user approval; read `/proc/iomem`, `/proc/kallsyms`,
  properties, sysfs. `zysys.light_temp` live (~51-53 °C) confirms the
  stock thermal path works.
- **No `/dev/mem`** on the device (`CONFIG_DEVMEM=n` or no node). User
  approved a one-time volatile `mknod /dev/mem c 1 1` — kernel refused
  ("No such device or address": devmem is compiled out). Node removed
  immediately (`rm -f /dev/mem`). Nothing persisted.
- Vendor `sample_lsadc 1` cannot open `/dev/hi_lsadc` (exclusively
  held by the stock thermal service; we did not disturb it).

## Changes

- `initramfs/etc/fanregs.conf`: real addresses/values filled in
  (BACKEND stays `stub` by default — flip to `devmem` at G4).
- `initramfs/bin/fanctl`: devmem backend rewritten to the vendor
  encoding — LSADC init sequence (timing→start→config→enable), DUTY
  written before PERIOD|ENABLE so the fan never enables with duty 0.

## What this unlocks

- **G4 is now only gated on G1** (UART): the first lab boot can run
  `fanctl daemon` with `BACKEND=devmem` and validate against the real
  fan/NTC. Remaining validation checklist for that session:
  1. read `0xf800700c`, check plausibility vs ambient → settle
     `LSADC_MAX` (1023 vs 4095);
  2. confirm fan RPM audibly tracks a duty change (375‰ vs 1000‰);
  3. only then is G4 passed.
