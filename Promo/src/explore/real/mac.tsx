import React from "react";
import { Img, staticFile } from "remotion";
import { useLook, SYSTEM_BLUE, type Appearance } from "./look";

// Window parts of the current macOS for the realistic desktop: the system colours for each appearance, the
// glass and what is made of it (toolbar buttons, segmented control, fields, menus), the frosted toolbar, the sidebar,
// the window controls and a set of plain line glyphs. The glyphs are drawn for these scenes (chevrons, a magnifier and the like);
// none is an SF Symbol or Apple artwork.

export type Pal = {
  dark: boolean;
  /** Window content and toolbar. */
  bg: string;
  /** A slightly recessed surface (list backgrounds, document canvas). */
  canvas: string;
  /** The floating sidebar panel. */
  sidebar: string;
  text: string;
  text2: string;
  text3: string;
  sep: string;
  /** Subtle fills: search fields, hovered rows, code gutters. */
  fill: string;
  /** A plain fill and edge in the glass's tone, for small things drawn by the apps themselves (the glass itself: `glass`). */
  glass: string;
  glassEdge: string;
  /** Unfocused selection. */
  selSoft: string;
  accent: string;
  /** Accent as text on the window background. */
  link: string;
};

export const PALETTES: Record<Appearance, Pal> = {
  light: {
    dark: false,
    bg: "#FFFFFF",
    canvas: "#F2F2F4",
    sidebar: "#EEEEF0",
    text: "rgba(0,0,0,0.86)",
    text2: "rgba(0,0,0,0.58)",
    text3: "rgba(0,0,0,0.28)",
    sep: "rgba(0,0,0,0.09)",
    fill: "rgba(0,0,0,0.05)",
    glass: "rgba(255,255,255,0.92)",
    glassEdge: "rgba(0,0,0,0.09)",
    selSoft: "rgba(0,0,0,0.07)",
    accent: SYSTEM_BLUE.light,
    link: "#0068DA",
  },
  dark: {
    dark: true,
    bg: "#1E1E20",
    canvas: "#28282A",
    sidebar: "#2B2B2E",
    text: "rgba(255,255,255,0.88)",
    text2: "rgba(255,255,255,0.55)",
    text3: "rgba(255,255,255,0.28)",
    sep: "rgba(255,255,255,0.09)",
    fill: "rgba(255,255,255,0.07)",
    glass: "rgba(255,255,255,0.09)",
    glassEdge: "rgba(255,255,255,0.10)",
    selSoft: "rgba(255,255,255,0.09)",
    accent: SYSTEM_BLUE.dark,
    link: "#4DA3FF",
  },
};

export function usePal(): Pal {
  const look = useLook();
  const base = PALETTES[look?.appearance ?? "light"];
  return look?.accent ? { ...base, accent: look.accent } : base;
}

// ---------------------------------------------------------------- the system's shape
//
// macOS 27's own, the same in every app: windows with 16 pt corners; a sidebar from edge to edge, flat, with a hint of the desktop's
// colour; a toolbar 52 pt high that ends in a line; round white buttons and capsules on it. Measured from Photos and Notes: controls 14 pt wide,
// their centres 26, 49 and 72 pt from the left and 26 from the top; sidebar rows 32 pt high, the chosen one grey, 10 pt in from both sides.
// (macOS 26 floats the sidebar as a glass panel in 26 pt corners instead.)

/** Corner radius of a window. Under Multisway's tab bar its two top corners are BAR_CORNER. */
export const WINDOW_CORNER = 16;
/** The app fills the gaps beside a window's top corners for this radius (StackBar.swift), so bar and window look like one piece. */
export const BAR_CORNER = 16;

/** Height of the unified toolbar of a document or browser window. */
export const TOOLBAR = 52;
/** Height of a plain title bar (Terminal). */
export const TITLEBAR = 30;
/** Height of a glass capsule in the toolbar, and the gap between two of them. */
export const CAPSULE = 36;
export const CAPSULE_GAP = 7;

/**
 * How much of its ink the toolbar of a window in the background keeps. (A little more than macOS leaves it, and its second line starts
 * from a darker grey: in the film such words sank into the white.)
 */
export const QUIET = 0.8;
export const secondLine = (pal: Pal, focused: boolean) => (focused || pal.dark ? pal.text2 : "rgba(0,0,0,0.74)");

/** A colour at part strength (any CSS colour). */
export const fade = (color: string, k: number) => `color-mix(in srgb, ${color} ${(k * 100).toFixed(1)}%, transparent)`;

// ---------------------------------------------------------------- what the desktop shows through
//
// macOS lets a little of the desktop through sidebars and frosted bars. Inside a tilted or masked window a backdrop-filter sees nothing, so it is
// drawn: the desktop picture, already out of focus, lies in the window where it lies behind it, under a light veil.

/** Where the window stands on its desk, in points: every window says it for what is drawn inside, added to what a box that carries it says. */
export const WindowPlace = React.createContext({ x: 0, y: 0 });
export const PlacedAt: React.FC<{ x: number; y: number; children: React.ReactNode }> = ({ x, y, children }) => {
  const at = React.useContext(WindowPlace);
  return <WindowPlace.Provider value={{ x: at.x + x, y: at.y + y }}>{children}</WindowPlace.Provider>;
};

