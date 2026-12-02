import React from "react";
import { useCurrentFrame, useVideoConfig } from "remotion";

// All promo timings are written in "T": frames at 30 fps. Components read T through `useT()`, so the
// same constants work when the composition renders at 60 fps (T advances by 0.5 per frame) and inside
// motion blur, which renders sub-frames.
export const BASE_FPS = 30;

/**
 * A time in T that replaces the frame's own for everything inside it. The landing page's loops
 * (src/launch/page.tsx) draw a chapter of the launch cut at times of their own, and the details
 * inside the windows that read `useT()` (a caret, typing dots) must follow the same time.
 */
export const TimeOverride = React.createContext<number | null>(null);

export function useT(): number {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const override = React.useContext(TimeOverride);
  return override ?? (frame * BASE_FPS) / fps;
}

// Music grid: "Funkee Monkeee" (Mixkit), 120 BPM, first beat 0.247 s into the file
// (scripts/analyze-music.mjs). One beat is 15 T, one bar 60 T.
export const BEAT = 15;
export const BAR = 60;
export const BEAT0 = 7.41;
/** Start of beat n (0-based). */
export const beat = (n: number) => BEAT0 + n * BEAT;
/** Start of bar n (1-based: bar 1 is the first downbeat). */
export const bar = (n: number) => BEAT0 + (n - 1) * BAR;

/** 1 on each beat, decaying to 0 before the next one: drives subtle beat pulses. */
export function beatPulse(t: number, every = BEAT, decay = 6, attack = 1.5): number {
  if (t < BEAT0) return 0;
  const since = (t - BEAT0) % every;
  // A short attack instead of a jump, then an exponential fall.
  return since < attack ? (since / attack) ** 2 : Math.exp(-(since - attack) / decay);
}
