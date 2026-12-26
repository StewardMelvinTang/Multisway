import React from "react";
import { ACCENT, FONT, UI } from "../theme";
import { STRIP, type Rect } from "../lib/layout";
import { pillGeometry } from "../stage/StackBars";
import { APPS, AppIcon, type Kind } from "../stage/apps";

// The studio cut's stack bar: one element that is the tab bar, the pill, or anything between, so
// that a change of style, or a window joining or leaving a stack, is a change of shape and never two
// bars cross-fading. Drawn to the same measurements as the shared
// TabBar and Pill (src/stage/StackBars.tsx, which the frozen cuts keep using): at style 0 with every
// tab whole it draws what TabBar draws, at style 1 what Pill draws, so `tabBarTabCenter` and
// `pillTabCenter` still aim the pointer at the right place at rest.
//
// - style: 0 tab bar, 1 pill. The strip along the zone's top shrinks into the pill's rounded
//   rectangle (its rect and corner radii interpolate), each tab's cell shrinks into its pill cell,
//   the icon travels from the middle of its tab to the pill's left inset, the title is cropped by its
//   shrinking cell (and fades with the pill's expansion), the selection is one shape throughout.
// - Each tab has a weight 0..1: a tab joining the stack opens from zero width where it lands, one
//   leaving closes to zero, and the others slide over (their cells share the width as before).
// - Titles are shortened ("…") to the room of `fitCount` tabs, not to the room of the moment, so the
//   ellipsis does not jump from letter to letter while widths sweep.

export type BarTab = { kind: Kind; weight?: number };

const clamp01 = (t: number) => Math.min(1, Math.max(0, t));
const mix = (a: number, b: number, m: number) => a + (b - a) * m;
const emphasis = (pos: number, i: number) => Math.max(0, 1 - Math.abs(pos - i));
const blur = { backdropFilter: "blur(22px) saturate(1.6)", WebkitBackdropFilter: "blur(22px) saturate(1.6)" } as const;
const SIDE = 9.6;
const CONTROL = 30;

/** The bar's tabs from kinds, all whole unless weights are given. */
export const barTabs = (kinds: Kind[], weights: Record<number, number> = {}): BarTab[] => kinds.map((kind, i) => ({ kind, weight: weights[i] ?? 1 }));

const CloseGlyph: React.FC<{ size: number; opacity: number }> = ({ size, opacity }) => (
  <div style={{ width: size, height: size, borderRadius: size / 2, background: UI.primary(0.16), opacity, display: "flex", alignItems: "center", justifyContent: "center" }}>
    <svg width={size * 0.5} height={size * 0.5} viewBox="0 0 10 10">
      <path d="M2.2 2.2l5.6 5.6M7.8 2.2l-5.6 5.6" style={{ stroke: UI.primary(0.85) }} strokeWidth="1.5" strokeLinecap="round" />
    </svg>
  </div>
);

