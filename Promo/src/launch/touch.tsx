import React from "react";
import { realStage, useLook } from "../explore/real/look";
import { clamp, ease, envelope, glide2, mixRect, S, spr, tween, type K2 } from "../lib/motion";
import { stackFrame } from "../lib/layout";
import { Window } from "../stage/Window";
import { Pill, TabBar, pillTabCenter } from "../stage/StackBars";
import { Ghost, ZoneHighlight } from "../stage/Overlays";
import { APPS, type Kind } from "../stage/apps";
import { project } from "./devices";
import { BASE, depth, laptopY, Layer, type View } from "./space";
import { SnapPulse, type HintItem } from "./kit";
import { LEFT2 } from "./stack";
import { RL, RU, SEAM1, UPPER, zl } from "./shape";
import { T } from "./timeline";

// 0:54–1:00 — Touch (bars 28–30). The camera is in on the laptop's screen. Its stacks change to the
// pill style, and a finger does what README, "By touch" describes for a touchscreen Mac: a tap on a
// collapsed pill only opens it, at a finger's size with every app's × showing; a tap on an app
// switches to it; an app dragged out of the pill is lifted into another zone, as with the mouse.
// The pill shrinks about a second after the last touch.
//
// The scene takes over the first display from ShapeScene in the state that scene ends in: the left
// stack, the right zone split in two, a stack in its upper half.

const u = T.touch;
export const UK = { style: u - 14, tap1: u + 30, tap2: u + 60, press: u + 90, lift: u + 96, drop: u + 132, shrink: u + 160 };

const LEFT_ZONE = zl(SEAM1);
/** The app that is dragged out of the upper right stack (Photos), and the stacks after the drop. */
const DRAGGED: Kind = "gallery";
const DRAGGED_AT = UPPER.indexOf(DRAGGED);
const UPPER_AFTER = UPPER.filter((k) => k !== DRAGGED);
const LOWER: Kind[] = ["sheet", DRAGGED];

const P1 = pillTabCenter(RU, UPPER.length, 2, 0);
const tabAt = (i: number) => {
  const c = pillTabCenter(RU, UPPER.length, i, 1, 1);
  // The finger lands on the right of the tab's title, so the app's icon and name stay in view.
  return { x: c.x + 26, y: c.y + 7 };
};
const P2 = tabAt(1);
const P3 = tabAt(DRAGGED_AT);
const DROP = { x: RL.x + RL.w / 2, y: RL.y + 130 };

/** The menu bar's app once an app has been tapped: Notes, then the window that was dragged out. */
export const touchApp = (t: number) => APPS[t < UK.drop ? "notes" : DRAGGED].app;

export const TOUCH_HINTS: HintItem[] = [
  { at: u + 20, out: u + 82, label: "Tap a pill, then an app." },
  { at: u + 90, out: u + 152, label: "Drag an app to another zone." },
];

// ---------------------------------------------------------------- the fingertip's path

/** How far the fingertip hovers off its target between touches (desk points). */
const OFF = { x: 14, y: 30 };
const AWAY: [number, number] = [1640, 1300];
const TIP: K2[] = [
  [u + 2, ...AWAY],
  [u + 24, P1.x + OFF.x, P1.y + OFF.y, true],
  [u + 30, P1.x, P1.y, true],
  [u + 33, P1.x, P1.y, true],
  [u + 41, P1.x + OFF.x, P1.y + OFF.y, true],
  [u + 54, P2.x + OFF.x, P2.y + OFF.y, true],
  [u + 60, P2.x, P2.y, true],
  [u + 63, P2.x, P2.y, true],
  [u + 71, P2.x + OFF.x, P2.y + OFF.y, true],
  [u + 84, P3.x + OFF.x, P3.y + OFF.y, true],
  [u + 90, P3.x, P3.y, true],
  [u + 98, P3.x, P3.y, true],
  [u + 126, DROP.x, DROP.y, true],
  [u + 134, DROP.x, DROP.y, true],
  [u + 142, DROP.x + OFF.x, DROP.y + OFF.y, true],
  // It is out of the frame before the camera pulls back.
  [u + 160, ...AWAY],
];
export const tipAt = (t: number) => glide2(t, TIP);

