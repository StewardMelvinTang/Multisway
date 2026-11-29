import React from "react";
import { AbsoluteFill } from "remotion";
import { C } from "../theme";
import { drift } from "../lib/motion";
import { BAR, beatPulse } from "../lib/time";

/**
 * The promo's living background: ink gradient with three slow light orbs that drift on their own
 * paths, a faint lift on every downbeat, a vignette and fine grain (which also prevents banding).
 */
export const Backdrop: React.FC<{ t: number; energy?: number }> = ({ t, energy = 1 }) => {
  const pulse = beatPulse(t, BAR, 14) * energy;
  const orb = (seed: number, x0: number, y0: number, ax: number, ay: number) => ({
    x: x0 + drift(t, seed) * ax,
    y: y0 + drift(t, seed + 7) * ay,
  });
  const a = orb(1, 22, 18, 9, 7);
  const b = orb(2, 82, 88, 8, 6);
  const c = orb(3, 64, 34, 12, 9);
  return (
    <AbsoluteFill style={{ background: `linear-gradient(180deg, ${C.ink900} 0%, ${C.ink950} 100%)` }}>
      <AbsoluteFill
        style={{
          background: [
            `radial-gradient(ellipse 48% 42% at ${a.x}% ${a.y}%, rgba(74,125,224,${0.3 + 0.06 * pulse}), transparent 70%)`,
            `radial-gradient(ellipse 52% 46% at ${b.x}% ${b.y}%, rgba(61,112,214,${0.22 + 0.05 * pulse}), transparent 70%)`,
            `radial-gradient(ellipse 36% 30% at ${c.x}% ${c.y}%, rgba(132,151,184,0.12), transparent 70%)`,
          ].join(","),
        }}
      />
      <AbsoluteFill style={{ background: "radial-gradient(ellipse 85% 75% at 50% 50%, transparent 55%, rgba(4,7,13,0.55) 100%)" }} />
      <Grain />
    </AbsoluteFill>
  );
};

export const Grain: React.FC<{ opacity?: number }> = ({ opacity = 0.05 }) => (
  <AbsoluteFill style={{ opacity, mixBlendMode: "overlay", pointerEvents: "none" }}>
    <svg width="100%" height="100%">
      <filter id="grain">
        <feTurbulence type="fractalNoise" baseFrequency="0.9" numOctaves="2" stitchTiles="stitch" />
        <feColorMatrix type="saturate" values="0" />
      </filter>
      <rect width="100%" height="100%" filter="url(#grain)" />
    </svg>
  </AbsoluteFill>
);

/** A full-frame flash of light, for hits on the beat. */
export const Flash: React.FC<{ amount: number; color?: string }> = ({ amount, color = "rgba(141,182,250,1)" }) =>
  amount <= 0.001 ? null : <AbsoluteFill style={{ background: `radial-gradient(ellipse 60% 55% at 50% 50%, ${color}, transparent 75%)`, opacity: amount, mixBlendMode: "screen", pointerEvents: "none" }} />;
