# Multisway promo: motion borrowed from the trailer references

> **Status, 2026-11-26: superseded for timing.** This file records how the techniques were measured from the trailers and matched in the 48 s cut. After review, the product owner found that cut too fast. The 80 s promo keeps the techniques (A–G), but no longer holds their rows to ±80 ms of the references. It uses slower springs, continuous paths and the music's beat grid instead; see "Motion techniques" in README.md. The tables below describe the earlier cut.

**Target:** techniques picked from 25 startup launch trailers. The trailers are in a local folder outside the repository.

**Evidence (local only, ignored by Git):** `.reanimate/trailers/`. It holds:
- a survey sheet for each trailer (`survey/<id>/sheet.jpg`);
- the chosen segments (`ref/`, and `ref30/` at 30 fps);
- the compare reports and sheets for each round (`compare-N/`);
- the round script (`verify.sh`).

**Destination:** the Remotion composition `promo` in `Promo/src/promo/`. It uses React with `interpolate`-style keyframes from `src/lib/anim.ts`.

**Fidelity:** mixed.
- **Copied:** the borrowed techniques, at motion-faithful level: trigger, order, stagger, timing (±80 ms), easing family, and travel relative to element size.
- **Ours:** content, copy, colours, fonts and the UI, which stay Multisway's.
- **Not used:** no footage, audio, logos or copy from the references.

**Reference capture:** `bun frames.ts --in <video> --start … --end … --fps 15 --width 480`.

Note: on this exFAT SSD, `frames.ts` counts AppleDouble `._*.png` files as frames. Delete them before running `sheet.ts`.

## Techniques picked, and why

| # | Technique | Source (segment) | Used for |
|---|---|---|---|
| A | Fixed label over fast background beats; one word in an inverse box | Alkera 0:01.1–0:05.1 (`ref/alkera-inverse`) | Cold open: "Your reference keeps getting [buried.]" over cuts of windows piling up |
| B | Words appear one by one; an inverse box appears at full width, and the words fill it | Alkera 0:05.2–0:06.3 | "Give every window [its own place.]" |
| C | Logo build: glowing strokes draw the outlines, the fill comes in, the wordmark reveals beside the mark, then a fly-through into the product | Studio 3.0 0:00–0:06.3 (`ref/studio-logo`) | The Sway mark builds, "Multisway" reveals, and the camera flies through the front window into the desktop |
| D | Two-tone headline, words appearing one by one (fade only), the second phrase in the accent colour; caption swaps fade out | Trellis 0:41.5–0:44 (`ref/trellis-head`); Routant 0:38.7 | Every desktop scene's caption |
| E | UI isolation: the window's frame shrinks to one panel floating on black with a rim glow, then its content fades in | Studio 3.0 0:13–0:14 (`ref/studio-panel`) | Pill → tab bar shown large on its own |
| F | Feature list: the product shifts right, list items fade in staggered on the left, then light up in turn | Studio 3.0 0:07.5–0:09 (`ref/studio-list`) | "Also built in" list beside the layout menu and linked-resize demos |
| G | End card: the mark draws itself, the wordmark slides out from behind it, the lockup rises as the CTA appears, the cursor glides in and clicks the CTA | Luca IQ 1:42.9–1:46.5 (`ref/luca-cta`) | Multisway end card with "Join the private beta waitlist" |

Seen but not used:
- **Live-action founders, archival footage and robots** (most YC launch videos): we have no footage, and shouldn't use theirs.
- **Routant's lens transition:** it only works as a logo reveal.
- **Big stats** (Hickory, Reconero, OpenLake): there are no measured numbers to show; HANDOFF doesn't allow performance claims.
- **Glitch and light-streak looks** (Hue, GrayPass, ClaimKit): off-brand for a calm Mac utility.

## Timeline rows (re-read at 30 fps from `ref30/`; t = 0 at each technique's trigger)

