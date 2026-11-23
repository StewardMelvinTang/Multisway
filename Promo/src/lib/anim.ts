import { Easing } from "remotion";

export const easeInOut = Easing.bezier(0.65, 0, 0.35, 1);
export const easeOut = Easing.bezier(0.16, 1, 0.3, 1);
export const easeIn = Easing.bezier(0.55, 0, 1, 0.45);
export const easeStd = Easing.bezier(0.25, 0.1, 0.25, 1);

export type Ease = (t: number) => number;
export type Key = [frame: number, value: number];

const clamp01 = (t: number) => Math.min(1, Math.max(0, t));

/** Piecewise keyframes: holds the first value before the first key and the last after the last. */
export function kf(f: number, keys: Key[], ease: Ease = easeInOut): number {
  if (f <= keys[0][0]) return keys[0][1];
  for (let i = 0; i < keys.length - 1; i++) {
    const [f0, v0] = keys[i];
    const [f1, v1] = keys[i + 1];
    if (f <= f1) {
      if (f1 === f0) return v1;
      return v0 + (v1 - v0) * ease(clamp01((f - f0) / (f1 - f0)));
    }
  }
  return keys[keys.length - 1][1];
}

/** 0 → 1 between two frames. */
export function ramp(f: number, f0: number, f1: number, ease: Ease = easeInOut): number {
  if (f1 <= f0) return f >= f1 ? 1 : 0;
  return ease(clamp01((f - f0) / (f1 - f0)));
}

/** A value that is 1 between `in` and `out`, with fades of `fade` frames at each end. */
export function window01(f: number, fin: number, fout: number, fade = 6, ease: Ease = easeOut): number {
  return Math.min(ramp(f, fin, fin + fade, ease), 1 - ramp(f, fout - fade, fout, ease));
}

/** Discrete state: the value of the last key whose frame is ≤ f. */
export function step<T>(f: number, keys: [number, T][]): T {
  let v = keys[0][1];
  for (const [kfFrame, value] of keys) if (f >= kfFrame) v = value;
  return v;
}

export const lerp = (a: number, b: number, t: number) => a + (b - a) * t;

export type Pt = { x: number; y: number };
export type PathKey = [frame: number, x: number, y: number];

/**
 * A pointer path through waypoints, eased per segment, with a slight arc so moves look hand-made
 * rather than ruler-straight.
 */
export function path(f: number, keys: PathKey[], arc = 0.06): Pt {
  if (f <= keys[0][0]) return { x: keys[0][1], y: keys[0][2] };
  for (let i = 0; i < keys.length - 1; i++) {
    const [f0, x0, y0] = keys[i];
    const [f1, x1, y1] = keys[i + 1];
    if (f <= f1) {
      const t = f1 === f0 ? 1 : easeInOut(clamp01((f - f0) / (f1 - f0)));
      const dx = x1 - x0;
      const dy = y1 - y0;
      const bend = Math.sin(Math.PI * t) * arc;
      return { x: x0 + dx * t - dy * bend, y: y0 + dy * t + dx * bend };
    }
  }
  const last = keys[keys.length - 1];
  return { x: last[1], y: last[2] };
}