const touching = (t: number, from: number, to: number) => Math.min(tween(t, from - 5, from, ease.outCubic), 1 - tween(t, to, to + 6));
/** 1 while the fingertip is on the glass. */
const down = (t: number) => Math.max(touching(t, UK.tap1, UK.tap1 + 3), touching(t, UK.tap2, UK.tap2 + 3), touching(t, UK.press, UK.drop + 2));

function when(from: number, to: number, pred: (t: number) => boolean): number {
  for (let t = from; t <= to; t += 0.5) if (pred(t)) return t;
  return to;
}
/** When the dragged app crosses into the lower zone. */
const crossIn = when(UK.lift, UK.drop, (k) => tipAt(k).y > RL.y + 12);

// ---------------------------------------------------------------- what the screen shows

/** Rings that spread on the glass from where the finger lands. */
const Ripple: React.FC<{ t: number; at: number; x: number; y: number }> = ({ t, at, x, y }) => {
  const s = t - at;
  if (s < 0 || s > 36) return null;
  const flash = tween(s, 0, 12, ease.outCubic);
  const mac = realStage(useLook());
  return (
    <>
      <div style={{ position: "absolute", left: x - 44, top: y - 44, width: 88, height: 88, borderRadius: "50%", scale: String(0.5 + 0.7 * flash), background: mac ? "rgba(128,128,128,0.32)" : "radial-gradient(circle, rgba(170,205,255,0.55) 0%, rgba(141,182,250,0.25) 55%, rgba(141,182,250,0) 72%)", opacity: 1 - flash, zIndex: 2700 }} />
      {[0, 7].map((delay) => {
        const p = tween(s, delay, delay + 28, ease.outCubic);
        if (p <= 0 || p >= 1) return null;
        const r = 24 + 74 * p;
        return <div key={delay} style={{ position: "absolute", left: x - r, top: y - r, width: 2 * r, height: 2 * r, borderRadius: "50%", boxShadow: `inset 0 0 0 ${3.2 - 2 * p}px rgba(214,230,255,${Math.min(1, 1.5 * (1 - p))}), 0 0 ${18 * (1 - p)}px rgba(141,182,250,${0.6 * (1 - p)})`, zIndex: 2700 }} />;
      })}
    </>
  );
};

