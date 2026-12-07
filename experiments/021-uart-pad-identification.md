# 021 — UART pads identified (physical inspection, no soldering)

**Date:** 2026-12-07 · **Device writes: none** (inspection + voltage
measurement only; cover opened, nothing connected to a host, nothing
written)

## Why this step, in this order

Phase 4 is gated on board documentation (ROADMAP), and the only prior
silkscreen data point — `NL-5H000-MAIN-V1`, 2 UART pads + USB pads —
came from a **sibling unit** in the Elektroda thread (ref #13), not
from this board. Before attaching anything, the pads on *this* board
revision had to be located and their logic level measured. UART-PREP
§3 requires exactly this: photograph first, identify with the
multimeter, never by assumption.

## Findings

1. **Board revision differs from the sibling:** silkscreen reads
   **`NL-5H045-MAIN`**, not `NL-5H000-MAIN-V1`. All software-verified
   facts (product ID `NL5H00X`, eMMC geometry, boot chain) stand — they
   came from this unit — but all *layout* claims from the Elektroda
   sibling are downgraded to hints: pad position/order does not
   necessarily carry over.
2. **UART header is present and silkscreen-labeled: TX, RX, GND** —
   three pads located roughly in the middle between the two HDMI
   ports; no pinout guessing needed. The sibling's "2 UART pads +
   USB pads" description roughly matches what is on this board.
3. **Logic level is 3.3 V, verified by measurement:** with the board
   briefly powered, black probe on the pad labeled GND, red probe on
   the pad labeled TX → **steady 3.31 V** (idle-high UART TX). This
   simultaneously confirms the 3.3 V logic level (no 1.8 V stop
   condition per UART-PREP §3.4) and, since the reading was taken
   *across* the two labeled pads, confirms the GND label is genuine —
   a clean logic-level voltage cannot be measured against a pad that
   is not actually ground.
4. **Adapter selected:** DSD TECH USB-to-TTL, CP2102 (3.3 V logic on
   TXD/RXD). Only GND, TXD, RXD will ever be used; the 3.3 V and 5 V
   pins stay disconnected (UART-PREP §6).

## Photos

Full-board and UART close-up photos are archived under
`docs/pictures/` (`pcb/`, `pcb/zoom-in/`, `pcb/zoom-in-uart/`, plus
`disassembly/` and `power-supply/` reference sets). Reviewed by the
user for sensitive content and stripped of metadata before commit.

## Deliberately skipped / deviations from UART-PREP

- The §3.4 continuity check (GND pad vs. USB shield) was skipped with
  user approval: the TX–GND voltage measurement across the labeled
  pads already proves the GND reference (see finding 3).
- No adapter wires attached yet — first contact will be the passive
  sniff (§4): GND + device-TX→adapter-RXD only, adapter TXD floating.

## What this unlocks

- Phase 4 checkbox 1 (board documentation for this exact revision) is
  satisfied.
- Next step: passive boot-log sniff at 115200 8N1 (fallbacks
  57600/38400/921600 if garbage), expecting the U-Boot 2019.07 banner;
  wedged cables instead of soldering are approved, with strain relief
  so contacts cannot migrate onto neighboring pads.
