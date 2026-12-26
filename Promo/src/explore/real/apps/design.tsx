import React from "react";
import type { AppProps } from "../RealWindow";
import { Avatar, Glass, glass, GlassButton, GlassDivider, Glyph, secondLine, Sidebar, SideHeading, Toolbar, TOOLBAR, usePal } from "../mac";
import { useSnap } from "../look";

// A design tool with an album poster on its canvas. The canvas fills the whole window; the layers panel,
// the tools, the inspector and the zoom are glass floating over it. (The poster's other formats once ran under that
// glass: a cut-off second poster and a blue inspector.) The poster is scaled to fit with its title selected,
// and the inspector shows that title's real geometry and type. The poster is laid out in points and every number in the inspector is the
// one it is drawn with.

const SERIF = 'Charter, "Iowan Old Style", Georgia, serif';

/** The artboard, in points. */
const AW = 420;
const AH = 594;

const VERMILION = "#D4472C";
const CREAM = "#F0E8D6";
const PAPER = "#EFE8DA";
const ULTRA = "#2D4FB8";
const INK = "#161414";

/** The selected layer: the title, in artboard points. */
const SEL = { x: 30, y: 70, w: 262, h: 258 };
const TITLE_SIZE = 92;
const TITLE_LINE = 86;

export const DesignApp: React.FC<AppProps> = ({ w, h, focused }) => {
  const pal = usePal();
  const snap = useSnap();
  const layers = w >= 760;
  const sideW = layers ? 224 : 0;
  const inspW = w >= 760 ? 240 : w >= 560 ? 224 : 196;
  const canvasL = sideW;
  const canvasW = w - sideW - inspW;
  const canvasH = h - TOOLBAR;
  const k = Math.min((canvasW - 64) / AW, (canvasH - 76) / AH);
  const zoom = Math.round(k * 100);
  const ax = snap((canvasW - AW * k) / 2);
  const ay = snap(Math.max(34, (canvasH - AH * k) / 2 + 6));
  const canvasBg = pal.dark ? "#18181A" : "#E6E6E8";

  // The selection, in screen space so its edge and handles stay one pixel and seven pixels.
  const px = canvasL + ax;
  const py = TOOLBAR + ay;
  const sx = px + SEL.x * k;
  const sy = py + SEL.y * k;
  const sw = SEL.w * k;
  const sh = SEL.h * k;
  const tools = canvasW + inspW > 520 ? TOOLS : TOOLS.slice(0, 4);
  const label = (text: string, x: number, y: number) => <div style={{ position: "absolute", left: x, top: y - 17, fontSize: 11, color: focused ? pal.link : pal.text2, whiteSpace: "nowrap" }}>{text}</div>;
  // The inspector's box.
  const insp = { x: w - inspW, y: TOOLBAR, w: inspW };

  return (
    <>
      {/* 1. The canvas, from edge to edge. */}
      <div style={{ position: "absolute", inset: 0, background: canvasBg, overflow: "hidden" }}>
        {label("Poster · A2", px, py)}
        <div style={{ position: "absolute", left: px, top: py, width: AW, height: AH, scale: String(k), transformOrigin: "0 0", boxShadow: "0 0 0 0.5px rgba(0,0,0,0.12), 0 2px 10px rgba(0,0,0,0.12)" }}>
          <Poster />
        </div>
        {/* Selection */}
        <div style={{ position: "absolute", left: sx, top: sy, width: sw, height: sh, boxShadow: `inset 0 0 0 1px ${pal.accent}` }} />
        {[0, 0.5, 1].flatMap((fx) =>
          [0, 0.5, 1]
            .filter((fy) => fx !== 0.5 || fy !== 0.5)
            .map((fy) => <div key={`${fx}-${fy}`} style={{ position: "absolute", left: sx + fx * sw - 3.5, top: sy + fy * sh - 3.5, width: 7, height: 7, background: "#FFFFFF", boxShadow: `inset 0 0 0 1px ${pal.accent}` }} />),
        )}
        <div style={{ position: "absolute", left: sx + sw / 2, top: sy + sh + 8, translate: "-50% 0", padding: "2px 5px", borderRadius: 4, background: pal.accent, color: "#FFFFFF", fontSize: 10.5, fontWeight: 600, whiteSpace: "nowrap", fontVariantNumeric: "tabular-nums" }}>
          {SEL.w} × {SEL.h}
        </div>
      </div>
      {/* 2. What lies over it. */}
      <Pane x={insp.x} y={insp.y} w={insp.w}>
        <Inspector wide={inspW >= 224} />
      </Pane>
      <div style={{ position: "absolute", left: sideW + 12, bottom: 12, zIndex: 3 }}>
        <Glass pad={12} style={{ gap: 12, fontSize: 13, fontWeight: 550, color: pal.text, fontVariantNumeric: "tabular-nums" }}>
          <svg width={14} height={14} viewBox="0 0 16 16">
            <path d="M2.5 8h11" stroke={pal.text} strokeWidth={1.6} strokeLinecap="round" />
          </svg>
          <GlassDivider />
          {zoom}%
          <GlassDivider />
          <Glyph name="plus" size={14} color={pal.text} weight={1.6} />
        </Glass>
      </div>
      {layers && (
        <Sidebar w={sideW} focused={focused} buttons={<GlassButton glyph="sidebar" />}>
          <LayersPanel focused={focused} />
        </Sidebar>
      )}
      <Toolbar
        focused={focused}
        controls={!layers}
        from={layers ? sideW + 14 : 92}
        solid
        left={
          <div style={{ display: "flex", flexDirection: "column", justifyContent: "center", margin: "0 4px 0 6px", whiteSpace: "nowrap" }}>
            <div style={{ display: "flex", alignItems: "center", gap: 4, fontSize: 14.5, fontWeight: 700, color: pal.text, letterSpacing: "-0.01em" }}>
              Poster
              <Glyph name="chevronDown" size={11} color={pal.text2} />
            </div>
            <div style={{ fontSize: 11, color: secondLine(pal, focused), marginTop: 1 }}>Drafts</div>
          </div>
        }
        right={
          <>
            <Glass pad={4} style={{ gap: 2 }}>
              {tools.map((tool, i) => (
                <div key={i} style={{ width: 28, height: 28, borderRadius: 14, display: "flex", alignItems: "center", justifyContent: "center", ...(i === 0 ? glass(pal, "control", pal.accent) : {}) }}>
                  {tool(i === 0 ? "#FFFFFF" : pal.text)}
                </div>
              ))}
            </Glass>
            {w > 700 && (
              <div style={{ display: "flex", marginLeft: 6 }}>
                <Avatar name="June Okafor" color="#C2683A" size={24} />
                <div style={{ marginLeft: -6, borderRadius: 13, boxShadow: `0 0 0 2px ${pal.bg}` }}>
                  <Avatar name="Sam Keller" color="#4E7D5B" size={24} />
                </div>
              </div>
            )}
            <Glass tint pad={16} style={{ color: "#FFFFFF", fontSize: 13.5, fontWeight: 600 }}>
              Share
            </Glass>
          </>
        }
      />
    </>
  );
};