export const TouchScene: React.FC<{ t: number }> = ({ t }) => {
  const pill = spr(t, UK.style + 1, S.ui);
  const pc = clamp(pill);
  const bars = 1 - clamp(pill * 1.7);
  const pills = clamp(pill * 1.5 - 0.25);
  const square = pc < 0.5;
  const open = t < UK.shrink ? spr(t, UK.tap1 + 1, S.ui) : 1 - spr(t, UK.shrink, S.soft);
  const upper = mixRect(stackFrame(RU, true), RU, pc);
  const notes = spr(t, UK.tap2 + 1, S.soft);
  const landed = spr(t, UK.drop + 1, S.soft);
  const lifting = t >= UK.lift && t < UK.drop;
  const lift = t >= UK.lift ? spr(t, UK.lift, S.ui) : 0;
  const swap = tween(t, UK.drop, UK.drop + 6);
  const held = touching(t, UK.press, UK.drop);
  const mac = realStage(useLook());
  const tip = tipAt(t);
  return (
    <>
      <Layer z={depth(1, 0)}>
        <Window kind="chat" rect={mixRect(stackFrame(LEFT_ZONE, true), LEFT_ZONE, pc)} z={10} squareTop={square} />
      </Layer>
      <Layer z={depth(2, 0)}>
        {/* The first tap only opens the pill, so no window of this stack has the focus before the second. */}
        {t < UK.tap2 + 30 && <Window kind="terminal" rect={upper} z={10} squareTop={square} />}
        {t >= UK.tap2 && <Window kind="notes" rect={upper} z={11} squareTop={square} opacity={clamp(notes * 1.6)} scale={0.975 + 0.025 * notes} focused={t < UK.drop} />}
        <Window kind="sheet" rect={RL} z={14} />
        {t >= UK.drop && <Window kind={DRAGGED} rect={RL} z={15} opacity={clamp(landed * 1.6)} scale={0.975 + 0.025 * landed} focused />}
      </Layer>
      <Layer z={depth(3, 0)}>
        {bars > 0 && (
          <div style={{ opacity: bars }}>
            <TabBar zone={LEFT_ZONE} tabs={LEFT2} selected={3} z={12} />
            <TabBar zone={RU} tabs={UPPER} selected={2} z={13} />
          </div>
        )}
        {pills > 0 && (
          <div style={{ opacity: pills, translate: `0 ${(1 - pc) * -5}px` }}>
            <Pill zone={LEFT_ZONE} tabs={LEFT2} selected={3} expansion={0} z={15} />
            {swap < 1 && (
              <Pill zone={RU} tabs={UPPER} selected={2 - spr(t, UK.tap2 + 1, S.ui)} expansion={open} touch={clamp(open)} hover={t >= UK.tap2 - 2 && t < UK.tap2 + 7 ? 1 : t >= UK.press - 2 && t < UK.lift ? DRAGGED_AT : null} lifted={lifting ? DRAGGED_AT : null} opacity={1 - swap} z={15} />
            )}
            {swap > 0 && <Pill zone={RU} tabs={UPPER_AFTER} selected={1} expansion={open} touch={clamp(open)} opacity={swap} z={16} />}
            {t >= UK.drop && <Pill zone={RL} tabs={LOWER} selected={1} expansion={0} opacity={clamp(spr(t, UK.drop + 3, S.ui))} z={16} />}
          </div>
        )}
      </Layer>
      <Layer z={depth(5, 0)}>
        <ZoneHighlight rect={RL} opacity={envelope(t, crossIn, UK.drop, 5, 6) * 0.9} />
        <SnapPulse t={t} at={UK.drop + 2} rect={RL} />
      </Layer>
      <Layer z={depth(6, 0)}>
        <Ripple t={t} at={UK.tap1} x={P1.x} y={P1.y} />
        <Ripple t={t} at={UK.tap2} x={P2.x} y={P2.y} />
        <Ripple t={t} at={UK.press} x={P3.x} y={P3.y} />
        <Ripple t={t} at={UK.drop} x={DROP.x} y={DROP.y} />
        {/* While the finger stays down, a soft disc travels with it. */}
        {held > 0.01 && <div style={{ position: "absolute", left: tip.x - 30, top: tip.y - 30, width: 60, height: 60, borderRadius: "50%", background: mac ? "rgba(128,128,128,0.30)" : "radial-gradient(circle, rgba(170,205,255,0.4) 0%, rgba(141,182,250,0.16) 60%, rgba(141,182,250,0) 74%)", boxShadow: mac ? "inset 0 0 0 1px rgba(255,255,255,0.5)" : "inset 0 0 0 1.2px rgba(205,224,255,0.55)", opacity: held, zIndex: 2700 }} />}
      </Layer>
      {t >= UK.lift && t < UK.drop + 8 && (
        <Layer z={depth(7, 0) + 14 * clamp(lift)}>
          {/* The lifted app rides just above the fingertip, where the finger does not hide it. */}
          <Ghost x={tip.x - 6} y={tip.y - 62} kind={DRAGGED} lift={lift || 1} titleOpacity={envelope(t, crossIn, UK.drop, 5, 5)} opacity={t < UK.drop ? clamp(lift * 2) : 1 - tween(t, UK.drop, UK.drop + 7)} />
        </Layer>
      )}
    </>
  );
};

// ---------------------------------------------------------------- the hand

