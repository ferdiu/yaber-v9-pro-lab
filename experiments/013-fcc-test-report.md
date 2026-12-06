# 013 — FCC test report 2A4K9-U5 (offline verification)

**Date:** 2026-12-06 · **Device writes: none** (offline document work)

## Why this step, in this order

The FCC filing for `2A4K9-U5` had been on the references list since the
beginning (as the *model-difference declaration* and the *internal
photos*), but only as third-party web pages (fccid.io mirrors). Before
Phase 4 (UART) — where board-level claims start to matter — I wanted the
primary source archived locally and the claims checked verbatim, rather
than trusting a mirror's summary.

The user had downloaded the full PDF (60 pages) and confirmed by eye
that its photo pages are test-setup evidence (the EUT positioned for
RF measurements) — they prove the device was actually tested, but show
no PCB, so this entry records only what the *text* actually proves.

## The document

- **Archived:** `artifacts/reference/fcc-2A4K9-U5-test-report.pdf`
  (sha256 `b58a9ef7…c5f2`, 1.6 MB, 60 pages).
- FCC ID **2A4K9-U5**, applicant **YABER TECHNOLOGIES CO., LIMITED**.
- Test report no. **18220WC20023803**, Shenzhen Anbotek Compliance
  Laboratory; standard FCC Part 15 Subpart E (UNII), method
  ANSI C63.10:2020.

## What it proves (verbatim evidence)

1. **Pro V9 is in the certified model list.** The report covers
   "V5, U5, V6, Pro V7, K1, … Pro V8, Pro Y7, Pro Y8, **Pro V9**, Pro
   V11, …" — dozens of SKUs. Our unit is squarely inside the filing.
2. **All listed models are the same hardware.** The report states:
   *"(Note: All samples are the same except the model number, so we
   prepare "V5" for test only.)"* — the strongest manufacturer-side
   confirmation that Pro V9 shares the V5/U5 board. This upgrades
   reference #6 from "declaration" to "tested statement".
3. **Radio/antenna inventory:** Bluetooth BDR+EDR on a **PCB antenna**;
   Wi-Fi 2.4G/5.2G/5.8G on **FPC antennas**, 2 dBi peak. Matches the
   two-antenna layout a board inspection should expect.
4. **Power rating:** input 100–240 V~, 50/60 Hz, **50 W** — consistent
   with the LED-lamp class of the unit (relevant context for the
   ZYCustom fan-curve thermal budget from experiment 008).
5. Nothing about boot, flashing, eMMC, or UART — FCC RF reports don't
   cover that. **No new boot-path evidence.**

## What it does *not* give us

- The photo pages are **test-setup photos** (EUT placement for the RF
  measurements) — they prove the unit was physically tested, but show
  **no PCB**, so they are no help for UART pad location. Pad location
  still rests on the Elektroda thread evidence (reference #13:
  `NL-5H000-MAIN-V1` board, 2 UART pads + USB pads) and will need
  physical inspection in Phase 4.

## What this unlocks

- Reference list updated: items 6–7 now point at the archived primary
  source instead of relying solely on fccid.io.
- Phase 4 (UART access) remains the next hardware gate; the board is
  confirmed identical-in-design to the U5 photos already on file, so
  those photos remain a legitimate candidate lead for pad location.