/** The inspector: a pale column at the window's right edge, under the toolbar's line. */
const Pane: React.FC<{ x: number; y: number; w: number; children: React.ReactNode }> = ({ x, y, w, children }) => {
  const pal = usePal();
  return <div style={{ position: "absolute", left: x, top: y, bottom: 0, width: w, zIndex: 2, overflow: "hidden", background: pal.dark ? pal.sidebar : "#F8F8FA", boxShadow: `inset 1px 0 0 ${pal.dark ? "rgba(0,0,0,0.5)" : "rgba(14,24,48,0.115)"}` }}>{children}</div>;
};

// ---------------------------------------------------------------- the poster

const Poster: React.FC = () => (
  <div style={{ position: "absolute", inset: 0, background: PAPER, overflow: "hidden", color: INK }}>
    <div style={{ position: "absolute", left: 0, top: 0, width: AW, height: 370, background: VERMILION }} />
    <div style={{ position: "absolute", left: 358 - 54, top: 370 - 54, width: 108, height: 108, borderRadius: 54, background: ULTRA }} />
    <div style={{ position: "absolute", left: 32, top: 30, fontSize: 12.5, fontWeight: 650, letterSpacing: "0.14em", color: CREAM }}>PALE ORCHARD</div>
    <div style={{ position: "absolute", right: 30, top: 30, fontSize: 12.5, fontWeight: 650, letterSpacing: "0.14em", color: CREAM }}>NEW ALBUM</div>
    <div style={{ position: "absolute", left: SEL.x, top: SEL.y, width: SEL.w, height: SEL.h, fontFamily: SERIF, fontWeight: 700, fontSize: TITLE_SIZE, lineHeight: `${TITLE_LINE}px`, letterSpacing: "-0.025em", color: CREAM, whiteSpace: "nowrap" }}>
      Low
      <br />
      Tide
      <br />
      Hours
    </div>
    <div style={{ position: "absolute", left: 32, top: 398, fontFamily: SERIF, fontStyle: "italic", fontSize: 27, color: INK }}>The new album</div>
    <div style={{ position: "absolute", left: 32, top: 452, right: 32, fontSize: 15, lineHeight: "21px" }}>
      <div style={{ fontWeight: 700 }}>Out now on vinyl, CD and streaming</div>
      <div>Released Friday 6 November 2026</div>
      <div>Includes Harbour Lights and Paper Boats</div>
    </div>
    <div style={{ position: "absolute", left: 32, right: 32, bottom: 26, display: "flex", justifyContent: "space-between", fontSize: 11, fontWeight: 600, letterSpacing: "0.06em" }}>
      <span>OUT NOW</span>
      <span>SMALL HOURS RECORDS</span>
    </div>
  </div>
);

