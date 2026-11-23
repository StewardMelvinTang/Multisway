import React from "react";
import { AbsoluteFill, useCurrentFrame, useVideoConfig } from "remotion";
import { easeInOut, ramp } from "../lib/anim";
import { Screen } from "../stage/Screen";
import { Keycaps, type KeyEvent } from "../stage/Overlays";

/**
 * Shared frame for the page loops: a logical desktop scaled to the composition, keycaps in
 * composition pixels, and an optional cross-fade back to frame 0 for loops whose last state
 * differs from their first.
 */
export const LoopFrame: React.FC<{
  w: number;
  h: number;
  app: (f: number) => string;
  keys?: KeyEvent[];
  crossfade?: number;
  Body: React.FC<{ f: number }>;
}> = ({ w, h, app, keys = [], crossfade = 0, Body }) => {
  const f = useCurrentFrame();
  const { width, durationInFrames } = useVideoConfig();
  const back = crossfade > 0 ? ramp(f, durationInFrames - crossfade, durationInFrames - 1, easeInOut) : 0;
  return (
    <AbsoluteFill style={{ backgroundColor: "#0A111E" }}>
      <AbsoluteFill>
        <Screen w={w} h={h} scale={width / w} app={app(f)}>
          <Body f={f} />
        </Screen>
      </AbsoluteFill>
      {back > 0 && (
        <AbsoluteFill style={{ opacity: back }}>
          <Screen w={w} h={h} scale={width / w} app={app(0)}>
            <Body f={0} />
          </Screen>
        </AbsoluteFill>
      )}
      <Keycaps events={keys} />
    </AbsoluteFill>
  );
};
