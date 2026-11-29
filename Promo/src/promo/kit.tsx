import React from "react";
import { C, FONT, UI } from "../theme";
import { clamp, ease, envelope, lerp, mixRect, S, spr, tween, vel, type Rect } from "../lib/motion";
import { Screen } from "../stage/Screen";
import { Words, type Part } from "../stage/Text";

// Shared pieces of the promo: the floating display, captions, keycaps, drags and the zone morph.

export const W = 1920;
export const H = 1080;
export const DESK = { w: 1440, h: 900 };
/** The display's resting place: below the caption band, centred. */
export const DEVICE: Rect = { x: (W - 1224) / 2, y: 262, w: 1224, h: 765 };
export const CAPTION_Y = 140;

export type Cam = { zoom: number; x: number; y: number };

/** The floating display with its desktop. `rect` is in composition pixels (16:10). */
export const Device: React.FC<{
  rect?: Rect;
  app: string;
  cam?: Cam;
  rotX?: number;
  rotY?: number;
  blur?: number;
  dim?: number;
  opacity?: number;
  glow?: number;
  radius?: number;
  children: React.ReactNode;
}> = ({ rect = DEVICE, app, cam, rotX = 0, rotY = 0, blur = 0, dim = 0, opacity = 1, glow = 0, radius = 18, children }) => {
  const scale = rect.w / DESK.w;
  return (
    <div style={{ position: "absolute", inset: 0, perspective: 2600, perspectiveOrigin: `${rect.x + rect.w / 2}px ${rect.y + rect.h / 2}px`, opacity }}>
      <div
        style={{
          position: "absolute",
          left: rect.x,
          top: rect.y,
          width: rect.w,
          height: rect.h,
          borderRadius: radius * (scale / 0.85),
          overflow: "hidden",
          background: C.ink950,
          rotate: rotX || rotY ? undefined : undefined,
          transform: rotX || rotY ? `rotateX(${rotX}deg) rotateY(${rotY}deg)` : undefined,
          filter: blur > 0.05 ? `blur(${blur}px)` : undefined,
          boxShadow: [
            "0 0 0 1px rgba(255,255,255,0.12)",
            "inset 0 1px 0 rgba(255,255,255,0.08)",
            `0 ${40 + 20 * glow}px ${120 + 60 * glow}px rgba(0,0,0,0.6)`,
            "0 12px 40px rgba(0,0,0,0.4)",
            glow > 0 ? `0 0 ${90 * glow}px ${12 * glow}px rgba(106,155,242,${0.3 * glow})` : "",
          ]
            .filter(Boolean)
            .join(","),
        }}
      >
        <Screen w={DESK.w} h={DESK.h} scale={scale} app={app} camera={cam}>
          {children}
        </Screen>
        {dim > 0 && <div style={{ position: "absolute", inset: 0, background: `rgba(6,10,18,${dim})` }} />}
      </div>
    </div>
  );
};

// ---------------------------------------------------------------- captions

export type Caption = { at: number; out?: number; parts: Part[]; size?: number };

/** Captions above the display. A new caption's words arrive while the old one's leave. */
export const Captions: React.FC<{ t: number; items: Caption[]; y?: number }> = ({ t, items, y = CAPTION_Y }) => (
  <>
    {items
      .filter((c) => t >= c.at - 2 && (c.out === undefined || t < c.out + 30))
      .map((c, i) => (
        <div key={`${c.at}-${i}`} style={{ position: "absolute", left: 0, right: 0, top: y, translate: "0 -50%", display: "flex", justifyContent: "center" }}>
          <Words t={t} parts={c.parts} at={c.at} out={c.out} size={c.size ?? 60} stagger={2.6} />
        </div>
      ))}
  </>
);

// ---------------------------------------------------------------- keycaps

export type Combo = { at: number; keys: string[]; hold?: number; label?: string };

