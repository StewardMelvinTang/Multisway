import React from "react";
import { ACCENT, FONT, UI } from "../theme";
import { STRIP, type Rect } from "../lib/layout";
import { pillGeometry } from "../stage/StackBars";
import { AppGlass, DEEP, GlassDisc, TITLE_GLOW } from "../stage/appglass";
import { APPS, AppIcon, type Kind } from "../stage/apps";

// Multisway's stack bar as the film shows it: one element that is the tab bar, the pill, or anything between, so that a change of
// style, or a window joining or leaving a stack, is a change of shape and never two bars cross-fading. It is made of the app's glass
// (stage/appglass.tsx), at 25 % colour with the lit edge, in the measurements of the app's StackBar.swift. The shared
// TabBar and Pill (stage/StackBars.tsx) draw this bar whenever there is a Look, so it is the same everywhere, and `tabBarTabCenter`, `pillTabCenter` and the others aim the pointer at the right place at rest.
//
// - style: 0 tab bar, 1 pill. The strip along the zone's top shrinks into the pill (its rect and corner radii interpolate; the two
//   pieces beside the window's round corners draw in first), each tab's cell shrinks into its pill cell, the icon travels from the
//   middle of its tab to its place in the pill, the title is cropped by its shrinking cell (and fades with the pill's expansion), the
//   selection is one shape throughout.
// - Each tab has a weight 0..1: a tab joining the stack opens from zero width where it lands, one
//   leaving closes to zero, and the others slide over (their cells share the width as before).
// - Titles are shortened ("…") to the room of `fitCount` tabs, not to the room of the moment, so the
//   ellipsis does not jump from letter to letter while widths sweep.
// - `opacity` goes to the glass and to what lies on it separately: glass inside a faded parent sees nothing behind it.
// - Nothing here is placed by `left`, `top`, `width` or `height` with a fraction. The browser puts every such box on a whole point of the page,
//   each for itself: while a pill opened or closed, its icons, names and marks each went over to the next point on another frame, a hop of
//   1.2 px in the film. So that nothing hops, the glass is laid out in whole points and brought to its exact place and size by a transform, the marks are drawn as vectors, and each icon, name and button stands on a `translate`.

export type BarTab = { kind: Kind; weight?: number };

const clamp01 = (t: number) => Math.min(1, Math.max(0, t));
const mix = (a: number, b: number, m: number) => a + (b - a) * m;
const emphasis = (pos: number, i: number) => Math.max(0, 1 - Math.abs(pos - i));
const SIDE = 9.6;
const CONTROL = 30;
/**
 * The pill's corners, as a share of a full half circle: in the film a little tighter than the app's. The marks inside it follow.
 */
const PILL_ROUND = 0.95;

/**
 * How the bar changes its shape: all of it comes to rest softly. (A spring that runs past its end has to be cut off there, because a pill
 * cannot be more than open: it would stop dead at a third of its speed.)
 */
export const BAR_SPRING = {
  /** A pill opens and closes. */
  open: { w: 21, z: 1 },
  close: { w: 15, z: 1 },
  /** Tab bar to pill and back. */
  style: { w: 18, z: 1 },
  /** A tab joins or leaves. */
  join: { w: 20, z: 1 },
};

