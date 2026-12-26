import React from "react";
import { clamp } from "../lib/motion";
import { MARK, markWidth } from "../stage/Mark";

// The end card's mark in colour, and the app's Dock icon for the
// title. The same parts and the same build as studio/mark.tsx; new are the colours and a face for each part.
//
// The mark is three windows standing at three angles. So each part is a face of its own: deep navy for the fixed one,
// cobalt for the front one, a cooler, shaded blue for the one that waits, each a little lighter where the light comes from
// (upper left). That is all the light there is: nothing runs over the mark or the name.

/** Navy for the name and the fixed face; the button (end.tsx) stays the strongest blue on the card. */
export const NAVY = "#0F1D40";
type Face = { from: string; to: string; edge: string };
const FACES: Record<"fixed" | "front" | "wait", Face> = {
  fixed: { from: "#1B2F63", to: "#0B1636", edge: "#33508F" },
  front: { from: "#3460CC", to: "#1D43A8", edge: "#789BEE" },
  wait: { from: "#5672AE", to: "#33497F", edge: "#8FA8DC" },
};

const perimeter = (w: number, h: number, r = 16) => 2 * (w + h - 4 * r) + 2 * Math.PI * r;

export const CardMark: React.FC<{
  size: number;
  /** The build, as studio/mark.tsx. */
  fixed?: number;
  fixedDraw?: number;
  frontDraw?: number;
  front?: number;
  swing?: number;
  id?: string;
}> = ({ size, fixed = 1, fixedDraw = 0, frontDraw = 1, front = 1, swing = 1, id = "cm" }) => {
  const { fixed: fx, front: fr, wait: wt, pivot, radius, gap: g } = MARK;
  const outline = Math.max(0, 1 - front) * clamp(frontDraw * 1.5);
  const pF = perimeter(fx.w, fx.h), pR = perimeter(fr.w, fr.h);
  /** A face: its fill, and the light on its upper left edge. */
  const face = (name: keyof typeof FACES, r: { x: number; y: number; w: number; h: number }) => {
    const f = FACES[name];
    return (
      <>
        <defs>
          <linearGradient id={`${id}-${name}`} gradientUnits="userSpaceOnUse" x1={r.x} y1={r.y} x2={r.x + r.w * 0.55} y2={r.y + r.h}>
            <stop offset="0" stopColor={f.from} />
            <stop offset="1" stopColor={f.to} />
          </linearGradient>
          <linearGradient id={`${id}-${name}-rim`} gradientUnits="userSpaceOnUse" x1={r.x} y1={r.y} x2={r.x + r.w * 0.9} y2={r.y + r.h * 0.6}>
            <stop offset="0" stopColor={f.edge} stopOpacity={0.9} />
            <stop offset="0.55" stopColor={f.edge} stopOpacity={0} />
          </linearGradient>
        </defs>
        <rect x={r.x} y={r.y} width={r.w} height={r.h} rx={radius} fill={`url(#${id}-${name})`} />
        <rect x={r.x + 0.9} y={r.y + 0.9} width={r.w - 1.8} height={r.h - 1.8} rx={radius - 0.9} fill="none" stroke={`url(#${id}-${name}-rim)`} strokeWidth={1.8} />
      </>
    );
  };
  return (
    <svg width={markWidth(size)} height={size} viewBox={`${MARK.view.x} ${MARK.view.y} ${MARK.view.w} ${MARK.view.h}`} style={{ display: "block", overflow: "visible" }}>
      <defs>
        <mask id={`${id}-cut`} maskUnits="userSpaceOnUse" x="-100" y="-100" width="500" height="500">
          <rect x="-100" y="-100" width="500" height="500" fill="#fff" />
          <rect x={fr.x - g} y={fr.y - g} width={fr.w + 2 * g} height={fr.h + 2 * g} rx={radius + g} fill="#000" />
        </mask>
      </defs>
      <g mask={`url(#${id}-cut)`} opacity={clamp(swing * 3)}>
        <g transform={`rotate(${15 * swing} ${pivot.x} ${pivot.y})`}>{face("wait", wt)}</g>
      </g>
      <g opacity={front}>{face("front", fr)}</g>
      <rect x={fr.x} y={fr.y} width={fr.w} height={fr.h} rx={radius} fill="none" stroke={FACES.front.to} strokeWidth={4.5} strokeLinecap="round" strokeDasharray={pR} strokeDashoffset={pR * (1 - frontDraw)} opacity={outline} />
      <g opacity={fixed}>{face("fixed", fx)}</g>
      <rect x={fx.x} y={fx.y} width={fx.w} height={fx.h} rx={radius} fill="none" stroke={NAVY} strokeWidth={4} strokeDasharray={pF} strokeDashoffset={pF * (1 - fixedDraw)} opacity={fixedDraw > 0 ? 1 - fixed : 0} />
    </svg>
  );
};

