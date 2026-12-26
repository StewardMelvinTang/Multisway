import React from "react";
import { clamp, lerp } from "../lib/motion";
import { BASE, DESK, H, PERSPECTIVE, W, type View } from "./space";
import { realStage, useLook } from "../explore/real/look";

// The laptop's base and the monitor's stand, drawn as flat vector art.
//
// They used to be CSS 3D planes. Where two such planes met (the deck and its front lip) the browser
// left a jagged line, because it cannot anti-alias the shared edge of two separately composited
// planes, and edges inside a steeply turned plane came out slightly bowed. So the geometry is
// projected here, with the same camera and perspective as the 3D stage (`project`), and drawn as one
// SVG in the frame's own pixels: every edge is a real vector edge.
//
// The laptop is drawn in the style of a MacBook (silver body, black keyboard well with the usual
// six-row layout, speaker grilles, a large trackpad). It carries no logo and uses no Apple asset.

type P3 = [number, number, number];
type P2 = [number, number];

/** How far the deck and the foot are turned towards the camera from the screen's plane (degrees). */
export const FLOOR = 68;

/** Where a point of the 3D stage lands in the frame: the stage's own transform, then its perspective. */
export function project(view: View, [X, Y, Z]: P3): P2 {
  const k = BASE * view.zoom;
  let x = (X - view.x) * k;
  let y = (Y - view.y) * k;
  let z = (Z - (view.z ?? 0)) * k;
  const ry = (view.ry * Math.PI) / 180;
  const rx = (view.rx * Math.PI) / 180;
  [x, z] = [x * Math.cos(ry) + z * Math.sin(ry), -x * Math.sin(ry) + z * Math.cos(ry)];
  [y, z] = [y * Math.cos(rx) - z * Math.sin(rx), y * Math.sin(rx) + z * Math.cos(rx)];
  const s = PERSPECTIVE / (PERSPECTIVE - z);
  return [view.sx + x * s, view.sy + y * s];
}

/**
 * A plane hinged on a horizontal line through `o` and turned `phi` towards the camera. Returns the
 * stage point for (u across, v away from the hinge, dz above the surface).
 */
const plane = (o: P3, phi: number, grow = 1) => {
  const c = Math.cos((phi * Math.PI) / 180);
  const s = Math.sin((phi * Math.PI) / 180);
  return (u: number, v: number, dz = 0): P3 => [o[0] + u, o[1] + v * grow * c - dz * s, o[2] + v * grow * s + dz * c];
};

/** Points round a rounded rectangle, clockwise from the top left; radii are [tl, tr, br, bl]. */
function roundRect(x: number, y: number, w: number, h: number, r: number | [number, number, number, number], n = 6): P2[] {
  const [tl, tr, br, bl] = typeof r === "number" ? [r, r, r, r] : r;
  const pts: P2[] = [];
  const arc = (cx: number, cy: number, rad: number, a0: number) => {
    for (let i = 0; i <= n; i++) {
      const a = ((a0 + (90 * i) / n) * Math.PI) / 180;
      pts.push([cx + rad * Math.cos(a), cy + rad * Math.sin(a)]);
    }
  };
  arc(x + tl, y + tl, tl, 180);
  arc(x + w - tr, y + tr, tr, 270);
  arc(x + w - br, y + h - br, br, 0);
  arc(x + bl, y + h - bl, bl, 90);
  return pts;
}

const path = (pts: P2[]) => `M${pts.map((p) => `${p[0].toFixed(2)} ${p[1].toFixed(2)}`).join("L")}Z`;

/** The convex hull of a set of points (the silhouette of a slab seen from any side). */
function hull(points: P2[]): P2[] {
  const p = [...points].sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  const cross = (o: P2, a: P2, b: P2) => (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]);
  const lower: P2[] = [];
  for (const q of p) {
    while (lower.length >= 2 && cross(lower[lower.length - 2], lower[lower.length - 1], q) <= 0) lower.pop();
    lower.push(q);
  }
  const upper: P2[] = [];
  for (const q of [...p].reverse()) {
    while (upper.length >= 2 && cross(upper[upper.length - 2], upper[upper.length - 1], q) <= 0) upper.pop();
    upper.push(q);
  }
  return [...lower.slice(0, -1), ...upper.slice(0, -1)];
}