/**
 * The ground of a surface that lets the desktop through; fills its positioned parent. "tint" (sidebars): only the hue of what lies behind, on a
 * light grey. "soft" (the browser's top): the picture itself, as behind frosted glass. `x`, `y`: where the parent begins in the window.
 */
export const DeskGlass: React.FC<{ kind?: "tint" | "soft"; veil?: string; x?: number; y?: number }> = ({ kind = "tint", veil, x = 0, y = 0 }) => {
  const pal = usePal();
  const desk = useLook()?.desk;
  const at = React.useContext(WindowPlace);
  const ground = veil ?? (pal.dark ? "rgba(43,43,46,0.86)" : kind === "tint" ? "rgba(240,241,243,0.77)" : "rgba(255,255,255,0.56)");
  return (
    <div style={{ position: "absolute", inset: 0, overflow: "hidden", background: pal.dark ? "#38383C" : kind === "tint" ? "#E9EAEE" : "#D9DDEA" }}>
      {desk &&
        // Where a window floats out over the screen's edge the picture goes on mirrored: it ended there, in a straight line down the window's glass.
        [0, ...(at.x + x < 0 ? [-1] : []), ...(at.x + x > desk.w / 3 ? [1] : [])].map((side) => (
          <Img key={side} src={staticFile(`${desk.src}-${kind}.jpg`)} style={{ position: "absolute", left: 0, top: 0, width: desk.w, height: desk.h, maxWidth: "none", transform: `translate(${(-at.x - x + side * (desk.w - 0.5)).toFixed(2)}px, ${(-at.y - y).toFixed(2)}px)${side ? " scaleX(-1)" : ""}` }} />
        ))}
      <div style={{ position: "absolute", inset: 0, background: ground }} />
    </div>
  );
};

// ---------------------------------------------------------------- glass
//
// Drawn, not a backdrop-filter, for the same reason. Two backgrounds in one box: the body and, in the ring of the transparent border, the rim.
// It is a quiet glass: a whiter, denser body, a thin rim that hardly changes round the shape, a soft shadow and no dark inner edge.

export type GlassKind =
  /** Buttons, fields: thin. */
  | "control"
  /** Menus, popovers: thicker, so text stays readable over anything. */
  | "panel";

export function glass(pal: Pal, kind: GlassKind = "control", tint?: string): React.CSSProperties {
  const box: React.CSSProperties = { border: "1px solid transparent", boxSizing: "border-box" };
  if (tint) {
    return {
      ...box,
      background: `linear-gradient(180deg, color-mix(in srgb, ${tint} 93%, white), ${tint} 58%, color-mix(in srgb, ${tint} 97%, white)) padding-box, linear-gradient(128deg, color-mix(in srgb, ${tint} 58%, white), color-mix(in srgb, ${tint} 86%, white) 34%, color-mix(in srgb, ${tint} 96%, black) 62%, color-mix(in srgb, ${tint} 68%, white)) border-box`,
      boxShadow: `0 0 0 0.75px color-mix(in srgb, ${tint} 60%, rgba(0,0,0,0.22)), 0 1px 2px rgba(10,20,45,0.10), 0 4px 12px ${fade(tint, 0.2)}`,
    };
  }
  if (pal.dark) {
    const [top, mid] = kind === "panel" ? ["rgba(66,66,71,0.97)", "rgba(50,50,54,0.96)"] : ["rgba(255,255,255,0.17)", "rgba(255,255,255,0.11)"];
    return {
      ...box,
      background: `linear-gradient(180deg, ${top}, ${mid} 60%, ${top}) padding-box, linear-gradient(128deg, rgba(255,255,255,0.42), rgba(255,255,255,0.14) 34%, rgba(255,255,255,0.10) 64%, rgba(255,255,255,0.32)) border-box`,
      boxShadow: `0 0 0 0.75px rgba(0,0,0,0.42), 0 1px 3px rgba(0,0,0,0.24), 0 ${kind === "panel" ? "14px 40px" : "4px 14px"} rgba(0,0,0,0.28)`,
    };
  }
  const [top, mid] = kind === "panel" ? ["rgba(255,255,255,0.98)", "rgba(250,251,253,0.95)"] : ["rgba(255,255,255,0.96)", "rgba(252,253,254,0.86)"];
  return {
    ...box,
    background: `linear-gradient(180deg, ${top}, ${mid} 58%, ${top}) padding-box, linear-gradient(128deg, #FFFFFF 12%, rgba(238,241,246,0.92) 42%, rgba(230,234,241,0.92) 64%, #FFFFFF 90%) border-box`,
    boxShadow: ["0 0 0 0.75px rgba(14,24,48,0.10)", kind === "panel" ? "0 2px 6px rgba(14,24,48,0.08)" : "0 1px 2px rgba(14,24,48,0.06)", kind === "panel" ? "0 16px 44px rgba(14,24,48,0.21)" : "0 4px 14px rgba(14,24,48,0.08)"].join(", "),
  };
}

// ---------------------------------------------------------------- window controls

