import React from "react";
import { AbsoluteFill } from "remotion";
import { C, FONT, UI } from "../theme";
import { clamp, drift, ease, lerp, S, spr, tween } from "../lib/motion";
import { Pointer } from "../stage/Overlays";
import { Grain } from "../stage/Fx";
import { Layer, type View } from "./space";
import type { ChapterItem } from "./timeline";

// Shared pieces of the launch cut: the camera path, the backdrop, the chapter header, the hint chip
// and the pointer.

/** The whole display in frame, below the chapter header. */
export const FULL: View = { x: 720, y: 450, zoom: 0.92, z: 0, rx: 0, ry: 0, sx: 960, sy: 612 };

// ---------------------------------------------------------------- camera

/** A CSS-style cubic-bezier easing curve. */
export function bezier(x1: number, y1: number, x2: number, y2: number) {
  const cx = 3 * x1, bx = 3 * (x2 - x1) - cx, ax = 1 - cx - bx;
  const cy = 3 * y1, by = 3 * (y2 - y1) - cy, ay = 1 - cy - by;
  const fx = (u: number) => ((ax * u + bx) * u + cx) * u;
  return (x: number) => {
    if (x <= 0) return 0;
    if (x >= 1) return 1;
    let lo = 0, hi = 1, u = x;
    for (let i = 0; i < 28; i++) {
      const v = fx(u);
      if (Math.abs(v - x) < 1e-7) break;
      if (v < x) lo = u;
      else hi = u;
      u = (lo + hi) / 2;
    }
    return ((ay * u + by) * u + cy) * u;
  };
}

/** Camera moves start gently, travel, and take a long time to settle. */
export const CAMERA_EASE = bezier(0.56, 0, 0.14, 1);

export type ViewKey = [t: number, view: Partial<View>];
const PROPS = ["x", "y", "zoom", "z", "rx", "ry", "sx", "sy"] as const;

/**
 * One camera through keyed views. Each property rests at every key that sets it and eases from one
 * key to the next on `CAMERA_EASE` (zoom geometrically), so every move starts and ends at rest.
 */
export function viewPath(t: number, keys: ViewKey[], life = 1, base: View = FULL): View {
  const out = { ...base };
  for (const prop of PROPS) {
    let a: [number, number] | null = null;
    let b: [number, number] | null = null;
    for (const [time, v] of keys) {
      const value = v[prop];
      if (value === undefined) continue;
      if (time <= t) a = [time, value];
      else {
        b = [time, value];
        break;
      }
    }
    if (a && b) {
      const p = CAMERA_EASE((t - a[0]) / (b[0] - a[0]));
      out[prop] = prop === "zoom" ? a[1] * (b[1] / a[1]) ** p : lerp(a[1], b[1], p);
    } else if (a ?? b) {
      out[prop] = (a ?? b)![1];
    }
  }
  // The camera is never quite still.
  out.x += drift(t, 1) * 4 * life;
  out.y += drift(t, 4) * 2.5 * life;
  out.rx += drift(t, 6) * 0.3 * life;
  out.ry += drift(t, 9) * 0.45 * life;
  return out;
}

/** How far the camera is pushed in, relative to the wide view. */
export const pushOf = (view: View) => view.zoom / FULL.zoom;

// ---------------------------------------------------------------- backdrop

/**
 * A deep blue backdrop with two slow pools of colour and a pool of light in the middle, behind the
 * display, so the frame has a lit centre and darker edges.
 */
export const Backdrop: React.FC<{ t: number; push?: number }> = ({ t, push = 1 }) => {
  const a = { x: 20 + drift(t, 1) * 7, y: 16 + drift(t, 8) * 6 };
  const b = { x: 84 + drift(t, 2) * 7, y: 90 + drift(t, 9) * 5 };
  return (
    <AbsoluteFill style={{ background: "#0A1022" }}>
      <div
        style={{
          position: "absolute",
          inset: "-8%",
          scale: String(1 + 0.1 * (clamp(push, 0.5, 1.7) - 1)),
          background: [
            "radial-gradient(ellipse 58% 62% at 50% 54%, rgba(120,112,236,0.34), rgba(120,112,236,0) 74%)",
            `radial-gradient(ellipse 54% 48% at ${a.x}% ${a.y}%, rgba(64,108,224,0.42), rgba(64,108,224,0) 72%)`,
            `radial-gradient(ellipse 58% 52% at ${b.x}% ${b.y}%, rgba(132,84,214,0.34), rgba(132,84,214,0) 72%)`,
            "linear-gradient(180deg, #111B3A 0%, #0A1022 100%)",
          ].join(","),
        }}
      />
      <AbsoluteFill style={{ background: "radial-gradient(ellipse 90% 80% at 50% 50%, rgba(3,5,10,0) 58%, rgba(3,5,10,0.42) 100%)" }} />
      <Grain opacity={0.06} />
    </AbsoluteFill>
  );
};

// ---------------------------------------------------------------- chapter header