const Frame: React.FC<{ children: React.ReactNode }> = ({ children }) => (
  <svg width={W} height={H} viewBox={`0 0 ${W} ${H}`} style={{ position: "absolute", left: 0, top: 0, display: "block", overflow: "visible", pointerEvents: "none" }}>
    {children}
  </svg>
);

// The keyboard, in key units: a notebook's usual six rows (function row, numbers, three letter
// rows, and the bottom row with a wide space bar and an inverted-T of arrows). Every row is 14.5
// units wide.
const KEY_ROWS: number[][] = [
  [1.5, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1],
  [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1.5],
  [1.5, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1],
  [1.75, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1.75],
  [2.25, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2.25],
  [1, 1, 1, 1.25, 5, 1.25, 1],
];
/** Every key as a rectangle inside a well `w` wide: [x, y, w, h]. Returns the keys and the well's height. */
function keyRects(w: number) {
  const pad = 16;
  const u = (w - 2 * pad) / 14.5;
  const gap = u * 0.09;
  const keys: [number, number, number, number][] = [];
  KEY_ROWS.forEach((row, r) => {
    let cx = pad;
    for (const k of row) {
      keys.push([cx + gap / 2, pad + r * u + gap / 2, k * u - gap, u - gap]);
      cx += k * u;
    }
    if (r === 5) {
      // Arrows: left and right are half height, like up and down between them.
      const half = u / 2;
      const low = pad + r * u + half + gap / 4;
      const hh = half - gap * 0.75;
      keys.push([cx + gap / 2, low, u - gap, hh], [cx + u + gap / 2, pad + r * u + gap / 2, u - gap, hh], [cx + u + gap / 2, low, u - gap, hh], [cx + 2 * u + gap / 2, low, u - gap, hh]);
    }
  });
  return { keys, height: 6 * u + 2 * pad, unit: u };
}

/** A blurred dark ellipse on the desk under a slab. */
const ContactShadow: React.FC<{ id: string; pts: P2[]; blur: number; opacity: number }> = ({ id, pts, blur, opacity }) => (
  <>
    <defs>
      <filter id={id} x="-30%" y="-60%" width="160%" height="220%">
        <feGaussianBlur stdDeviation={Math.max(0.5, blur)} />
      </filter>
    </defs>
    <path d={path(pts)} fill="#000" opacity={opacity} filter={`url(#${id})`} />
  </>
);

const ellipse = (cx: number, cy: number, rx: number, ry: number, n = 36): P2[] => Array.from({ length: n }, (_, i) => [cx + rx * Math.cos((2 * Math.PI * i) / n), cy + ry * Math.sin((2 * Math.PI * i) / n)] as P2);

/**
 * The laptop's base: a deck as deep as the lid is tall, hinged on the lid's bottom edge. `rect` is
 * the lid's outer rectangle in desk points; `f` unfolds the deck from the hinge (0 to 1).
 */
