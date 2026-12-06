# 006 — Projector-control inventory: how stock Android drives the hardware

Date: 2026-12-06
Device writes: **none**

## Why this step now

Before any custom-Linux plan can be taken seriously, I need to know how the
projector-specific hardware — panel output, light source, fan, keystone,
autofocus, IR — is actually driven today. If it all flows through documented
device nodes and vendor daemons, replicating it later is engineering; if it
flows through opaque userspace blobs with no visible interface, it's a
research project. Read-only `ps`/`getprop`/`/dev` listing answers this
cheaply.

## What I found

### Kernel interfaces: ~50 `/dev/hi_*` nodes

The monolithic kernel drivers from experiment 002 expose a comprehensive
device-node API — the full HiSilicon MSP (Media Service Platform) surface:

- Display/picture: `hi_disp`, `hi_vo`, `hi_pq`, `hi_tde`, `hi_panel`,
  `hi_hdmi(tx implied)`, `hi_hdmirx`, `hi_vpss`, `hi_dbe`
- Media: `hi_vdec`, `hi_omxvdec`, `hi_vfmw`-family (`hi_avplay`,
  `hi_sync`, `hi_adec`, `hi_aenc`, `hi_ao`, `hi_ai`, `hi_adsp`, `hi_amp`),
  `hi_demux`, `hi_jpeg`, `hi_vi`, `hi_vfe`
- Platform/control: `hi_sys`, `hi_module`, `hi_mmz` (`mmz_userdev`),
  `hi_gpio`, `hi_i2c`, `hi_pwm`, `hi_ir`, `hi_lsadc` (low-speed ADC —
  buttons/sensors), `hi_pm` (power management), `hi_wdg` (watchdog),
  `hi_otp`, `hi_sci`, `hi_cipher`, `hi_stat`, `hi_log`

**Key point:** every projector function has a character-device interface —
the same nodes the public SDK's binary libs (`libhifb`, `libpq`,
`libdrv_tde`…) talk to. So "drive the panel from custom Linux" = open these
nodes with the SDK's ioctls. The ABI is the risk (kernel-version-specific),
not the existence of an interface.

### Vendor daemons (stock userspace)

HiSilicon HAL services: `hwsysmanager@1.0`, `hwtvmw@1.0`, `hwgraphics@1.0`,
`hwaudio@1.0`, `hwandroidmediahal@2.0`, `hwdlnaservice@1.0`,
`hiavplayer` — plus ODM ("newlink") additions: `pqserver` (picture quality),
`cmdsrv` (command server — likely the projector-control RPC),
`xirisvc2.3.0` + `android_ir_user` (IR remote), `virtualkeypad`, and a
`boa-service` (the port-80 web UI). `cameraserver` runs — consistent with a
camera-based autofocus/auto-keystone sensor.

### Keystone & autofocus: properties, not drivers

`getprop` shows keystone is a **software PQ/DISP operation**, driven purely
by properties with live corner coordinates:

```
persist.hisi.keystone.enable=true
persist.hisi.keystone.lt=[104.8,1040.0]  rt=[1450.1,1054.7]
persist.hisi.keystone.lb=[79.8,255.0]    rb=[1445.1,245.3]
```

and autofocus/auto-keystone are ODM services configured via
`persist.newlink.auto_focus_*` / `persist.newlink.autokeystone_*` props
(including yaw/roll values — there is an orientation sensor in the loop).

### Not found

No `/sys/class/thermal`, no `hwmon`, no `leds` (beyond the eMMC activity
LED). **Fan and light-source control have no generic kernel interface** —
they must be driven through `hi_pwm`/`hi_gpio`/`hi_lsadc` by vendor daemons
(`hwsysmanager` is the prime suspect). That's the riskiest piece to
replicate: get fan control wrong and the lamp cooks itself. Any custom-Linux
milestone must keep stock thermal/fan behavior as a hard requirement, and
reverse-engineering `hwsysmanager`'s use of `hi_pwm`/`hi_lsadc` is a
dedicated future step.

## Where this left me

The control story is better than feared: well-defined device nodes +
property-driven keystone + identifiable daemons. The critical safety item
is fan/lamp thermal management via `hi_pwm`/`hi_lsadc` under
`hwsysmanager`. Next recon options: trace `hwsysmanager`/`cmdsrv` behavior
(read-only `strace`-style observation is not possible without pushing tools
— blocked by the no-write rule), analyze the `system`/`vendor` images
**offline** from the backup (host-side, zero risk), or move to UART prep.
Offline image analysis is clearly the best next move.
