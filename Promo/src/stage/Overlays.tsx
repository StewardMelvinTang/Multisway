import React from "react";
import { useVideoConfig } from "remotion";
import { useT } from "../lib/time";
import { ACCENT, C, FONT, UI } from "../theme";
import { inset, type Rect } from "../lib/layout";
import { easeOut, ramp } from "../lib/anim";
import { APPS, AppIcon, type Kind } from "./apps";
import { useLook } from "../explore/real/look";
import { DEEP, NameCapsule } from "./appglass";
import { CarriedIcon } from "./TabLift";

/** A generic arrow pointer with an optional click ring. */
export const Pointer: React.FC<{ x: number; y: number; clicks?: number[]; pressed?: number; opacity?: number; size?: number }> = ({ x, y, clicks = [], pressed = 0, opacity = 1, size = 1 }) => {
  const frame = useT();
  const look = useLook();
  const mac = look !== null;
  const last = mac && !look.clickRing ? undefined : clicks.filter((c) => c <= frame).pop();
  const ring = last === undefined ? 1 : ramp(frame, last, last + 12, easeOut);
  return (
    <div style={{ position: "absolute", left: x, top: y, zIndex: 3000, opacity, pointerEvents: "none", scale: size === 1 ? undefined : String(size), transformOrigin: "0 0" }}>
      {ring < 1 && (
        <div
          style={{
            position: "absolute",
            left: -18 * ring - 4,
            top: -18 * ring - 4,
            width: 8 + 36 * ring,
            height: 8 + 36 * ring,
            borderRadius: "50%",
            border: `2px solid ${ACCENT}`,
            opacity: 0.8 * (1 - ring),
          }}
        />
      )}
      <svg width="26" height="34" viewBox="0 0 13 17" style={{ position: "absolute", left: -2, top: -1, scale: String(1 - 0.08 * pressed), transformOrigin: "2px 1px", filter: "drop-shadow(0 2px 3px rgba(0,0,0,0.45))" }}>
        <path d="M1.2 0.9v13.2l3.2-3.1 2.3 5.2 2.1-0.9-2.2-5.1h4.5z" fill={mac ? "#000000" : "#FFFFFF"} stroke={mac ? "#FFFFFF" : "#0A111E"} strokeWidth={mac ? 1 : 0.9} strokeLinejoin="round" />
      </svg>
    </div>
  );
};

export type KeyEvent = { at: number; keys: string[]; hold?: number; label?: string };

/**
 * Keycaps for shortcuts, drawn in the composition's own pixels (outside the scaled desktop) so they
 * stay readable at every size.
 */