/** Shortcut keycaps: keys drop in one after another, press together on `at`, then lift away. */
export const KeyCombo: React.FC<{ t: number; combos: Combo[]; y?: number }> = ({ t, combos, y = 952 }) => {
  const c = combos.find((k) => t >= k.at - 14 && t < k.at + (k.hold ?? 20) + 16);
  if (!c) return null;
  const inAt = c.at - 12;
  const outAt = c.at + (c.hold ?? 20);
  const size = 58;
  return (
    <div style={{ position: "absolute", left: 0, right: 0, top: y, display: "flex", justifyContent: "center", gap: 14, zIndex: 50, fontFamily: FONT }}>
      {c.keys.map((k, i) => {
        const p = spr(t, inAt + i * 2, S.pop);
        const press = spr(t, c.at + i * 0.6, { w: 40, z: 0.6 }) * (1 - spr(t, c.at + 4, S.ui));
        const q = tween(t, outAt + i * 1.5, outAt + i * 1.5 + 10, ease.inOutCubic);
        return (
          <div
            key={i}
            style={{
              minWidth: size * 1.55,
              height: size * 1.55,
              padding: `0 ${size * 0.42}px`,
              boxSizing: "border-box",
              borderRadius: size * 0.34,
              background: `linear-gradient(180deg, rgba(40,52,76,0.92), rgba(20,28,44,0.92))`,
              boxShadow: `inset 0 1px 0 rgba(255,255,255,0.18), inset 0 0 0 1px rgba(255,255,255,0.12), 0 ${7 * (1 - press)}px 0 rgba(0,0,0,0.55), 0 ${18}px ${40}px rgba(0,0,0,0.4), 0 0 ${30 * press}px rgba(106,155,242,${0.45 * press})`,
              translate: `0px ${(1 - clamp(p, 0, 1.2)) * 40 + press * 6 - q * 24}px`,
              scale: String(0.85 + 0.15 * clamp(p, 0, 1.1)),
              opacity: clamp(p * 2) * (1 - q),
              filter: `blur(${(1 - clamp(p)) * 6 + q * 6}px)`,
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              gap: size * 0.3,
              color: C.mist50,
              fontSize: size * 0.72,
              fontWeight: 600,
            }}
          >
            <span>{k}</span>
            {c.label && i === c.keys.length - 1 && <span style={{ fontSize: size * 0.48, fontWeight: 500, opacity: 0.75 }}>{c.label}</span>}
          </div>
        );
      })}
    </div>
  );
};

// ---------------------------------------------------------------- drags

export type Pt = { x: number; y: number };

/**
 * A window carried by its title bar: it trails the pointer slightly, leans into the motion, lifts
 * while held and settles into `target` on release with a critically damped spring (no bounce, like
 * the app's own snap).
 */
export function carry(t: number, start: Rect, pointer: (t: number) => Pt, grab: number, drop: number, target: Rect | null) {
  if (t < grab) return { rect: start, lift: 0, tilt: 0 };
  const g = pointer(grab);
  const lag = 1.4;
  const at = (time: number): Rect => {
    const p = pointer(Math.max(grab, time - lag));
    return { ...start, x: start.x + p.x - g.x, y: start.y + p.y - g.y };
  };
  const vx = vel((time) => pointer(time).x, Math.min(t, drop));
  const lift = t < drop ? spr(t, grab, S.ui) : (1 - spr(t, drop, S.soft)) * spr(drop, grab, S.ui);
  const tilt = t < drop ? clamp(vx * 0.12, -2.4, 2.4) * lift : clamp(vel((time) => pointer(time).x, drop - 1) * 0.12, -2.4, 2.4) * (1 - spr(t, drop, S.snap));
  if (t < drop || !target) return { rect: at(Math.min(t, drop)), lift, tilt };
  return { rect: mixRect(at(drop), target, spr(t, drop, S.snap)), lift, tilt };
}

// ---------------------------------------------------------------- zone morph (layouts)

type U = [number, number, number, number];
export const LAYOUT_UNITS: { name: string; zones: U[] }[] = [
  { name: "Equal Halves", zones: [[0, 0, 0.5, 1], [0.5, 0, 0.5, 1]] },
  { name: "Three Columns", zones: [[0, 0, 1 / 3, 1], [1 / 3, 0, 1 / 3, 1], [2 / 3, 0, 1 / 3, 1]] },
  { name: "Wide Center", zones: [[0, 0, 0.25, 1], [0.25, 0, 0.5, 1], [0.75, 0, 0.25, 1]] },
  { name: "Four Quarters", zones: [[0, 0, 0.5, 0.5], [0.5, 0, 0.5, 0.5], [0, 0.5, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5]] },
  { name: "Six Grid", zones: [[0, 0, 1 / 3, 0.5], [1 / 3, 0, 1 / 3, 0.5], [2 / 3, 0, 1 / 3, 0.5], [0, 0.5, 1 / 3, 0.5], [1 / 3, 0.5, 1 / 3, 0.5], [2 / 3, 0.5, 1 / 3, 0.5]] },
  { name: "Wide Left / Two Right", zones: [[0, 0, 0.6, 1], [0.6, 0, 0.4, 0.5], [0.6, 0.5, 0.4, 0.5]] },
  { name: "Top and Bottom", zones: [[0, 0, 1, 0.5], [0, 0.5, 1, 0.5]] },
  { name: "Equal Halves", zones: [[0, 0, 0.5, 1], [0.5, 0, 0.5, 1]] },
];
const SLOTS = 6;
const slotsOf = (zones: U[]): { u: U; o: number }[] =>
  Array.from({ length: SLOTS }, (_, i) => (i < zones.length ? { u: zones[i], o: 1 } : { u: zones[zones.length - 1], o: 0 }));

