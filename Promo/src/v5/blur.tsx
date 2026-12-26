import React from "react";
import { AbsoluteFill, Freeze, useCurrentFrame } from "remotion";
import { Clock, FPS, TPS } from "./time";
import { BASE, PERSPECTIVE, type View } from "./Stage3D";

// Motion blur by sub-frame sampling and the v5 clock: the studio cut's sampler (src/studio/blur.tsx),
// copied so it runs on the v5 clock (30 T per second) with an origin. See that file for how the
// samples are combined and why the sample count must be the same in every frame.
//
// For the whole film (V5.tsx) two additions, both off unless asked for, so the slices that use
// `<MotionBlur samples origin>` render exactly as before:
// - `samplesAt(frame)`: the number of samples for each frame, from how far things move during its
//   shutter (`streakCount`): one sample while the frame is still, up to `samples` in the fastest
//   moves. Stacked in the browser, a changing count shifts still areas by a level or two (the
//   samples' 8-bit running mean, measured there), so a varying count is for proxies only...
// - `sub`: ...unless the samples are averaged outside the browser. With `sub = k` the frame draws only
//   its k-th sample (nothing if it has fewer than k + 1): render-v5.sh renders each sample of each
//   frame as its own image and averages them in linear light (numpy), which is exact for still areas
//   whatever the count, and keeps one copy of the scene per browser tab (low memory per process).

/** Samples per frame: 21 (src/studio/blur.tsx, `SAMPLES`). */
export const SAMPLES = 21;
/** Shutter: a third of a frame (120 degrees). */
export const SHUTTER = 1 / 3;

/** The time offsets (in output frames) of a frame's n samples (n odd: the middle one is the frame itself). */
export const sampleOffsets = (samples: number, shutter = SHUTTER) => {
  const raw = Math.max(1, Math.round(samples));
  const n = raw % 2 === 1 ? raw : raw + 1;
  return Array.from({ length: n }, (_, i) => shutter * ((i + 0.5) / n - 0.5));
};

/** Draws `children` `n` times across the shutter (n odd, the middle sample is the frame itself) and averages them. */
export const MotionBlur: React.FC<{
  samples: number;
  origin: number;
  shutter?: number;
  /** Samples for each output frame (default: `samples` in every frame). */
  samplesAt?: (frame: number) => number;
  /** Draw only this sample of the frame (for averaging outside the browser). */
  sub?: number;
  /** With `sub`: draw the frame at this offset (output frames) instead. */
  subOffset?: number;
  /** The frame to draw (default: the composition's current frame). */
  at?: number;
  children: React.ReactNode;
}> = ({ samples, origin, shutter = SHUTTER, samplesAt, sub, subOffset, at, children }) => {
  const current = useCurrentFrame();
  const frame = at ?? current;
  const offsets = sampleOffsets(samplesAt ? samplesAt(frame) : samples, shutter);
  const n = offsets.length;
  if (sub !== undefined) {
    if (sub >= n) return <AbsoluteFill style={{ background: "#000" }} />;
    return (
      <AbsoluteFill>
        <Freeze frame={frame + (subOffset ?? offsets[sub])}>
          <Clock origin={origin}>{children}</Clock>
        </Freeze>
      </AbsoluteFill>
    );
  }
  const mid = (n - 1) / 2;
  const order = [mid];
  for (let k = 1; k <= mid; k++) order.push(mid - k, mid + k);
  return (
    <AbsoluteFill>
      {order.map((i, k) => (
        <AbsoluteFill key={k === 0 ? "centre" : `s${k}`} style={{ opacity: k === 0 ? 1 : 1 / (k + 1) }}>
          <Freeze frame={frame + offsets[i]}>
            <Clock origin={origin}>{children}</Clock>
          </Freeze>
        </AbsoluteFill>
      ))}
    </AbsoluteFill>
  );
};

// ---------------------------------------------------------------- how much a frame moves

/** Where a desk point (z above the screen) lands in the frame under a view: Stage3D's camera transform and perspective, in JS. */
export function project(view: View, x: number, y: number, z = 0): { x: number; y: number } {
  const k = BASE * view.zoom;
  // translate(-x, -y, -z), then scale
  let px = (x - view.x) * k;
  let py = (y - view.y) * k;
  let pz = (z - (view.z ?? 0)) * k;
  // rotateY, then rotateX (CSS applies the rightmost first: rotateX(rx) rotateY(ry) scale ... )
  const ry = (view.ry * Math.PI) / 180;
  const rx = (view.rx * Math.PI) / 180;
  const x1 = px * Math.cos(ry) + pz * Math.sin(ry);
  const z1 = -px * Math.sin(ry) + pz * Math.cos(ry);
  px = x1;
  pz = z1;
  const y2 = py * Math.cos(rx) - pz * Math.sin(rx);
  const z2 = py * Math.sin(rx) + pz * Math.cos(rx);
  py = y2;
  pz = z2;
  // perspective about (sx, sy)
  const s = PERSPECTIVE / (PERSPECTIVE - pz);
  return { x: view.sx + px * s, y: view.sy + py * s };
}

/** The desk point under a frame point, ignoring tilt (good enough to choose test points). */
const unproject = (view: View, fx: number, fy: number) => {
  const k = BASE * view.zoom;
  return { x: view.x + (fx - view.sx) / k, y: view.y + (fy - view.sy) / k };
};

/** The farthest any of a 5 x 3 grid of frame points travels during the shutter of film time t (px). */
export function cameraStreak(viewAt: (t: number) => View, t: number, shutter = SHUTTER): number {
  const half = (shutter * TPS) / FPS / 2;
  const a = viewAt(t - half);
  const b = viewAt(t + half);
  let worst = 0;
  for (const fx of [80, 520, 960, 1400, 1840]) {
    for (const fy of [80, 540, 1000]) {
      const p = unproject(a, fx, fy);
      const pa = project(a, p.x, p.y);
      const pb = project(b, p.x, p.y);
      worst = Math.max(worst, Math.hypot(pb.x - pa.x, pb.y - pa.y));
    }
  }
  return worst;
}

/**
 * Samples for a streak of `px` pixels: one per 2.5 px of travel (so no step between two samples is
 * wider than an antialiased edge), odd, one when nothing moves a whole pixel during the shutter.
 */
export function streakCount(px: number, max = SAMPLES): number {
  if (px < 1) return 1;
  return Math.min(max % 2 ? max : max - 1, 1 + 2 * Math.ceil(px / 5));
}

export type BlurMode = "adaptive" | "fixed";