// ---------------------------------------------------------------- layers

const LAYERS: [string, "text" | "ellipse" | "rect", boolean?][] = [
  ["Title", "text", true],
  ["Band name", "text"],
  ["Label", "text"],
  ["Subtitle", "text"],
  ["Release details", "text"],
  ["Footer", "text"],
  ["Dot", "ellipse"],
  ["Upper field", "rect"],
  ["Background", "rect"],
];

const LayersPanel: React.FC<{ focused: boolean }> = ({ focused }) => {
  return (
    <div style={{ paddingTop: 2 }}>
      <SideHeading>Pages</SideHeading>
      <LayerRow label="Print" depth={0} on="soft" />
      <LayerRow label="Social" depth={0} />
            <SideHeading>Layers</SideHeading>
      <LayerRow label="Poster · A2" depth={0} icon="frame" open bold />
      {LAYERS.map(([label, icon, on]) => (
        <LayerRow key={label} label={label} depth={1} icon={icon} on={on ? (focused ? "accent" : "soft") : undefined} />
      ))}
      <LayerRow label="Poster · Square" depth={0} icon="frame" />
      <LayerRow label="Poster · Story" depth={0} icon="frame" />
    </div>
  );
};

const LayerRow: React.FC<{ label: string; depth: number; icon?: "frame" | "text" | "ellipse" | "rect"; on?: "accent" | "soft"; open?: boolean; bold?: boolean }> = ({ label, depth, icon, on, open, bold }) => {
  const pal = usePal();
  const fg = on === "accent" ? "#FFFFFF" : pal.text;
  const ic = on === "accent" ? "#FFFFFF" : pal.text2;
  return (
    <div style={{ height: 28, margin: "0 10px", padding: `0 8px 0 ${6 + depth * 16}px`, borderRadius: 7.5, display: "flex", alignItems: "center", gap: 6, background: on === "accent" ? pal.accent : on === "soft" ? pal.selSoft : undefined, fontSize: 12.5, color: fg, whiteSpace: "nowrap" }}>
      {icon === "frame" && <Glyph name={open ? "chevronDown" : "chevronRight"} size={9} color={pal.text3} style={{ marginLeft: -2 }} />}
      {icon && <LayerIcon kind={icon} color={ic} />}
      <span style={{ overflow: "hidden", textOverflow: "ellipsis", fontWeight: bold ? 600 : 430 }}>{label}</span>
    </div>
  );
};

const LayerIcon: React.FC<{ kind: "frame" | "text" | "ellipse" | "rect"; color: string }> = ({ kind, color }) => {
  const s = { fill: "none", stroke: color, strokeWidth: 1.3, strokeLinecap: "round" as const };
  return (
    <svg width={13} height={13} viewBox="0 0 16 16" style={{ display: "block", flexShrink: 0 }}>
      {kind === "frame" && <path d="M5 1.5v13M11 1.5v13M1.5 5h13M1.5 11h13" {...s} />}
      {kind === "text" && <path d="M3 3.5h10M8 3.5v10" {...s} strokeWidth={1.6} />}
      {kind === "ellipse" && <circle cx={8} cy={8} r={5.5} {...s} />}
      {kind === "rect" && <rect x={2.5} y={3} width={11} height={10} rx={0.8} {...s} />}
    </svg>
  );
};

// ---------------------------------------------------------------- tools

const tl = (color: string) => ({ fill: "none", stroke: color, strokeWidth: 1.4, strokeLinecap: "round" as const, strokeLinejoin: "round" as const });
const ToolSvg: React.FC<{ children: React.ReactNode }> = ({ children }) => (
  <svg width={15} height={15} viewBox="0 0 16 16" style={{ display: "block", overflow: "visible" }}>
    {children}
  </svg>
);