| # | element | property | from → to | start ms | duration ms | easing | stagger | source (30 fps frames) |
|---|---|---|---|---|---|---|---|---|
| A1 | label chip | opacity | 0 → 1 | 133 after the first background cut | 100 | linear | – | a-label f3 cut, f7–f9 fade |
| A2 | background beat | hard cut | – | about every 700 | 0 | cut | 0.80, 0.74, 0.73, 0.60, 0.60 s gaps | 15 fps sheet: 1.13, 1.93, 2.67, 3.40, 4.00, 4.60 s |
| A3 | label chip | opacity | 1 → 0 | – | 100 | linear | – | a-card2 f2–f5 |
| B1 | words before the box | opacity | 0 → 1 | 100 after A3 ends | 67 each | linear | 100 ms | a-card2 f8, f11 |
| B2 | inverse box | light grey → ink, already at full width | – | 100 after the last word before the box | 100 | linear | – | a-card2 f14–f16 |
| B3 | words in the box | opacity | 0 → 1 | the first word arrives with the box | 33–67 each | linear | 111 ms (3, 4, 3 frames) | a-card2 f14, f17, f21, f24 |
| B4 | card | hold, then hard cut | – | – | 1800 (ours trimmed to 700) | cut | – | a-exit f19 |
| C1 | mark outlines | stroke traced from two ends | 0 → 1 | 170 | 360 | ease-out | 2 strokes together | c-strokes f2–f13 |
| C1b | camera | scale | about 3 → 1, held, then a bell ease | 300 (zoom out from f9) | 500 | ease-in-out (round 2; first read as ease-out) | – | c-strokes f5–f24 |
| C2 | mark fill | gradient → solid | 0 → 1 | 530 | 670 | ease-in-out | – | c-strokes f13–f33 |
| C4 | wordmark | reveal from behind the mark (the mark moves aside) | hidden → shown | – | 300, then a 170 gap widen | ease-in-out | – | c-word f2–f11, f11–f16 |
| C5 | camera | scale (fly-through) | 1 → about 12 | – | 330 | ease-in | – | c-fly f7–f17 |
| C6 | product | edge lights, then content opacity | 0 → 1 | +33 after C5 | 130 edges + 270 content | ease-out | – | c-fly f18–f22, f24–f32 |
| D1 | headline words | opacity (no movement) | 0 → 1 | 67 | 67–100 each | linear | 100 ms per word, the accent phrase included | d-head f2, f5, f8, f11 |
| D2 | caption swap | whole caption opacity | 1 → 0 | – | 200 | linear | – | trellis 10 fps f19–21 |
| E1 | frame | clip from the window to a panel | full window → panel | 300 | 200–300 | ease-in-out | – | e-iso f9–f15 (round 6 re-read) |
| E2 | panel content | opacity, rows top to bottom | 0 → 1 | 530 | 470 | ease-out | rows staggered | e-iso f16–f30 |
| E3 | panel content (exit) | opacity | 1 → 0 | – | 330 | linear | – | e-exit 15 fps f4–f9 |
| F1 | product | x shift right | 0 → about 10 % of the frame width | 0 | 267 | ease-out | – | f-list f0–f8 |
| F2 | list items | opacity 0 → 0.5, then 0.5 → 1 | – | 300 | 100, then 200 | linear | 100 ms (3 frames) | f-list f9–f36 |
| G1 | mark | stroke draw-on, rising into place | 0 → 1 | 33 (cut) | 230 | ease-out | – | g-cta1 f1–f8 |
| G2 | wordmark | slides out from behind the mark | hidden → shown | 900 | 330 | ease-out | – | g-cta1 f27–f37 |
| G3 | lockup | translateY up | 0 → about −6 % of the frame height | 1650 | 200 | ease-in-out | – | g-cta2 f0–f6 |
| G4 | CTA button | rises from below the frame | off-frame → rest | 1683 | 170 | ease-out | – | g-cta2 f1–f5 |
| G5 | badge (ours: tagline) | opacity | 0 → 1 | 1783 | 200 | linear | – | g-cta2 f4–f10 |
| G6 | cursor | enters, then moves to the button | off-frame bottom right → button | 1983 | 470 | ease-out | – | g-cta2 f10–f24 |
| G7 | button | press: ripple 170, lighten 200 | – | 3050 | 200 | ease-out | – | g-cta2 f42–f47 |
| G8 | cursor | leaves | button → bottom left | 3320 | 330 | ease-in | – | luca 15 fps 4.20–4.53 s |

## Deviations decided up front
- **F3:** Studio brightens its items progressively. Ours also marks the active item, and it stays active for as long as its demo runs (about 2.5 s). The last three step at 333 ms.
- **C:**
  - The waiting window's 15° swing (1000–1500 ms, ease-out) is our addition, because the mark has three shapes.
  - Studio's "3.0" morph and long holds are left out, so the desktop appears by about 7 s.
  - The wordmark sits to the right of the mark, mirrored from Studio.
- **E:** the panel growing back into the full desktop after E3 is our addition. Studio cuts to the next panel instead.
- **G:** the mark's fill fading in after the strokes (200 ms) is our addition; Luca's mark is line art.
- **G:** Luca swaps the button label to its URL after the click. We have no domain yet (`TODO(domain)`), so the label stays.

## Additions (ours, not from the references)
Shift-drag snapping, stacks with the pill, tab drag and cancel, the desktop and windows. All of these come from the existing Multisway scenes.

## Verification (round 6)

**Method:**
- **Rendering:** the promo is rendered to internal storage.
- **Extraction:** for each technique, a 30 fps window of the clone is aligned to the reference window's trigger (`.reanimate/trailers/verify.sh`).
- **Whole-window timing:** `compare.ts --offset 0`.
- **Row timings:** reference-over-clone frame strips (`strips.sh` → `.reanimate/trailers/strips-6/`), read frame by frame. All of `.reanimate/` stays local and is ignored by Git.

Each row is marked as one of:
- **read**: compared on the round-6 strips or compare sheets;
- **construction**: the clone's keyframes are set to the reference's measured frames, but no strip compares them;
- **not compared**: no clone window was extracted for it.

