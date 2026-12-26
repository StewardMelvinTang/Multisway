import { drift, lerp } from "../lib/motion";
import type { View } from "./Stage3D";
import { REST } from "./desk";
import { GAPS } from "./timeline";

// The camera of v5: the landing-page cut's (src/launch/kit.tsx, `viewPath`), ported unchanged. Keys
// are views (Stage3D.tsx, `View`); every property rests at each key that sets it and eases to the
// next on CAMERA_EASE (zoom geometrically), and a slow drift keeps it from ever being quite still.

/** A CSS-style cubic-bezier easing curve. */
export function bezier(x1: number, y1: number, x2: number, y2: number) {
  const cx = 3 * x1, bx = 3 * (x2 - x1) - cx, ax = 1 - cx - bx;
  const cy = 3 * y1, by = 3 * (y2 - y1) - cy, ay = 1 - cy - by;
  const fx = (u: number) => ((ax * u + bx) * u + cx) * u;
  return (x: number) => {
    if (x <= 0) return 0;
    if (x >= 1) return 1;
    let lo = 0, hi = 1, u = x;
    for (let i = 0; i < 28; i++) {
      const v = fx(u);
      if (Math.abs(v - x) < 1e-7) break;
      if (v < x) lo = u;
      else hi = u;
      u = (lo + hi) / 2;
    }
    return ((ay * u + by) * u + cy) * u;
  };
}

/** Camera moves start gently, travel, and take a long time to settle. */
export const CAMERA_EASE = bezier(0.56, 0, 0.14, 1);

/**
 * The film's one resting view: the whole lid in frame under the caption. It is desk.ts `REST` (the
 * screen 70 % of the frame wide, the desktop's top 170 px from the frame's top, following the desk
 * height), so every chapter rests at the same size; the old cut's FULL (zoom 0.92, 74 %) is retired.
 */
export const FULL: View = REST;

/** `into`: how the move that ends at this key eases (default CAMERA_EASE). */
export type ViewKey = [t: number, view: Partial<View>, into?: (x: number) => number];
const PROPS = ["x", "y", "zoom", "z", "rx", "ry", "sx", "sy"] as const;

/** The drift's own clock: in the added bars (timeline.ts) it all but stands, so that after them the camera floats exactly as it did without them. */
const floating = (t: number) =>
  GAPS.reduce((f, [at, long]) => {
    if (t <= at) return f;
    const u = Math.min(1, (t - at) / long);
    // (What of the added time the clock leaves out: all of it in the end, evenly at both ends.)
    return f - long * (3 * u * u - 2 * u * u * u);
  }, t);

/** One camera through keyed views (the old cut's `viewPath`, unchanged). `life` scales the drift. */
export function viewPath(t: number, keys: ViewKey[], life = 1, base: View = FULL): View {
  const out = { ...base };
  for (const prop of PROPS) {
    let a: [number, number] | null = null;
    let b: [number, number] | null = null;
    let into = CAMERA_EASE;
    for (const [time, v, own] of keys) {
      const value = v[prop];
      if (value === undefined) continue;
      if (time <= t) a = [time, value];
      else {
        b = [time, value];
        into = own ?? CAMERA_EASE;
        break;
      }
    }
    if (a && b) {
      const p = into((t - a[0]) / (b[0] - a[0]));
      out[prop] = prop === "zoom" ? a[1] * (b[1] / a[1]) ** p : lerp(a[1], b[1], p);
    } else if (a ?? b) {
      out[prop] = (a ?? b)![1];
    }
  }
  // The camera is never quite still.
  const f = floating(t);
  out.x += drift(f, 1) * 4 * life;
  out.y += drift(f, 4) * 2.5 * life;
  out.rx += drift(f, 6) * 0.3 * life;
  out.ry += drift(f, 9) * 0.45 * life;
  return out;
}
