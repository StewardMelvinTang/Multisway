import { clamp, lerp } from "../lib/motion";
import { project } from "./blur";
import { HINT, hintPose } from "./kit";
import { SK, STACK_HINTS } from "./stack";
import { TK, TOUCH_HINTS } from "./touch";
import { viewAt } from "./V5";

// Where the film's lens is focused on one thing, to lead the eye to it. It is a lens over the finished picture, not a property of any
// window: sharp round one place of the screen, softer the farther from it, over windows, bezel and backdrop alike. The caption above and the hint chip lie in front of the lens and stay sharp.
// Only twice in the film, both times on a pill, the smallest thing it asks one to look at. A browser cannot blur by a varying amount, so
// scripts/v5-focus.py does it on the finished frames, from the numbers of scripts/v5-focus.ts.

/** The lens's sharp place from `t` on: a point of the screen (desk points) and the half axes (frame px) of what is sharp round it. */
export type Place = { t: number; at: [x: number, y: number]; r: [x: number, y: number] };
export type Focus = {
  /** It comes in from `from` to `on` and goes from `off` to `to` (T). */
  from: number;
  on: number;
  off: number;
  to: number;
  /** Where it is sharp. With more than one place it glides from each to the next, and stands before the first and after the last. */
  places: Place[];
  /** How soft the picture gets (sigma, frame px), and over how many times the half axes. */
  soft: number;
  reach: number;
};

export const FOCUS: Focus[] = [
  // The style button has been clicked: the right pill, and Notes picked in it. Then it goes over to the left pill with the pointer, and
  // opens as Calendar's icon comes out of it, long enough to be noticed.
  {
    from: SK.toPill + 6, on: SK.toPill + 21, off: SK.pick1 + 23, to: SK.pick1 + 33, soft: 2.5, reach: 1.5,
    places: [
      { t: SK.pick1 + 4, at: [1018, 104], r: [560, 190] },
      { t: SK.pick1 + 23, at: [288, 104], r: [430, 190] },
    ],
  },
  // A finger on the pill, and on the app it takes: open as that app has come out of the pill with the finger.
  {
    from: TK.tap1 - 15, on: TK.tap1, off: TK.press + 3, to: TK.press + 14, soft: 2.5, reach: 1.5,
    places: [
      { t: TK.press + 2, at: [1040, 110], r: [500, 210] },
      { t: TK.press + 14, at: [1090, 190], r: [500, 240] },
    ],
  },
];

/** The chips that are up while the lens is on: half their widths (frame px, measured on a frame). */
const HALF: Record<string, number> = { "Pill or tab bar, one click": 236.9, "Drag an icon to another zone": 289.5, "Tap a pill to open it": 200.1, "Drag an app to another zone": 285.7 };
const CHIPS = [...STACK_HINTS, ...TOUCH_HINTS];

const smooth = (u: number) => { const k = clamp(u); return k * k * k * (k * (6 * k - 15) + 10); };
/** Where the lens is sharp at time t. */
function placeAt(places: Place[], t: number): Omit<Place, "t"> {
  const next = places.findIndex((q) => t < q.t);
  if (next <= 0) return next < 0 ? places[places.length - 1] : places[0];
  const a = places[next - 1], b = places[next], k = smooth((t - a.t) / (b.t - a.t));
  const mix = (p: [number, number], q: [number, number]): [number, number] => [lerp(p[0], q[0], k), lerp(p[1], q[1], k)];
  return { at: mix(a.at, b.at), r: mix(a.r, b.r) };
}
/** Everything the frame at film time t needs, or null where the picture is sharp all over. */
export function focusAt(t: number) {
  const f = FOCUS.find((q) => t > q.from && t < q.to);
  if (!f) return null;
  const k = Math.min(smooth((t - f.from) / (f.on - f.from)), 1 - smooth((t - f.off) / (f.to - f.off)));
  if (k * f.soft < 0.06) return null;
  const { at, r } = placeAt(f.places, t);
  const c = project(viewAt(t), ...at);
  const chips = CHIPS.filter((h) => t >= h.at - 1 && t < h.out + 14).map((h) => {
    if (!HALF[h.label]) throw Error(`the lens does not know the width of "${h.label}"`);
    const { show, dy, scale } = hintPose(t, h);
    return { half: HALF[h.label] * scale, y: HINT.y + dy, r: (HINT.h / 2) * scale, show };
  }).filter((q) => q.show > 0.004);
  return { soft: k * f.soft, c: [c.x, c.y], r, reach: f.reach, chips };
}
