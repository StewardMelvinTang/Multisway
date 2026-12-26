import React from "react";
import { AbsoluteFill, Freeze, useCurrentFrame, useVideoConfig } from "remotion";
import { TimeOverride } from "../lib/time";
import { TPS } from "./timeline";

// Motion blur by sub-frame sampling, and the fork's clock.
//
// Every sample is the whole picture drawn at its own time: `Freeze` sets the frame, and `Clock`
// turns that frame into the fork's T and provides it through lib/time's TimeOverride, so every
// `useT()` below it (the film, and the shared windows' carets and typing dots) reads the sample's
// own time. Nothing inside may take its time from a prop computed above the wrapper.
//
// How the samples are combined:
// - The centre sample (the frame's own time) is drawn first and opaque, then sample k (k = 1..n-1)
//   over it at opacity 1/(k+1): the running mean, so all samples weigh the same and the shutter is
//   centred on the frame's own time (the picture stays in sync with the sound).
// - @remotion/motion-blur's CameraMotionBlur was not used: it samples frame + 1 - k/3n (k = 1..n),
//   so its picture runs about 0.8 frame ahead of the sound, it lowers the sample count near frame 0,
//   and it stacks the samples with plus-lighter at opacity 1/n.
// - Measured (a still frame rendered with 1 and with n samples):
//   Chrome's 8-bit compositing rounds every blend, so a still area comes out slightly lighter than
//   with one sample: +0 to +1 level with n = 5, +1 to +2 with n = 11, +3 with n = 21 (backdrop and
//   caption). The lift depends only on n and the pixel's value, so it is the same in every frame as
//   long as n is: the film keeps n constant (Studio.tsx, blur "always"), and switching n between
//   frames would show as a 2-level step in still areas.

/**
 * Samples per frame for the film: 21. At 11 the fastest
 * interface move (the Switch deck's outgoing card, about 70 px per frame) smeared 23 px in steps of
 * 2.1 px and showed as stepped copies; at 21 the steps are 1.1 px and the smear reads as one streak
 * (measured against 31 and 61 samples). Costs about 1.5x the
 * render time of 11. Must stay the same in every frame (see above): it lifts still areas by a fixed
 * amount (+0.75 level mean against 11).
 */
export const SAMPLES = 21;

/** Shutter: a third of a frame (120°), as measured in a film with a similar look (32 to 39 % of the per-frame travel). */
export const SHUTTER = 1 / 3;

/** Provides the fork's time (T) for everything inside, from the (possibly frozen, sub-frame) frame. */
export const Clock: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  return <TimeOverride.Provider value={(frame * TPS) / fps}>{children}</TimeOverride.Provider>;
};

/**
 * Draws `children` `n` times across the shutter (n odd, so the middle sample is the frame itself) and
 * averages them. `samplesAt(frame)` gives n for each frame.
 */
export const MotionBlur: React.FC<{ samplesAt: (frame: number) => number; shutter?: number; children: React.ReactNode }> = ({ samplesAt, shutter = SHUTTER, children }) => {
  const frame = useCurrentFrame();
  const raw = Math.max(1, Math.round(samplesAt(frame)));
  const n = raw % 2 === 1 ? raw : raw + 1;
  const mid = (n - 1) / 2;
  // Offsets of the samples: the middle of each of n equal slices of the shutter.
  const offsets = Array.from({ length: n }, (_, i) => shutter * ((i + 0.5) / n - 0.5));
  // The centre first, then outwards, alternating before and after it.
  const order = [mid];
  for (let k = 1; k <= mid; k++) order.push(mid - k, mid + k);
  return (
    <AbsoluteFill>
      {order.map((i, k) => (
        <AbsoluteFill key={k === 0 ? "centre" : `s${k}`} style={{ opacity: k === 0 ? 1 : 1 / (k + 1) }}>
          <Freeze frame={frame + offsets[i]}>
            <Clock>{children}</Clock>
          </Freeze>
        </AbsoluteFill>
      ))}
    </AbsoluteFill>
  );
};