export const LaptopBase: React.FC<{ view: View; rect: { x: number; y: number; w: number; h: number }; f: number }> = ({ view, rect, f }) => {
  // The realistic desktop draws the hardware in flat tones.
  const flat = realStage(useLook());
  if (f <= 0.001) return null;
  const w = rect.w;
  const depth = rect.h;
  const thick = 26 * f;
  const at = plane([rect.x, rect.y + rect.h - 2, 0], lerp(34, FLOOR, f), f);
  const to = (pts: P2[], dz = 0) => pts.map(([u, v]) => project(view, at(u, v, dz)));
  const k = BASE * view.zoom;

  const outline = roundRect(0, 0, w, depth, [12, 12, 50, 50], 8);
  const top = to(outline);
  const body = hull([...top, ...to(outline, -thick)]);

  // Keyboard well, keys, grilles, trackpad: positions on the deck.
  const kw = w * 0.8;
  const kx = (w - kw) / 2;
  const { keys, height: kh, unit } = keyRects(kw);
  const ky = depth * 0.06;
  const padW = w * 0.4;
  const padY = ky + kh + depth * 0.035;
  const padH = depth - padY - depth * 0.05;
  const keyPath = (dz: number, inset: number) => keys.map(([x, y, kwid, khei]) => path(to(roundRect(kx + x + inset, ky + y + inset, kwid - 2 * inset, khei - 2 * inset, unit * 0.11, 3), dz))).join("");
  // Speaker grilles: a dot pattern carried onto the deck by the affine map that fits each strip.
  const grille = (gx: number, id: string) => {
    const gw = kx * 0.58;
    const o = project(view, at(gx, ky + 12));
    const ux = project(view, at(gx + 100, ky + 12));
    const vy = project(view, at(gx, ky + 112));
    const m = [(ux[0] - o[0]) / 100, (ux[1] - o[1]) / 100, (vy[0] - o[0]) / 100, (vy[1] - o[1]) / 100, o[0], o[1]].map((n) => n.toFixed(4)).join(" ");
    return (
      <React.Fragment key={id}>
        <defs>
          <pattern id={id} width={9} height={9} patternUnits="userSpaceOnUse" patternTransform={`matrix(${m})`}>
            <circle cx={4.5} cy={4.5} r={1.9} fill="rgba(74,82,98,0.55)" />
          </pattern>
        </defs>
        <path d={path(to(roundRect(gx, ky + 12, gw, kh - 24, 8, 3)))} fill={`url(#${id})`} />
      </React.Fragment>
    );
  };
  const notch = to([[w / 2 - w * 0.075, depth], [w / 2 + w * 0.075, depth]]).concat(to([[w / 2 + w * 0.068, depth], [w / 2 - w * 0.068, depth]], -9 * f));
  const shadow = to(ellipse(w / 2, depth * 0.52, w * 0.6, depth * 0.62), -thick - 4);
  const a = clamp(f * 1.5);
  return (
    <Frame>
      <defs>
        <linearGradient id="lap-top" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#C4C9D2" />
          <stop offset="0.07" stopColor="#E3E6EB" />
          <stop offset="0.5" stopColor="#ECEEF2" />
          <stop offset="1" stopColor="#D9DDE4" />
        </linearGradient>
        <linearGradient id="lap-side" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#C2C8D2" />
          <stop offset="1" stopColor="#8E96A4" />
        </linearGradient>
        <linearGradient id="lap-key" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#30333A" />
          <stop offset="1" stopColor="#202227" />
        </linearGradient>
      </defs>
      <ContactShadow id="lap-shadow" pts={shadow} blur={26 * k} opacity={0.6 * a} />
      {/* The body's silhouette (its front and side faces), then the top surface over it. */}
      <path d={path(body)} fill={flat ? "#AAB1BC" : "url(#lap-side)"} />
      <path d={path(notch)} fill="rgba(58,66,84,0.55)" />
      <path d={path(top)} fill={flat ? "#E3E6EB" : "url(#lap-top)"} stroke="rgba(255,255,255,0.9)" strokeWidth={1.1} />
      {/* Hinge */}
      <path d={path(to(roundRect(w * 0.11, 0, w * 0.78, depth * 0.024, [0, 0, 10, 10], 3)))} fill="#1A1B20" />
      {grille(kx * 0.21, "lap-grille-l")}
      {grille(w - kx * 0.79, "lap-grille-r")}
      {/* Keyboard: a lit rim, the black well, each key's side and its raised top. */}
      <path d={path(to(roundRect(kx - 2, ky - 2, kw + 4, kh + 4, 20, 5)))} fill="rgba(255,255,255,0.7)" />
      <path d={path(to(roundRect(kx, ky, kw, kh, 18, 5)))} fill="#0A0B0E" />
      <path d={keyPath(0, 0)} fill="#131417" />
      <path d={keyPath(3.5 * f, 1.2)} fill={flat ? "#222428" : "url(#lap-key)"} stroke="rgba(255,255,255,0.06)" strokeWidth={0.6} />
      {/* Trackpad */}
      <path d={path(to(roundRect((w - padW) / 2, padY, padW, padH, 20, 5)))} fill="rgba(255,255,255,0.26)" stroke="rgba(88,98,118,0.38)" strokeWidth={1} />
    </Frame>
  );
};

