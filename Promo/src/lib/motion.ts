// Motion primitives for the promo. Everything takes time in T (30 fps frames, see time.ts) and is
// continuous in t, so it renders smoothly at 60 fps and in motion-blur sub-frames.

export const clamp = (v: number, a = 0, b = 1) => Math.min(b, Math.max(a, v));
export const lerp = (a: number, b: number, t: number) => a + (b - a) * t;
export const invLerp = (a: number, b: number, v: number) => (b === a ? (v >= b ? 1 : 0) : clamp((v - a) / (b - a)));

// ---------------------------------------------------------------- easing curves

export const ease = {
  linear: (x: number) => x,
  /** Quintic smootherstep: zero velocity and acceleration at both ends (minimum-jerk feel). */
  smoother: (x: number) => x * x * x * (x * (x * 6 - 15) + 10),
  inOutCubic: (x: number) => (x < 0.5 ? 4 * x * x * x : 1 - (-2 * x + 2) ** 3 / 2),
  inOutQuart: (x: number) => (x < 0.5 ? 8 * x ** 4 : 1 - (-2 * x + 2) ** 4 / 2),
  outCubic: (x: number) => 1 - (1 - x) ** 3,
  outQuart: (x: number) => 1 - (1 - x) ** 4,
  outQuint: (x: number) => 1 - (1 - x) ** 5,
  outExpo: (x: number) => (x >= 1 ? 1 : 1 - 2 ** (-10 * x)),
  inCubic: (x: number) => x * x * x,
  inQuart: (x: number) => x ** 4,
  inExpo: (x: number) => (x <= 0 ? 0 : 2 ** (10 * x - 10)),
  inOutExpo: (x: number) =>
    x <= 0 ? 0 : x >= 1 ? 1 : x < 0.5 ? 2 ** (20 * x - 10) / 2 : (2 - 2 ** (-20 * x + 10)) / 2,
  outBack: (x: number, s = 1.4) => 1 + (s + 1) * (x - 1) ** 3 + s * (x - 1) ** 2,
};
export type EaseFn = (x: number) => number;

/** 0 → 1 between t0 and t1 with an easing curve (default: smootherstep). */
export const tween = (t: number, t0: number, t1: number, fn: EaseFn = ease.smoother) => fn(invLerp(t0, t1, t));

/** In, hold, out: 0 → 1 over [a, a+din], 1 until b, 1 → 0 over [b, b+dout]. */
export const envelope = (t: number, a: number, b: number, din = 10, dout = 10, fnIn: EaseFn = ease.outCubic, fnOut: EaseFn = ease.inOutCubic) =>
  Math.min(tween(t, a, a + din, fnIn), 1 - tween(t, b, b + dout, fnOut));

// ---------------------------------------------------------------- springs

export type SpringCfg = { w: number; z: number };
/**
 * Damped spring presets: natural frequency w (rad/s) and damping ratio z.
 * - `ui`: crisp with ~3 % overshoot, for interface pops.
 * - `pop`: lively ~10 % overshoot, for type and keycaps.
 * - `soft`: no overshoot, for windows and the camera (the app itself doesn't bounce windows).
 * - `glide`: slow, no overshoot, for large moves.
 */
export const S = {
  ui: { w: 17, z: 0.75 },
  pop: { w: 15, z: 0.58 },
  bouncy: { w: 13, z: 0.45 },
  soft: { w: 15, z: 1 },
  snap: { w: 22, z: 1 },
  glide: { w: 8, z: 1 },
  slow: { w: 5.5, z: 1 },
} satisfies Record<string, SpringCfg>;

/** Analytic spring step response from 0 to 1, starting at t0 (T units). */
export function spr(t: number, t0: number, cfg: SpringCfg = S.ui): number {
  const s = (t - t0) / 30;
  if (s <= 0) return 0;
  const { w, z } = cfg;
  if (z >= 1) {
    // Critically damped (z = 1) or over-damped (treated as critical: same feel, no oscillation).
    return 1 - Math.exp(-w * s) * (1 + w * s);
  }
  const wd = w * Math.sqrt(1 - z * z);
  return 1 - Math.exp(-z * w * s) * (Math.cos(wd * s) + ((z * w) / wd) * Math.sin(wd * s));
}

