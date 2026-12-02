import { clamp } from "../lib/motion";
import { beat } from "../lib/time";
import { CAMERA_EASE, type HintItem, type ViewKey } from "./kit";
import { BASE, type View } from "./space";
import { KEYS, KEYS2, view2At, viewAt } from "./camera";
import { COUNT_AT, PILE, Q_AT, TITLE } from "./open";
import { SK, STACK_HINTS } from "./stack";
import { STEPS, SWITCH_HINTS, WK } from "./switch";
import { HK, LAND_HITS, SHAPE_HINTS, SNAPS } from "./shape";
import { MK, MOVE_HINTS } from "./move";
import { TOUCH_HINTS, UK } from "./touch";
import { E } from "./end";
import { CHAPTERS, T } from "./timeline";
import type { SfxName } from "./sfx.gen";

// The launch cut's sound effects, as a list of cues. Every cue is placed by the moment it should be
// heard (`t`, in T) and is derived from the same constants that drive the picture, so retiming a
// scene retimes its sound. The effects themselves come from scripts/make-sfx.mjs.
//
// Levels are gains on files that already peak well below full scale; `SFX_GAIN` in Launch.tsx scales
// them all. The intent is a layer under the music: felt on the hits, heard in the gaps.

export type Cue = { t: number; s: SfxName; g: number };
const cues: Cue[] = [];
const cue = (t: number, s: SfxName, g: number) => cues.push({ t, s, g });
const pick = <N extends SfxName>(list: readonly N[], i: number): N => list[((i % list.length) + list.length) % list.length];

const KEY = ["key1", "key2", "key3", "key4", "key5"] as const;
const POP = ["pop1", "pop2", "pop3"] as const;
const SNAP = ["snap1", "snap2", "snap3", "snap4"] as const;
const LAND = ["land1", "land2", "land3", "land4", "land5", "land6", "land7", "land8"] as const;
const TAB = ["tab1", "tab2", "tab3", "tab4", "tab5", "tab6", "tab7", "tab8", "tab9"] as const;

/** A mouse click: down, and up four T later (the pointer's own press lasts that long). */
const click = (t: number, g = 0.46) => {
  cue(t, "clickDown", g);
  cue(t + 4, "clickUp", g * 0.9);
};
/** A press that is held: down at `t0`, up at `t1`. */
const hold = (t0: number, t1: number, g = 0.46) => {
  cue(t0, "clickDown", g);
  cue(t1, "clickUp", g * 0.9);
};

// ---------------------------------------------------------------- hints, keys and headers

let keyCount = 0;
/** Each chip arrives with a small pop; each press of its keys is a key. */
function hints(items: HintItem[], keyFor: (label: string) => SfxName | null = () => null) {
  items.forEach((h, i) => {
    cue(h.at + 1, pick(POP, i), 0.2);
    cue(h.at, "swish3", 0.2);
    for (const p of h.presses ?? []) cue(p, keyFor(h.label) ?? pick(KEY, keyCount++), 0.34);
  });
}
hints(STACK_HINTS);
hints(SWITCH_HINTS, (label) => (label === "Return" ? "keyReturn" : null));
hints(SHAPE_HINTS);
hints(MOVE_HINTS);
hints(TOUCH_HINTS);
CHAPTERS.forEach((c) => {
  cue(c.at + 1, "swish2", 0.32);
  cue(c.at + 3, "pop4", 0.12);
});

// ---------------------------------------------------------------- camera

/** Where in a move the camera is fastest (the peak of the easing curve's slope). */
const PEAK = (() => {
  let best = 0, at = 0.35;
  for (let u = 0.02; u < 1; u += 0.01) {
    const v = CAMERA_EASE(u + 0.005) - CAMERA_EASE(u - 0.005);
    if (v > best) {
      best = v;
      at = u;
    }
  }
  return at;
})();
const centre = (v: View) => ({ x: v.sx + (720 - v.x) * BASE * v.zoom, y: v.sy + (450 - v.y) * BASE * v.zoom });
const moveTimes: number[] = [];
/**
 * A whoosh for every camera move, loudest where the camera is fastest. Its kind follows the move:
 * in, out, a turn, or a pass to the left.
 */
function moves(keys: ViewKey[], view: (t: number) => View, from: number) {
  for (let i = 0; i + 1 < keys.length; i++) {
    const [ta] = keys[i];
    const [tb] = keys[i + 1];
    if (ta < from || moveTimes.some((m) => Math.abs(m - ta) < 20)) continue;
    const a = view(ta), b = view(tb);
    const dz = Math.log(b.zoom / a.zoom);
    const rot = Math.abs(b.ry - a.ry) + Math.abs(b.rx - a.rx);
    const ca = centre(a), cb = centre(b);
    const shift = Math.hypot(cb.x - ca.x, cb.y - ca.y);
    if (Math.abs(dz) < 0.06 && rot < 3 && shift < 60) continue;
    moveTimes.push(ta);
    const kind: SfxName = rot > 8 ? "whooshTurn" : dz > 0.1 ? "whooshIn" : cb.x - ca.x < -150 ? "whooshLeft" : dz < -0.06 ? "whooshOut" : "whooshPan";
    cue(ta + PEAK * (tb - ta), kind, clamp(0.18 + 0.4 * Math.abs(dz) + shift / 4500 + rot / 160, 0.2, 0.42));
  }
}
moves(KEYS, viewAt, T.flip + 36);
moves(KEYS2, view2At, T.displays);

// ---------------------------------------------------------------- 0:00 the pile, the flip, the title