const TOOLS: ((c: string) => React.ReactNode)[] = [
  (c) => (
    <ToolSvg>
      <path d="M3.5 2l9 5.2-3.9 1 2.3 4.3-1.6.9-2.3-4.3-3 2.6z" fill={c} />
    </ToolSvg>
  ),
  (c) => (
    <ToolSvg>
      <path d="M5 1.5v13M11 1.5v13M1.5 5h13M1.5 11h13" {...tl(c)} />
    </ToolSvg>
  ),
  (c) => (
    <ToolSvg>
      <rect x={2} y={3} width={12} height={10} rx={1} {...tl(c)} />
    </ToolSvg>
  ),
  (c) => (
    <ToolSvg>
      <path d="M3 3.5h10M8 3.5v10" {...tl(c)} strokeWidth={1.7} />
    </ToolSvg>
  ),
  (c) => (
    <ToolSvg>
      <circle cx={8} cy={8} r={5.8} {...tl(c)} />
    </ToolSvg>
  ),
  (c) => <Glyph name="pen" size={15} color={c} />,
  (c) => (
    <ToolSvg>
      <path d="M4.6 9.2V4.4a1.1 1.1 0 0 1 2.2 0v3.8M6.8 7.6V3.2a1.1 1.1 0 0 1 2.2 0v4.4M9 7.8V4a1.1 1.1 0 0 1 2.2 0v4.6M11.2 8.4V6a1.1 1.1 0 0 1 2.2 0v3.6c0 2.7-1.8 4.9-4.6 4.9-1.8 0-2.9-.8-3.9-2.2L2.8 9.6a1.1 1.1 0 0 1 1.7-1.3l.6.8" {...tl(c)} strokeWidth={1.2} />
    </ToolSvg>
  ),
];

// ---------------------------------------------------------------- inspector

const Inspector: React.FC<{ wide: boolean }> = ({ wide }) => {
  const pal = usePal();
  return (
    <div style={{ padding: "4px 0 0", fontSize: 12 }}>
      <div style={{ display: "flex", gap: 14, padding: "10px 14px 10px", fontSize: 12.5, fontWeight: 620 }}>
        <span style={{ color: pal.text }}>Design</span>
        <span style={{ color: pal.text2 }}>Prototype</span>
        {wide && <span style={{ color: pal.text2 }}>Export</span>}
      </div>
      <Section title="Position">
        <Pair>
          <Field label="X" value={String(SEL.x)} />
          <Field label="Y" value={String(SEL.y)} />
        </Pair>
        <Pair>
          <Field label={<RotateIcon />} value="0°" />
          <Field label={<OpacityIcon />} value="100%" />
        </Pair>
      </Section>
      <Section title="Size">
        <Pair>
          <Field label="W" value={String(SEL.w)} />
          <Field label="H" value={String(SEL.h)} />
        </Pair>
      </Section>
      <Section title="Text">
        <Pair>
          <Select value="Charter" />
        </Pair>
        <Pair>
          <Select value="Bold" />
          <Select value={String(TITLE_SIZE)} />
        </Pair>
        <Pair>
          <Field label={<LineHeightIcon />} value={String(TITLE_LINE)} />
          <Field label={<TrackingIcon />} value="−2.5%" />
        </Pair>
        <AlignRow />
      </Section>
      <Section title="Fill">
        <Swatch hex={CREAM} />
      </Section>
      <Section title="Stroke" add />
      <Section title="Effects" add />
      <Section title="Export" add />
    </div>
  );
};

const Section: React.FC<{ title: string; add?: boolean; children?: React.ReactNode }> = ({ title, add, children }) => {
  const pal = usePal();
  return (
    <div style={{ padding: "10px 14px 11px", borderTop: `1px solid ${pal.sep}` }}>
      <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", fontSize: 11.5, fontWeight: 650, color: pal.text, marginBottom: children ? 8 : 0 }}>
        {title}
        {add && <Glyph name="plus" size={12} color={pal.text2} />}
      </div>
      <div style={{ display: "flex", flexDirection: "column", gap: 6 }}>{children}</div>
    </div>
  );
};

const Pair: React.FC<{ children: React.ReactNode }> = ({ children }) => <div style={{ display: "flex", gap: 8 }}>{children}</div>;

