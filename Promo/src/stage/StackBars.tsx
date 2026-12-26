import React from "react";
import { ACCENT, FONT, UI } from "../theme";
import { STRIP, type Rect } from "../lib/layout";
import { APPS, AppIcon, type Kind } from "./apps";
import { useLook } from "../explore/real/look";
import { GlassDisc } from "./appglass";
// (Each uses the other, but only while drawing, never as the files are loaded.)
import { barTabs, StackBar } from "../v5/bars";

// The two stack styles, drawn to the measurements in Multisway/Overlays/StackBar.swift:
// - Pill: 30 pt row, 30 pt per icon collapsed; 34 pt row and 130 pt tabs expanded, plus the style
//   button and × (24 pt each); corner radius 9; 7 pt below the zone's top, centred.
// With a Look (the realistic Mac, version 5) both are drawn by the film's one bar, v5/bars.tsx, in the app's glass. The geometry below
// holds for both looks: the app kept its sizes when it got its glass.
// - Tab bar: a 30 pt strip along the zone's top with rounded top corners; tabs share the width;
//   the selected tab is filled and marked with a 16 × 2 accent bar; × at the right end of a tab.

const clamp01 = (t: number) => Math.min(1, Math.max(0, t));
const emphasis = (pos: number, i: number) => Math.max(0, 1 - Math.abs(pos - i));

const blur = { backdropFilter: "blur(22px) saturate(1.6)", WebkitBackdropFilter: "blur(22px) saturate(1.6)" } as const;

const TabTitle: React.FC<{ text: string; size: number; e: number; color?: string }> = ({ text, size, e, color }) => (
  <span
    style={{
      fontSize: size,
      fontWeight: 430 + 200 * e,
      color: color ?? UI.primary(0.62 + 0.38 * e),
      whiteSpace: "nowrap",
      overflow: "hidden",
      textOverflow: "ellipsis",
      minWidth: 0,
      letterSpacing: "-0.003em",
    }}
  >
    {text}
  </span>
);

export const CloseGlyph: React.FC<{ size: number; opacity: number }> = ({ size, opacity }) => {
  // On glass: a disc of 13 pt in the middle of the 16 pt box it had.
  if (useLook())
    return (
      <div style={{ position: "relative", width: size, height: size }}>
        <GlassDisc x={size / 2} y={size / 2} d={(size * 13) / 16} sign="close" size={size * 0.38} show={opacity} />
      </div>
    );
  return (
  <div
    style={{
      width: size,
      height: size,
      borderRadius: size / 2,
      background: UI.primary(0.16),
      opacity,
      display: "flex",
      alignItems: "center",
      justifyContent: "center",
    }}
  >
    <svg width={size * 0.5} height={size * 0.5} viewBox="0 0 10 10">
      <path d="M2.2 2.2l5.6 5.6M7.8 2.2l-5.6 5.6" style={{ stroke: UI.primary(0.85) }} strokeWidth="1.5" strokeLinecap="round" />
    </svg>
  </div>
  );
};

/** The style switch glyph: a pill on the tab bar, a strip on the pill. */
const StyleGlyph: React.FC<{ to: "pill" | "strip"; opacity?: number }> = ({ to, opacity = 1 }) => (
  <svg width="13" height="11" viewBox="0 0 13 11" style={{ opacity }}>
    {to === "pill" ? (
      <rect x="1" y="3" width="11" height="5" rx="2.5" fill="none" style={{ stroke: UI.primary(0.6) }} strokeWidth="1.4" />
    ) : (
      <g fill="none" style={{ stroke: UI.primary(0.6) }} strokeWidth="1.4">
        <rect x="1" y="1" width="11" height="9" rx="2" />
        <path d="M1 4.2h11" />
      </g>
    )}
  </svg>
);

export type TabBarProps = {
  zone: Rect;
  tabs: Kind[];
  /** Selection position; fractional while the highlight slides. */
  selected: number;
  z: number;
  opacity?: number;
  hover?: number | null;
  closeOpacity?: number;
  lifted?: number | null;
  picker?: { index: number; filter: string } | null;
  /** Pointer over the style button. */
  styleHover?: boolean;
  /** With a Look only: how far the hovered tab is lit, and the tab under a pressed button (v5/bars.tsx). */
  hoverShow?: number;
  pressed?: { index: number; amount: number } | null;
  corners?: number;
};

