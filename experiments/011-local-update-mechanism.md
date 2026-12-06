# 011 — The "Local Update" mechanism (and a root USB hook)

Date: 2026-12-06
Device writes: **none** (offline analysis of the verified backup)

## Why this step

The manual documents a `Local Update` menu but not its package format or
signature policy — a potential future delivery mechanism for custom
software, so worth understanding. All analysis on the backup images.

## What the update path actually is

### The ODM's real mechanism: `newlink_update.sh` from USB

`/vendor/bin/nl_usb_update.sh` runs **at every boot** (triggered by
`sys.boot_completed=1` in `vendor/etc/init/hw/init.bigfish.rc`) **as root**:

```sh
path=($(ls /mnt/media_rw))
for mountpoint in ${path[@]}; do
    shpath='/mnt/media_rw/'$mountpoint'/newlink_update.sh'
    if [ -e $shpath ]; then source $shpath $mountpoint; break; fi
done
```

i.e. **any USB stick containing `/newlink_update.sh` is sourced as root at
boot.** No signature, no prompt. This is simultaneously:

- a serious stock-firmware security hole (physical access ⇒ root), and
- a legitimate *delivery* channel the ODM itself uses — the same stick could
  stage a chroot environment or run diagnostics without touching eMMC
  (carefully: the hook itself writes nothing; what the script does is up to
  its author; still counts as "runs code on the device" for rule purposes).

Also present: `/data/local/nlsu/update_after_boot.sh` is sourced as root at
boot **if it exists** — a persistence hook, but placing it requires writing
to `/data` (out of scope under the current rules).

### The menu "Local Update"

The standard AOSP `/system/bin/updater` exists, and the recovery image is a
full Android recovery (18.5 MB kernel). The menu entry almost certainly
feeds an `update.zip` (or vendor `.img`) to recovery. **Signature policy:
undetermined** — the recovery ramdisk contents are embedded in the kernel
image and not yet unpacked; strings analysis of the compressed payload was
inconclusive. This is the remaining open sub-item; resolving it means
unpacking the recovery ramdisk offline (doable, deferred).

## Interaction with our plans

- For the USB-boot goal, `newlink_update.sh` is **not** a path to booting
  another OS (it runs after Android is already up), but it *is* a possible
  no-write way to run a root helper at boot — e.g. to launch a `kexec`
  experiment — *if* the user ever approves executing code via USB stick.
  Noted, not used.
- The recovery-path signature question stays open until the recovery
  ramdisk is unpacked.

## Verdict

Roadmap item resolved with findings; sub-question (recovery signature
checks) carried forward.