cue(beat(2.4), "whooshOut", 0.2);
PILE.slice(1).forEach((w, i) => cue(w.at + 3, pick(LAND, i), 0.15 + 0.014 * i));
cue(Q_AT + 2, "swish1", 0.32);
cue(T.flip, "riser", 0.3);
cue(T.flip - 1, "whooshBig", 0.38);
cue(T.flip + 1, "impact", 0.36);
[0, 2.5, 4].forEach((d, i) => cue(TITLE.in + d + 1, pick(POP, i), 0.16));
cue(TITLE.in + 22 + 10, "shine", 0.5);
cue(TITLE.down + 5, "swishDown", 0.34);
TAB.forEach((s, i) => cue(COUNT_AT + i * 3.75 + 1, s, 0.36));

// ---------------------------------------------------------------- 0:08 Stack

cue(SK.open + 1, "pop4", 0.26);
cue(SK.open, "swish2", 0.24);
hold(SK.grab, SK.drop);
cue(SK.drop + 3, "snap1", 0.34);
hold(SK.tabPress, SK.tabDrop);
cue(SK.tabLift + 1, "pop2", 0.16);
cue(SK.tabDrop + 3, "snap2", 0.32);
click(SK.toPill);
cue(SK.toPill + 3, "swish1", 0.32);
click(SK.pick);
cue(SK.pick + 4, "card1", 0.36);
click(SK.toBar);
cue(SK.toBar + 3, "swishDown", 0.32);

// ---------------------------------------------------------------- 0:20 Switch

WK.clicks.forEach((k) => click(k));
cue(WK.tilt + 16, "riffle", 0.34);
let cards = 0;
STEPS.forEach(([at, dir]) => cue(at + 4, dir > 0 ? pick(["card1", "card2"] as const, cards++) : "cardBack", 0.4));
cue(WK.picker + 2, "pop3", 0.18);
cue(WK.choose + 3, "snap3", 0.3);

// ---------------------------------------------------------------- 0:32 Shape

HK.lay.forEach((k, i) => {
  cue(k + 2, "swish2", 0.34);
  cue(k + 1, pick(POP, i + 1), 0.14);
});
LAND_HITS.forEach((k, i) => cue(k, pick(SNAP, i), 0.32));
cue(HK.back + 3, "swishDown", 0.36);
hold(HK.press, HK.release);
cue(HK.press + 15, "swish1", 0.22);
cue(HK.press + 42, "swishDown", 0.22);
cue(HK.release + 1, "snap4", 0.2);
click(HK.menu);
cue(HK.menu + 2, "pop4", 0.22);
click(HK.split);
cue(HK.split + 8, "snap2", 0.32);
cue(HK.split + 2, "swish1", 0.28);

// ---------------------------------------------------------------- 0:44 Move

cue(MK.open + 1, "pop4", 0.26);
cue(MK.open, "swish2", 0.24);
hold(MK.grab, MK.drop);
cue(MK.grab + 16, "swish1", 0.24);
cue(MK.drop + 2, "land3", 0.2);
hold(MK.rgrab, MK.rdrop);
cue(MK.rgrab + 14, "swish3", 0.22);
cue(MK.rdrop + 2, "snap4", 0.18);

// ---------------------------------------------------------------- 0:54 Touch

cue(UK.style + 3, "swish1", 0.3);
cue(UK.tap1, "tab3", 0.4);
cue(UK.tap1 + 2, "pop4", 0.26);
cue(UK.tap2, "tab5", 0.4);
cue(UK.tap2 + 4, "card1", 0.38);
cue(UK.press, "tab7", 0.4);
cue(UK.lift + 1, "pop2", 0.18);
cue(UK.drop, "tab9", 0.3);
cue(UK.drop + 3, "snap2", 0.34);
cue(UK.shrink + 2, "swishDown", 0.24);

// ---------------------------------------------------------------- 0:50 the displays

cue(T.displays + 40, "thud", 0.22);
SNAPS.forEach((k, i) => cue(k + 1, pick(SNAP, i + 1), 0.32));

// ---------------------------------------------------------------- 1:00 the end card

cue(E.mark + 2, "impact", 0.24);
cue(E.mark + 6, "shineSmall", 0.36);
cue(E.word + 4, "swish1", 0.36);
cue(E.tag + 2, "swish3", 0.28);
cue(E.cta + 1, "pop1", 0.28);
cue(E.url + 1, "pop2", 0.14);
cue(E.credit + 1, "pop3", 0.14);
cue(E.credit + 8, "tab9", 0.16);
cue(E.glint + 11, "shine", 0.52);
click(E.click, 0.5);
cue(E.click + 1, "impact", 0.26);
cue(E.swap + 2, "swish1", 0.3);
cue(E.swap + 7, "pop1", 0.2);
cue(E.click + 16, "shineSmall", 0.36);
cue(E.glint2 + 11, "shine", 0.46);

/** Clicks, pops and keys play this much louder than their cue says (raised after the first listen). */
const BOOST = 1.13;
const boosted = (s: SfxName) => /^(click|pop|key)/.test(s);

/**
 * Second raise, after the next listen: everything except the swooshes plays a further 25 % louder
 * than it did (so clicks, pops and keys are at 1.13 × 1.25 of their cue). The swooshes are the air
 * sounds: the camera's whooshes, the swishes on text and windows that slide, and the riser.
 */
const RAISE = 1.25;
const swoosh = (s: SfxName) => /^(whoosh|swish|riser)/.test(s);

export const CUES: Cue[] = cues
  .filter((c) => c.t >= 0 && c.t < T.stop)
  .map((c) => ({ ...c, g: c.g * (boosted(c.s) ? BOOST : 1) * (swoosh(c.s) ? 1 : RAISE) }))
  .sort((a, b) => a.t - b.t);