export const TabBar: React.FC<TabBarProps> = ({ zone, tabs, selected, z, opacity = 1, hover = null, closeOpacity = 0, lifted = null, picker = null, styleHover = false, hoverShow, pressed, corners }) => {
  const look = useLook();
  if (look) return <StackBar zone={zone} tabs={barTabs(tabs)} selected={selected} style={0} corners={corners} z={z} opacity={opacity} hover={hover} hoverShow={hoverShow} closeOpacity={closeOpacity} lifted={lifted} picker={picker} styleHover={styleHover} pressed={pressed} />;
  const side = 9.6;
  const control = 30;
  const tabW = Math.max(0, zone.w - control - side - 4) / Math.max(1, tabs.length);
  const matches = (k: Kind) => !picker?.filter || APPS[k].title.toLowerCase().includes(picker.filter.toLowerCase());
  return (
    <div
      style={{
        position: "absolute",
        left: zone.x,
        top: zone.y,
        width: zone.w,
        height: STRIP,
        zIndex: z,
        opacity,
        borderRadius: "16px 16px 0 0",
        background: UI.strip,
        ...blur,
        boxShadow: "inset 0 0.5px 0 rgba(255,255,255,0.14), inset 0 -0.5px 0 rgba(0,0,0,0.5)",
        fontFamily: FONT,
        overflow: "hidden",
      }}
    >
      {/* Selection: one shape that slides between tabs. */}
      <div
        style={{
          position: "absolute",
          left: side + 2 + selected * tabW,
          top: 3,
          width: tabW - 4,
          height: STRIP - 6,
          borderRadius: 7,
          background: UI.primary(0.13),
        }}
      >
        <div style={{ position: "absolute", left: "50%", bottom: 2, width: 16, height: 2, marginLeft: -8, borderRadius: 1, background: ACCENT }} />
      </div>
      {tabs.map((k, i) => {
        const e = emphasis(selected, i);
        const hasNext = i < tabs.length - 1;
        const dividerOpacity = hasNext ? 1 - Math.max(e, emphasis(selected, i + 1)) : 0;
        const dim = (matches(k) ? 1 : 0.35) * (lifted === i ? 0.35 : 1);
        return (
          <div key={`${k}-${i}`} style={{ position: "absolute", left: side + i * tabW, top: 0, width: tabW, height: STRIP }}>
            {hover === i && e < 0.5 && (
              <div style={{ position: "absolute", left: 2, top: 3, width: tabW - 4, height: STRIP - 6, borderRadius: 7, background: UI.primary(0.06) }} />
            )}
            {picker?.index === i && (
              <div style={{ position: "absolute", left: 2, top: 3, width: tabW - 4, height: STRIP - 6, borderRadius: 7, boxShadow: `inset 0 0 0 2px ${ACCENT}` }} />
            )}
            <div
              style={{
                position: "absolute",
                left: 2,
                top: 3,
                width: tabW - 4,
                height: STRIP - 6,
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
                gap: 6,
                padding: "0 26px 0 10px",
                boxSizing: "border-box",
                opacity: dim,
              }}
            >
              <AppIcon kind={k} size={16} />
              <TabTitle text={APPS[k].title} size={12} e={e} />
            </div>
            {picker && i < 9 && !picker.filter && (
              <div style={{ position: "absolute", right: 8, top: 4, fontSize: 9, fontWeight: 800, color: UI.primary(0.55) }}>{i + 1}</div>
            )}
            {dividerOpacity > 0 && (
              <div style={{ position: "absolute", right: 0, top: STRIP / 2 - 6, width: 1, height: 12, background: UI.separator, opacity: dividerOpacity }} />
            )}
            {hover === i && closeOpacity > 0 && tabW >= 70 && (
              <div style={{ position: "absolute", right: 8, top: (STRIP - 16) / 2 }}>
                <CloseGlyph size={16} opacity={closeOpacity} />
              </div>
            )}
          </div>
        );
      })}
      <div
        style={{
          position: "absolute",
          right: 4,
          top: 0,
          width: control,
          height: STRIP,
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
        }}
      >
        {styleHover && <div style={{ position: "absolute", inset: "4px 2px", borderRadius: 6, background: UI.primary(0.1) }} />}
        <StyleGlyph to="pill" />
      </div>
    </div>
  );
};

export type PillProps = {
  zone: Rect;
  tabs: Kind[];
  selected: number;
  /** 0 collapsed (icons only) → 1 expanded (titles, style button and ×). */
  expansion: number;
  z: number;
  opacity?: number;
  hover?: number | null;
  closeOpacity?: number;
  lifted?: number | null;
  /** Animated tab count, so the pill can grow smoothly when a window joins. */
  count?: number;
  /** Opacity of the last tab (for one that just joined). */
  lastTabOpacity?: number;
  styleHover?: boolean;
  /**
   * 0…1: opened by a tap (README, "By touch"): 44 pt tall, larger targets and buttons, and every
   * app's × showing.
   */
  touch?: number;
};

export function pillGeometry(zone: Rect, count: number, expansion: number, touch = 0) {
  const e = expansion;
  const row = 30 + 4 * e + 10 * touch;
  const tab = 30 + 100 * e + 20 * touch;
  const controls = 2 * (24 + 12 * touch) * e;
  const inset = 8;
  const width = Math.min(zone.w - 12, count * tab + controls + inset);
  const x = zone.x + (zone.w - width) / 2;
  const y = zone.y + 7;
  const along = Math.max(0, width - controls - inset);
  const step = Math.min(tab, along / Math.max(1, count));
  return { row, tab, controls, width, x, y, step };
}

