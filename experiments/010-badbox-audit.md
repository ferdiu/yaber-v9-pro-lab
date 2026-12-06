# 010 — BADBOX 2.0 audit of the stock images

Date: 2026-12-06
Device writes: **none** (offline analysis of the verified backup)

## Why this step

The sibling project (experiment 008, reference 12) found preinstalled
BADBOX 2.0 ad-fraud malware on a WiMiUS P63 — same Hi3751V350 platform
family, different ODM firmware (Kystar). Since we have a complete offline
`system`/`vendor` dump, checking our own unit costs nothing but attention.

## Method

IoCs from the published analysis (package names and C2/task domains):
`com.android.media.module.services`, `com.ad.service`,
`com.google.kanku.lite`, `task.ad3g.com`, `task.ipmoyu.com`, plus
`zeasn`/`whale` launcher markers. Searched all app directories in both
images: `/system/app`, `/system/priv-app`, `/system/framework`,
`/product`, `/vendor/app`, and the live `/data/app` (empty — no
user-installed apps on this unit).

## Results

**No IoC matches.** Zero occurrences of any known BADBOX 2.0 indicator.

Stock app inventory is consistent with a legit vendor build:
HiSilicon base apps (`HiTvPlayer`, `HiPinyinIME`, casting `HBCastNew`),
ODM apps (`RGTPLauncher` — Rigal launcher, `NewLinkService`, `ZYCustomUI`,
`ZYBluetooth`, `NLSourcePlayer`, `NLHotkeyService`, `WTProvision`,
`TvTestingTools`) and AOSP standards.

One generic name checked out individually: `Service2.apk` — its dex shows a
Chinese utility stack (hutool, okhttp3, gson, freemarker, jcseg word
segmentation) with no ad-task or C2 strings; consistent with an ODM helper
service, not malware.

## Caveats

- This clears only *known* IoCs in *preinstalled* locations. A runtime
  audit (network connections from the stock launcher) is a separate,
  device-side question.
- If the projector is ever used online with the stock OS, the launcher and
  OTA channel remain trust decisions, not verified-safe components.

## Impact

No action needed. Noted for the record; the stock-image analysis arc
(006–010) is complete.