| Row | Reference | Clone | Error | How checked | Result |
|---|---|---|---|---|---|
| A1 label in | f7–f9 after the cut | f4–f7 after the cut | −100 ms | construction | pass |
| A2 beat cuts | every 600–800 ms | every 700 ms | – | construction | pass |
| A3 label out | f2–f5 | f2–f5 | 0 | read (round-4 sheet) | pass |
| B1 words before the box | f8, f11 | f10, f12, f15 (three words) | +67 ms first word, then 67–100 ms apart | read | pass |
| B2 box (grey → solid, at full width) | f14–f16 | f18–f20 | +133 ms: we have three words before the box, not two | read | pass by design |
| B3 words in the box | f14, f17, f21, f24 | f18, f21, f25 | the same 3–4-frame stagger | read | pass |
| B4 hold and cut | 1.8 s | 0.7 s (trimmed on purpose) | – | construction | deviation, by choice |
| C1 strokes from two ends | f2–f13 | f3–f13 | +33 ms | read | pass |
| C1b zoom to rest | f9–f24 | f9–f24 | 0 start and end | read | pass. Peak residual below |
| C2 fill | visible f15, solid by about f30 | visible f15, solid by f24 | 0 start, −200 ms end | read | pass on start, residual on end |
| C4 wordmark | f2–f10 | f4–f10 | +67 ms start, 0 end | read (round 4) | pass |
| C5 fly-through | f7–f17 | f12–f17 (with a lead-in push) | 0 end, peak +33–67 ms | read | pass |
| C6 edge lights, then content | lights f18–f22; content f24–f32 | lights f19–f23; content f26–f32 | +33 to +67 ms | read | pass |
| D1 headline words | f2, f5, f8, f11 (then the accent words) | f2, f5, f8, f11… | 0 | read | pass |
| D2 caption swap | 200 ms fade | 200 ms fade | 0 | construction | pass |
| E1 window → panel clip | f9–f15 | f9–f15 | 0 | read | pass |
| E2 panel content | f16–f30, rows in turn | f16–f30, bar, then window | 0 | read | pass |
| E3 content out | 330 ms | 330 ms | 0 | construction | pass |
| F1 shift right | f0–f8 | f0–f8 | 0 | read | pass |
| F2 list items | f9, then +3 f each | f9, then +3 f each | 0 | read | pass |
| G1 mark draws | f1–f8 | f1–f8 | 0 | read | pass |
| G2 word slides out from behind the mark | f27–f37 | f27–f37 | 0 | read | pass |
| G3 lockup rises and shrinks | f0–f6 (cta2 window) | f0–f6 | 0 | read | pass |
| G4 CTA rises from below the frame | f1–f5 | f1–f5 | 0 | read | pass |
| G5 badge or tagline | f4–f10 | f4–f10 | 0 | read | pass |
| G6 cursor enters → button | f10–f24 | f10–f22 | −67 ms | read | pass |
| G7 press | f42–f47 | f42–f47 | 0 | read | pass |
| G8 cursor leaves | after f48 | f48–f58 | – | read | pass |

**Whole-window `compare.ts`: 2 of 9 windows pass (D, F), 7 fail.** The failures are on window duration and peak, not on the rows above:
- **Reference motion we don't borrow:** the Studio camera drift and its "3.0" morph; the Luca drift and its URL swap; Alkera's chat cards sliding behind the label.
- **Our own additions:** the waiting window's swing, the pointer, and the cut into the next scene.
- **Content:** different content changes how much each frame differs.

That is why each row is judged on the strips.

**Residuals:**
- **C1b peak:** the activity peak during the logo zoom comes 0.17–0.27 s later than the reference's.
  - **Cause:** the reference's thick light trails dominate its activity early. Our 5-unit outlines don't.
  - **Still matches:** the zoom's start, end and easing family.
- **C2 end:** our fill is solid by f24, the reference's by about f30.
  - **Cause:** we keep the 15° swing finishing at f45, so the mark must be solid before then.

**Rest state:** `MarkBuild` at rest against `multisway-mark-color-on-dark.svg` at 552 px: 0.00 % mismatch (`compare.ts --threshold 0.01`).

**Rounds:**
1. Baseline.
2. C1b changed to hold, then ease-in-out; a push added before C5; E1 changed to ease-out; the end-card lockup made larger.
3. The E desktop fade made front-loaded; E2 spread over its rows; strokes made heavier.
4. B words moved 2 frames earlier; C4 changed to linear.
5. The outlines removed at full fill (the mark now rests exactly on the pack's mark); C6 rebuilt as edge lights that widen, then a fill-in; the dark backdrop fades before the cut; the pointer carried across the isolation scene's cuts.
6. C2 changed to ease-out (visible by f15); C6 content moved to f26–f32; E1 re-read at f9–f15; G2 made to slide the word out from behind the mark; G3 made to shrink the lockup as it rises.