/** A press held from t0 to t1, eased in and out (for the pointer and buttons). */
export const press = (t: number, t0: number, t1: number) => (t < t0 ? 0 : t < t1 ? spr(t, t0, { w: 40, z: 1 }) : 1 - spr(t, t1, { w: 40, z: 1 }));

/** A spring that goes 0 → 1 at `t0` and back 1 → 0 at `t1`. */
export const sprIO = (t: number, t0: number, t1: number, cfgIn: SpringCfg = S.ui, cfgOut: SpringCfg = S.soft) =>
  t < t1 ? spr(t, t0, cfgIn) : spr(t1, t0, cfgIn) * (1 - spr(t, t1, cfgOut));

/**
 * A value moved by springs through a list of targets: [t, value][]. Each change starts from where
 * the previous spring actually is, so retargeting mid-move stays continuous.
 */
export function sprTo(t: number, keys: [number, number][], cfg: SpringCfg = S.soft): number {
  const at = (i: number, time: number): number => {
    if (i === 0) return keys[0][1];
    const [ti, vi] = keys[i];
    if (time < ti) return at(i - 1, time);
    const from = at(i - 1, ti);
    return from + (vi - from) * spr(time, ti, cfg);
  };
  return at(keys.length - 1, t);
}

// ---------------------------------------------------------------- continuous paths

export type K1 = [t: number, v: number, hold?: boolean];
export type K2 = [t: number, x: number, y: number, hold?: boolean];

/**
 * Cubic Hermite interpolation through keys with continuous velocity (Catmull-Rom tangents).
 * A key marked `hold` (and the first and last keys) has zero velocity, so motion eases into and out
 * of it; elsewhere the value flows through without stopping. `monotone` prevents overshoot (camera).
 */
function hermite(t: number, ts: number[], vs: number[], holds: boolean[], monotone: boolean): number {
  const n = ts.length;
  if (t <= ts[0]) return vs[0];
  if (t >= ts[n - 1]) return vs[n - 1];
  let i = 0;
  while (i < n - 2 && t > ts[i + 1]) i++;
  const tan = (k: number) => {
    if (k === 0 || k === n - 1 || holds[k]) return 0;
    const m = (vs[k + 1] - vs[k - 1]) / (ts[k + 1] - ts[k - 1]);
    if (!monotone) return m;
    const d0 = (vs[k] - vs[k - 1]) / (ts[k] - ts[k - 1]);
    const d1 = (vs[k + 1] - vs[k]) / (ts[k + 1] - ts[k]);
    if (d0 * d1 <= 0) return 0;
    return Math.sign(m) * Math.min(Math.abs(m), 3 * Math.abs(d0), 3 * Math.abs(d1));
  };
  const h = ts[i + 1] - ts[i];
  const s = (t - ts[i]) / h;
  const s2 = s * s, s3 = s2 * s;
  return (2 * s3 - 3 * s2 + 1) * vs[i] + (s3 - 2 * s2 + s) * h * tan(i) + (-2 * s3 + 3 * s2) * vs[i + 1] + (s3 - s2) * h * tan(i + 1);
}

export function glide1(t: number, keys: K1[], monotone = true): number {
  return hermite(t, keys.map((k) => k[0]), keys.map((k) => k[1]), keys.map((k) => !!k[2]), monotone);
}

export function glide2(t: number, keys: K2[]): { x: number; y: number } {
  const ts = keys.map((k) => k[0]);
  const holds = keys.map((k) => !!k[3]);
  return { x: hermite(t, ts, keys.map((k) => k[1]), holds, false), y: hermite(t, ts, keys.map((k) => k[2]), holds, false) };
}

/** Numerical velocity (per T) of a function of time. */
export const vel = (fn: (t: number) => number, t: number, h = 0.5) => (fn(t + h) - fn(t - h)) / (2 * h);

// ---------------------------------------------------------------- organic drift

/** Smooth pseudo-noise from summed sines (deterministic): -1…1. */
export const drift = (t: number, seed = 0) =>
  (Math.sin(t * 0.021 + seed * 1.7) * 0.6 + Math.sin(t * 0.047 + seed * 3.1) * 0.3 + Math.sin(t * 0.093 + seed * 5.3) * 0.1);

export type Rect = { x: number; y: number; w: number; h: number };
export const mixRect = (a: Rect, b: Rect, p: number): Rect => ({ x: lerp(a.x, b.x, p), y: lerp(a.y, b.y, p), w: lerp(a.w, b.w, p), h: lerp(a.h, b.h, p) });