export const TrafficLights: React.FC<{ focused: boolean; cy: number; x?: number }> = ({ focused, cy, x = 19 }) => {
  const pal = usePal();
  const d = 14;
  const off = pal.dark ? "#4A4A4D" : "rgba(20,26,44,0.17)";
  const colors = focused ? ["#FF5F57", "#FEBC2E", "#28C840"] : [off, off, off];
  return (
    <div style={{ position: "absolute", left: x, top: cy - d / 2, display: "flex", gap: 9, zIndex: 5 }}>
      {colors.map((c, i) => (
        <div
          key={i}
          style={{
            width: d,
            height: d,
            borderRadius: d / 2,
            background: focused ? `radial-gradient(circle at 50% 18%, color-mix(in srgb, ${c} 86%, white), ${c} 62%)` : c,
            boxShadow: `inset 0 0 0 0.75px rgba(0,0,0,${focused ? 0.13 : 0.06})`,
          }}
        />
      ))}
    </div>
  );
};

/** A glass capsule holding toolbar buttons. `tint`: the one important button of a window (`true`: the accent colour); its glyph is white then. */
export const Glass: React.FC<{ children: React.ReactNode; style?: React.CSSProperties; pad?: number; tint?: string | boolean }> = ({ children, style, pad = 11, tint }) => {
  const pal = usePal();
  return (
    <div
      style={{
        height: CAPSULE,
        borderRadius: CAPSULE / 2,
        padding: `0 ${pad - 1}px`,
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        gap: 16,
        flexShrink: 0,
        ...glass(pal, "control", tint === true ? pal.accent : tint || undefined),
        ...style,
      }}
    >
      {children}
    </div>
  );
};

/** The thin line between two halves of one capsule (back | forward, minus | plus). */
export const GlassDivider: React.FC = () => <div style={{ width: 1, height: 18, margin: "0 -3px", background: usePal().dark ? "rgba(255,255,255,0.16)" : "rgba(14,24,48,0.13)", flexShrink: 0 }} />;

/** A round glass button. */
export const GlassButton: React.FC<{ glyph: GlyphName; size?: number; tint?: string | boolean; color?: string; icon?: number }> = ({ glyph, size = CAPSULE, tint, color, icon = Math.round(size * 0.48) }) => {
  const pal = usePal();
  return (
    <Glass pad={1} tint={tint} style={{ width: size, height: size, borderRadius: size / 2 }}>
      <Glyph name={glyph} size={icon} color={color ?? (tint ? "#FFFFFF" : pal.text)} />
    </Glass>
  );
};

/** One choice of several, in a capsule; `on` lies on a darker capsule of its own. `h`: 36 in a toolbar, 28 in content. */
export const Segmented: React.FC<{ items: React.ReactNode[]; on: number; h?: number; pad?: number; style?: React.CSSProperties }> = ({ items, on, h = CAPSULE, pad = 13, style }) => {
  const pal = usePal();
  const inner = h - 8;
  return (
    <Glass pad={4} style={{ height: h, borderRadius: h / 2, gap: 0, ...style }}>
      {items.map((item, i) => (
        <div
          key={i}
          style={{
            height: inner,
            borderRadius: inner / 2,
            padding: `0 ${pad}px`,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            fontSize: 13,
            fontWeight: i === on ? 600 : 500,
            color: pal.text,
            whiteSpace: "nowrap",
            background: i === on ? (pal.dark ? "rgba(255,255,255,0.18)" : "rgba(14,24,48,0.12)") : undefined,
            boxShadow: i === on ? `inset 0 0.75px 0 rgba(${pal.dark ? "255,255,255,0.14" : "14,24,48,0.10"}), inset 0 -0.75px 0 rgba(255,255,255,${pal.dark ? 0.08 : 0.55})` : undefined,
          }}
        >
          {item}
        </div>
      ))}
    </Glass>
  );
};

// ---------------------------------------------------------------- toolbar

/**
 * What a toolbar lays over the content that runs under it: the window's own colour, dense enough for the title, and a line where it ends. Over an
 * empty window only the line is to be seen. `solid`: nothing of the content comes through.
 */
export const ToolbarGround: React.FC<{ height?: number; bg?: string; left?: number; solid?: boolean; line?: boolean }> = ({ height = TOOLBAR, bg, left = 0, solid = false, line = true }) => {
  const pal = usePal();
  const c = bg ?? pal.bg;
  return <div style={{ position: "absolute", left, right: 0, top: 0, height, background: solid ? c : fade(c, 0.74), boxShadow: line ? `inset 0 -1px 0 ${pal.dark ? "rgba(255,255,255,0.10)" : "rgba(0,0,0,0.095)"}` : undefined, pointerEvents: "none" }} />;
};

/**
 * Content that runs under a toolbar: drawn as it is, and in the bar's strip once more, blurred, as the frosted bar shows
 * it. The children are drawn twice, so give it only what reaches into the strip (`strip`) if the rest is long.
 */
export const UnderToolbar: React.FC<{ children: React.ReactNode; strip?: React.ReactNode; height?: number; bg?: string; blur?: number }> = ({ children, strip, height = TOOLBAR, bg, blur = 11 }) => {
  const pal = usePal();
  return (
    <>
      {children}
      <div style={{ position: "absolute", left: 0, right: 0, top: 0, height, overflow: "hidden", background: bg ?? pal.bg }}>
        <div style={{ position: "absolute", left: 0, right: 0, top: 0, bottom: -60, filter: `blur(${blur}px)` }}>{strip ?? children}</div>
      </div>
    </>
  );
};

