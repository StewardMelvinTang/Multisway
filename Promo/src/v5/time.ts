// The v5 clock. One T is 1/30 s, as in the landing-page cut (src/launch): its scenes play at the
// speed they have there. The composition renders at 60 fps, so T advances by 0.5
// per output frame, and by fractions of that inside the motion-blur samples.
//
// `Clock` provides the time to everything below it through lib/time's `TimeOverride`, so the shared
// components that call `useT()` (a caret, typing dots, the pointer's click ring) follow the same
// clock as the film. The motion-blur sampler (blur.tsx) puts one Clock under each sample.

import React from "react";
import { useCurrentFrame, useVideoConfig } from "remotion";
import { TimeOverride } from "../lib/time";

/** T per second. */
export const TPS = 30;
/** Output frames per second. */
export const FPS = 60;
/** One output frame in T. */
export const FRAME = TPS / FPS;
/** Seconds of a time in T. */
export const sec = (t: number) => t / TPS;
/** Output frames of a duration in T. */
export const framesOf = (t: number) => Math.ceil(t / FRAME);

/**
 * Provides the film's time (T) for everything inside, from the (possibly frozen, sub-frame) frame:
 * `origin` + frame in T. A slice of the film starts its clock at the T where it begins, so the scenes
 * keep the landing-page cut's own times.
 */
export const Clock: React.FC<{ origin: number; children: React.ReactNode }> = ({ origin, children }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  return React.createElement(TimeOverride.Provider, { value: origin + (frame * TPS) / fps }, children);
};