const Field: React.FC<{ label: React.ReactNode; value: string }> = ({ label, value }) => {
  const pal = usePal();
  return (
    <div style={{ flex: 1, minWidth: 0, height: 24, borderRadius: 8, background: pal.fill, display: "flex", alignItems: "center", gap: 7, padding: "0 8px", fontSize: 12, whiteSpace: "nowrap", overflow: "hidden" }}>
      <span style={{ color: pal.text2, fontSize: 11, display: "flex" }}>{label}</span>
      <span style={{ color: pal.text, fontVariantNumeric: "tabular-nums" }}>{value}</span>
    </div>
  );
};

const RotateIcon: React.FC = () => {
  const pal = usePal();
  return (
    <svg width={12} height={12} viewBox="0 0 16 16" style={{ display: "block" }}>
      <path d="M2.5 13.5h11M2.5 13.5V2.5M2.5 7.5a6 6 0 0 1 6 6" fill="none" stroke={pal.text2} strokeWidth={1.4} strokeLinecap="round" />
    </svg>
  );
};

const LineHeightIcon: React.FC = () => {
  const pal = usePal();
  return (
    <svg width={12} height={12} viewBox="0 0 16 16" style={{ display: "block" }}>
      <path d="M2 1.8h12M2 14.2h12M5 11.5l3-7.5 3 7.5M6.1 9h3.8" fill="none" stroke={pal.text2} strokeWidth={1.4} strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
};

const TrackingIcon: React.FC = () => {
  const pal = usePal();
  return (
    <svg width={12} height={12} viewBox="0 0 16 16" style={{ display: "block" }}>
      <path d="M1.5 2v12M14.5 2v12M5 12l3-8 3 8M6.1 9.4h3.8" fill="none" stroke={pal.text2} strokeWidth={1.4} strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
};

const OpacityIcon: React.FC = () => {
  const pal = usePal();
  return (
    <svg width={12} height={12} viewBox="0 0 16 16" style={{ display: "block" }}>
      <rect x={2} y={2} width={12} height={12} rx={2} fill="none" stroke={pal.text2} strokeWidth={1.4} />
      <path d="M2 14L14 2v10a2 2 0 0 1-2 2z" fill={pal.text2} />
    </svg>
  );
};

const Select: React.FC<{ value: string }> = ({ value }) => {
  const pal = usePal();
  return (
    <div style={{ flex: 1, minWidth: 0, height: 24, borderRadius: 8, background: pal.fill, display: "flex", alignItems: "center", justifyContent: "space-between", padding: "0 8px", fontSize: 12, color: pal.text, whiteSpace: "nowrap" }}>
      {value}
      <Glyph name="chevronDown" size={10} color={pal.text2} />
    </div>
  );
};

const AlignRow: React.FC = () => {
  const pal = usePal();
  const s = { fill: "none", stroke: pal.text2, strokeWidth: 1.3, strokeLinecap: "round" as const };
  const lines = [
    "M3 4.5h10M3 8h6M3 11.5h8",
    "M3 4.5h10M5 8h6M4 11.5h8",
    "M3 4.5h10M7 8h6M5 11.5h8",
  ];
  return (
    <div style={{ display: "flex", gap: 2, height: 24, borderRadius: 8, background: pal.fill, padding: 2, width: "fit-content" }}>
      {lines.map((d, i) => (
        <div key={i} style={{ width: 28, height: 20, borderRadius: 5, display: "flex", alignItems: "center", justifyContent: "center", background: i === 0 ? (pal.dark ? "rgba(255,255,255,0.14)" : "#FFFFFF") : undefined, boxShadow: i === 0 && !pal.dark ? "0 0.5px 1.5px rgba(0,0,0,0.18)" : undefined }}>
          <svg width={14} height={14} viewBox="0 0 16 16">
            <path d={d} {...s} />
          </svg>
        </div>
      ))}
    </div>
  );
};

const Swatch: React.FC<{ hex: string }> = ({ hex }) => {
  const pal = usePal();
  return (
    <div style={{ display: "flex", gap: 8 }}>
      <div style={{ flex: 1, height: 24, borderRadius: 8, background: pal.fill, display: "flex", alignItems: "center", gap: 8, padding: "0 6px", fontSize: 12, color: pal.text, fontVariantNumeric: "tabular-nums" }}>
        <div style={{ width: 14, height: 14, borderRadius: 3, background: hex, boxShadow: "inset 0 0 0 0.5px rgba(0,0,0,0.2)" }} />
        {hex.slice(1)}
      </div>
      <div style={{ width: 56, height: 24, borderRadius: 8, background: pal.fill, display: "flex", alignItems: "center", justifyContent: "flex-end", padding: "0 8px", fontSize: 12, color: pal.text, fontVariantNumeric: "tabular-nums", boxSizing: "border-box" }}>100%</div>
    </div>
  );
};