/** True round an app whose toolbar the scene draws itself: `Toolbar` leaves everything out there. (It has no ground, so two of them would show through each other.) */
export const NoToolbar = React.createContext(false);

/** The unified toolbar: window controls, an optional title, and buttons on each side, on its ground (`ToolbarGround`). */
export const Toolbar: React.FC<{
  focused: boolean;
  title?: React.ReactNode;
  subtitle?: React.ReactNode;
  /** Where the toolbar's own content starts (after a sidebar, or after the controls). */
  from?: number;
  left?: React.ReactNode;
  right?: React.ReactNode;
  height?: number;
  /** Draw the window controls (off when a sidebar draws them). */
  controls?: boolean;
  /** The ground's colour (the window's, if left out). "none": no ground (the app or the scene draws its own). */
  bg?: string;
  /** Nothing of the content comes through the ground. */
  solid?: boolean;
  /** The line under it. */
  line?: boolean;
}> = ({ focused, title, subtitle, from = 92, left, right, height = TOOLBAR, controls = true, bg, solid, line }) => {
  const pal = usePal();
  if (React.useContext(NoToolbar)) return null;
  return (
    <div style={{ position: "absolute", left: 0, right: 0, top: 0, height, zIndex: 3 }}>
      {bg !== "none" && <ToolbarGround height={height} bg={bg} solid={solid} line={line} />}
      {controls && <TrafficLights focused={focused} cy={height / 2} />}
      <div style={{ position: "absolute", left: from, right: 10, top: 0, height, display: "flex", alignItems: "center", gap: CAPSULE_GAP, opacity: focused ? 1 : QUIET }}>
        {left}
        {title !== undefined && (
          <div style={{ minWidth: 0, display: "flex", flexDirection: "column", justifyContent: "center", marginLeft: 8 }}>
            <div style={{ fontSize: 14.5, fontWeight: 700, color: pal.text, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis", letterSpacing: "-0.01em" }}>{title}</div>
            {subtitle && <div style={{ fontSize: 11.5, color: secondLine(pal, focused), whiteSpace: "nowrap", marginTop: 0.5 }}>{subtitle}</div>}
          </div>
        )}
        <div style={{ flex: 1 }} />
        {right}
      </div>
    </div>
  );
};

// ---------------------------------------------------------------- sidebar

/** The sidebar's ground and the line at its right: fills its positioned parent. */
export const SidebarGround: React.FC<{ x?: number }> = ({ x = 0 }) => {
  const pal = usePal();
  return (
    <>
      <DeskGlass x={x} />
      <div style={{ position: "absolute", right: 0, top: 0, bottom: 0, width: 1, background: pal.dark ? "rgba(0,0,0,0.5)" : "rgba(14,24,48,0.115)" }} />
    </>
  );
};

/**
 * The sidebar: from the window's top edge to its bottom, `w` wide, the window's controls at its top and at the right of that row, if the window
 * has them, one or two round buttons (`buttons`). Its rows start under the toolbar's height.
 */
export const Sidebar: React.FC<{ w: number; focused: boolean; children: React.ReactNode; buttons?: React.ReactNode }> = ({ w, focused, children, buttons }) => (
  <div style={{ position: "absolute", left: 0, top: 0, bottom: 0, width: w, zIndex: 4, overflow: "hidden" }}>
    <SidebarGround />
    <TrafficLights focused={focused} cy={TOOLBAR / 2} />
    {buttons && <div style={{ position: "absolute", right: 7, top: 0, height: TOOLBAR, display: "flex", alignItems: "center", gap: 7, opacity: focused ? 1 : QUIET }}>{buttons}</div>}
    <div style={{ position: "absolute", left: 0, right: 0, top: TOOLBAR, bottom: 0 }}>{children}</div>
  </div>
);

/** A row of a sidebar: its height, how far in it begins, and the look of the chosen one. */
export const SIDE_ROW = 32;
const rowBox = (pal: Pal, on: boolean, indent: number): React.CSSProperties => ({ height: SIDE_ROW, margin: "0 10px", padding: `0 9px 0 ${6 + indent}px`, borderRadius: 8.5, boxSizing: "border-box", display: "flex", alignItems: "center", gap: 7, background: on ? (pal.dark ? "rgba(255,255,255,0.13)" : "rgba(22,28,44,0.105)") : undefined, fontSize: 13, color: pal.text, whiteSpace: "nowrap" });

/** A row in a sidebar: optional glyph (or `icon`, drawn by the app), label, optional count or `end`; `on` marks the selection. */
export const SideRow: React.FC<{ label: string; glyph?: GlyphName; icon?: React.ReactNode; count?: string | number; end?: React.ReactNode; on?: boolean; color?: string; indent?: number }> = ({ label, glyph, icon, count, end, on = false, color, indent = 0 }) => {
  const pal = usePal();
  return (
    <div style={rowBox(pal, on, indent)}>
      {glyph && <Glyph name={glyph} size={17} color={color ?? pal.accent} weight={1.4} />}
      {icon}
      <span style={{ flex: 1, overflow: "hidden", textOverflow: "ellipsis", fontWeight: on ? 640 : 450 }}>{label}</span>
      {count !== undefined && <span style={{ fontSize: 12.5, color: pal.dark ? pal.text2 : "rgba(0,0,0,0.46)", fontVariantNumeric: "tabular-nums" }}>{count}</span>}
      {end}
    </div>
  );
};

/** A heading in a sidebar: small, grey, at the foot of a row of its own. */
export const SideHeading: React.FC<{ children: React.ReactNode; h?: number }> = ({ children, h = 31 }) => {
  const pal = usePal();
  return <div style={{ height: h, boxSizing: "border-box", padding: "0 16px 5px", display: "flex", alignItems: "flex-end", fontSize: 11.5, lineHeight: "14px", fontWeight: 620, color: pal.dark ? pal.text3 : "rgba(0,0,0,0.46)", whiteSpace: "nowrap" }}>{children}</div>;
};

/** A search field, as in toolbars (`h` 36) and sidebars (28, the default 30 between them). */
export const SearchField: React.FC<{ w?: number | string; text?: string; placeholder?: string; h?: number }> = ({ w = 180, text, placeholder = "Search", h = 30 }) => {
  const pal = usePal();
  return (
    <div style={{ width: w, height: h, borderRadius: h / 2, display: "flex", alignItems: "center", gap: 6, padding: "0 10px", fontSize: 13, color: text ? pal.text : pal.text2, flexShrink: 0, whiteSpace: "nowrap", overflow: "hidden", ...glass(pal) }}>
      <Glyph name="search" size={14} color={pal.text} weight={1.5} />
      {text ?? placeholder}
    </div>
  );
};

// ---------------------------------------------------------------- menus and popovers

/** A glass sheet over a window: a popover, a menu's ground. */
export const Popover: React.FC<{ children: React.ReactNode; style?: React.CSSProperties }> = ({ children, style }) => {
  const pal = usePal();
  return <div style={{ position: "absolute", borderRadius: 14, padding: 5, color: pal.text, ...glass(pal, "panel"), ...style }}>{children}</div>;
};

export type MenuItem = { label: string; glyph?: GlyphName; keys?: string; on?: boolean; off?: boolean } | "line";

/** A menu: rows of 26 pt, the chosen one on the accent colour. */
export const Menu: React.FC<{ items: MenuItem[]; w?: number; style?: React.CSSProperties }> = ({ items, w = 200, style }) => {
  const pal = usePal();
  return (
    <Popover style={{ width: w, fontSize: 13, ...style }}>
      {items.map((m, i) =>
        m === "line" ? (
          <div key={i} style={{ height: 1, margin: "5px 11px", background: pal.sep }} />
        ) : (
          <div key={i} style={{ height: 26, borderRadius: 9, padding: "0 11px", display: "flex", alignItems: "center", gap: 8, whiteSpace: "nowrap", background: m.on ? pal.accent : undefined, color: m.on ? "#FFFFFF" : m.off ? pal.text3 : pal.text }}>
            {m.glyph && <Glyph name={m.glyph} size={14} />}
            <span style={{ flex: 1 }}>{m.label}</span>
            {m.keys && <span style={{ opacity: 0.55 }}>{m.keys}</span>}
          </div>
        ),
      )}
    </Popover>
  );
};

// ---------------------------------------------------------------- glyphs

export type GlyphName =
  | "chevronLeft"
  | "chevronRight"
  | "chevronDown"
  | "sidebar"
  | "search"
  | "plus"
  | "share"
  | "compose"
  | "trash"
  | "archive"
  | "reply"
  | "flag"
  | "tray"
  | "paperplane"
  | "doc"
  | "folder"
  | "zoomIn"
  | "zoomOut"
  | "pen"
  | "list"
  | "grid"
  | "checklist"
  | "table"
  | "textformat"
  | "lock"
  | "reload"
  | "play"
  | "pause"
  | "back"
  | "forward"
  | "shuffle"
  | "repeat"
  | "heart"
  | "location"
  | "car"
  | "walk"
  | "clock"
  | "person"
  | "bubble"
  | "hash"
  | "bell"
  | "calendar"
  | "photo"
  | "star"
  | "gear"
  | "hammer"
  | "branch"
  | "info"
  | "ellipsis"
  | "attachment"
  | "stack"
  | "map"
  | "video"
  | "capture"
  | "face"
  | "saved"
  | "updown"
  | "aspect"
  | "filter"
  | "folderPlus"
  | "markup";

/** Plain line glyphs, drawn on a 16-point grid. */
export const Glyph: React.FC<{ name: GlyphName; size?: number; color?: string; weight?: number; style?: React.CSSProperties }> = ({ name, size = 16, color = "currentColor", weight = 1.4, style }) => {
  const s = { fill: "none", stroke: color, strokeWidth: weight, strokeLinecap: "round" as const, strokeLinejoin: "round" as const };
  const f = { fill: color };
  const g: Record<GlyphName, React.ReactNode> = {
    chevronLeft: <path d="M10 3L5 8l5 5" {...s} strokeWidth={weight * 1.25} />,
    chevronRight: <path d="M6 3l5 5-5 5" {...s} strokeWidth={weight * 1.25} />,
    chevronDown: <path d="M3.5 6l4.5 4.5L12.5 6" {...s} />,
    sidebar: (
      <g {...s}>
        <rect x="1.5" y="2.5" width="13" height="11" rx="2.5" />
        <path d="M6 2.5v11" />
      </g>
    ),
    search: (
      <g {...s}>
        <circle cx="7" cy="7" r="4.6" />
        <path d="M10.4 10.4L14 14" />
      </g>
    ),
    plus: <path d="M8 2.5v11M2.5 8h11" {...s} />,
    share: (
      <g {...s}>
        <path d="M5.5 6H4.2A1.2 1.2 0 0 0 3 7.2v6.1a1.2 1.2 0 0 0 1.2 1.2h7.6a1.2 1.2 0 0 0 1.2-1.2V7.2A1.2 1.2 0 0 0 11.8 6h-1.3" />
        <path d="M8 1.5v8.5M5.5 4L8 1.5 10.5 4" />
      </g>
    ),
    compose: (
      <g {...s}>
        <path d="M13 9v3.8a1.2 1.2 0 0 1-1.2 1.2H3.2A1.2 1.2 0 0 1 2 12.8V4.2A1.2 1.2 0 0 1 3.2 3H7" />
        <path d="M12.3 1.8l1.9 1.9-6.4 6.4-2.5.6.6-2.5z" />
      </g>
    ),
    trash: (
      <g {...s}>
        <path d="M2.5 4h11M6 4V2.5h4V4M4 4l.7 9.3a1.2 1.2 0 0 0 1.2 1.1h4.2a1.2 1.2 0 0 0 1.2-1.1L12 4" />
      </g>
    ),
    archive: (
      <g {...s}>
        <rect x="1.8" y="2.5" width="12.4" height="3.2" rx="1" />
        <path d="M2.8 5.7v7a1.2 1.2 0 0 0 1.2 1.2h8a1.2 1.2 0 0 0 1.2-1.2v-7M6.3 8.5h3.4" />
      </g>
    ),
    reply: <path d="M6.5 3.5L2.5 7.5l4 4M2.5 7.5h6.8a4.2 4.2 0 0 1 4.2 4.2v.8" {...s} />,
    flag: <path d="M3.5 14.5V2.2M3.5 2.8c3-1.6 5.6 1.6 9 0v6.4c-3.4 1.6-6-1.6-9 0" {...s} />,
    tray: (
      <g {...s}>
        <path d="M1.8 9.2l1.9-5.6A1.2 1.2 0 0 1 4.8 2.8h6.4a1.2 1.2 0 0 1 1.1.8l1.9 5.6v3.6a1.2 1.2 0 0 1-1.2 1.2H3a1.2 1.2 0 0 1-1.2-1.2z" />
        <path d="M1.8 9.2h3.6l.9 1.8h3.4l.9-1.8h3.6" />
      </g>
    ),
    paperplane: <path d="M14.2 1.8L1.8 7.2l5 1.9 1.9 5 5.5-12.3zM6.8 9.1l7.4-7.3" {...s} />,
    doc: (
      <g {...s}>
        <path d="M9.5 1.8H4.2A1.2 1.2 0 0 0 3 3v10a1.2 1.2 0 0 0 1.2 1.2h7.6A1.2 1.2 0 0 0 13 13V5.3z" />
        <path d="M9.5 1.8v3.5H13" />
      </g>
    ),
    folder: <path d="M1.8 4.2A1.2 1.2 0 0 1 3 3h3.4l1.5 1.6h5.1a1.2 1.2 0 0 1 1.2 1.2v6.9a1.2 1.2 0 0 1-1.2 1.2H3a1.2 1.2 0 0 1-1.2-1.2z" {...s} />,
    zoomIn: (
      <g {...s}>
        <circle cx="7" cy="7" r="4.6" />
        <path d="M10.4 10.4L14 14M7 5v4M5 7h4" />
      </g>
    ),
    zoomOut: (
      <g {...s}>
        <circle cx="7" cy="7" r="4.6" />
        <path d="M10.4 10.4L14 14M5 7h4" />
      </g>
    ),
    pen: <path d="M10.8 2.2l3 3-8.4 8.4-3.7.7.7-3.7zM9.2 3.8l3 3" {...s} />,
    list: <path d="M5.5 4h8M5.5 8h8M5.5 12h8M2.5 4h.1M2.5 8h.1M2.5 12h.1" {...s} strokeWidth={weight * 1.2} />,
    grid: (
      <g {...s}>
        <rect x="2" y="2" width="5" height="5" rx="1.2" />
        <rect x="9" y="2" width="5" height="5" rx="1.2" />
        <rect x="2" y="9" width="5" height="5" rx="1.2" />
        <rect x="9" y="9" width="5" height="5" rx="1.2" />
      </g>
    ),
    checklist: (
      <g {...s}>
        <path d="M2.2 4.2l1.3 1.3 2.4-2.6M2.2 10.7l1.3 1.3 2.4-2.6M8.2 4.5h5.6M8.2 11h5.6" />
      </g>
    ),
    table: (
      <g {...s}>
        <rect x="1.8" y="2.5" width="12.4" height="11" rx="1.6" />
        <path d="M1.8 6.2h12.4M1.8 9.8h12.4M6.2 6.2v7.3" />
      </g>
    ),
    textformat: <path d="M2 13l3.4-9.5L8.8 13M3.2 10h4.4M10.5 8.6c.5-.7 1.2-1 2-1 1.2 0 1.9.7 1.9 1.9V13M14.4 10.6c-2.8 0-4.1.5-4.1 1.4 0 .7.5 1.1 1.4 1.1 1.4 0 2.7-.9 2.7-2.5" {...s} />,
    lock: (
      <g {...s}>
        <rect x="3.5" y="7" width="9" height="7" rx="1.6" />
        <path d="M5.5 7V5a2.5 2.5 0 0 1 5 0v2" />
      </g>
    ),
    reload: <path d="M13 8a5 5 0 1 1-1.5-3.6M13 2.5v2.8h-2.8" {...s} />,
    play: <path d="M4.5 2.5v11l9-5.5z" {...f} />,
    pause: (
      <g {...f}>
        <rect x="4" y="2.5" width="2.8" height="11" rx="0.8" />
        <rect x="9.2" y="2.5" width="2.8" height="11" rx="0.8" />
      </g>
    ),
    back: <path d="M7.5 3.5v9L1.5 8zM14.5 3.5v9L8.5 8z" {...f} />,
    forward: <path d="M8.5 3.5v9l6-4.5zM1.5 3.5v9l6-4.5z" {...f} />,
    shuffle: <path d="M1.8 4.5h2.4c3.5 0 4.6 7 8 7h2M1.8 11.5h2.4c1.2 0 2.1-.8 2.9-2M9 6.4c.9-1.1 1.9-1.9 3.2-1.9h2M12.5 2.8l1.7 1.7-1.7 1.7M12.5 9.8l1.7 1.7-1.7 1.7" {...s} />,
    repeat: <path d="M2.5 7.5V6.6A2.1 2.1 0 0 1 4.6 4.5h9M11.6 2.5l2 2-2 2M13.5 8.5v.9a2.1 2.1 0 0 1-2.1 2.1h-9M4.4 13.5l-2-2 2-2" {...s} />,
    heart: <path d="M8 13.6C3.4 10.4 1.8 8.1 1.8 5.7 1.8 3.8 3.3 2.4 5 2.4c1.3 0 2.3.7 3 1.8.7-1.1 1.7-1.8 3-1.8 1.7 0 3.2 1.4 3.2 3.3 0 2.4-1.6 4.7-6.2 7.9z" {...s} />,
    location: <path d="M14 2L2 7l5.3 1.7L9 14z" {...s} />,
    car: (
      <g {...s}>
        <path d="M2.5 10V8l1.4-3.6A1.2 1.2 0 0 1 5 3.6h6a1.2 1.2 0 0 1 1.1.8L13.5 8v2a.9.9 0 0 1-.9.9H3.4a.9.9 0 0 1-.9-.9zM2.5 8h11M4.5 11v1.6M11.5 11v1.6" />
      </g>
    ),
    walk: <path d="M8.6 2.6h.1M7.6 5.2l-2 2.6 1.4 1.6M7.6 5.2l1.8 1.6 2 .8M7.6 5.2l-.4 4.6-1.8 4M7.2 9.8l2.2 1.4.8 2.8" {...s} />,
    clock: (
      <g {...s}>
        <circle cx="8" cy="8" r="6" />
        <path d="M8 4.5V8l2.4 1.6" />
      </g>
    ),
    person: (
      <g {...s}>
        <circle cx="8" cy="5.2" r="2.7" />
        <path d="M2.8 14c.4-2.8 2.6-4.4 5.2-4.4s4.8 1.6 5.2 4.4" />
      </g>
    ),
    bubble: <path d="M8 2.5c3.4 0 6 2.2 6 4.9s-2.6 4.9-6 4.9c-.7 0-1.4-.1-2-.3L3 13.4l.7-2.5C2.6 10 2 8.8 2 7.4 2 4.7 4.6 2.5 8 2.5z" {...s} />,
    hash: <path d="M6.2 2.2l-1.4 11.6M11.2 2.2L9.8 13.8M2.6 5.8h11.2M2.2 10.2h11.2" {...s} />,
    bell: <path d="M4 11.5V7.3a4 4 0 0 1 8 0v4.2l1.3 1.3H2.7zM6.6 14.2a1.5 1.5 0 0 0 2.8 0" {...s} />,
    calendar: (
      <g {...s}>
        <rect x="2" y="3" width="12" height="11" rx="2" />
        <path d="M2 6.5h12M5.2 1.8v2.4M10.8 1.8v2.4" />
      </g>
    ),
    photo: (
      <g {...s}>
        <rect x="1.8" y="3" width="12.4" height="10" rx="1.8" />
        <circle cx="5.6" cy="6.4" r="1.1" />
        <path d="M2.4 12l3.6-3.4 2.4 2.2 2.4-2.6 3.4 3.4" />
      </g>
    ),
    star: <path d="M8 2.2l1.8 3.7 4 .6-2.9 2.8.7 4L8 11.4l-3.6 1.9.7-4L2.2 6.5l4-.6z" {...s} />,
    gear: (
      <g {...s}>
        <circle cx="8" cy="8" r="2.2" />
        <path d="M8 1.8v1.6M8 12.6v1.6M14.2 8h-1.6M3.4 8H1.8M12.4 3.6l-1.1 1.1M4.7 11.3l-1.1 1.1M12.4 12.4l-1.1-1.1M4.7 4.7L3.6 3.6" />
      </g>
    ),
    hammer: <path d="M9.6 5.4l-7.2 7.2 1 1 7.2-7.2M7.4 3.2l2-1.4 4.6 4.6-1.4 2L11 6.8 9.6 5.4z" {...s} />,
    branch: (
      <g {...s}>
        <circle cx="4.5" cy="3.5" r="1.6" />
        <circle cx="4.5" cy="12.5" r="1.6" />
        <circle cx="11.5" cy="5.5" r="1.6" />
        <path d="M4.5 5.1v5.8M11.5 7.1c0 2.6-2.5 3-5.6 4" />
      </g>
    ),
    info: (
      <g {...s}>
        <circle cx="8" cy="8" r="6" />
        <path d="M8 7.2v4M8 4.9h.01" strokeWidth={weight * 1.3} />
      </g>
    ),
    ellipsis: (
      <g {...f}>
        <circle cx="3.5" cy="8" r="1.3" />
        <circle cx="8" cy="8" r="1.3" />
        <circle cx="12.5" cy="8" r="1.3" />
      </g>
    ),
    stack: (
      <g {...s}>
        <rect x="1.8" y="5.4" width="12.4" height="9" rx="2" />
        <path d="M3.2 3.3h9.6M4.7 1.3h6.6" />
      </g>
    ),
    map: <path d="M1.8 4l4.1-1.7 4.2 1.7 4.1-1.7V12l-4.1 1.7L5.9 12l-4.1 1.7zM5.9 2.3V12M10.1 4v9.7" {...s} />,
    video: (
      <g {...s}>
        <rect x="1" y="3.6" width="9.8" height="8.8" rx="2.2" />
        <path d="M10.8 7l3.4-2.3a.4.4 0 0 1 .6.3v6a.4.4 0 0 1-.6.3L10.8 9" />
      </g>
    ),
    capture: (
      <g {...s}>
        <path d="M1.8 5V3.4a1.6 1.6 0 0 1 1.6-1.6H5M11 1.8h1.6a1.6 1.6 0 0 1 1.6 1.6V5M14.2 11v1.6a1.6 1.6 0 0 1-1.6 1.6H11M5 14.2H3.4a1.6 1.6 0 0 1-1.6-1.6V11" />
        <rect x="4.2" y="5.6" width="7.6" height="5.4" rx="1.3" />
        <circle cx="8" cy="8.3" r="1.1" />
      </g>
    ),
    face: (
      <g {...s}>
        <circle cx="8" cy="8" r="6.2" />
        <circle cx="8" cy="6.5" r="2" />
        <path d="M4.2 12.7c.6-1.8 2-2.7 3.8-2.7s3.2.9 3.8 2.7" />
      </g>
    ),
    saved: (
      <g {...s}>
        <path d="M5 5.6H4a1.6 1.6 0 0 0-1.6 1.6v5a1.6 1.6 0 0 0 1.6 1.6h3.2M11 5.6h1a1.6 1.6 0 0 1 1.6 1.6M8 1.6v7M5.8 6.5L8 8.7l2.2-2.2" />
        <circle cx="11.7" cy="11.9" r="2.7" />
        <path d="M11.7 10.6v1.4l.9.5" />
      </g>
    ),
    updown: <path d="M4.6 6L8 2.6 11.4 6M4.6 10L8 13.4l3.4-3.4" {...s} />,
    aspect: (
      <g {...s}>
        <rect x="2.4" y="4.4" width="11.2" height="7.2" rx="1.8" />
        <path d="M6.6 1.9L8 .7l1.4 1.2M6.6 14.1L8 15.3l1.4-1.2" />
      </g>
    ),
    filter: <path d="M1.8 4.6h12.4M4 8h8M6 11.4h4" {...s} />,
    folderPlus: (
      <g {...s}>
        <path d="M9.2 4.6H7.9L6.4 3H3a1.2 1.2 0 0 0-1.2 1.2v8.5a1.2 1.2 0 0 0 1.2 1.2h10a1.2 1.2 0 0 0 1.2-1.2V8.6M1.8 7h7.4" />
        <path d="M12.6 1.6v5M10.1 4.1h5" />
      </g>
    ),
    markup: (
      <g {...s}>
        <circle cx="8" cy="8" r="6.2" />
        <path d="M6 13.4l2-8 2 8M7.2 9.8h1.6" />
      </g>
    ),
    attachment: <path d="M12.6 7.6l-4.9 4.9a3 3 0 0 1-4.2-4.2l5.4-5.4a2 2 0 0 1 2.8 2.8L6.5 10a1 1 0 0 1-1.4-1.4l4.4-4.4" {...s} />,
  };
  return (
    <svg width={size} height={size} viewBox="0 0 16 16" style={{ display: "block", flexShrink: 0, overflow: "visible", ...style }}>
      {g[name]}
    </svg>
  );
};

/** A round avatar with initials in a flat colour. */
export const Avatar: React.FC<{ name: string; color: string; size?: number }> = ({ name, color, size = 28 }) => (
  <div style={{ width: size, height: size, borderRadius: size / 2, background: color, color: "#FFFFFF", fontSize: size * 0.4, fontWeight: 600, display: "flex", alignItems: "center", justifyContent: "center", flexShrink: 0, letterSpacing: "0.01em" }}>
    {name
      .split(" ")
      .map((p) => p[0])
      .join("")
      .slice(0, 2)}
  </div>
);
