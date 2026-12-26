import React from "react";
import { ACCENT } from "../theme";
import type { SpringCfg } from "../lib/motion";
import { APPS, AppIcon, type Kind } from "./apps";
import { AppGlass, DEEP, NameCapsule } from "./appglass";

// A tab or a pill's icon in the hand, and the line it can be let go on (the app's Overlays/TabLift.swift).

/** The app's own springs: the icon as it is lifted, and as what it would do changes (another zone, the line). */
export const LIFT_SPRING: SpringCfg = { w: 28.6, z: 0.75 };
export const LOOK_SPRING: SpringCfg = { w: 24.2, z: 0.68 };
/** The line and the zones fade in and out in this long (T; 0.12 s). */
export const LINE_FADE = 3.6;

const clamp01 = (v: number) => Math.min(1, Math.max(0, v));
const mix = (a: number, b: number, k: number) => a + (b - a) * k;

/**
 * What a drag from a tab or an icon carries. Every number is 0..1 and may run over a little (a spring):
 * - `lift`: it comes out of the bar, growing from 70 % to its full 44 pt;
 * - `own`: over the zone it came from, where letting go does nothing: the icon faded to 40 %, the name to 55 % (its capsule stays whole, or
 *   the window's text would be read through the name);
 * - `over`: over another zone: 140 %, a deeper shadow;
 * - `free`: near the line: 70 %, inside a dashed window outline, and the capsule says "Free window".
 */
export const CarriedIcon: React.FC<{
  /** The pointer's tip (desk points): the icon's middle. */
  x: number;
  y: number;
  kind: Kind;
  lift?: number;
  own?: number;
  over?: number;
  free?: number;
  /** 0..1: the capsule below it. */
  name?: number;
  title?: string;
  /** Degrees, about the pointer's tip; the capsule hangs straighter. */
  tilt?: number;
  opacity?: number;
  /** How far the capsule hangs below the pointer's tip. The app has it at 38 pt; the film's arrow is larger, and must not lie on the letters. */
  hang?: number;
}> = ({ x, y, kind, lift = 1, own = 0, over = 0, free = 0, name = 1, title, tilt = 0, opacity = 1, hang = 48 }) => {
  const shown = clamp01(opacity);
  if (shown <= 0.001) return null;
  const there = shown * mix(1, 0.4, clamp01(own));
  const f = clamp01(free);
  const big = clamp01(over) * (1 - f);
  const scale = mix(0.7, 1, lift) * mix(mix(1, 1.4, over), 0.7, free);
  // The words change where neither can be read, never one through the other.
  const plain = clamp01(name) * clamp01(1 - 2.4 * f), loose = clamp01(name) * clamp01((f - 0.45) / 0.45);
  return (
    <div style={{ ...DEEP, position: "absolute", left: x, top: y, width: 0, height: 0, rotate: tilt ? `${tilt}deg` : undefined }}>
      {f > 0.002 && (
        <div style={{ ...DEEP, position: "absolute", left: -29, top: -23, width: 58, height: 46, scale: String(mix(0.6, 1, free)) }}>
          <AppGlass w={58} h={46} r={9} show={f * there} shadow={0.8} />
          <svg width={58} height={46} style={{ position: "absolute", left: 0, top: 0, opacity: f * there }}>
            <rect x={1} y={1} width={56} height={44} rx={8} fill="none" style={{ stroke: ACCENT }} strokeWidth={2} strokeDasharray="5 3" />
          </svg>
        </div>
      )}
      <div style={{ position: "absolute", left: -22, top: -22, opacity: there, scale: String(scale), filter: `drop-shadow(0 ${mix(3, 6, big)}px ${mix(7, 11, big)}px rgba(0,0,0,${mix(0.26, 0.34, big)}))` }}>
        <AppIcon kind={kind} size={44} />
      </div>
      <div style={{ ...DEEP, position: "absolute", left: 0, top: 0, width: 0, height: 0, rotate: tilt ? `${-0.7 * tilt}deg` : undefined }}>
        <NameCapsule x={0} y={hang} text={title ?? APPS[kind].title} size={13} weight={600} pad={[10, 4]} show={plain * shown} ink={mix(1, 0.55, clamp01(own))} />
        <NameCapsule x={0} y={hang} text="Free window" size={13} weight={600} pad={[10, 4]} show={loose * shown} free />
      </div>
    </div>
  );
};

/** The line between two zones while something held over it would leave them: lit along its whole length, 4 pt short of both ends. */
export const LitLine: React.FC<{
  /** Where it is (desk x, or y with `across`), and its ends along the other axis. */
  at: number;
  from: number;
  to: number;
  show: number;
  /** A line that lies across, between an upper and a lower zone. */
  across?: boolean;
  z?: number;
}> = ({ at, from, to, show, across = false, z = 2600 }) => {
  if (show <= 0.001) return null;
  const long = to - from - 8;
  const glow = (a: number, blur: number) => `0 0 ${blur}px color-mix(in srgb, ${ACCENT} ${a}%, transparent)`;
  return (
    <div
      style={{
        position: "absolute",
        left: across ? from + 4 : at - 3,
        top: across ? at - 3 : from + 4,
        width: across ? long : 6,
        height: across ? 6 : long,
        borderRadius: 3,
        background: ACCENT,
        boxShadow: `${glow(90, 16)}, ${glow(50, 6)}`,
        opacity: show,
        zIndex: z,
      }}
    />
  );
};