export const Keycaps: React.FC<{ events: KeyEvent[]; bottom?: number }> = ({ events, bottom }) => {
  const frame = useT();
  const { width, height } = useVideoConfig();
  const active = events.filter((e) => frame >= e.at - 5 && frame <= e.at + (e.hold ?? 16) + 8).pop();
  if (!active) return null;
  const hold = active.hold ?? 16;
  const show = Math.min(ramp(frame, active.at - 5, active.at, easeOut), 1 - ramp(frame, active.at + hold, active.at + hold + 8, easeOut));
  const press = Math.min(ramp(frame, active.at, active.at + 2), 1 - ramp(frame, active.at + 4, active.at + 8));
  const size = Math.round(width * 0.03);
  return (
    <div
      style={{
        position: "absolute",
        left: 0,
        right: 0,
        bottom: bottom ?? height * 0.06,
        display: "flex",
        justifyContent: "center",
        gap: size * 0.28,
        zIndex: 4000,
        opacity: show,
        translate: `0px ${(1 - show) * size * 0.4}px`,
        fontFamily: FONT,
      }}
    >
      {active.keys.map((k, i) => (
        <div
          key={i}
          style={{
            minWidth: size * 1.55,
            height: size * 1.55,
            padding: `0 ${size * 0.42}px`,
            boxSizing: "border-box",
            borderRadius: size * 0.34,
            background: "rgba(22,30,46,0.82)",
            backdropFilter: "blur(14px)",
            WebkitBackdropFilter: "blur(14px)",
            boxShadow: `inset 0 0 0 1px rgba(255,255,255,0.16), 0 ${size * 0.1 * (1 - press)}px 0 rgba(0,0,0,0.5), 0 ${size * 0.3}px ${size * 0.7}px rgba(0,0,0,0.35)`,
            translate: `0px ${press * size * 0.08}px`,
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
          {active.label && i === active.keys.length - 1 && <span style={{ fontSize: size * 0.5, fontWeight: 500, opacity: 0.75 }}>{active.label}</span>}
        </div>
      ))}
    </div>
  );
};

/** The zone picker shown during a Shift drag or a tab drag (Overlays/ZonePreview.swift). */
export const ZoneHighlight: React.FC<{ rect: Rect; opacity: number; label?: string; z?: number }> = ({ rect, opacity, label, z = 2500 }) => {
  const look = useLook();
  if (opacity <= 0) return null;
  const r = inset(rect, 4); // ZonePreview insets the zone frame by 4 pt.
  // The zone as the app draws it now, its name on glass: each part fades for itself (appglass.tsx).
  if (look)
    return (
      <div style={{ ...DEEP, position: "absolute", left: r.x, top: r.y, width: r.w, height: r.h, zIndex: z }}>
        <div style={{ position: "absolute", inset: 0, opacity, borderRadius: 14, background: `color-mix(in srgb, ${ACCENT} 14%, transparent)`, boxShadow: `inset 0 0 0 2px ${ACCENT}` }} />
        {label && <NameCapsule x={r.w / 2} y={r.h / 2} text={label} show={Math.min(1, opacity)} centred />}
      </div>
    );
  return (
    <div
      style={{
        position: "absolute",
        left: r.x,
        top: r.y,
        width: r.w,
        height: r.h,
        zIndex: z,
        opacity,
        borderRadius: 14,
        background: "rgba(106,155,242,0.16)",
        boxShadow: `inset 0 0 0 2px ${ACCENT}`,
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        fontFamily: FONT,
      }}
    >
      {label && (
        <div
          style={{
            padding: "8px 14px",
            borderRadius: 999,
            background: UI.material,
            backdropFilter: "blur(20px)",
            WebkitBackdropFilter: "blur(20px)",
            boxShadow: `inset 0 0 0 0.5px ${UI.materialStroke}`,
            color: UI.primary(1),
            fontSize: 15,
            fontWeight: 650,
          }}
        >
          {label}
        </div>
      )}
    </div>
  );
};

/** A lifted tab: the app's icon and a short title follow the pointer (Overlays/TabLift.swift). */
export const Ghost: React.FC<{ x: number; y: number; kind: Kind; lift: number; titleOpacity: number; opacity?: number }> = ({ x, y, kind, lift, titleOpacity, opacity = 1 }) => {
  const look = useLook();
  if (opacity <= 0) return null;
  if (look) return <div style={{ ...DEEP, position: "absolute", left: 0, top: 0, zIndex: 2900 }}><CarriedIcon x={x} y={y} kind={kind} lift={lift} name={titleOpacity} opacity={opacity} /></div>;
  return (
    <div style={{ position: "absolute", left: x - 110, top: y - 28, width: 220, zIndex: 2900, opacity, display: "flex", flexDirection: "column", alignItems: "center", gap: 4, fontFamily: FONT }}>
      <div style={{ scale: String(0.7 + 0.3 * lift), filter: "drop-shadow(0 3px 8px rgba(0,0,0,0.4))" }}>
        <AppIcon kind={kind} size={44} />
      </div>
      <div
        style={{
          opacity: titleOpacity,
          padding: "3px 8px",
          borderRadius: 999,
          background: UI.material,
          backdropFilter: "blur(20px)",
          WebkitBackdropFilter: "blur(20px)",
          boxShadow: `inset 0 0 0 0.5px ${UI.materialStroke}`,
          color: UI.primary(1),
          fontSize: 11,
          fontWeight: 550,
          whiteSpace: "nowrap",
        }}
      >
        {APPS[kind].title}
      </div>
    </div>
  );
};

/**
 * The divider in the light appearance (Overlays/ZoneDividers.swift): a 2 pt line in the accent colour at 70 %, and the grip, an 18 x 62 pt
 * plate in the window's own white with a grey mark. `held` 0..1: the pointer has hold of it: the grip grows a little, its mark gets darker.
 */
export const LightDivider: React.FC<{ x: number; top: number; bottom: number; opacity: number; grip: number; gripY: number; held?: number }> = ({ x, top, bottom, opacity, grip, gripY, held = 0 }) => {
  if (opacity <= 0.002) return null;
  const h = Math.min(1, Math.max(0, held));
  return (
    <>
      <div style={{ position: "absolute", left: x - 10, top, width: 20, height: bottom - top, zIndex: 2400, opacity, background: `color-mix(in srgb, ${ACCENT} 2.5%, transparent)` }} />
      <div style={{ position: "absolute", left: x - 1, top, width: 2, height: bottom - top, zIndex: 2401, opacity, borderRadius: 1, background: `color-mix(in srgb, ${ACCENT} ${70 + 30 * h}%, transparent)` }} />
      {grip > 0.002 && (
        <div
          style={{
            position: "absolute",
            left: x - 9,
            top: gripY - 31,
            width: 18,
            height: 62,
            zIndex: 2402,
            opacity: Math.min(1, grip) * opacity,
            scale: String((0.85 + 0.15 * Math.min(1.05, grip)) * (1 + 0.07 * held)),
            borderRadius: 8,
            background: "#FFFFFF",
            boxShadow: "0 0 0 0.75px rgba(0,0,0,0.13), 0 3px 10px rgba(0,0,0,0.16)",
          }}
        >
          <div style={{ position: "absolute", left: 7.5, top: 20, width: 3, height: 22, borderRadius: 1.5, background: `rgba(0,0,0,${0.5 + 0.25 * h})` }} />
        </div>
      )}
    </>
  );
};

/** The line where two snapped windows meet, and its grip while dragging (Overlays/ZoneDividers.swift). */
export const Divider: React.FC<{ x: number; top: number; bottom: number; opacity: number; grip: number }> = ({ x, top, bottom, opacity, grip }) => {
  const look = useLook();
  if (opacity <= 0) return null;
  const mid = (top + bottom) / 2;
  if (look) return <LightDivider x={x} top={top} bottom={bottom} opacity={opacity} grip={grip} gripY={mid} />;
  return (
    <>
      <div style={{ position: "absolute", left: x - 6, top, width: 12, height: bottom - top, zIndex: 2400, opacity, background: "rgba(106,155,242,0.05)" }} />
      <div style={{ position: "absolute", left: x - 1, top, width: 2, height: bottom - top, zIndex: 2401, opacity, borderRadius: 1, background: "rgba(106,155,242,0.75)" }} />
      {grip > 0 && (
        <div
          style={{
            position: "absolute",
            left: x - 8,
            top: mid - 24,
            width: 16,
            height: 48,
            zIndex: 2402,
            opacity: grip * opacity,
            borderRadius: 8,
            background: "#262F41",
            boxShadow: `inset 0 0 0 1px ${UI.separator}, 0 4px 12px rgba(0,0,0,0.4)`,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
          }}
        >
          <div style={{ width: 3, height: 22, borderRadius: 1.5, background: UI.primary(0.55) }} />
        </div>
      )}
    </>
  );
};

// The twelve built-in layouts (README, "Place and switch windows"), as unit rectangles.
type U = [number, number, number, number];
export const LAYOUTS: { name: string; zones: U[] }[] = [
  { name: "Equal Halves", zones: [[0, 0, 0.5, 1], [0.5, 0, 0.5, 1]] },
  { name: "Narrow Left / Wide Right", zones: [[0, 0, 0.4, 1], [0.4, 0, 0.6, 1]] },
  { name: "Wide Left / Narrow Right", zones: [[0, 0, 0.6, 1], [0.6, 0, 0.4, 1]] },
  { name: "Three Columns", zones: [[0, 0, 1 / 3, 1], [1 / 3, 0, 1 / 3, 1], [2 / 3, 0, 1 / 3, 1]] },
  { name: "Wide Center", zones: [[0, 0, 0.25, 1], [0.25, 0, 0.5, 1], [0.75, 0, 0.25, 1]] },
  { name: "Wide Left / Two Right", zones: [[0, 0, 0.6, 1], [0.6, 0, 0.4, 0.5], [0.6, 0.5, 0.4, 0.5]] },
  { name: "Two Left / Wide Right", zones: [[0, 0, 0.4, 0.5], [0, 0.5, 0.4, 0.5], [0.4, 0, 0.6, 1]] },
  { name: "Four Quarters", zones: [[0, 0, 0.5, 0.5], [0.5, 0, 0.5, 0.5], [0, 0.5, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5]] },
  { name: "Top and Bottom", zones: [[0, 0, 1, 0.5], [0, 0.5, 1, 0.5]] },
  { name: "Tall Top / Short Bottom", zones: [[0, 0, 1, 0.7], [0, 0.7, 1, 0.3]] },
  { name: "Six Grid", zones: [[0, 0, 1 / 3, 0.5], [1 / 3, 0, 1 / 3, 0.5], [2 / 3, 0, 1 / 3, 0.5], [0, 0.5, 1 / 3, 0.5], [1 / 3, 0.5, 1 / 3, 0.5], [2 / 3, 0.5, 1 / 3, 0.5]] },
  { name: "Full Screen", zones: [[0, 0, 1, 1]] },
];

export const LayoutDiagram: React.FC<{ zones: U[]; w: number; h: number; color: string }> = ({ zones, w, h, color }) => (
  <svg width={w} height={h} viewBox={`0 0 ${w} ${h}`} style={{ display: "block", flexShrink: 0 }}>
    {zones.map(([x, y, zw, zh], i) => (
      <rect key={i} x={x * w + 1} y={y * h + 1} width={zw * w - 2} height={zh * h - 2} rx={1.5} fill="none" style={{ stroke: color }} strokeWidth={1.2} />
    ))}
  </svg>
);

/** The menu bar item's Layout menu: each item shows a small diagram of its zones. */
export const LayoutMenu: React.FC<{ x: number; y: number; reveal: number; hover: number | null; checked: number }> = ({ x, y, reveal, hover, checked }) => {
  if (reveal <= 0) return null;
  return (
    <div
      style={{
        position: "absolute",
        left: x,
        top: y,
        width: 270,
        zIndex: 2800,
        opacity: Math.min(1, reveal * 1.4),
        translate: `0px ${(1 - reveal) * -8}px`,
        padding: 5,
        borderRadius: 11,
        background: "rgba(30,37,51,0.84)",
        backdropFilter: "blur(28px) saturate(1.6)",
        WebkitBackdropFilter: "blur(28px) saturate(1.6)",
        boxShadow: `inset 0 0 0 0.5px ${UI.materialStroke}, 0 18px 40px rgba(0,0,0,0.5)`,
        fontFamily: FONT,
      }}
    >
      <div style={{ padding: "4px 10px 6px", fontSize: 11, fontWeight: 650, color: UI.primary(0.45) }}>Layout</div>
      {LAYOUTS.map((l, i) => {
        const on = hover === i;
        return (
          <div
            key={l.name}
            style={{
              display: "flex",
              alignItems: "center",
              gap: 10,
              height: 25,
              padding: "0 10px 0 6px",
              borderRadius: 6,
              background: on ? C.blue600 : "transparent",
              color: on ? "#FFFFFF" : UI.primary(0.9),
              fontSize: 13,
              fontWeight: 450,
              opacity: ramp(reveal * 14, i * 0.5, i * 0.5 + 2),
            }}
          >
            <span style={{ width: 12, fontSize: 11, fontWeight: 700 }}>{checked === i ? "✓" : ""}</span>
            <LayoutDiagram zones={l.zones} w={26} h={17} color={on ? "#FFFFFF" : UI.primary(0.7)} />
            <span style={{ whiteSpace: "nowrap" }}>{l.name}</span>
          </div>
        );
      })}
      <div style={{ height: 1, margin: "5px 8px", background: UI.separator }} />
      <div style={{ height: 25, padding: "0 10px 0 28px", display: "flex", alignItems: "center", fontSize: 13, color: UI.primary(0.9) }}>Edit Layouts…</div>
    </div>
  );
};