// A right hand seen from the back: the index finger out, tapering through its two joints; the other
// three fingers curled, so only their first joints show, each smaller than the one before; the thumb
// out to the side with its joint; the wrist narrower than the knuckles. An original drawing: one
// outline, in units of about a desk point, with the top of the index finger at (0, −2). The pad of
// the finger, which touches the glass, is at (0, PAD).
const OUTLINE = [
  "M0 -2",
  // the tip, then down the right side of the index finger through both joints
  "C10 -2 17.5 6 18.5 20 C19.5 34 19 48 20.5 60 C21.5 68 21 76 21.5 88 C22 104 22.5 112 24 122",
  // over the three curled fingers
  "C24.5 108 31 95 46 94 C60 93 71 100 73 118",
  "C75 112 84 108 95 109 C107 110 116 118 117 133",
  "C118 136 124 136 131 137 C141 138 148 147 149 162",
  // the outer edge of the hand, in to the wrist, out along the forearm
  "C152 190 155 232 150 272 C146 304 132 334 122 362 C116 380 114 396 115 414 C116 460 122 510 128 560",
  "L0 560",
  "C4 510 10 462 11 420 C11 400 6 384 -4 368",
  // the ball of the thumb, its joint, its tip, and back down to the web
  "C-18 348 -36 330 -50 306 C-62 286 -74 262 -80 238 C-83 226 -86 214 -86 200 C-87 184 -84 168 -76 160",
  "C-68 152 -56 156 -53 168 C-50 182 -48 196 -44 210 C-40 226 -32 240 -27 246 C-24 250 -23.5 244 -23.5 236",
  // up the left side of the index finger
  "C-23.5 200 -22.5 160 -22.5 130 C-22.5 118 -21 108 -21 96 C-21 82 -20.5 72 -20 62 C-19.5 48 -19 34 -18.5 20 C-17.5 6 -10 -2 0 -2 Z",
].join(" ");
const PAD = 15;
/** The drawing's box: the outline moved so that all of it has positive coordinates. */
const BOX = { ox: 110, oy: 12, w: 290, h: 580 };
const shift = (d: string) => {
  let i = 0;
  return d.replace(/-?\d+(\.\d+)?/g, (n) => String(Number(n) + (i++ % 2 === 0 ? BOX.ox : BOX.oy)));
};
const shifted = shift(OUTLINE);
/** The lines between the curled fingers, running down to the knuckles. */
const BETWEEN = shift("M24 124 C25 150 26 180 27 204 M73 120 C73.5 150 74 182 74 208 M117 135 C117 160 117 190 116 216");
/** Creases: the index finger's two joints, the bent joints of the curled fingers, the thumb's joint. */
const CREASES = shift(
  "M-12 60 Q0 56 12.5 60 M-11 66 Q0 62.5 11.5 66 M-14 124 Q0 119 15 124 M-13 131 Q0 127 14 131 M34 108 Q47 102 62 109 M82 122 Q95 117 108 123 M123 149 Q132 145 142 151 M-82 207 Q-72 200 -57 205",
);
/** The knuckles at the base of the fingers, and the tendons that run from them to the wrist. */
const KNUCKLES = shift("M-10 226 Q1 219 12 226 M38 212 Q50 205 62 212 M84 219 Q95 213 106 220 M123 232 Q132 227 141 233");
const TENDONS = shift("M3 242 C18 290 40 340 50 376 M50 228 C54 280 58 334 59 376 M95 236 C88 286 76 336 70 376 M131 248 C116 296 92 344 82 378");
const NAIL = shift("M-11 17 C-11 7 -6 3 0 3 C6 3 11 7 11 17 L10.5 30 C7 35.5 -7 35.5 -10.5 30 Z");

/** Where the forearm fades out, along the drawing's height, with a smooth start and end. */
const FADE = { from: 330, to: 520 };
const FADE_STOPS: [number, number][] = Array.from({ length: 9 }, (_, i) => {
  const p = i / 8;
  return [p, Math.round(255 * (1 - p * p * (3 - 2 * p)))];
});
/**
 * The frosting behind the glass hand covers the hand as far as the wrist, in one piece. Chromium does
 * not fade a backdrop filter with a mask, and one cut into bands by clipping parents blurs outside the
 * outline, so the blur simply ends at the wrist, where the fill is already fading.
 */
const FROSTED = shift(OUTLINE.replace("C116 460 122 510 128 560 L0 560 C4 510 10 462 11 420", "L11 420"));

/**
 * How the hand is painted. The outline and its inner lines are the same for every look; `dot` draws
 * no hand at all, only a frosted disc where the finger would be.
 */
