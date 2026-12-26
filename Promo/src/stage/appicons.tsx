import React from "react";
import type { Kind } from "./apps";

// The stand-in apps' icons on the realistic desktop. A small white sheet with fine print in the middle of a coloured tile looks the same for
// every app at the size of a tab. So:
//
// - one sign for each app, large and bold enough to be known at 16 points, and three kinds of tile among them, as in a real Dock: coloured ones,
//   light ones (calendar, design) and dark ones (terminal, code editor); Photos and the map fill their whole tile;
// - one light on all of them: the tile a little lighter at the top with a lit upper edge, the sign with a soft shadow close under it.
//
// All drawn for the film on a grid of 64; no Apple icon, SF Symbol or third-party artwork is copied.

/** macOS's own rounded square on the grid: the tile lies from 2 to 62. */
const TILE =
  "M22.64 2H41.36C47.3 2 50.27 2 52.95 2.88L53.47 3.02C56.96 4.29 59.71 7.04 60.98 10.53L61.12 11.05C62 13.73 62 16.7 62 22.64V41.36C62 47.3 62 50.27 61.12 52.95L60.98 53.47C59.71 56.96 56.96 59.71 53.47 60.98L52.95 61.12C50.27 62 47.3 62 41.36 62H22.64C16.7 62 13.73 62 11.05 61.12L10.53 60.98C7.04 59.71 4.29 56.96 3.02 53.47L2.88 52.95C2 50.27 2 47.3 2 41.36V22.64C2 16.7 2 13.73 2.88 11.05L3.02 10.53C4.29 7.04 7.04 4.29 10.53 3.02L11.05 2.88C13.73 2 16.7 2 22.64 2Z";

type Sign = {
  /** The tile, from top to bottom. */
  tile: [string, string];
  /** A light tile gets a hairline round it, a dark one a clearer lit edge. */
  tone?: "light" | "dark";
  /** What stands on the tile, in one colour: drawn once more under itself, as its shadow. */
  shape?: (fill: string) => React.ReactNode;
  /** The shadow's colour. */
  shade?: string;
  /** What fills the tile, cut to its outline; `id` names the drawing's own gradients. */
  scene?: (id: string) => React.ReactNode;
  /** The sign itself in its colours. `small`: at the size of a tab. */
  art: (id: string, small: boolean) => React.ReactNode;
};

const stroke = (color: string, w: number) => ({ fill: "none", stroke: color, strokeWidth: w, strokeLinecap: "round" as const, strokeLinejoin: "round" as const });
const down = (id: string, a: string, b: string, y1 = 0, y2 = 1) => (
  <linearGradient id={id} x1="0" y1={y1} x2="0" y2={y2}>
    <stop offset="0" stopColor={a} />
    <stop offset="1" stopColor={b} />
  </linearGradient>
);

const PAGE = "M21.5 11.5H36.6L48 22.9V46.5A6 6 0 0 1 42 52.5H22A6 6 0 0 1 16 46.5V17.5A6 6 0 0 1 21.5 11.5Z";
const BUBBLE_FRONT = "M18.4 24.5H38.6A8.4 8.4 0 0 1 47 32.9V38.6A8.4 8.4 0 0 1 38.6 47H27.6L19.9 53.1A1.7 1.7 0 0 1 17.1 51.8V46.9A8.4 8.4 0 0 1 10 38.6V32.9A8.4 8.4 0 0 1 18.4 24.5Z";
const BUBBLE_BACK = "M27 11H45.6A8.4 8.4 0 0 1 54 19.4V26.6A8.4 8.4 0 0 1 48.6 34.4";
const ROUND = "M32 11.5A18.7 18.7 0 1 1 23.4 46.8L15.8 49.4A2 2 0 0 1 13.3 46.8L15.9 39.4A18.7 18.7 0 0 1 32 11.5Z";
const PIN = "M42 13.5A11.2 11.2 0 0 1 53.2 24.7C53.2 32 46.5 37.6 43.6 42.3A1.9 1.9 0 0 1 40.4 42.3C37.5 37.6 30.8 32 30.8 24.7A11.2 11.2 0 0 1 42 13.5Z";

