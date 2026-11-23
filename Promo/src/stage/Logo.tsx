import React from "react";
import { C, FONT } from "../theme";
import { easeOut, kf, ramp } from "../lib/anim";

// The "Sway" mark, built from the master geometry in Multisway-Icon-Pack/source/generator/brand.py:
// fixed pane, front window, and the waiting window swung 15° about the front window's lower-right
// corner and cut back 12 units around it. At t = 1 it is exactly multisway-mark-color-on-dark.svg.

const FIXED = { x: 25.68, y: 48, w: 76, h: 160 };
const FRONT = { x: 117.68, y: 72, w: 80, h: 136 };
const WAIT = { x: 117.68, y: 64, w: 80, h: 136 };
const PIVOT = { x: 197.68, y: 204 };
const GAP = 12;

export const SwayMark: React.FC<{ t: number; size: number; id?: string }> = ({ t, size, id = "sway" }) => {
  const fixedIn = ramp(t, 0, 0.42, easeOut);
  const frontIn = ramp(t, 0.18, 0.6, easeOut);
  const swing = kf(t, [[0.42, 0], [1, 15]], easeOut);
  const waitIn = ramp(t, 0.42, 0.62);
  const h = size;
  const w = (size * 228.64) / 184;
  return (
    <svg width={w} height={h} viewBox="13.68 36 228.64 184" style={{ display: "block", overflow: "visible" }}>
      <defs>
        <mask id={`${id}-cut`} maskUnits="userSpaceOnUse" x="-100" y="-100" width="500" height="500">
          <rect x="-100" y="-100" width="500" height="500" fill="#fff" />
          <rect x={FRONT.x - GAP} y={FRONT.y - GAP} width={FRONT.w + 2 * GAP} height={FRONT.h + 2 * GAP} rx={16 + GAP} fill="#000" />
        </mask>
      </defs>
      <g mask={`url(#${id}-cut)`} opacity={waitIn}>
        <rect
          x={WAIT.x}
          y={WAIT.y}
          width={WAIT.w}
          height={WAIT.h}
          rx={16}
          fill={C.slate500}
          transform={`rotate(${swing} ${PIVOT.x} ${PIVOT.y})`}
        />
      </g>
      <rect
        x={FRONT.x}
        y={FRONT.y + (1 - frontIn) * 18}
        width={FRONT.w}
        height={FRONT.h}
        rx={16}
        fill={C.blue400}
        opacity={frontIn}
      />
      <rect
        x={FIXED.x}
        y={FIXED.y + (1 - fixedIn) * 24}
        width={FIXED.w}
        height={FIXED.h}
        rx={16}
        fill={C.mist50}
        opacity={fixedIn}
      />
    </svg>
  );
};

/**
 * The horizontal lockup: cap height 0.56 × the mark's height, caps centred on the mark, and a
 * mark-to-word gap of ⅔ of the fixed pane's width (icon pack README, "Lockup construction").
 * The word is set live in Inter Display SemiBold, the lockup's typeface.
 */
export const Lockup: React.FC<{ markT: number; wordT: number; height: number }> = ({ markT, wordT, height }) => {
  const capHeight = 0.56 * height;
  const fontSize = capHeight / 0.727; // Inter's cap height is about 0.727 em.
  const gap = ((2 / 3) * 76 * height) / 184;
  return (
    <div style={{ display: "flex", alignItems: "center", gap }}>
      <SwayMark t={markT} size={height} id="lockup" />
      <div
        style={{
          fontFamily: FONT,
          fontWeight: 600,
          fontVariationSettings: '"opsz" 32',
          fontSize,
          lineHeight: 1,
          letterSpacing: "-0.01em",
          color: C.mist50,
          opacity: wordT,
          translate: `${(1 - wordT) * -fontSize * 0.25}px 0px`,
          clipPath: `inset(-20% ${(1 - wordT) * 100}% -20% 0)`,
        }}
      >
        Multisway
      </div>
    </div>
  );
};