export const Pill: React.FC<PillProps> = ({ zone, tabs, selected, expansion, z, opacity = 1, hover = null, closeOpacity = 0, lifted = null, count, lastTabOpacity = 1, styleHover = false, touch = 0 }) => {
  const look = useLook();
  if (look) {
    const last = tabs.length - 1;
    const weights = count !== undefined ? { [last]: clamp01(count - last) } : {};
    return <StackBar zone={zone} tabs={barTabs(tabs, weights)} selected={selected} style={1} expansion={expansion} touch={touch} z={z} opacity={opacity} hover={hover} closeOpacity={closeOpacity} lifted={lifted} styleHover={styleHover} />;
  }
  const e = clamp01(expansion);
  const n = count ?? tabs.length;
  const g = pillGeometry(zone, n, e, touch);
  const icon = 16 + 6 * touch;
  const titleOpacity = clamp01((e - 0.25) / 0.55);
  return (
    <div
      style={{
        position: "absolute",
        left: g.x,
        top: g.y,
        width: g.width,
        height: g.row,
        zIndex: z,
        opacity,
        borderRadius: 9 + 4 * touch,
        background: UI.material,
        ...blur,
        boxShadow: `inset 0 0 0 0.5px ${UI.materialStroke}, 0 2px 14px rgba(0,0,0,0.3)`,
        overflow: "hidden",
        fontFamily: FONT,
      }}
    >
      <div style={{ position: "absolute", left: 4 + 2 + selected * g.step, top: 3, width: g.step - 4, height: g.row - 6, borderRadius: 6, background: "rgba(106,155,242,0.26)" }} />
      <div style={{ position: "absolute", left: 4 + (g.step - 12) / 2 + selected * g.step, top: g.row - 7, width: 12, height: 2, borderRadius: 1, background: ACCENT }} />
      {tabs.map((k, i) => {
        const em = emphasis(selected, i);
        const fade = i === tabs.length - 1 ? lastTabOpacity : 1;
        return (
          <div key={`${k}-${i}`} style={{ position: "absolute", left: 4 + i * g.step, top: 0, width: g.step, height: g.row, opacity: fade * (lifted === i ? 0.35 : 1) }}>
            {hover === i && em < 0.5 && (
              <div style={{ position: "absolute", left: 2, top: 3, width: g.step - 4, height: g.row - 6, borderRadius: 6, background: UI.primary(0.1) }} />
            )}
            <AppIcon kind={k} size={icon} style={{ position: "absolute", left: 5 + 2 * e + 2 * touch, top: (g.row - icon) / 2 }} />
            {touch > 0.01 && (
              <div style={{ position: "absolute", left: 5 + 2 * e + 2 * touch + icon - 6, top: (g.row - icon) / 2 - 5 }}>
                <CloseGlyph size={11 + 3 * touch} opacity={touch * titleOpacity} />
              </div>
            )}
            <div
              style={{
                position: "absolute",
                left: 28 + 12 * touch,
                right: 8,
                top: 0,
                height: g.row,
                display: "flex",
                alignItems: "center",
                opacity: titleOpacity,
              }}
            >
              <TabTitle text={APPS[k].title} size={12 + 1.5 * touch} e={em} />
            </div>
            {hover === i && e >= 0.75 && closeOpacity > 0 && (
              <div style={{ position: "absolute", left: 5 + 2 * e + 10, top: g.row / 2 - 12 }}>
                <CloseGlyph size={11} opacity={closeOpacity * clamp01((e - 0.75) / 0.25)} />
              </div>
            )}
          </div>
        );
      })}
      {e > 0 && (
        <div style={{ position: "absolute", right: 0, top: 0, height: g.row, width: g.controls, display: "flex", opacity: titleOpacity }}>
          <div style={{ flex: 1, display: "flex", alignItems: "center", justifyContent: "center", position: "relative" }}>
            {styleHover && <div style={{ position: "absolute", inset: "5px 1px", borderRadius: 6, background: UI.primary(0.12) }} />}
            <StyleGlyph to="strip" />
          </div>
          <div style={{ flex: 1, display: "flex", alignItems: "center", justifyContent: "center", color: UI.primary(0.6), fontSize: 11 + 3 * touch, fontWeight: 700 }}>×</div>
        </div>
      )}
    </div>
  );
};

/** Centre of tab `i` in a tab bar (for aiming the pointer). */
export function tabBarTabCenter(zone: Rect, count: number, i: number) {
  const side = 9.6;
  const tabW = Math.max(0, zone.w - 30 - side - 4) / Math.max(1, count);
  return { x: zone.x + side + (i + 0.5) * tabW, y: zone.y + STRIP / 2, w: tabW };
}

export function tabBarStyleButton(zone: Rect) {
  return { x: zone.x + zone.w - 4 - 15, y: zone.y + STRIP / 2 };
}

/** Centre of tab `i` in a pill at the given expansion. */
export function pillTabCenter(zone: Rect, count: number, i: number, expansion: number, touch = 0) {
  const g = pillGeometry(zone, count, expansion, touch);
  return { x: g.x + 4 + (i + 0.5) * g.step, y: g.y + g.row / 2 };
}

export function pillStyleButton(zone: Rect, count: number) {
  const g = pillGeometry(zone, count, 1);
  return { x: g.x + g.width - 36, y: g.y + g.row / 2 };
}