type Look = {
  /** Fill, from the lit side to the far side, and how opaque it is. */
  fill: [string, string, string];
  opacity: [number, number, number];
  /** The colour the edges and the gaps between the fingers turn to, and how strongly. */
  shade: string;
  depth: number;
  /** The highlight on the back of the hand and along the finger. */
  light: number;
  /** The fine lines: creases, the lines between the fingers, the nail's edge. */
  line: string;
  nail: string;
  /** The outline, if any. */
  rim: string | null;
  rimWidth: number;
  /** A soft white glow just inside the outline. */
  glow: number;
  /** Blur of what is behind the hand (px), for the see-through looks. */
  frost: number;
  /** The hand's shadow on the screen. */
  shadow: number;
  /** A flat, hard-edged shadow in this colour instead of soft shading. */
  hard?: string;
};
const LOOKS = {
  // Natural hands, shaded and without an outline, in three tones.
  "skin-light": { fill: ["#FADCC6", "#F1C6A8", "#DDA684"], opacity: [1, 1, 1], shade: "rgb(150,84,52)", depth: 0.55, light: 0.34, line: "rgba(138,80,54,0.42)", nail: "#FDEDE4", rim: null, rimWidth: 0, glow: 0, frost: 0, shadow: 0.42 },
  "skin-medium": { fill: ["#E6B892", "#D4A27A", "#B9835B"], opacity: [1, 1, 1], shade: "rgb(98,54,28)", depth: 0.55, light: 0.26, line: "rgba(92,50,28,0.46)", nail: "#F2D5C2", rim: null, rimWidth: 0, glow: 0, frost: 0, shadow: 0.42 },
  "skin-deep": { fill: ["#A27252", "#8A5B3D", "#6E452B"], opacity: [1, 1, 1], shade: "rgb(46,22,8)", depth: 0.6, light: 0.2, line: "rgba(40,20,8,0.5)", nail: "#CDA690", rim: null, rimWidth: 0, glow: 0, frost: 0, shadow: 0.42 },
  // A matte white hand, like a clay model.
  clay: { fill: ["#FFFFFF", "#F0F3F8", "#CCD3E0"], opacity: [1, 1, 1], shade: "rgb(84,98,136)", depth: 0.5, light: 0.5, line: "rgba(96,110,146,0.4)", nail: "#FFFFFF", rim: null, rimWidth: 0, glow: 0, frost: 0, shadow: 0.42 },
  // A dark silhouette with a thin blue edge.
  ink: { fill: ["#243352", "#141E34", "#0A111E"], opacity: [0.96, 0.96, 0.96], shade: "rgb(0,0,0)", depth: 0.5, light: 0.1, line: "rgba(190,214,255,0.3)", nail: "rgba(190,214,255,0.12)", rim: "rgba(141,182,250,0.85)", rimWidth: 1.5, glow: 0, frost: 0, shadow: 0.5 },
  // The brand's blue.
  blue: { fill: ["#A9C8FC", "#6A9BF2", "#345FC4"], opacity: [1, 1, 1], shade: "rgb(18,38,110)", depth: 0.55, light: 0.36, line: "rgba(255,255,255,0.5)", nail: "rgba(255,255,255,0.35)", rim: "rgba(255,255,255,0.55)", rimWidth: 1.2, glow: 0, frost: 0, shadow: 0.45 },
  // Line art: a white outline over a faint dark veil.
  line: { fill: ["#0A111E", "#0A111E", "#0A111E"], opacity: [0.28, 0.28, 0.28], shade: "rgb(0,0,0)", depth: 0, light: 0, line: "rgba(255,255,255,0.85)", nail: "rgba(255,255,255,0)", rim: "#FFFFFF", rimWidth: 2.6, glow: 0, frost: 0, shadow: 0.3 },
  // A flat editorial drawing: one colour, one hard shadow, a dark outline.
  flat: { fill: ["#F6C9A6", "#F6C9A6", "#F6C9A6"], opacity: [1, 1, 1], shade: "rgb(60,34,24)", depth: 0, light: 0, line: "rgba(52,30,22,0.75)", nail: "#FFF1E8", rim: "#2A1A14", rimWidth: 2.6, glow: 0, frost: 0, shadow: 0.36, hard: "#E2A47E" },
  // Frosted glass, tinted blue (the look of the first redraw).
  glass: { fill: ["#E6EEFF", "#B4C6F2", "#7E96D6"], opacity: [0.72, 0.56, 0.5], shade: "rgb(22,40,96)", depth: 0.28, light: 0.34, line: "rgba(255,255,255,0.7)", nail: "rgba(255,255,255,0.34)", rim: "rgba(255,255,255,0.9)", rimWidth: 1.9, glow: 0.45, frost: 7, shadow: 0.36 },
  dot: null,
} satisfies Record<string, Look | null>;
export type HandStyle = keyof typeof LOOKS;