const StyleGlyph: React.FC<{ to: "pill" | "strip" }> = ({ to }) => (
  <svg width="13" height="11" viewBox="0 0 13 11">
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

export type StackBarProps = {
  zone: Rect;
  tabs: BarTab[];
  /** Selection position (an index; fractional while it slides). */
  selected: number;
  /** 0 tab bar, 1 pill. */
  style: number;
  /** The pill's expansion (0 icons only, 1 titles and buttons). */
  expansion?: number;
  /** The pill opened by a finger (README, "By touch"). */
  touch?: number;
  z: number;
  opacity?: number;
  hover?: number | null;
  closeOpacity?: number;
  lifted?: number | null;
  /** The ⌃⌥W picker: the highlighted tab, and what has been typed (StackBar.swift: numbers until typing starts, non-matches dimmed). */
  picker?: { index: number; filter: string } | null;
  styleHover?: boolean;
  /** How many tabs the titles are shortened for (default: the sum of the weights, rounded). */
  fitCount?: number;
  /** The selection's fill (default 1). */
  selection?: number;
  /**
   * The tab under a pressed pointer or finger, and how far it is pressed (0..1, kit.tsx `pressOf`):
   * the tab darkens as the button goes down, so a click reads before its answer.
   */
  pressed?: { index: number; amount: number } | null;
  /**
   * Per-tab highlight, 0..1 by index (the opening's count, the Switch chapter's ripple): an accent
   * fill with a 1.5 pt accent ring, the size of the selection, so it reads at 1.5x and on the strip.
   */
  glow?: number[];
};

/** Where the bar is: its rect, and each tab's cell (left, width) relative to it, at style `m`. */
export function barGeometry(zone: Rect, tabs: BarTab[], m: number, expansion = 0, touch = 0) {
  const n = tabs.reduce((s, t) => s + (t.weight ?? 1), 0);
  const tabW = Math.max(0, zone.w - CONTROL - SIDE - 4) / Math.max(1, n);
  const g = pillGeometry(zone, n, expansion, touch);
  const rect = { x: mix(zone.x, g.x, m), y: mix(zone.y, g.y, m), w: mix(zone.w, g.width, m), h: mix(STRIP, g.row, m) };
  let cum = 0;
  const cells = tabs.map((t) => {
    const wt = t.weight ?? 1;
    const c = { left: mix(SIDE + cum * tabW, 4 + cum * g.step, m), width: wt * mix(tabW, g.step, m), barW: wt * tabW, pillW: wt * g.step };
    cum += wt;
    return c;
  });
  return { rect, cells, tabW, g, n };
}

export const StackBar: React.FC<StackBarProps> = ({ zone, tabs, selected, style, expansion = 0, touch = 0, z, opacity = 1, hover = null, closeOpacity = 0, lifted = null, picker = null, styleHover = false, fitCount, selection = 1, pressed = null, glow }) => {
  const m = clamp01(style);
  const e = clamp01(expansion);
  const { rect, cells, tabW, g, n } = barGeometry(zone, tabs, m, e, touch);
  const titleOpacity = mix(1, clamp01((e - 0.25) / 0.55), m);
  const fit = Math.max(1, fitCount ?? Math.round(n));
  const fitTabW = Math.max(0, zone.w - CONTROL - SIDE - 4) / fit;
  const fitStep = pillGeometry(zone, fit, 1, touch).step;
  const barRoom = fitTabW - 4 - 36 - 22;
  const pillRoom = fitStep - (28 + 12 * touch) - 8;
  const titleRoom = Math.max(0, m < 0.5 ? barRoom : pillRoom);
  const icon = 16 + 6 * touch * m;
  const radius = 9 + 4 * touch;
  const rTop = mix(16, radius, m);
  const rBottom = mix(0, radius, m);
  const row = rect.h;
  const matches = (k: Kind) => !picker?.filter || APPS[k].title.toLowerCase().includes(picker.filter.toLowerCase());
  // The selection: one shape, between the tab bar's and the pill's.
  const si = Math.max(0, Math.min(tabs.length - 1, Math.floor(selected)));
  const sj = Math.min(tabs.length - 1, si + 1);
  const sf = selected - si;
  const cellAt = (i: number) => cells[Math.max(0, Math.min(cells.length - 1, i))];
  const selLeft = mix(cellAt(si).left, cellAt(sj).left, sf) + 2;
  const selW = mix(cellAt(si).width, cellAt(sj).width, sf) - 4;
  const shadows: string[] = [];
  if (m < 1) shadows.push(`inset 0 0.5px 0 rgba(255,255,255,${0.14 * (1 - m)})`, `inset 0 -0.5px 0 rgba(0,0,0,${0.5 * (1 - m)})`);
  if (m > 0) shadows.push(m >= 1 ? `inset 0 0 0 0.5px ${UI.materialStroke}` : `inset 0 0 0 0.5px color-mix(in srgb, ${UI.materialStroke} ${m * 100}%, transparent)`, `0 2px 14px rgba(0,0,0,${0.3 * m})`);
  const background = m <= 0 ? UI.strip : m >= 1 ? UI.material : `color-mix(in srgb, ${UI.strip}, ${UI.material} ${m * 100}%)`;
  return (
    <div
      style={{
        position: "absolute",
        left: rect.x,
        top: rect.y,
        width: rect.w,
        height: row,
        zIndex: z,
        opacity,
        borderRadius: `${rTop}px ${rTop}px ${rBottom}px ${rBottom}px`,
        background,
        ...blur,
        boxShadow: shadows.join(", "),
        fontFamily: FONT,
        overflow: "hidden",
      }}
    >
      <div
        style={{
          position: "absolute",
          left: selLeft,
          top: 3,
          width: Math.max(0, selW),
          height: row - 6,
          borderRadius: mix(7, 6, m),
          background: m <= 0 ? UI.primary(0.13) : m >= 1 ? "rgba(106,155,242,0.26)" : `color-mix(in srgb, ${UI.primary(0.13)}, rgba(106,155,242,0.26) ${m * 100}%)`,
          opacity: selection,
        }}
      >
        <div style={{ position: "absolute", left: "50%", top: row - 6 - 4 + (m > 0 ? 0 : 0), width: mix(16, 12, m), height: 2, translate: "-50% 0", borderRadius: 1, background: ACCENT }} />
      </div>
      {tabs.map((t, i) => {
        const c = cells[i];
        if (c.width <= 0.01) return null;
        const em = emphasis(selected, i);
        const hasNext = i < tabs.length - 1;
        const dividerOpacity = hasNext ? (1 - Math.max(em, emphasis(selected, i + 1))) * (1 - m) * Math.min(t.weight ?? 1, tabs[i + 1].weight ?? 1) : 0;
        const dim = (matches(t.kind) ? 1 : 0.35) * (lifted === i ? 0.35 : 1);
        // The icon and title as one group: centred in the tab's content box in the tab bar, at the
        // pill's left inset in the pill.
        const barCentre = c.barW / 2 - 8;
        const pillLeft = 5 + 2 * e + 2 * touch;
        const gap = mix(6, 28 + 12 * touch - pillLeft - (16 + 6 * touch), m);
        const showClose = hover === i && closeOpacity > 0;
        return (
          <div key={`${t.kind}-${i}`} style={{ position: "absolute", left: c.left, top: 0, width: c.width, height: row, overflow: "hidden" }}>
            {hover === i && em < 0.5 && (
              <div style={{ position: "absolute", left: 2, top: 3, width: c.width - 4, height: row - 6, borderRadius: mix(7, 6, m), background: UI.primary(mix(0.06, 0.1, m)) }} />
            )}
            {pressed?.index === i && pressed.amount > 0.001 && (
              <div style={{ position: "absolute", left: 2, top: 3, width: c.width - 4, height: row - 6, borderRadius: mix(7, 6, m), background: UI.primary(0.14), opacity: pressed.amount }} />
            )}
            {(glow?.[i] ?? 0) > 0.001 && (
              <div style={{ position: "absolute", left: 2, top: 3, width: c.width - 4, height: row - 6, borderRadius: mix(7, 6, m), background: "rgba(61,112,214,0.2)", boxShadow: "inset 0 0 0 1.5px rgba(61,112,214,0.9)", opacity: glow![i] }} />
            )}
            {picker?.index === i && <div style={{ position: "absolute", left: 2, top: 3, width: c.width - 4, height: row - 6, borderRadius: mix(7, 6, m), boxShadow: `inset 0 0 0 2px ${ACCENT}` }} />}
            <div
              style={{
                position: "absolute",
                left: mix(barCentre, pillLeft, m),
                top: 3,
                height: row - 6,
                translate: m >= 1 ? undefined : `${-50 * (1 - m)}% 0`,
                display: "flex",
                alignItems: "center",
                gap,
                opacity: dim * (t.weight ?? 1) < 1 ? dim * Math.min(1, (t.weight ?? 1) * 2.5) : dim,
                whiteSpace: "nowrap",
              }}
            >
              <AppIcon kind={t.kind} size={icon} />
              <span
                style={{
                  fontSize: mix(12, 12 + 1.5 * touch, m),
                  fontWeight: 430 + 200 * em,
                  color: UI.primary(0.62 + 0.38 * em),
                  whiteSpace: "nowrap",
                  overflow: "hidden",
                  textOverflow: "ellipsis",
                  minWidth: 0,
                  maxWidth: titleRoom,
                  letterSpacing: "-0.003em",
                  opacity: titleOpacity,
                }}
              >
                {APPS[t.kind].title}
              </span>
            </div>
            {picker && i < 9 && !picker.filter && (
              <div style={{ position: "absolute", right: mix(8, 4, m), top: mix(4, 2, m), fontSize: 9, fontWeight: 800, color: UI.primary(0.55) }}>{i + 1}</div>
            )}
            {dividerOpacity > 0 && <div style={{ position: "absolute", right: 0, top: STRIP / 2 - 6, width: 1, height: 12, background: UI.separator, opacity: dividerOpacity }} />}
            {showClose && m < 0.5 && tabW >= 70 && (
              <div style={{ position: "absolute", right: 8, top: (STRIP - 16) / 2 }}>
                <CloseGlyph size={16} opacity={closeOpacity} />
              </div>
            )}
            {showClose && m >= 0.5 && e >= 0.75 && (
              <div style={{ position: "absolute", left: 5 + 2 * e + 10, top: row / 2 - 12 }}>
                <CloseGlyph size={11} opacity={closeOpacity * clamp01((e - 0.75) / 0.25)} />
              </div>
            )}
            {touch > 0.01 && m > 0 && (
              <div style={{ position: "absolute", left: pillLeft + icon - 6, top: (row - icon) / 2 - 5 }}>
                <CloseGlyph size={11 + 3 * touch} opacity={touch * titleOpacity} />
              </div>
            )}
          </div>
        );
      })}
      {m < 1 && (
        <div style={{ position: "absolute", right: 4, top: 0, width: CONTROL, height: row, display: "flex", alignItems: "center", justifyContent: "center", opacity: 1 - m }}>
          {styleHover && m < 0.5 && <div style={{ position: "absolute", inset: "4px 2px", borderRadius: 6, background: UI.primary(0.1) }} />}
          <StyleGlyph to="pill" />
        </div>
      )}
      {m > 0 && e > 0 && (
        <div style={{ position: "absolute", right: 0, top: 0, height: row, width: g.controls, display: "flex", opacity: titleOpacity * m }}>
          <div style={{ flex: 1, display: "flex", alignItems: "center", justifyContent: "center", position: "relative" }}>
            {styleHover && m >= 0.5 && <div style={{ position: "absolute", inset: "5px 1px", borderRadius: 6, background: UI.primary(0.12) }} />}
            <StyleGlyph to="strip" />
          </div>
          <div style={{ flex: 1, display: "flex", alignItems: "center", justifyContent: "center", color: UI.primary(0.6), fontSize: 11 + 3 * touch, fontWeight: 700 }}>×</div>
        </div>
      )}
    </div>
  );
};