/** The icon's outline (macOS's own rounded square), in the pack's 1024 grid. */
const ICON_SHAPE =
  "M383.41 100H640.59C722.19 100 763 103.9 799.79 112.14L806.92 113.89C854.88 131.34 892.66 169.12 910.11 217.08L911.86 224.21C920.1 261 924 301.81 924 383.41V640.59C924 722.19 920.1 763 911.86 799.79L910.11 806.92C892.66 854.88 854.88 892.66 806.92 910.11L799.79 911.86C763 920.1 722.19 924 640.59 924H383.41C301.81 924 261 920.1 224.21 911.86L217.08 910.11C169.12 892.66 131.34 854.88 113.89 806.92L112.14 799.79C103.9 763 100 722.19 100 640.59V383.41C100 301.81 103.9 261 112.14 224.21L113.89 217.08C131.34 169.12 169.12 131.34 217.08 113.89L224.21 112.14C261 103.9 301.81 100 383.41 100Z";

/**
 * The app's icon as it stands in the Dock, the dark one: the shape, the colours and the mark's place are
 * the icon pack's (Multisway-Icon-Pack/source/Multisway-AppIcon-portable.svg). Its three windows build as in `CardMark`:
 * the fixed one is there, the front one is drawn and fills, the one that waits swings out from behind it. `size`: its side.
 */
export const DockIcon: React.FC<{ size: number; fixed?: number; frontDraw?: number; front?: number; swing?: number; id?: string }> = ({ size, fixed = 1, frontDraw = 1, front = 1, swing = 1, id = "di" }) => {
  const { fixed: fx, front: fr, wait: wt, pivot, radius, gap: g } = MARK;
  const pR = perimeter(fr.w, fr.h);
  const down = (name: string, from: string, to: string) => (
    <linearGradient id={`${id}-${name}`} x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stopColor={from} />
      <stop offset="1" stopColor={to} />
    </linearGradient>
  );
  return (
    <svg width={size} height={size} viewBox="100 100 824 824" style={{ display: "block", overflow: "visible" }}>
      <defs>
        {down("bg", "#22344F", "#0B1322")}
        {down("fixed", "#F1F5FA", "#C2CDDC")}
        {down("front", "#8DB6FA", "#4A7DE0")}
        {down("back", "#8497B8", "#4A5C82")}
        <radialGradient id={`${id}-glow`} cx="0.62" cy="0.40" r="0.55">
          <stop offset="0" stopColor="#6A9BF2" stopOpacity="0.16" />
          <stop offset="1" stopColor="#6A9BF2" stopOpacity="0" />
        </radialGradient>
        <linearGradient id={`${id}-sheen`} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#FFFFFF" stopOpacity="0.10" />
          <stop offset="0.5" stopColor="#FFFFFF" stopOpacity="0" />
        </linearGradient>
        <linearGradient id={`${id}-rim`} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#FFFFFF" stopOpacity="0.34" />
          <stop offset="0.35" stopColor="#FFFFFF" stopOpacity="0.05" />
          <stop offset="1" stopColor="#FFFFFF" stopOpacity="0.10" />
        </linearGradient>
        <clipPath id={`${id}-shape`}>
          <path d={ICON_SHAPE} />
        </clipPath>
        <mask id={`${id}-cut`} maskUnits="userSpaceOnUse" x="-100" y="-100" width="500" height="500">
          <rect x="-100" y="-100" width="500" height="500" fill="#fff" />
          <rect x={fr.x - g} y={fr.y - g} width={fr.w + 2 * g} height={fr.h + 2 * g} rx={radius + g} fill="#000" />
        </mask>
      </defs>
      {["bg", "glow", "sheen"].map((f) => (
        <path key={f} d={ICON_SHAPE} fill={`url(#${id}-${f})`} />
      ))}
      {/* (Half of the stroke falls outside and is cut off.) */}
      <path d={ICON_SHAPE} fill="none" stroke={`url(#${id}-rim)`} strokeWidth={12} clipPath={`url(#${id}-shape)`} />
      <g transform="translate(512 504) scale(2.85375) translate(-128 -128)">
        <g mask={`url(#${id}-cut)`} opacity={clamp(swing * 3)}>
          <rect x={wt.x} y={wt.y} width={wt.w} height={wt.h} rx={radius} fill={`url(#${id}-back)`} transform={`rotate(${15 * swing} ${pivot.x} ${pivot.y})`} />
        </g>
        <rect x={fr.x} y={fr.y} width={fr.w} height={fr.h} rx={radius} fill={`url(#${id}-front)`} opacity={front} />
        <rect x={fr.x} y={fr.y} width={fr.w} height={fr.h} rx={radius} fill="none" stroke="#8DB6FA" strokeWidth={5} strokeLinecap="round" strokeDasharray={pR} strokeDashoffset={pR * (1 - frontDraw)} opacity={Math.max(0, 1 - front) * clamp(frontDraw * 1.5)} />
        <rect x={fx.x} y={fx.y} width={fx.w} height={fx.h} rx={radius} fill={`url(#${id}-fixed)`} opacity={fixed} />
      </g>
    </svg>
  );
};