/** The bar's tabs from kinds, all whole unless weights are given. */
export const barTabs = (kinds: Kind[], weights: Record<number, number> = {}): BarTab[] => kinds.map((kind, i) => ({ kind, weight: weights[i] ?? 1 }));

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
  /** How far that tab is lit (0..1, default 1): eased, so it does not flash up as the pointer passes. */
  hoverShow?: number;
  closeOpacity?: number;
  lifted?: number | null;
  /** The ⌃⌥W picker: the highlighted tab, and what has been typed (StackBar.swift: numbers until typing starts, non-matches dimmed). */
  picker?: { index: number; filter: string } | null;
  /** The style button under the pointer: lit (or how far, 0..1). */
  styleHover?: boolean | number;
  /** The tab bar's pieces beside its window's round corners (default 1): 0 while the window leans away under it. */
  corners?: number;
  /** How many tabs the titles are shortened for (default: the sum of the weights, rounded). */
  fitCount?: number;
  /** The selection's fill (default 1). */
  selection?: number;
  /**
   * The tab under a pressed pointer or finger, and how far it is pressed (0..1, kit.tsx `pressOf`):
   * the tab darkens as the button goes down, so a click reads before its answer.
   */
  pressed?: { index: number; amount: number } | null;
  /** No longer needed (the glass has no seam); kept so that callers need not change. */
  plain?: number;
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

/** In the open pill, by mouse and by finger alike: the icon's left edge in its cell, and the gap from it to the title. */
const PILL_ICON = { left: 9, gap: 5 };
/**
 * The icon's left edge in its cell in the pill. Closed, it stands exactly in the middle of the cell, and so in the middle of
 * the blue selection with the line under it. As the pill opens it keeps to the cell's left edge, and the cell grows to its right. (Kept in
 * the middle of the growing cell at first, the icons in the middle of a pill would swing to the right and return.)
 */
export function pillIconLeft(cell: number, icon: number, e: number, touch = 0) {
  const closed = (cell - 100 * e - 20 * touch - icon) / 2;
  return mix(closed, PILL_ICON.left, clamp01(e));
}