/**
 * The monitor's stand: a foot lying on the desk and a neck that rises from it behind the screen.
 * `bottom` is the y of the screen's outer bottom edge in desk points. It is drawn before the screen,
 * which hides the top of the neck.
 */
export const MonitorStand: React.FC<{ view: View; bottom: number; f: number }> = ({ view, bottom, f }) => {
  const flat = realStage(useLook());
  if (f <= 0.001) return null;
  const k = BASE * view.zoom;
  const fw = 470, fd = 250, thick = 13;
  const neckZ = -52;
  const o: P3 = [DESK.w / 2 - fw / 2, bottom + 150 * f, -170];
  const at = plane(o, FLOOR, f);
  const to = (pts: P2[], dz = 0) => pts.map(([u, v]) => project(view, at(u, v, dz)));
  const outline = roundRect(0, 0, fw, fd, 56, 8);
  const top = to(outline);
  const body = hull([...top, ...to(outline, -thick)]);
  // The neck stands where its plane meets the foot's surface.
  const s = (neckZ - o[2]) / Math.sin((FLOOR * Math.PI) / 180);
  const joinY = o[1] + s * f * Math.cos((FLOOR * Math.PI) / 180);
  const nw = 84;
  const neck = ([[-nw, bottom - 60], [nw, bottom - 60], [nw, joinY], [-nw, joinY]] as P2[]).map(([x, y]) => project(view, [DESK.w / 2 + x, y, neckZ]));
  const shadeTo = project(view, [DESK.w / 2, bottom + 70, neckZ]);
  const shadeFrom = project(view, [DESK.w / 2, bottom - 4, neckZ]);
  return (
    <Frame>
      <defs>
        <linearGradient id="mon-top" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#F2F4F7" />
          <stop offset="1" stopColor="#D5D9E1" />
        </linearGradient>
        <linearGradient id="mon-side" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#C2C8D2" />
          <stop offset="1" stopColor="#8E96A4" />
        </linearGradient>
        <linearGradient id="mon-neck" gradientUnits="userSpaceOnUse" x1={neck[0][0]} y1={neck[0][1]} x2={neck[1][0]} y2={neck[1][1]}>
          <stop offset="0" stopColor="#A1A8B5" />
          <stop offset="0.36" stopColor="#EEF0F4" />
          <stop offset="0.62" stopColor="#D8DCE3" />
          <stop offset="1" stopColor="#979FAC" />
        </linearGradient>
        <linearGradient id="mon-neck-shade" gradientUnits="userSpaceOnUse" x1={shadeFrom[0]} y1={shadeFrom[1]} x2={shadeTo[0]} y2={shadeTo[1]}>
          <stop offset="0" stopColor="rgba(30,36,50,0.6)" />
          <stop offset="1" stopColor="rgba(30,36,50,0)" />
        </linearGradient>
      </defs>
      <ContactShadow id="mon-shadow" pts={to(ellipse(fw / 2, fd * 0.52, fw * 0.66, fd * 0.78), -thick - 4)} blur={22 * k} opacity={0.6} />
      <path d={path(body)} fill={flat ? "#A9B0BB" : "url(#mon-side)"} />
      <path d={path(top)} fill={flat ? "#E4E7EC" : "url(#mon-top)"} stroke="rgba(255,255,255,0.9)" strokeWidth={1.1} />
      <path d={path(neck)} fill={flat ? "#C8CDD5" : "url(#mon-neck)"} />
      {!flat && <path d={path(neck)} fill="url(#mon-neck-shade)" />}
    </Frame>
  );
};
