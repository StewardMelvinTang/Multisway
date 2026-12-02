import { ease, glide1, invLerp, lerp, tween } from "../lib/motion";
import { beat } from "../lib/time";
import { FULL, viewPath, type ViewKey } from "./kit";
import type { View } from "./space";
import { T } from "./timeline";
import { explodeAt } from "./open";
import { SWITCH_VIEW } from "./switch";
import { SHAPE_VIEW } from "./shape";

// The camera of the launch cut. Before the flip it pulls back from the first window and swings round
// the pile; afterwards it rests at each key of `KEYS` and eases between them (kit.tsx, `viewPath`),
// with the flip's turn added on top while it lasts.
//
// Framing rule: at rest the display is either wholly inside the frame, or the camera is pushed in
// on the right stack with the frame's left edge on a boundary between two tabs of the left stack
// (and the menu bar's left-hand text out of frame). No title rests half cut off at the frame's edge;
// text only crosses the edge while the camera is moving. Every view also keeps the display's top
// edge at y 160 or lower, so the header's strip above it stays clear: the header never moves.

const EDGE = 90;
const s = T.stack;
const d = T.displays;
const u = T.touch;
const e = T.end;

const TABS: Partial<View> = { x: 720, y: 450, zoom: 1, sy: 548 };
/** Left edge at desk x 408, the boundary before the left stack's last tab. */
const STYLE: Partial<View> = { x: 1024, y: 290, zoom: 1.46 };

const DUO: Partial<View> = { x: 720, y: 450, zoom: 0.4, ry: 7, sx: 478, sy: 476 };
const TOUCH: Partial<View> = { x: 740, y: 446, zoom: 0.94, ry: 4, sx: 960, sy: 612 };

export const KEYS: ViewKey[] = [
  [T.flip, { x: 730, y: 470, zoom: 0.76, z: 0, rx: 0, ry: 0, sx: 960, sy: 480 }],
  [T.flip + 34, { x: 720, y: 450, zoom: 0.84, sy: 520 }],
  [T.flip + 40, { x: 720, y: 450, zoom: 0.84, sy: 520 }],
  // Closer while each tab lights up; the whole display stays in the frame.
  [T.flip + 84, TABS],
  [s - 10, TABS],
  // Stack
  [s + 26, FULL],
  [s + 200, FULL],
  [s + 238, STYLE],
  [s + 324, STYLE],
  [s + 358, FULL],
  ...SWITCH_VIEW,
  ...SHAPE_VIEW,
  // The display pulls back and becomes a laptop while the monitor slides in beside it.
  [d + 2, FULL],
  [d + 44, DUO],
  // After the monitor's third window the camera goes in on the laptop's screen for the touches (the
  // whole display in frame, its top edge at y 165), then both step to the left for the end card.
  [u - 22, DUO],
  [u + 14, TOUCH],
  [e - 24, TOUCH],
  [e + 12, { x: 720, y: 450, zoom: 0.31, ry: 11, sx: 318, sy: 668 }],
];

const SECOND: View = { x: 720, y: 450, zoom: 0.6, z: 0, rx: 0, ry: -5, sx: 2800, sy: 480 };
export const KEYS2: ViewKey[] = [
  [d + 8, { sx: 2800, sy: 480, zoom: 0.6, ry: -5 }],
  [d + 50, { sx: 1330 }],
  [u - 22, { sx: 1330, sy: 480, zoom: 0.6, ry: -5 }],
  // It leaves the frame to the right while the camera is in on the laptop.
  [u + 14, { sx: 3500, sy: 560, zoom: 1.5, ry: -5 }],
  [e - 24, { sx: 3500, sy: 560, zoom: 1.5, ry: -5 }],
  [e + 12, { sx: 600, sy: 400, zoom: 0.43, ry: 11 }],
];

/** The devices float a little; everything else has the usual drift. */
const life = (t: number) => 1 - 0.55 * tween(t, d, d + 40);

export function viewAt(t: number): View {
  if (t < T.flip) {
    const orbit = glide1(t, [[beat(2), 0], [beat(7), -40]]);
    return {
      x: glide1(t, [[0, 720], [beat(7), 730]]),
      y: glide1(t, [[0, 446], [beat(7), 470]]),
      // It starts inside the display (no edge in the frame) and pulls back out of it.
      zoom: glide1(t, [[0, 1.3], [beat(3), 1.0], [beat(7), 0.76]]),
      rx: glide1(t, [[beat(2), 0], [beat(7), 21]]),
      ry: lerp(orbit, -EDGE, ease.inQuart(invLerp(T.flip - 10, T.flip, t))),
      z: 370 * explodeAt(t),
      sx: 960,
      sy: 480,
    };
  }
  const view = viewPath(t, KEYS, life(t));
  const p = ease.outQuart(invLerp(T.flip, T.flip + 24, t));
  return { ...view, rx: view.rx + 21 * (1 - p), ry: view.ry + EDGE * (1 - p), z: (view.z ?? 0) + 120 * explodeAt(t) };
}

/** The second display (later the monitor). */
export const view2At = (t: number): View => viewPath(t + 37, KEYS2.map(([k, view]): ViewKey => [k + 37, view]), life(t), SECOND);
