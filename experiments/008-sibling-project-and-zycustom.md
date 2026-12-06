# 008 — The sibling-project goldmine and our own `ZYCustom.ini`

Date: 2026-12-06
Device writes: **none** (host-side research + reading the verified backup)

## Why this step now

Experiment 007 showed the ODM layer is `newlink`-branded. That name is the
search key that generic "hi3751" queries were missing — so I went looking
for other documented products from the same ODM before doing any more
blind reverse engineering.

## The sibling project

Found: [`Vibhav-Aggarwal/hi3751v350-projector`](https://github.com/Vibhav-Aggarwal/hi3751v350-projector) —
teardown-grade documentation of **Whale OS projectors on the same
Hi3751V350 + Newlink ODM board family** (Newlink LT6XX / `KJM_LT603_K240`,
sold as EGate Atom 4X, WIMIUS P62, etc.), captured live over ADB the same
way we did. Their docs independently confirm and extend our findings:

- Same access path (ADB :5555, root), same U-Boot 2019.07, same
  `selinux=permissive`, no AVB — matches our experiments 001/003.
- Same partition *map*, **different sizes**: their unit has an 8 GB eMMC
  (`system` 2500M, `userdata` p26 3584M) vs our 3.64 GiB (`system` 1226M,
  `userdata` p25 1963M). Third independent confirmation (after
  kolezka/NL5H00X) that this platform ships in 4 GB and 8 GB storage
  variants — partition offsets are never portable between them.
- Their hardware doc decodes the vendor "personality" file
  **`/vendor/etc/ZYCustom.ini`**: fan part (DFH8025S PWM, no tach), focus
  stepper (28BYJ-48 on 4 GPIOs, ~2400 steps), accelerometer (SC7A20TR — no
  gyro, hence vertical-only auto-keystone), NTC thermistor with an 80 °C
  hard power-off, LED PWM with thermal derating.

## Our own `ZYCustom.ini`

The file exists on **our** unit too — extracted from the backed-up
`vendor.img` (now at `artifacts/captures/vendor-etc-ZYCustom.ini`, scanned:
no personal data). Ours matches the family structure and gives this unit's
own values:

- **Fan:** PWM mode (not GPIO), 36 kHz, duty table
  `570, 650, 730, 815, 900, 1000` — the exact thermal curve a custom Linux
  must implement via `HI_UNF_PWM_*` → `/dev/hi_pwm` (see 006/007).
- **Focus motor:** 4-phase GPIO stepper on `GPIO4_6, GPIO4_5, GPIO7_0,
  GPIO4_3`, with lens limit switches on `GPIO2_7`/`GPIO4_2`.
- **NTC thermistor:** Steinhart-ish constants baked in
  (`FW_NTC_B=3345.646939`, `FW_NTC_LNa=-8.964791936`),
  `FW_MAX_TEMP=120000` (milli-°C → 120 °C), protection enabled with
  immediate-poweroff option.
- Keystone/AF parameters consistent with the live properties from 006.

This is the thermal-safety data that experiment 006 flagged as the hard
requirement for any custom OS — now fully specified, from our own unit.

## What this closes and what remains

Closes: ODM identity (007), fan/thermal mechanics, focus-motor interface,
IR map (their `atv-etc-key.xml` is directly comparable), and a
community-proven set of "what a rooted 1 GiB arm32 unit can run".

Still open: UART access (Phase 4), a RAM-only OpenHarmony-5.10 boot attempt
(Phase 5), EXT_CSD (blocked on push exception), and the display-driver
kernel source (HiDPTSmartSDK V2R1 remains unleaked; the CSDN build-command
post proves it exists in the wild: `make menuconfig
SDK_CFGFILE=configs/hi3751v350/hi3751demo_hi3751v352F_android_32bit_1024M_cfg_e1.mak`
— note `hi3751v352F`, the same silicon variant named in our `fastboot.img`
DDR-training strings, 32-bit / 1024M — exactly our configuration).