/** The stand-in for a finger: a frosted disc with a bright ring. */
const TouchDot: React.FC<{ x: number; y: number; k: number; down: number }> = ({ x, y, k, down: d }) => {
  const r = 27 * k * (1 - 0.14 * d);
  return (
    <div style={{ position: "absolute", left: x - r, top: y - r, width: 2 * r, height: 2 * r, borderRadius: "50%", background: `rgba(255,255,255,${0.2 + 0.2 * d})`, backdropFilter: "blur(6px)", WebkitBackdropFilter: "blur(6px)", boxShadow: `inset 0 0 0 2.2px rgba(255,255,255,0.95), 0 ${10 - 6 * d}px ${26 - 14 * d}px rgba(0,0,0,0.42)`, pointerEvents: "none" }} />
  );
};

export const Hand: React.FC<{ t: number; view: View; variant?: HandStyle }> = ({ t, view, variant = "dot" }) => {
  if (t < u + 2 || t > u + 160) return null;
  const tip = tipAt(t);
  const [x, y] = project(view, [tip.x, laptopY(tip.y), 0]);
  const d = down(t);
  const k = BASE * view.zoom * 0.95 * (1 - 0.03 * d);
  const look: Look | null = LOOKS[variant];
  if (!look) return <TouchDot x={x} y={y} k={BASE * view.zoom} down={d} />;
  const box: React.CSSProperties = { position: "absolute", left: -BOX.ox, top: -BOX.oy, width: BOX.w, height: BOX.h };
  const { line, shade } = look;
  return (
    <div style={{ position: "absolute", left: x, top: y, width: 0, height: 0, transformOrigin: "0 0", transform: `rotate(-31deg) scale(${k.toFixed(4)}) translate(0px, ${-PAD}px)`, pointerEvents: "none" }}>
      {/* The hand's shadow on the glass: it closes in under the finger as the finger comes down. */}
      <svg width={BOX.w} height={BOX.h} viewBox={`0 0 ${BOX.w} ${BOX.h}`} style={{ ...box, overflow: "visible", display: "block" }}>
        <defs>
          <linearGradient id="hand-fade-g" gradientUnits="userSpaceOnUse" x1="0" y1={FADE.from + BOX.oy} x2="0" y2={FADE.to + BOX.oy}>
            {FADE_STOPS.map(([o, v]) => (
              <stop key={o} offset={o} stopColor={`rgb(${v},${v},${v})`} />
            ))}
          </linearGradient>
          <mask id="hand-fade" maskUnits="userSpaceOnUse" x={-80} y={-80} width={BOX.w + 160} height={BOX.h + 160}>
            <rect x={-80} y={-80} width={BOX.w + 160} height={BOX.h + 160} fill="url(#hand-fade-g)" />
          </mask>
          <filter id="hand-blur" x="-40%" y="-15%" width="180%" height="140%">
            <feGaussianBlur stdDeviation={14 - 8 * d} />
          </filter>
          <radialGradient id="hand-contact" gradientUnits="userSpaceOnUse" cx={BOX.ox + 3} cy={BOX.oy + PAD + 6} r="34">
            <stop offset="0" stopColor="#02050C" stopOpacity="0.55" />
            <stop offset="1" stopColor="#02050C" stopOpacity="0" />
          </radialGradient>
        </defs>
        <g mask="url(#hand-fade)">
          <path d={shifted} fill="#02050C" opacity={look.shadow} filter="url(#hand-blur)" transform={`translate(${18 - 12 * d} ${30 - 20 * d})`} />
        </g>
        <circle cx={BOX.ox + 3} cy={BOX.oy + PAD + 6} r="34" fill="url(#hand-contact)" opacity={d} />
      </svg>
      {look.frost > 0 && <div style={{ ...box, clipPath: `path("${FROSTED}")`, backdropFilter: `blur(${look.frost}px)`, WebkitBackdropFilter: `blur(${look.frost}px)` }} />}
      <svg width={BOX.w} height={BOX.h} viewBox={`0 0 ${BOX.w} ${BOX.h}`} style={{ ...box, overflow: "visible", display: "block" }}>
        <defs>
          <clipPath id="hand-clip">
            <path d={shifted} />
          </clipPath>
          <linearGradient id="hand-fill" gradientUnits="userSpaceOnUse" x1={BOX.ox - 80} y1={BOX.oy} x2={BOX.ox + 170} y2={BOX.oy + 380}>
            {look.fill.map((c, i) => (
              <stop key={i} offset={i / 2} stopColor={c} stopOpacity={look.opacity[i]} />
            ))}
          </linearGradient>
          <radialGradient id="hand-light" gradientUnits="userSpaceOnUse" cx={BOX.ox + 34} cy={BOX.oy + 270} r="130">
            <stop offset="0" stopColor="#fff" stopOpacity={look.light} />
            <stop offset="1" stopColor="#fff" stopOpacity="0" />
          </radialGradient>
          <linearGradient id="hand-finger-light" gradientUnits="userSpaceOnUse" x1={BOX.ox - 22} y1="0" x2={BOX.ox + 22} y2="0">
            <stop offset="0" stopColor="#fff" stopOpacity="0" />
            <stop offset="0.36" stopColor="#fff" stopOpacity={look.light * 0.9} />
            <stop offset="0.7" stopColor="#fff" stopOpacity="0" />
          </linearGradient>
          <filter id="hand-soft" x="-50%" y="-50%" width="200%" height="200%">
            <feGaussianBlur stdDeviation="3.4" />
          </filter>
          <filter id="hand-softer" x="-50%" y="-50%" width="200%" height="200%">
            <feGaussianBlur stdDeviation="6" />
          </filter>
        </defs>
        <g mask="url(#hand-fade)">
          <path d={shifted} fill={look.hard ?? "url(#hand-fill)"} />
          <g clipPath="url(#hand-clip)">
            {look.hard ? (
              // One lit shape, moved up and to the left of the outline: what is left over is the shadow.
              <path d={shifted} fill={look.fill[0]} transform="translate(-12 -5)" />
            ) : (
              <>
                {/* Volume: the edges turn away from the light, the back of the hand and the finger catch it. */}
                <path d={shifted} fill="none" stroke={shade} strokeWidth={22} filter="url(#hand-softer)" opacity={look.depth} />
                <rect x="0" y="0" width={BOX.w} height={BOX.h} fill="url(#hand-light)" />
                <rect x={BOX.ox - 22} y={BOX.oy + 8} width={44} height={205} fill="url(#hand-finger-light)" />
                <path d={TENDONS} fill="none" stroke={shade} strokeWidth={7} strokeLinecap="round" filter="url(#hand-softer)" opacity={look.depth * 0.5} />
                <path d={BETWEEN} fill="none" stroke={shade} strokeWidth={8} strokeLinecap="round" filter="url(#hand-soft)" opacity={look.depth * 0.9} />
                <path d={KNUCKLES} fill="none" stroke={shade} strokeWidth={5} strokeLinecap="round" filter="url(#hand-soft)" opacity={look.depth * 0.7} />
              </>
            )}
            <path d={BETWEEN} fill="none" stroke={line} strokeWidth={look.hard || variant === "line" ? 2 : 1.4} strokeLinecap="round" />
            <path d={CREASES} fill="none" stroke={line} strokeWidth={look.hard || variant === "line" ? 1.6 : 1.2} strokeLinecap="round" opacity={0.8} />
            <path d={NAIL} fill={look.nail} stroke={line} strokeWidth={look.hard || variant === "line" ? 1.6 : 1.1} />
            {look.glow > 0 && <path d={shifted} fill="none" stroke="#fff" strokeWidth={7} filter="url(#hand-soft)" opacity={look.glow} />}
          </g>
          {look.rim && <path d={shifted} fill="none" stroke={look.rim} strokeWidth={look.rimWidth} strokeLinejoin="round" />}
        </g>
      </svg>
    </div>
  );
};
