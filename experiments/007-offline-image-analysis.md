# 007 — Offline dissection of the stock `system`/`vendor` images

Date: 2026-12-06
Device writes: **none** (host-side; images from the verified backup, read
with `debugfs` — no mounting, no device contact)

## Why this step now

Experiment 006 mapped the live control surface (`/dev/hi_*` nodes, daemons,
properties) but left the mechanism questions: which binary touches
`hi_pwm`, what the vendor services actually are, and who the ODM is. All of
that is answered by the files already sitting in the verified backup — no
reason to touch the device at all. `debugfs` reads the ext4 images directly;
the sandbox forbids loop mounts, and debugfs turned out to be the better
tool anyway (no root needed, no accidental writes possible).

## What I found

### The ODM is "newlink", brand "Rigal"

`/vendor/build.prop` says `ro.product.vendor.brand=Rigal` and the ODM
property namespace is `newlink` throughout. Rigal is a known projector OEM —
consistent with the "Guangzhou Shiyuan" ODM lead from the MAC OUI in
experiment 001.

### Focus/keystone hardware confirmed

- `zysys.projection.has.motor_focus=1` — **motorized focus** exists.
- `vendor.newlink.sensor.type=6dsensor` — a **6-axis IMU** feeds the
  auto-keystone (matching the yaw/roll properties seen live in 006).
- `vendor.newlink.Camera_Type=1`, `camera_self_test`, `camera_ratio=1.15`,
  `gprojcr_focal=155` — camera-based autofocus, parameters baked in.
- `vendor/bin` contains purpose-built ODM tools: `breathlight`,
  `logo_keystone`, `ir_user`, `virtualkeypad`, `pqserver`, plus HiSilicon
  sample tools (`sample_gpio_dir`, `sample_dvbplay_ir`).

### Fan/lamp control: `cmdsrv` speaks the HiSilicon PWM API

`cmdsrv` (the command server already seen running in 006) links against the
HiSilicon unified PWM interface — its strings include `HI_UNF_PWM_Init /
SetAttr / SendSignal / DeInit` and even a usage example
(`sample_pwm 0 36000 500`). So the fan (and possibly lamp driver enable)
path is: Android/ODM → `cmdsrv` → `HI_UNF_PWM_*` → `/dev/hi_pwm`. That's a
concrete, documented-API control path to replicate for any custom Linux —
the safety-critical item from experiment 006 now has a mechanism, not just a
name.

### Boot/config files

The system image is system-as-root (init files at `/`), sepolicy and
`file_contexts` are plain text — SELinux is permissive anyway. Nothing in
the init RCs contradicts the boot-chain picture from 003/004.

## Where this left me

The stock-software picture is essentially complete: HiSilicon MSP base +
`newlink`/Rigal ODM layer (focus motor, IMU keystone, camera AF, breath
light, `cmdsrv` PWM control). For a custom Linux the replicable set is now
explicit: `/dev/hi_*` ioctls via public SDK libs + `HI_UNF_PWM_*` for
fan/lamp. The remaining big-ticket items are all boot-path work: UART
(Phase 4), then a RAM-only 5.10 boot attempt (Phase 5). Open recon threads:
full HiDPTSmartSDK V2R1 leak (display kernel drivers), EXT_CSD (blocked on
push exception).