const HEAD_Y = 92;
const HEAD_SIZE = 58;
/**
 * The header's two moves, the same every time. In: it fades over `fadeIn` T while its blur clears
 * over `blurIn` T and it rises `rise` px on a spring (`RISE`). Out: it lifts and fades over `outFor` T.
 */
const HEAD = { fadeIn: 9, blurIn: 11.2, outFor: 11, rise: 20, blur: 5 };
const RISE = { w: 13, z: 1 };

/**
 * The chapter's sentence, centred above the display. It stays where it is for the whole chapter,
 * whatever the camera does (close-ups are framed to leave its strip clear), and changes only between
 * chapters, always the same way: the old sentence lifts out and fades, then the new one rises in from
 * below. Nothing else about it ever moves.
 */
export const Header: React.FC<{ t: number; items: ChapterItem[] }> = ({ t, items }) => (
  <>
    {items
      .filter((c) => t >= c.at && t < c.out + HEAD.outFor)
      .map((c) => {
        // In: a critically damped rise (no overshoot) while the blur clears. Out: an eased lift.
        const rise = 1 - spr(t, c.at, RISE);
        const show = tween(t, c.at, c.at + HEAD.fadeIn, ease.outCubic);
        const out = tween(t, c.out, c.out + HEAD.outFor, ease.inOutCubic);
        const blur = (1 - tween(t, c.at, c.at + HEAD.blurIn, ease.outCubic)) * HEAD.blur + out * HEAD.blur;
        return (
          <div
            key={c.word}
            style={{
              position: "absolute",
              left: 960,
              top: HEAD_Y + rise * HEAD.rise - out * HEAD.rise * 0.8,
              translate: "-50% -50%",
              opacity: show * (1 - out),
              filter: blur > 0.05 ? `blur(${blur}px)` : undefined,
              whiteSpace: "nowrap",
              fontFamily: FONT,
              fontVariationSettings: '"opsz" 32',
              fontSize: HEAD_SIZE,
              lineHeight: 1.1,
              letterSpacing: "-0.03em",
              textShadow: "0 2px 16px rgba(3,5,10,0.5)",
            }}
          >
            <span style={{ fontWeight: 680, color: C.mist50 }}>{c.word}</span>
            <span style={{ fontWeight: 540, color: C.blue300 }}> {c.rest}</span>
          </div>
        );
      })}
  </>
);

// ---------------------------------------------------------------- hint chip

export type HintItem = { at: number; out: number; keys?: string[]; label: string; presses?: number[] };

/**
 * The modifier and Return symbols, drawn here: they are not in the Inter subset, and a missing glyph
 * would be filled in from a system font.
 */
const GLYPHS: Record<string, string> = {
  "⌃": "M5 14 L12 7 L19 14",
  "⌥": "M3 7 H8.5 L15.5 18 H21 M14.5 7 H21",
  "⇧": "M12 4 L20 13 H15.6 V20 H8.4 V13 H4 Z",
  "⌘": "M9 9 H15 V15 H9 Z M9 9 V6.5 A2.5 2.5 0 1 0 6.5 9 Z M15 9 H17.5 A2.5 2.5 0 1 0 15 6.5 Z M15 15 V17.5 A2.5 2.5 0 1 0 17.5 15 Z M9 15 H6.5 A2.5 2.5 0 1 0 9 17.5 Z",
  "↩": "M19 6 V11.5 A3.5 3.5 0 0 1 15.5 15 H6 M10 11 L6 15 L10 19",
};

const Keycap: React.FC<{ label: string; press: number; size: number }> = ({ label, press, size }) => (
  <div
    style={{
      minWidth: size,
      height: size,
      padding: `0 ${size * 0.26}px`,
      boxSizing: "border-box",
      borderRadius: size * 0.26,
      background: "linear-gradient(180deg, rgba(58,72,100,0.96), rgba(30,40,60,0.96))",
      boxShadow: `inset 0 1px 0 rgba(255,255,255,0.2), inset 0 0 0 1px rgba(255,255,255,0.12), 0 ${4 * (1 - press)}px 0 rgba(0,0,0,0.55), 0 0 ${22 * press}px rgba(106,155,242,${0.55 * press})`,
      translate: `0 ${press * 4}px`,
      display: "flex",
      alignItems: "center",
      justifyContent: "center",
      fontSize: size * 0.5,
      fontWeight: 620,
      color: C.mist50,
    }}
  >
    {GLYPHS[label] ? (
      <svg width={size * 0.56} height={size * 0.56} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2.2} strokeLinecap="round" strokeLinejoin="round" style={{ display: "block" }}>
        <path d={GLYPHS[label]} />
      </svg>
    ) : (
      label
    )}
  </div>
);

/**
 * One glass chip at the bottom of the frame: what to do right now, with its keys. It moves and fades
 * but is never filtered: a filter on a backdrop-filtered element leaves a boxy halo while it fades.
 */
