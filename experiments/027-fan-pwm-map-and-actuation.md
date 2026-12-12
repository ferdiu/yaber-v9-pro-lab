# 027 — Fan PWM map corrected and actuated: fanctl can drive the fan

**Date:** 2026-12-12 · **Device writes: none to storage.** RAM-boot session;
the only writes were to the fan PWM **duty register** (hardware actuation,
explicitly approved for this test; U-Boot re-applies 570/1000 on the next
power cycle). Session logs: `uart-logs/uart-20261212-1142*.log` (local).

## Why this step, in this order

Experiment 026 left the kernel booted and `fanctl` running with
`BACKEND=stub`; the fan was spinning only because U-Boot had set
`pwmNo(0x2) freq(36000) duty(570) inv(1)`. Gate G4 needs us to drive it.
Per the user's rule, the hardware was probed **read-only first**, then
actuation was requested explicitly.

## Read-only probe — and what it disproved

`busybox devmem` rejects `0x`-prefixed high addresses (`devmem: invalid
number '0xf8b30000'`), so all reads/writes must pass **decimal** addresses;
the initramfs shell computes them correctly (`$((0xf8b30000))` = 4172480512).

Scanning the 4 KiB block at `0xf8b30000` for non-zero words gave a clean
structure: **four channels, stride 0x20**, channels 0/1/3 holding an
identical bootloader default (`0x00C7018F`, `0x18F`, `0xC7`), and channel 2
different:

| ch2 offset | value | meaning |
|---|---|---|
| `+0x00` | `0x00005DB0` | period << 4 = 1499 ticks (`54 MHz / 36 kHz − 1`), **no enable bit** |
| `+0x04` | `0x00002841` | duty count 644 << 4 **\| 1 (enable)** |
| `+0x08` | `0x000005DB` | period ticks raw (1499) |
| `+0x0C` | `0x00000284` | duty ticks raw (644) |

The inversion is arithmetic-proof: `1499 − 644 = 855 = 1500 × 570/1000`,
i.e. the register stores the **inverted** high time because U-Boot passed
`inv(1)`.

**Experiment 020's map was wrong in three ways:** the fan is PWM *channel 2*
(base + 2×0x20 = `0xf8b30040`), the enable bit lives in the **duty** register
(bit 0), not in the period register, and the stored count is inverted.

## Actuation (approved, in three steps)

| step | write to `0xf8b30044` | read-back | observation |
|---|---|---|---|
| 1 — no-op | `10305` (`0x2841`, the value already there) | `0x00002841` | write path correct, no physical change |
| 2a — 600/1000 | `9585` (`0x2571`) | `0x00002571` | **no audible change** (only +5% duty) |
| 2b — 900/1000 | `2385` (`0x951`) | `0x00000951` | **fan clearly audible, sped up** |
| 3 — restore | `10305` (`0x2841`) | `0x00002841` | back to stock |

Duty formula (inverted polarity, 36 kHz):

```
count = 1499 - 1500 * duty_per_mille / 1000
+0x04 = (count << 4) | 1
+0x00 = 1499 << 4                     (period; unchanged for 36 kHz)
```

**Conclusion: PWM actuation works — the fan is under our control.** Gate G4
is now half-closed: actuation done, temperature sensing still open.

## LSADC (temperature) — not usable yet

Read-only scan of the `0xf8007000` block:

| offset | value | note |
|---|---|---|
| `+0x00` | `0x000080FF` | exp 020 expected `0xFC012200` here |
| `+0x04` | `0x00000005` | |
| `+0x08` | `0x00000258` = 600 | ✅ matches exp 020 |
| `+0x0C` | `0xC20000FC` | reproducible |
| `+0x14` | `0x00000009` | |
| `+0x1C`, `+0x20` | **0** | start/enable **not set** → no conversion |

So the NTC path **cannot** be read passively: the block is uninitialised and
its layout only partly matches experiment 020. Obtaining a temperature
requires writing the vendor init sequence, and the map must be re-derived
from the vendor driver binary rather than guessed.

> **Refined 2026-12-12 (experiment 028 notes):** the map is now derived
> from `hi_lsadc.ko` plus HiSilicon's own `adc_hi35xx` driver in `raw/`.
> `+0x00 = 0x80FF` is the IP's documented CONFIG reset value (bit 15 = the
> analog circuit held in reset, which is *why* there is no conversion), the
> block is STOP (`+0x20`) → configure → START (`+0x1C`), `+0x04`/`+0x08` are
> GLITCHSAMPLE/TIMESCAN as written by the companion MCU, and `+0x14 = 9` is
> the interrupt status of channels 0 and 3. Two questions — the NTC's
> channel and the result-word offset — are still open; see that file.

## Consequence for fanctl

`fanctl` needs, in this order (**item 1 done 2026-12-12**, see
`experiments/028-lsadc-map-derivation-notes.md`):

1. corrected PWM constants + **decimal** addresses + inverted-duty formula
   (its current code uses hex addresses, which busybox devmem rejects, and
   no inversion — so the `devmem` backend could never have worked);
2. a re-derived LSADC init/read sequence (blocked on the vendor map);
3. until (2) lands, the thermal loop has no trustworthy temperature input,
   so `BACKEND` stays `stub` and the fan stays at the bootloader's 570/1000.

## Shutdown behaviour — the MCU owns the lamp, the fan and the rails

`/bin/busybox poweroff -f` (no `shutdown`/`poweroff` symlinks exist in the
initramfs, but the applets are compiled into busybox) worked at the SoC level:

```
[ 1366.352859] reboot: Power down
======== [PARAM] ========
SUSPENDTYPE: shutdown
GPIO GROUP 0x0..0x4 disable
====== [ARM power down] ======
===== [waiting for powerkey] =====
```

PSCI `SYSTEM_OFF` is functional: the kernel told the companion MCU "shutdown",
the MCU powered the ARM domain down and sat in standby until the power key.
**But the lamp and the fan kept running.** The MCU (slave core) owns the light
engine, the fan and the standby rails — `light on` is part of the MCU's own
parameter dump — and only stock `hwsysmanager` sends the deeper "power
everything off" request before the SoC dies.

Consequences:

- For lab sessions the practical shutdown is: physical switch / unplug, or
  boot Android and power off from there. `poweroff -f` alone leaves the lamp
  lit and the fan spinning, which also means the burn-in clock keeps running.
- "Turn the lamp off from our Linux" is an MCU-IPC (mailbox) task, not a
  register poke — a Phase 6 item, not a fanctl concern.

### Bonus: the MCU log names the LSADC registers

The same dump prints the ADC configuration the MCU programmed:

```
LSADC channel A enable / B,C,D disable
LSADC GLITCHSAMPLE: 0x5      <-- matches our read of +0x04 = 0x5
LSADC TIMESCAN: 0x258        <-- matches our read of +0x08 = 600
lsadc:6bit,data_delta=8,enable deglitch,power down,continue scan
```

So `+0x04` = glitch sample and `+0x08` = time scan, channel **A** is the
enabled one, and the block scans continuously once started. That is the
corroboration the LSADC map derivation needed (tracked in the experiment-028
notes).

## Safety notes

- The lamp is lit by the bootloader for the whole session (exp 026
  correction) — keep sessions short.
- Every write in this experiment was to a PWM duty register; no eMMC
  partition, no U-Boot env, nothing persistent. A power cycle restores
  U-Boot's own 570/1000.
- `duty 1000` clamps to an inverted count of 0; use 999 max in code to avoid
  a degenerate `0<<4|1` (= full-on) if the formula is ever changed.
