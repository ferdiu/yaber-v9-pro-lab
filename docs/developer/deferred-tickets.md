# Deferred tickets

A running list of issues and improvements found during development or reported
by code/security reviews, intentionally **not** addressed where they were
found. Tickets can also be opened on user request ("keep this in mind,
address later"). Each entry records provenance, severity, and status.

- Status: `OPEN` · `IN PROGRESS` · `DONE` · `WONTFIX`
- Severity:
  - `BLOCKER` — must be fixed before the affected feature ships
  - `HIGH` — real bug or security exposure, schedule soon
  - `MEDIUM` — should be fixed, no urgency
  - `NIT` — polish, hygiene, minor debt

## Counters

| Type | Meaning                              | Next ID |
|------|--------------------------------------|---------|
| SEC  | Security finding                     | SEC-1   |
| BUG  | Confirmed defect                     | BUG-2   |
| DEBT | Technical debt / code quality        | DEBT-2  |
| UX   | User-facing behavior / usability     | UX-1    |
| PERF | Performance concern                  | PERF-1  |
| DEC  | Open design question (needs a human) | DEC-4   |
| OPS  | Deployment / operations / migration  | OPS-1   |

## Conventions

- Heading: `### <TYPE>-<n> · <short title> · STATUS · SEVERITY · opened YYYY-MM-DD`
- Body: `**From:**` provenance (review/user, branch, commit, date),
  `**Problem:**`, `**Action:**`, dated `**YYYY-MM-DD note:**` updates,
  `**Resolved:**` when DONE.
- New tickets go under their type section (create the section if missing).
- IDs are never reused; counters survive compaction.
- DONE/WONTFIX tickets are removed only by compaction, never edited away.

## Compaction config

- Trigger: user request, OR automatically when this file exceeds **400 lines**
- Rule: remove `DONE`/`WONTFIX` tickets resolved more than **90 days** ago
- Never remove: OPEN/IN PROGRESS tickets, this header, the counters table
- Log each compaction in `## Compaction log` (date, tickets removed, lines before/after)

## Security (SEC)

## Bugs (BUG)

### BUG-1 · Device tree bootargs are inert — BL31 supplies the bootargs partition instead · OPEN · NIT · opened 2026-12-12
- **From:** first custom 5.10 boot, experiment 026 (`experiments/026-first-linux-boot-5.10.md`), observed live in `/proc/cmdline`.
- **Problem:** `kernel-dts/yaber-pro-v9.dts` declares `chosen/bootargs = "earlycon keep_bootcon console=ttyAMA0,115200 … rdinit=/init …"`, but none of it applies. The booter loads the `bootargs` partition to 0x17bcf000 (`chosen/pdmparam`: `bootargsPart=0x17bcf000,0x10000`) and BL31 passes that to BL33, so `/proc/cmdline` is the stock Android line. `earlycon`/`keep_bootcon` therefore never take effect (which is why the first boot's panic had no early log) and the DTS is actively misleading to the next reader.
- **Action:** make the DTS honest — either drop the inert `bootargs` and document the override next to `chosen`, or keep it as a commented record of what we *would* pass if bootargs ever became controllable. Changing the real cmdline is a partition write (see DEC-2's sibling constraint) and out of scope.

## Technical debt (DEBT)

### DEBT-1 · busybox devmem rejects 0x-prefixed high addresses · OPEN · NIT · opened 2026-12-12
- **From:** read-only fan probe, experiment 027; reproduced twice on the device.
- **Problem:** `busybox devmem 0xf8b30000 32` prints `devmem: invalid number '0xf8b30000'` (busybox v1.31.0) while decimal works. Every MMIO poke in the lab initramfs therefore relies on shell arithmetic (`$((0xf8b30000))`) to convert first. Easy to forget in a one-off command, and a silent parse failure reads back as `0x00000000`, which looks like a hardware answer.
- **Action:** either build a syscall-only `devmem2` (open/mmap/write/exit via `svc`, `-nostdlib` — no static ARM libc on the build host) or extend `scripts/check-tools.sh` with an assertion on the busybox behaviour so the workaround can never regress silently. Cheap alternative: a `/bin/peek` wrapper in the initramfs that accepts hex and converts.

## User experience (UX)

## Performance (PERF)

## Decisions (DEC)

### DEC-1 · UART standby wake key (remote power-on) · OPEN · NIT · opened 2026-12-12
- **From:** user request 2026-12-12 ("add a task for later when we are more confident with our hardware"), following the MCU parameter dump in `uart-logs/uart-20261212-115315.log` (local/gitignored) and experiment 027.
- **Problem:** the companion standby MCU can wake the ARM on a byte received on the console UART. Its dump prints `UART wakeup key: 0xff`, and `0xff` is the same unused-slot sentinel used for `LSADC ZERO` and the unused `LSADC POWERKEY1/2` pairs, so the key is almost certainly disabled — consistent with `auto wakeup flag: 0x0` and `TIMER WAKEUP: 0xffffffff`. The live wake sources are the power key and four IR keys (`0xf40bf708`, `0xeb14fd02`, `0x639cff00`, `0xbf40fe01`); the last observed resume was `====== [wake up by IR] ======`. The mechanism is plausible because the MCU keeps the console UART alive while the ARM domain is off (it keeps printing `stb gpio states` after `[ARM power down]`).
- **Action:** deliberately deferred until we are confident with the hardware. When picked up: while in standby (`[waiting for powerkey]`), send single bytes over the console UART and watch — not a storage write, so a disabled key simply does nothing. If a byte wakes it, record which one and whether it is framed. Only then consider *enabling* a key, which is an MCU standby-config write needing explicit approval plus a restore plan. Value: remote power-on for test cycles, which also shortens lamp-on exposure.

### DEC-2 · Lamp and fan stay on after PSCI poweroff — lamp control needs the MCU protocol · OPEN · MEDIUM · opened 2026-12-12
- **From:** shutdown test at the end of experiment 027; operator observed lamp and fan still running after `busybox poweroff -f`.
- **Problem:** PSCI `SYSTEM_OFF` works (`reboot: Power down` → `SUSPENDTYPE: shutdown` → `[ARM power down]` → `[waiting for powerkey]`), but the light engine, the fan and the standby rails belong to the companion MCU; only stock `hwsysmanager` sends the deeper power-off before the SoC dies. Consequence: every lab session is burn-in-limited because the bootloader lights the lamp and our Linux cannot extinguish it; sessions must end with the physical switch, an unplug, or a boot into Android.
- **Action:** find the ARM↔MCU channel (mailbox? which vendor `/dev/hi_*` node?) and where a lamp on/off request is expressed, starting from the archived ODM userspace (`cmdsrv`/`hwsysmanager`, experiments 006/007) rather than speculation. This is MCU IPC work, not a register poke, and any resulting request is hardware actuation requiring explicit approval.

### DEC-3 · LSADC: NTC channel and result-register offset still unresolved · OPEN · MEDIUM · opened 2026-12-12
- **From:** LSADC derivation, `experiments/028-lsadc-map-derivation-notes.md` (2026-12-12, from `hi_lsadc.ko` and the vendored `raw/device_soc_hisilicon/common/platform/adc/adc_hi35xx.{h,c}`), plus the companion MCU dump in `uart-logs/uart-20261212-115315.log`.
- **Problem:** the block layout is now derived and consistent (`+0x00` CONFIG with `0x80FF` = IP reset value, bit 15 = analog in reset; STOP `+0x20` → configure → START `+0x1C`; `+0x04`/`+0x08` = GLITCHSAMPLE/TIMESCAN as the MCU writes them; `+0x14` = INTR_STATUS flagged on channels 0 and 3). Two questions remain and block any thermal curve: **(a)** which channel carries the NTC — the MCU says "channel A" (bit 8) while experiment 020's constant `0xFC012200` implies channel 1 (bit 9); **(b)** whether the result word is `+0x0C` (what the vendor driver reads, but a *hole* in the hi35xx register map — medium confidence, argued only from the INT_STATUS correlation) or `DATA0/DATA1` at `+0x2C`/`+0x30`. Until both are settled, `fanctl` must stay `BACKEND=stub` and `LSADC_VERIFIED=0`; the fan keeps running at U-Boot's 570/1000.
- **2026-12-12 note:** provenance re-checked after review. `adc_hi35xx` is
  from the **hi3516/hi3518 camera SoCs**, not our `Hi3751V352F`, so "same IP"
  is an assumption — the offsets it supplies (notably `START 0x1c` /
  `STOP 0x20`) are **not** proven for our silicon. What is device- or
  binary-verified: `hi_lsadc` exists in our vendor kernel; `0xf8007000` is
  the only occurrence of that literal in the whole image (inside the
  `hi_lsadc` region); the MCU writes `GLITCHSAMPLE 0x5`/`TIMESCAN 0x258` to
  `+0x04`/`+0x08`; and `+0x00 = 0x80FF` equals the hi35xx CONFIG **reset**
  value. The hi3751 SDK in `raw/` ships no LSADC register definitions at all,
  only the clock gate. Treat the probe in 028 §8 as the arbiter.
- **Action:** one short read-only session using the probe in experiment 028 §8 — dump `+0x0C…+0x3C` and the clock gate `0xf8a20500` with decimal addresses (note DEBT-1), then, if the passive dump is inconclusive, one approved write of the CONFIG word with a single channel enabled and a re-read. Set `LSADC_VERIFIED=1` and `BACKEND=devmem` only after an on-silicon read-back matches a plausible NTC temperature.

## Operations (OPS)

## Compaction log