export const StackBar: React.FC<StackBarProps> = ({ zone, tabs, selected, style, expansion = 0, touch = 0, z, opacity = 1, hover = null, hoverShow = 1, closeOpacity = 0, lifted = null, picker = null, styleHover = false, corners = 1, fitCount, selection = 1, pressed = null, glow }) => {
  if (opacity <= 0.001) return null;
  const m = clamp01(style);
  const e = clamp01(expansion);
  const lit = Number(styleHover);
  const { rect, cells, tabW, g, n } = barGeometry(zone, tabs, m, e, touch);
  // (The names come as the pill slows down, not in the middle of its way: there one read each of them several times, next to itself.)
  const named = clamp01((e - 0.42) / 0.5);
  const titleOpacity = mix(1, named * named * (3 - 2 * named), m);
  const fit = Math.max(1, fitCount ?? Math.round(n));
  const fitTabW = Math.max(0, zone.w - CONTROL - SIDE - 4) / fit;
  const fitStep = pillGeometry(zone, fit, 1, touch).step;
  const barRoom = fitTabW - 4 - 36 - 22;
  // By finger every app has its × at the cell's right end: the title stops before it.
  const pillRoom = fitStep - 30 - mix(8, 30, touch);
  const titleRoom = Math.max(0, m < 0.5 ? barRoom : pillRoom);
  const icon = 16;
  const row = rect.h;
  const matches = (k: Kind) => !picker?.filter || APPS[k].title.toLowerCase().includes(picker.filter.toLowerCase());
  // The selection: one shape, between the tab bar's and the pill's.
  const si = Math.max(0, Math.min(tabs.length - 1, Math.floor(selected)));
  const sj = Math.min(tabs.length - 1, si + 1);
  const sf = selected - si;
  const cellAt = (i: number) => cells[Math.max(0, Math.min(cells.length - 1, i))];
  const selLeft = mix(cellAt(si).left, cellAt(sj).left, sf) + 2;
  const selW = mix(cellAt(si).width, cellAt(sj).width, sf) - 4;
  /** Everything that marks a tab is a capsule in its cell: 3 pt from the bar's upper and lower edge, 2 pt from its neighbours. `line`: only its outline, that wide. */
  const mark = (key: string, left: number, w: number, fill: string | undefined, show: number, line = 0) =>
    show <= 0.001 || w <= 4 + 2 * line ? null : (
      <rect key={key} x={left + 2 + line / 2} y={3 + line / 2} width={w - 4 - line} height={row - 6 - line} rx={Math.min((w - 4) / 2, ((row - 6) / 2) * mix(1, PILL_ROUND, m)) - line / 2} opacity={show} style={line ? { fill: "none", stroke: fill, strokeWidth: line } : { fill }} />
    );
  const accent = (a: number) => `color-mix(in srgb, ${ACCENT} ${a}%, transparent)`;
  // The pieces beside the window's corners are gone before the bar has left its zone's edges by a point.
  const fillers = clamp01(1 - 6 * m);
  const whole = { w: Math.max(1, Math.ceil(rect.w - 1e-3)), h: Math.max(1, Math.ceil(row - 1e-3)) };
  const place = (x: number, y: number) => `translate(${x.toFixed(4)}px, ${y.toFixed(4)}px)`;
  const flat: React.CSSProperties = { position: "absolute", left: 0, top: 0 };
  return (
    <div style={{ ...DEEP, ...flat, width: 0, height: 0, zIndex: z, fontFamily: FONT }}>
      <div style={{ ...DEEP, ...flat, width: whole.w, height: whole.h, transformOrigin: "0 0", transform: `${place(rect.x, rect.y)} scale(${rect.w / whole.w}, ${row / whole.h})` }}>
        <AppGlass w={whole.w} h={whole.h} r={{ top: mix(16, (row / 2) * PILL_ROUND, m), bottom: mix(0, (row / 2) * PILL_ROUND, m) }} show={opacity} fillers={fillers} pieces={corners} shadow={m} />
      </div>
      <div style={{ ...flat, width: whole.w, height: whole.h, transform: place(rect.x, rect.y), opacity: opacity < 1 ? opacity : undefined }}>
        <svg width={whole.w} height={whole.h} style={{ ...flat, display: "block", overflow: "visible" }}>
          {mark("selection", selLeft - 2, selW + 4, m <= 0 ? UI.primary(0.11) : m >= 1 ? accent(24) : `color-mix(in srgb, ${UI.primary(0.11)}, ${accent(24)} ${m * 100}%)`, selection)}
          {/* The accent line: always in the middle of the selection, under the whole entry when it is open, under the icon,
              which stands there too, when it is closed. */}
          <rect x={selLeft + selW / 2 - mix(8, 6, m)} y={row - 7} width={mix(16, 12, m)} height={2} rx={1} opacity={selection} style={{ fill: ACCENT }} />
          {tabs.map((t, i) => {
            const c = cells[i];
            if (c.width <= 0.01) return null;
            const em = emphasis(selected, i);
            const divider = i < tabs.length - 1 ? (1 - Math.max(em, emphasis(selected, i + 1))) * (1 - m) * Math.min(t.weight ?? 1, tabs[i + 1].weight ?? 1) : 0;
            return (
              <React.Fragment key={`${t.kind}-${i}`}>
                {/* Gone as the selection arrives under it. */}
                {hover === i && em < 0.5 && mark("hover", c.left, c.width, UI.primary(mix(0.05, 0.085, m)), hoverShow * (1 - 2 * em))}
                {pressed?.index === i && mark("pressed", c.left, c.width, UI.primary(0.14), pressed.amount)}
                {mark("glow", c.left, c.width, accent(22), glow?.[i] ?? 0)}
                {mark("ring", c.left, c.width, accent(90), glow?.[i] ?? 0, 1.5)}
                {picker?.index === i && mark("picker", c.left, c.width, ACCENT, 1, 2)}
                {divider > 0 && <rect x={c.left + c.width - 1} y={STRIP / 2 - 6} width={1} height={12} opacity={divider} style={{ fill: UI.primary(0.1) }} />}
              </React.Fragment>
            );
          })}
        </svg>
        {tabs.map((t, i) => {
          const c = cells[i];
          if (c.width <= 0.01) return null;
          const em = emphasis(selected, i);
          const dim = (matches(t.kind) ? 1 : 0.35) * (lifted === i ? 0.35 : 1);
          // The icon and title as one group: centred in the tab's content box in the tab bar, at the
          // pill's left inset in the pill.
          const barCentre = c.barW / 2 - 8;
          // (Of a tab that joins or leaves a closed pill the icon stays in the middle of what there is of its cell.)
          const pillLeft = pillIconLeft(g.step, icon, e, touch) - ((1 - e) * (g.step - c.pillW)) / 2;
          const gap = mix(6, PILL_ICON.gap, m);
          const kept = clamp01(((t.weight ?? 1) - 0.3) / 0.45);
          const closing = hover === i ? closeOpacity : 0;
          return (
            <div key={`${t.kind}-${i}`} style={{ ...flat, width: Math.ceil(c.width), height: whole.h, overflow: "hidden", transform: place(c.left, 0) }}>
              <div
                style={{
                  ...flat,
                  height: 24,
                  transform: `${place(mix(barCentre, pillLeft, m), row / 2 - 12)}${m >= 1 ? "" : ` translateX(${-50 * (1 - m)}%)`}`,
                  display: "flex",
                  alignItems: "center",
                  gap,
                  // (A tab that joins or leaves shows its name only while there is room for most of it: two cut names side by side read as noise.)
                  opacity: dim * kept,
                  whiteSpace: "nowrap",
                }}
              >
                <AppIcon kind={t.kind} size={icon} />
                <span
                  style={{
                    fontSize: 12,
                    fontWeight: 400 + 200 * em,
                    color: UI.primary(1),
                    textShadow: TITLE_GLOW,
                    whiteSpace: "nowrap",
                    overflow: "hidden",
                    textOverflow: "ellipsis",
                    minWidth: 0,
                    maxWidth: titleRoom,
                    // (Room for the light round the letters, which would be cut with them.)
                    boxSizing: "content-box",
                    padding: "4px 5px",
                    margin: "-4px -5px",
                    opacity: titleOpacity,
                  }}
                >
                  {APPS[t.kind].title}
                </span>
              </div>
              {picker && i < 9 && !picker.filter && (
                <div style={{ position: "absolute", right: mix(8, 4, m), top: mix(4, 2, m), fontSize: 9, fontWeight: 800, color: UI.primary(0.55) }}>{i + 1}</div>
              )}
              {/* The × of a tab, of an app in the open pill (on its icon's corner), and by finger of every app. */}
              {tabW >= 70 && <GlassDisc x={c.width - 16} y={row / 2} d={13} sign="close" size={6} show={closing * clamp01(1 - 2 * m)} />}
              <GlassDisc over x={pillLeft + icon - 1.5} y={(row - icon) / 2 + 1.5} d={9} sign="close" size={4.2} show={closing * clamp01(2 * m - 1) * clamp01((e - 0.75) / 0.25) * (1 - clamp01(touch))} />
              <GlassDisc x={c.width - 20} y={row / 2} d={16} sign="close" size={7.2} show={clamp01(touch) * m * titleOpacity * kept * dim} />
            </div>
          );
        })}
        {/* The round buttons at the right end: the change of style, and on the pill the one that hides it. */}
        <GlassDisc x={rect.w - 19} y={row / 2} d={20} sign="pill" size={11.6} show={clamp01(1 - 1.6 * m)} hot={lit} />
        {m > 0 && e > 0 && (
          <>
            <GlassDisc x={rect.w - (g.controls * 3) / 4} y={row / 2} d={18 + 4 * touch} sign="strip" size={10.6} show={titleOpacity * m} hot={lit} />
            <GlassDisc x={rect.w - g.controls / 4} y={row / 2} d={18 + 4 * touch} sign="close" size={8.4} show={titleOpacity * m} />
          </>
        )}
      </div>
    </div>
  );
};
