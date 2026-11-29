import React from "react";
import { C } from "../theme";
import { clamp, type Rect } from "../lib/motion";

// The Multisway mark, rebuilt from the icon pack's master geometry
// (Multisway-Icon-Pack/source/generator/brand.py) so each part can animate. With every part at 1 it
// matches multisway-mark-color-on-dark.svg exactly (pixel diff: 0.00 %).

export const MARK = {
  view: { x: 13.68, y: 36, w: 228.64, h: 184 },
  fixed: { x: 25.68, y: 48, w: 76, h: 160 },
  front: { x: 117.68, y: 72, w: 80, h: 136 },
  wait: { x: 117.68, y: 64, w: 80, h: 136 },
  pivot: { x: 197.68, y: 204 },
  radius: 16,
  gap: 12,
};
const perimeter = (w: number, h: number, r = 16) => 2 * (w + h - 4 * r) + 2 * Math.PI * r;

/** A part of the mark, in composition pixels, for a mark of height `size` centred at (cx, cy). */
export function markPart(part: "fixed" | "front" | "wait", cx: number, cy: number, size: number): Rect {
  const k = size / MARK.view.h;
  const p = MARK[part];
  return { x: cx - (MARK.view.w / 2) * k + (p.x - MARK.view.x) * k, y: cy - (MARK.view.h / 2) * k + (p.y - MARK.view.y) * k, w: p.w * k, h: p.h * k };
}
export const markWidth = (size: number) => (size * MARK.view.w) / MARK.view.h;

export const Mark: React.FC<{
  size: number;
  /** Fixed pane fill. */
  fixed?: number;
  /** Front window outline drawn (0…1) and fill. */
  frontDraw?: number;
  front?: number;
  /** Fixed pane outline drawn. */
  fixedDraw?: number;
  /** Waiting window: 0 hidden, 1 swung in to 15°; may overshoot slightly. */
  swing?: number;
  glow?: number;
  id?: string;
}> = ({ size, fixed = 1, frontDraw = 1, front = 1, fixedDraw = 0, swing = 1, glow = 1, id = "m" }) => {
  const pF = perimeter(MARK.fixed.w, MARK.fixed.h);
  const pR = perimeter(MARK.front.w, MARK.front.h);
  const g = MARK.gap;
  const { front: fr, fixed: fx, wait: wt, pivot } = MARK;
  const outline = Math.max(0, 1 - front) * clamp(frontDraw * 1.5);
  return (
    <svg width={markWidth(size)} height={size} viewBox={`${MARK.view.x} ${MARK.view.y} ${MARK.view.w} ${MARK.view.h}`} style={{ display: "block", overflow: "visible" }}>
      <defs>
        <mask id={`${id}-cut`} maskUnits="userSpaceOnUse" x="-100" y="-100" width="500" height="500">
          <rect x="-100" y="-100" width="500" height="500" fill="#fff" />
          <rect x={fr.x - g} y={fr.y - g} width={fr.w + 2 * g} height={fr.h + 2 * g} rx={MARK.radius + g} fill="#000" />
        </mask>
        <filter id={`${id}-glow`} x="-50%" y="-50%" width="200%" height="200%">
          <feGaussianBlur stdDeviation="4" result="b" />
          <feMerge>
            <feMergeNode in="b" />
            <feMergeNode in="SourceGraphic" />
          </feMerge>
        </filter>
      </defs>
      <g mask={`url(#${id}-cut)`} opacity={clamp(swing * 3)}>
        <rect x={wt.x} y={wt.y} width={wt.w} height={wt.h} rx={MARK.radius} fill={C.slate500} transform={`rotate(${15 * swing} ${pivot.x} ${pivot.y})`} />
      </g>
      <rect x={fr.x} y={fr.y} width={fr.w} height={fr.h} rx={MARK.radius} fill={C.blue400} opacity={front} />
      <rect x={fx.x} y={fx.y} width={fx.w} height={fx.h} rx={MARK.radius} fill={C.mist50} opacity={fixed} />
      {(outline > 0 || fixedDraw > 0) && (
        <g filter={`url(#${id}-glow)`} opacity={glow}>
          {fixedDraw > 0 && fixed < 1 && (
            <rect x={fx.x} y={fx.y} width={fx.w} height={fx.h} rx={MARK.radius} fill="none" stroke={C.mist50} strokeWidth={4} strokeDasharray={pF} strokeDashoffset={pF * (1 - fixedDraw)} opacity={1 - fixed} />
          )}
          {outline > 0 && (
            <rect
              x={fr.x}
              y={fr.y}
              width={fr.w}
              height={fr.h}
              rx={MARK.radius}
              fill="none"
              stroke={C.blue300}
              strokeWidth={4.5}
              strokeLinecap="round"
              strokeDasharray={pR}
              strokeDashoffset={pR * (1 - frontDraw)}
              opacity={outline}
            />
          )}
        </g>
      )}
    </svg>
  );
};