/**
 * The zone grid morphing from layout to layout: every zone springs to its next rectangle with a
 * small stagger; zones that aren't needed shrink into a neighbour and fade.
 */
export const ZoneMorph: React.FC<{ t: number; at: number; every: number; area: Rect; opacity: number }> = ({ t, at, every, area, opacity }) => {
  const idx = clamp(Math.floor((t - at) / every), 0, LAYOUT_UNITS.length - 1);
  const prev = slotsOf(LAYOUT_UNITS[Math.max(0, idx - 1)].zones);
  const next = slotsOf(LAYOUT_UNITS[idx].zones);
  const change = at + idx * every;
  const gap = 10;
  return (
    <div style={{ position: "absolute", inset: 0, opacity, zIndex: 900 }}>
      {next.map((s, i) => {
        const p = idx === 0 ? 1 : spr(t, change + i * 1.1, S.ui);
        const a = prev[i], b = s;
        const u = [lerp(a.u[0], b.u[0], p), lerp(a.u[1], b.u[1], p), lerp(a.u[2], b.u[2], p), lerp(a.u[3], b.u[3], p)];
        const o = lerp(a.o, b.o, clamp(p));
        const r = { x: area.x + u[0] * area.w + gap, y: area.y + u[1] * area.h + gap, w: u[2] * area.w - 2 * gap, h: u[3] * area.h - 2 * gap };
        return (
          <div
            key={i}
            style={{
              position: "absolute",
              left: r.x,
              top: r.y,
              width: Math.max(0, r.w),
              height: Math.max(0, r.h),
              borderRadius: 16,
              opacity: o,
              background: "rgba(106,155,242,0.13)",
              boxShadow: `inset 0 0 0 2px rgba(141,182,250,0.85), 0 0 40px rgba(106,155,242,0.18)`,
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              fontFamily: FONT,
              fontSize: 40,
              fontWeight: 700,
              color: "rgba(244,247,251,0.75)",
            }}
          >
            {i + 1}
          </div>
        );
      })}
    </div>
  );
};

/** A rolling label: the old text slides up and out while the new one rises in. */
export const RollLabel: React.FC<{ t: number; at: number; every: number; labels: string[]; size?: number }> = ({ t, at, every, labels, size = 30 }) => {
  const idx = clamp(Math.floor((t - at) / every), 0, labels.length - 1);
  const p = spr(t, at + idx * every, S.ui);
  const prev = labels[Math.max(0, idx - 1)];
  return (
    <div
      style={{
        position: "relative",
        height: size * 1.5,
        minWidth: 420,
        overflow: "hidden",
        fontFamily: FONT,
        fontSize: size,
        fontWeight: 600,
        color: C.mist50,
        padding: "0 24px",
        borderRadius: 999,
        background: UI.material,
        backdropFilter: "blur(20px)",
        boxShadow: `inset 0 0 0 1px ${UI.materialStroke}, 0 18px 40px rgba(0,0,0,0.35)`,
      }}
    >
      {idx > 0 && p < 1 && (
        <div style={{ position: "absolute", left: 0, right: 0, top: 0, height: size * 1.5, display: "flex", alignItems: "center", justifyContent: "center", translate: `0 ${-p * size * 1.5}px`, opacity: 1 - p, filter: `blur(${p * 4}px)` }}>{prev}</div>
      )}
      <div style={{ position: "absolute", left: 0, right: 0, top: 0, height: size * 1.5, display: "flex", alignItems: "center", justifyContent: "center", translate: `0 ${(idx > 0 ? 1 - p : 0) * size * 1.5}px`, opacity: idx > 0 ? clamp(p * 1.5) : 1 }}>
        {labels[idx]}
      </div>
    </div>
  );
};

/** Opacity/scale for a zone highlight that is shown between two times. */
export const highlight = (t: number, on: number, off: number) => {
  const v = envelope(t, on, off, 7, 8, ease.outCubic, ease.inOutCubic);
  return { opacity: v, scale: lerp(0.965, 1, spr(t, on, S.ui)) };
};