const SIGNS: Record<Kind, Sign> = {
  // An envelope in two tones: its flap is the lighter sheet.
  mail: {
    tile: ["#4DB2FF", "#1561EE"],
    shade: "#0A3FAE",
    shape: (f) => <rect x="10.5" y="17" width="43" height="30.5" rx="7" fill={f} />,
    art: (id) => (
      <g>
        <defs>{down(`${id}a`, "#D3E5FF", "#F4F9FF")}</defs>
        <rect x="10.5" y="17" width="43" height="30.5" rx="7" fill={`url(#${id}a)`} />
        <path d="M11.6 23.2L28.2 36.9A6 6 0 0 0 35.8 36.9L52.4 23.2" {...stroke("#1F6BEF", 3.4)} strokeLinecap="butt" opacity="0.9" />
        <path d="M11.6 21.2A7 7 0 0 1 17.5 17H46.5A7 7 0 0 1 52.4 21.2L35.8 34.9A6 6 0 0 1 28.2 34.9Z" fill="#FFFFFF" />
      </g>
    ),
  },
  // Something that answers: one round bubble with a voice in it.
  assistant: {
    tile: ["#F2688F", "#7C2A7A"],
    shade: "#3E0F42",
    shape: (f) => <path d={ROUND} fill={f} />,
    art: () => (
      <g>
        <path d={ROUND} fill="#FFFFFF" />
        <path d="M23.2 27.4V33M32 21.6V38.8M40.8 25.4V35" {...stroke("#A8357A", 5)} />
      </g>
    ),
  },
  // A sheet and the pencil that has just written on it.
  notes: {
    tile: ["#FFDE59", "#F9AE17"],
    shade: "#B26A00",
    shape: (f) => <rect x="13" y="12" width="33" height="40.5" rx="6.5" fill={f} />,
    art: (_id, small) => (
      <g>
        <rect x="13" y="12" width="33" height="40.5" rx="6.5" fill="#FFFFFF" />
        <path d={small ? "M20.5 22H38M20.5 31H30" : "M20.5 21.5H38.5M20.5 29.3H34M20.5 37.1H27.5"} {...stroke("#E8B04A", small ? 4 : 3.2)} />
        <g transform="translate(25.8 47.6) rotate(-45)">
          <path d="M0 0L7.5 -4.4H33.5A3.2 3.2 0 0 1 36.7 -1.2V1.2A3.2 3.2 0 0 1 33.5 4.4H7.5Z" fill="#FFFFFF" stroke="#FFFFFF" strokeWidth="4" strokeLinejoin="round" />
          <path d="M7.5 -4.4H28V4.4H7.5Z" fill="#F0642D" />
          <path d="M7.5 -4.4H28V-0.6H7.5Z" fill="#FF8A4C" />
          <path d="M28 -4.4H33.5A3.2 3.2 0 0 1 36.7 -1.2V1.2A3.2 3.2 0 0 1 33.5 4.4H28Z" fill="#4A4F5E" />
          <path d="M0 0L7.5 -4.4V4.4Z" fill="#FFD9AE" />
          <path d="M0 0L3.2 -1.9V1.9Z" fill="#3A3D49" />
        </g>
      </g>
    ),
  },
  // A table: its heading, its cells, and the sum.
  sheet: {
    tile: ["#41DB87", "#0B9A54"],
    shade: "#056336",
    shape: (f) => <rect x="11.5" y="12.5" width="41" height="39" rx="7" fill={f} />,
    art: (id) => (
      <g>
        <defs>
          <clipPath id={`${id}a`}>
            <rect x="11.5" y="12.5" width="41" height="39" rx="7" />
          </clipPath>
        </defs>
        <g clipPath={`url(#${id}a)`}>
          <rect x="11.5" y="12.5" width="41" height="39" fill="#17A862" />
          <rect x="11.5" y="12.5" width="41" height="11" fill="#FFFFFF" />
          {[26.3, 39.7].map((y) =>
            [11.5, 26.1, 40.7].map((x) => <rect key={`${x}${y}`} x={x} y={y} width={11.8} height={y > 30 ? 11.8 : 10.6} rx="0.8" fill={x > 40 && y > 30 ? "#FFE066" : x < 20 ? "#EAFBF1" : "#FFFFFF"} />),
          )}
        </g>
      </g>
    ),
  },
  // Two who talk: one bubble in front of the other.
  chat: {
    tile: ["#B08BFF", "#6A35E3"],
    shade: "#3E169E",
    shape: (f) => <path d={BUBBLE_FRONT} fill={f} />,
    art: () => (
      <g>
        <path d={`${BUBBLE_BACK}L46.9 34.4A10.9 10.9 0 0 0 38.6 22H18.7A8.4 8.4 0 0 1 27 11Z`} fill="#FFFFFF" opacity="0.56" />
        <path d={BUBBLE_FRONT} fill="#FFFFFF" />
        {[19.4, 28.5, 37.6].map((x) => (
          <circle key={x} cx={x} cy="35.8" r="3.1" fill="#7A45EC" />
        ))}
      </g>
    ),
  },
  // The prompt and its cursor.
  terminal: {
    tile: ["#40475A", "#10131C"],
    tone: "dark",
    shade: "#000000",
    shape: (f) => <path d="M15.5 20L27.5 32L15.5 44M34 44H48.5" {...stroke(f, 6)} />,
    art: () => (
      <g>
        <path d="M15.5 20L27.5 32L15.5 44" {...stroke("#5DF0B4", 6)} />
        <path d="M34 44H48.5" {...stroke("#FFFFFF", 6)} />
      </g>
    ),
  },
  // The sun over two ridges, from edge to edge.
  gallery: {
    tile: ["#FFC94F", "#FF6A4D"],
    scene: (id) => (
      <g>
        <defs>
          {down(`${id}a`, "#FFCB52", "#FF6F5A", 0, 0.85)}
          {down(`${id}b`, "#F0524F", "#C93262")}
          {down(`${id}c`, "#8E2A6B", "#4A1C5C")}
        </defs>
        <rect width="64" height="64" fill={`url(#${id}a)`} />
        <circle cx="41.5" cy="22.5" r="8.6" fill="#FFF6DC" />
        <path d="M0 49L17.2 28.9A5 5 0 0 1 24.8 28.9L52 62H0Z" fill={`url(#${id}b)`} />
        <path d="M12 64L36.3 39.4A5 5 0 0 1 43.5 39.5L66 64Z" fill={`url(#${id}c)`} />
      </g>
    ),
    art: () => null,
  },
  // The day.
  calendar: {
    tile: ["#FFFFFF", "#F1F2F5"],
    tone: "light",
    shade: "#30343C",
    scene: (id) => (
      <g>
        <defs>{down(`${id}a`, "#FF6B60", "#EB3440")}</defs>
        <rect width="64" height="21" fill={`url(#${id}a)`} />
        <circle cx="21" cy="12" r="2.9" fill="#FFFFFF" />
        <circle cx="43" cy="12" r="2.9" fill="#FFFFFF" />
      </g>
    ),
    art: () => <path d="M20 34.2L25.8 30.2V52M34.5 30.5H46.3L38.3 52" {...stroke("#23262E", 5.4)} />,
  },
  // Brackets and a slash.
  code: {
    tile: ["#3B4AA0", "#161C4A"],
    tone: "dark",
    shade: "#050822",
    shape: (f) => <path d="M20.5 21L10.8 32L20.5 43M43.5 21L53.2 32L43.5 43M36.5 16.5L27.5 47.5" {...stroke(f, 5.4)} />,
    art: () => (
      <g>
        <path d="M20.5 21L10.8 32L20.5 43M43.5 21L53.2 32L43.5 43" {...stroke("#FFFFFF", 5.4)} />
        <path d="M36.5 16.5L27.5 47.5" {...stroke("#FF9B5E", 5.4)} />
      </g>
    ),
  },
  // The globe.
  browser: {
    tile: ["#45D8E8", "#0A86CC"],
    shade: "#064E80",
    shape: (f) => <circle cx="32" cy="32" r="20.5" fill={f} />,
    art: (id, small) => (
      <g>
        <defs>
          <clipPath id={`${id}b`}>
            <circle cx="32" cy="32" r="20.5" />
          </clipPath>
        </defs>
        <g clipPath={`url(#${id}b)`} fill="none" stroke="#1192D2" strokeWidth={small ? 3.4 : 2.8}>
          <circle cx="32" cy="32" r="20.5" fill="#FFFFFF" stroke="none" />
          <ellipse cx="32" cy="32" rx="9" ry="21.5" />
          {small ? <path d="M10 32H54" /> : <path d="M10 25.2C22 21.6 42 21.6 54 25.2M10 38.8C22 42.4 42 42.4 54 38.8" />}
        </g>
      </g>
    ),
  },
  // A page with its corner turned.
  pdf: {
    tile: ["#FF8268", "#E1332B"],
    shade: "#8E110D",
    shape: (f) => <path d={PAGE} fill={f} />,
    art: (_id, small) => (
      <g>
        <path d={PAGE} fill="#FFFFFF" />
        <path d="M36.6 11.5L48 22.9H41.1A4.5 4.5 0 0 1 36.6 18.4Z" fill="#FFB9AA" />
        <path d={small ? "M23.5 31.5H40.5M23.5 41.5H33.5" : "M23.5 29.5H40.5M23.5 36.7H40.5M23.5 43.9H33"} {...stroke("#EE5A48", small ? 4.2 : 3.4)} />
      </g>
    ),
  },
  // A record.
  player: {
    tile: ["#FF7FB2", "#DB1F6D"],
    shade: "#7C0A3B",
    shape: (f) => <circle cx="32" cy="32" r="21.5" fill={f} />,
    art: (id) => (
      <g>
        <defs>{down(`${id}a`, "#3B3E4C", "#15161F")}</defs>
        <circle cx="32" cy="32" r="21.5" fill={`url(#${id}a)`} />
        <path d="M32 16.5A15.5 15.5 0 0 1 47.5 32M32 47.5A15.5 15.5 0 0 1 16.5 32" {...stroke("rgba(255,255,255,0.42)", 2.6)} />
        <circle cx="32" cy="32" r="8.6" fill="#FF6FA6" />
        <circle cx="32" cy="32" r="2.7" fill="#FFFFFF" />
      </g>
    ),
  },
  // The way there: land, water, a road, a pin.
  map: {
    tile: ["#BDEBB4", "#7FD597"],
    scene: (id) => (
      <g>
        <defs>
          {down(`${id}a`, "#C7EFB9", "#86D99B")}
          {down(`${id}b`, "#8AD4FF", "#4FA9F7")}
        </defs>
        <rect width="64" height="64" fill={`url(#${id}a)`} />
        <path d="M-2 26C10 30 14 42 30 44S52 54 54 66H-2Z" fill={`url(#${id}b)`} />
        <path d="M6 -4C10 14 20 18 22 32S36 52 68 50" fill="none" stroke="#FFFFFF" strokeWidth="7" />
      </g>
    ),
    shade: "#1E6B4A",
    shape: (f) => <path d={PIN} fill={f} />,
    art: (id) => (
      <g>
        <defs>{down(`${id}c`, "#FF6F61", "#E32B3C")}</defs>
        <path d={PIN} fill={`url(#${id}c)`} />
        <circle cx="42" cy="24.5" r="4.6" fill="#FFFFFF" />
      </g>
    ),
  },
  // The three first shapes.
  design: {
    tile: ["#FFFFFF", "#EEF1F7"],
    tone: "light",
    shade: "#2A2F3D",
    art: (id) => (
      <g>
        <defs>
          {down(`${id}a`, "#4B97FF", "#1F5FE8")}
          {down(`${id}b`, "#FF7C62", "#EE3F4B")}
          {down(`${id}c`, "#FFD052", "#FBA81C")}
        </defs>
        <rect x="31.5" y="12" width="21" height="21" rx="4.5" fill={`url(#${id}a)`} />
        <circle cx="22" cy="24.5" r="11.5" fill={`url(#${id}b)`} />
        <path d="M31.4 32.6A3 3 0 0 1 36.6 32.6L46.4 48.5A3 3 0 0 1 43.8 53H24.2A3 3 0 0 1 21.6 48.5Z" fill={`url(#${id}c)`} stroke="#FFFFFF" strokeWidth="2.4" />
      </g>
    ),
  },
};

