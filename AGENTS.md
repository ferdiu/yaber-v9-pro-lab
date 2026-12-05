# AGENTS.md

## What this repo is

A reproducible research lab for **booting Linux from USB on a YABER Pro V9
projector** (HiSilicon `hi3751`/`bigfish`, Android 9, product ID `NL5H00X`).
Docs + scripts only; there is no build system. Read `README.md`,
`docs/ROADMAP.md`, and the first-person diary in `experiments/` before
changing anything.

## Safety rules (absolute)

- **User mandate: NO write operation of any kind on the device — even after
  backups exist — until the user explicitly says so.** No partition writes,
  no `force_ro` changes, no U-Boot env edits, no `adb push` to rw mounts, no
  "harmless" tests. If a step seems to require a write, stop and ask.
- All device commands must be read-only. The only sanctioned transfer is
  **from** the device (e.g. `adb exec-out ... cat`).
- Never run scripts/offsets from the public `kolezka/NL5H00X` repo: its unit
  has a different eMMC size and partition geometry.
- Keep ADB (TCP/5555) off any untrusted network.
- **Never commit personal data**: serial numbers, MAC addresses, Wi-Fi
  credentials, LAN IPs. Raw dumps (`artifacts/backups/`, `*.img`) are
  gitignored for this reason — do not force-add them. `.env` is gitignored;
  committed docs must use `$DEVICE`, never a literal address.

## Working with the device

```bash
./scripts/check-tools.sh          # verify adb/dtc/... exist first
cp .env.example .env              # set DEVICE=ip:5555 (gitignored)
./scripts/adb-device.sh 'id'               # shell user
./scripts/adb-device.sh --root 'id'        # via vendor su 0 (NOT an unlock)
./scripts/adb-device.sh --root --raw 'cat /proc/cmdline'
./scripts/backup-partitions.sh -s          # verified boot-chain backup
```

- Default shell is `uid=2000`; prefix with `--root` (i.e. `su 0`) for
  hardware/sysfs reads. SELinux is `Permissive`.

## Facts that are easy to get wrong (verified — don't re-derive)

- `/sys/block/mmcblk0/size` is in **512-byte sectors** → user area is
  **3.640625 GiB**, not ~7.28 GiB.
- System is **32-bit** (`armv7l`) despite 64-bit-capable Cortex-A53 cores.
- `fastboot` partition = the U-Boot 2019.07 bootloader, **not** the Android
  fastboot protocol.
- Vendor `su 0` comes from the `userdebug` build ≠ unlocked bootloader.
- Menu `Boot Source Option` = HDMI/AV input selection, not a boot menu.
- Projector-critical drivers (`hi_fb`, `hi_pq`, `hi_tde`, `hi_demux`,
  `hi_mmz`) are **built into the kernel** — no `.ko` exists to reuse.
- The running FDT is supplied by the bootloader; it is not a blob in any
  partition. The authoritative copy is `artifacts/captures/fdt.dtb`/`.dts`.

## Repo conventions

- Evidence from the device goes in `artifacts/captures/` as **text** (dtb
  decompiled to `.dts`), hashed into `SHA256SUMS`.
- Diary entries live in `experiments/NNN-slug.md`, first person, each
  recording: date, "device writes: none" status, *why this step in this
  order*, commands, findings, and what it unlocked next.
- `docs/ROADMAP.md` is the status source of truth — update it in the same
  change as any diary entry that advances a phase.
- Suggest a conventional commit message after doc changes; the user commits.