export const Hints: React.FC<{ t: number; items: HintItem[]; y?: number }> = ({ t, items, y = 982 }) => (
  <>
    {items
      .filter((h) => t >= h.at - 1 && t < h.out + 14)
      .map((h) => {
        const p = spr(t, h.at, S.ui);
        const q = tween(t, h.out, h.out + 10, ease.inOutCubic);
        const press = Math.max(0, ...(h.presses ?? []).map((k) => (t < k ? 0 : spr(t, k, { w: 44, z: 0.7 }) * (1 - spr(t, k + 4, S.ui)))));
        const show = clamp(p * 1.8) * (1 - q);
        return (
          <div key={h.at} style={{ position: "absolute", left: 0, right: 0, top: y, translate: "0 -50%", display: "flex", justifyContent: "center", fontFamily: FONT, zIndex: 20 }}>
            <div style={{ position: "relative", translate: `0 ${(1 - clamp(p, 0, 1.08)) * 44 + q * 18}px`, scale: String(0.93 + 0.07 * clamp(p, 0, 1.05)) }}>
              {/* The shadow is its own layer, so the glass above it stays clean. */}
              <div style={{ position: "absolute", inset: 0, borderRadius: 43, boxShadow: "0 18px 44px rgba(0,0,0,0.42), 0 4px 12px rgba(0,0,0,0.3)", opacity: show }} />
              <div
                style={{
                  position: "relative",
                  display: "flex",
                  alignItems: "center",
                  gap: 13,
                  height: 86,
                  padding: h.keys ? "0 34px 0 17px" : "0 36px",
                  borderRadius: 43,
                  background: "rgba(22,30,46,0.69)",
                  backdropFilter: "blur(26px) saturate(1.5)",
                  WebkitBackdropFilter: "blur(26px) saturate(1.5)",
                  boxShadow: `inset 0 0 0 1px ${UI.materialStroke}, inset 0 1px 0 rgba(255,255,255,0.12)`,
                  opacity: show,
                }}
              >
                {h.keys?.map((k, i) => <Keycap key={i} label={k} press={press} size={54} />)}
                <div style={{ fontSize: 38, fontWeight: 560, letterSpacing: "-0.014em", color: C.mist50, whiteSpace: "nowrap", marginLeft: h.keys ? 9 : 0 }}>{h.label}</div>
              </div>
            </div>
          </div>
        );
      })}
  </>
);

// ---------------------------------------------------------------- pointer and pulses

/** The pointer on its own layer, kept a readable size whatever the zoom. */
export const Ptr: React.FC<{ x: number; y: number; zoom: number; clicks?: number[]; pressed?: number; opacity?: number; z?: number }> = ({ x, y, zoom, clicks, pressed, opacity = 1, z = 9 }) =>
  opacity <= 0.001 ? null : (
    <Layer z={z}>
      <Pointer x={x} y={y} clicks={clicks} pressed={pressed} opacity={opacity} size={clamp(1.5 / Math.sqrt(zoom), 1, 1.7)} />
    </Layer>
  );

/** A ring that runs round a window's frame when it lands in a zone. */
export const SnapPulse: React.FC<{ t: number; at: number; rect: { x: number; y: number; w: number; h: number }; radius?: number }> = ({ t, at, rect, radius = 16 }) => {
  const u = t - at;
  if (u < 0 || u > 22) return null;
  const grow = tween(u, 0, 20, ease.outCubic);
  const o = (1 - tween(u, 3, 22, ease.inOutCubic)) * tween(u, 0, 2);
  const d = 10 * grow;
  return <div style={{ position: "absolute", left: rect.x - d, top: rect.y - d, width: rect.w + 2 * d, height: rect.h + 2 * d, borderRadius: radius + d, boxShadow: `inset 0 0 0 ${2.5 - 1.5 * grow}px var(--ms-snap, rgba(190,214,255,0.95))`, opacity: o, zIndex: 2600, pointerEvents: "none" }} />;
};

// ---------------------------------------------------------------- glint

/**
 * A band of light that crosses its children diagonally, from the top left to the bottom right. Place
 * it inside a `position: relative` box and give it a copy of the box's content: the copy is drawn in
 * white with a glow and shows only inside the moving band. The padding keeps the glow from being cut
 * off at the box's edges.
 */
export const Glint: React.FC<{ t: number; at: number; dur?: number; pad?: number; gap?: number; children: React.ReactNode }> = ({ t, at, dur = 28, pad = 60, gap = 0, children }) => {
  const p = tween(t, at, at + dur, ease.inOutCubic);
  if (p <= 0 || p >= 1) return null;
  const c = lerp(-16, 116, p);
  const mask = `linear-gradient(125deg, rgba(0,0,0,0) ${c - 12}%, #000 ${c - 2}%, #000 ${c + 2}%, rgba(0,0,0,0) ${c + 12}%)`;
  return (
    <div
      style={{
        position: "absolute",
        inset: -pad,
        padding: pad,
        display: "flex",
        alignItems: "center",
        gap,
        pointerEvents: "none",
        filter: "brightness(0) invert(1) drop-shadow(0 0 4px rgba(255,255,255,0.95)) drop-shadow(0 0 22px rgba(130,175,255,0.95))",
        maskImage: mask,
        WebkitMaskImage: mask,
      }}
    >
      {children}
    </div>
  );
};
