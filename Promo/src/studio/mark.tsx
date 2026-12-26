import React from "react";
import { clamp } from "../lib/motion";
import { MARK, markWidth } from "../stage/Mark";

// The Multisway mark for the light studio: forked from src/stage/Mark.tsx with the icon pack's
// "color" palette (Multisway-Icon-Pack/source/mark/multisway-mark-color.svg, made for light
// backgrounds) instead of "color-on-dark", and without the glow round the outlines it draws while
// it builds. Same parts, same build.

const PAL = { waiting: "#44587C", front: "#3D70D6", fixed: "#101B2D" };
const perimeter = (w: number, h: number, r = 16) => 2 * (w + h - 4 * r) + 2 * Math.PI * r;

export const LightMark: React.FC<{
  size: number;
  fixed?: number;
  frontDraw?: number;
  front?: number;
  fixedDraw?: number;
  swing?: number;
  id?: string;
  /**
   * Where the two panes are on their way into the mark, in the mark's own units (its view is 184
   * tall): an offset from their place, so the end card can slide them together as two windows.
   */
  fixedAt?: { x: number; y: number };
  frontAt?: { x: number; y: number };
}> = ({ size, fixed = 1, frontDraw = 1, front = 1, fixedDraw = 0, swing = 1, id = "m", fixedAt = { x: 0, y: 0 }, frontAt = { x: 0, y: 0 } }) => {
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
      </defs>
      <g transform={`translate(${frontAt.x} ${frontAt.y})`}>
        <g mask={`url(#${id}-cut)`} opacity={clamp(swing * 3)}>
          <rect x={wt.x} y={wt.y} width={wt.w} height={wt.h} rx={MARK.radius} fill={PAL.waiting} transform={`rotate(${15 * swing} ${pivot.x} ${pivot.y})`} />
        </g>
        <rect x={fr.x} y={fr.y} width={fr.w} height={fr.h} rx={MARK.radius} fill={PAL.front} opacity={front} />
        <rect x={fr.x} y={fr.y} width={fr.w} height={fr.h} rx={MARK.radius} fill="none" stroke={PAL.front} strokeWidth={4.5} strokeLinecap="round" strokeDasharray={pR} strokeDashoffset={pR * (1 - frontDraw)} opacity={outline} />
      </g>
      <g transform={`translate(${fixedAt.x} ${fixedAt.y})`}>
        <rect x={fx.x} y={fx.y} width={fx.w} height={fx.h} rx={MARK.radius} fill={PAL.fixed} opacity={fixed} />
        <rect x={fx.x} y={fx.y} width={fx.w} height={fx.h} rx={MARK.radius} fill="none" stroke={PAL.fixed} strokeWidth={4} strokeDasharray={pF} strokeDashoffset={pF * (1 - fixedDraw)} opacity={fixedDraw > 0 ? 1 - fixed : 0} />
      </g>
    </svg>
  );
};