/** An app's icon at `size` points. Under 24 (a tab, a pill) the fine print is left out and the lit edge is thinner. */
export const AppSign: React.FC<{ kind: Kind; size: number; style?: React.CSSProperties }> = ({ kind, size, style }) => {
  const small = size < 24;
  const own = React.useId().replace(/[^a-zA-Z0-9]/g, "");
  const id = `as${own}`;
  const { tile, tone, shape, shade = "#000", scene, art } = SIGNS[kind];
  return (
    <svg width={size} height={size} viewBox="0 0 64 64" style={{ display: "block", flexShrink: 0, ...style }}>
      <defs>
        {down(`${id}t`, tile[0], tile[1])}
        <linearGradient id={`${id}r`} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#FFFFFF" stopOpacity={tone === "dark" ? 0.5 : 0.75} />
          <stop offset="0.3" stopColor="#FFFFFF" stopOpacity="0.1" />
          <stop offset="0.75" stopColor="#FFFFFF" stopOpacity="0.04" />
          <stop offset="1" stopColor="#FFFFFF" stopOpacity="0.24" />
        </linearGradient>
        <clipPath id={`${id}o`}>
          <path d={TILE} />
        </clipPath>
      </defs>
      <g clipPath={`url(#${id}o)`}>
        <path d={TILE} fill={`url(#${id}t)`} />
        {scene?.(`${id}s`)}
        {shape && (
          <g opacity={small ? 0.2 : 0.14}>
            <g transform={`translate(0 ${small ? 2.6 : 3.6})`}>{shape(shade)}</g>
            {!small && <g transform="translate(0 1.8)">{shape(shade)}</g>}
          </g>
        )}
        {art(`${id}a`, small)}
        {/* (Half of the stroke falls outside and is cut off.) */}
        <path d={TILE} fill="none" stroke={tone === "light" ? `rgba(20,28,48,${small ? 0.3 : 0.2})` : `url(#${id}r)`} strokeWidth={tone === "light" ? (small ? 3 : 2) : small ? 2.6 : 3} />
      </g>
    </svg>
  );
};
