import React from "react";
import type { AppProps } from "../RealWindow";
import { fade, Glass, GlassButton, GlassDivider, Glyph, Segmented, Toolbar, TOOLBAR, usePal, type Pal } from "../mac";

// Budget, a spreadsheet: the formula bar, a grid with column letters and row numbers, twelve
// categories with their monthly plan and what was spent in October, November and December, a
// total row whose December cell (E14, =SUM(E2:E13)) is selected, a floating chart of the spending
// per month, and the sheet tabs. The formula bar is a plain row under the toolbar's line; the tabs and the sum
// are glass floating over the sheet's foot. December runs to the film's "now", Thursday 17 December 2026.

type Row = { cat: string; plan: number; oct: number; nov: number; dec: number; note?: string };

// The first eight categories and their plans are the launch cut's stand-in sheet.
const ROWS: Row[] = [
  { cat: "Rent", plan: 1200, oct: 1200, nov: 1200, dec: 1200 },
  { cat: "Utilities", plan: 140, oct: 118.4, nov: 134.75, dec: 156.2, note: "Heating from November" },
  { cat: "Internet", plan: 45, oct: 45, nov: 45, dec: 45 },
  { cat: "Phone", plan: 35, oct: 35.99, nov: 35.99, dec: 38.49 },
  { cat: "Insurance", plan: 85, oct: 85, nov: 85, dec: 85 },
  { cat: "Tools", plan: 300, oct: 212, nov: 184, dec: 296, note: "Annual licence renewed" },
  { cat: "Hosting", plan: 120, oct: 120, nov: 120, dec: 120 },
  { cat: "Travel", plan: 800, oct: 640.3, nov: 312.6, dec: 512, note: "Two trips for the book" },
  { cat: "Books", plan: 150, oct: 62.5, nov: 118, dec: 96.4 },
  { cat: "Coffee", plan: 90, oct: 84.2, nov: 77.1, dec: 71.3 },
  { cat: "Printing", plan: 60, oct: 18, nov: 40.5, dec: 22 },
  { cat: "Misc", plan: 100, oct: 56.75, nov: 91.2, dec: 43.1 },
];

const sum = (f: (r: Row) => number) => ROWS.reduce((a, r) => a + f(r), 0);
const q4 = (r: Row) => r.oct + r.nov + r.dec;
const TOTAL = { plan: sum((r) => r.plan), oct: sum((r) => r.oct), nov: sum((r) => r.nov), dec: sum((r) => r.dec) };

/** Spent per month for the chart: July to September from the Q3 sheet, then this sheet's totals. */
const MONTHS: [string, number][] = [
  ["Jul", 3212.4],
  ["Aug", 2946.15],
  ["Sep", 3388.9],
  ["Oct", TOTAL.oct],
  ["Nov", TOTAL.nov],
  ["Dec", TOTAL.dec],
];

const money = (n: number) => `${n < 0 ? "−" : ""}$${Math.abs(n).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;

/** A colour (any CSS colour, as the Look's accent may be) at an alpha. */
const tint = (color: string, a: number) => `color-mix(in srgb, ${color} ${Math.round(a * 100)}%, transparent)`;

const sheetColors = (pal: Pal) =>
  pal.dark
    ? { grid: "rgba(255,255,255,0.085)", head: "#2A2A2D", headText: "rgba(255,255,255,0.5)", headRow: "rgba(255,255,255,0.05)", neg: "#FF6961", bar: "#4C9BE8", line: "#FF9F0A" }
    : { grid: "#E3E3E6", head: "#F5F5F7", headText: "rgba(0,0,0,0.5)", headRow: "#F4F6F9", neg: "#D70015", bar: "#3D85D6", line: "#E8890C" };

const GUTTER = 34;
const COLS: { letter: string; w: number }[] = [
  { letter: "A", w: 116 },
  { letter: "B", w: 80 },
  { letter: "C", w: 80 },
  { letter: "D", w: 80 },
  { letter: "E", w: 80 },
  { letter: "F", w: 88 },
  { letter: "G", w: 82 },
  { letter: "H", w: 176 },
  { letter: "I", w: 82 },
  { letter: "J", w: 82 },
  { letter: "K", w: 82 },
];
const COL_X = COLS.reduce<number[]>((xs, c, i) => [...xs, xs[i] + c.w], [GUTTER]);

const SEL = { col: 4, row: 14 }; // E14
/** The formula bar under the toolbar: the table starts below it. */
const FORMULA_BAR = 28;
const HEAD = TOOLBAR + FORMULA_BAR;

export const SheetApp: React.FC<AppProps> = ({ w, h, focused }) => {
  const pal = usePal();
  const icon = (name: React.ComponentProps<typeof Glyph>["name"]) => <Glyph name={name} size={17} color={pal.text} />;
  return (
    <>
      <Grid w={w} h={h} focused={focused} />
      <Toolbar
        focused={focused}
        solid
        title="Budget"
        subtitle="Edited"
        right={
          <>
            {w >= 620 && (
              <Glass>
                <SumGlyph color={pal.text} />
                {icon("table")}
                <ChartGlyph color={pal.text} />
                {icon("textformat")}
              </Glass>
            )}
            {w >= 460 && <GlassButton glyph="share" />}
            <GlassButton glyph="ellipsis" />
          </>
        }
      />
      <FormulaField focused={focused} />
      <Foot focused={focused} />
    </>
  );
};

const FormulaField: React.FC<{ focused: boolean }> = ({ focused }) => {
  const pal = usePal();
  return (
    <div style={{ position: "absolute", left: 0, right: 0, top: TOOLBAR, height: FORMULA_BAR, display: "flex", alignItems: "center", fontSize: 12.5, whiteSpace: "nowrap", overflow: "hidden", zIndex: 4, background: pal.bg }}>
      <div style={{ width: 60, display: "flex", alignItems: "center", justifyContent: "space-between", padding: "0 9px 0 13px", boxSizing: "border-box", color: pal.text, fontWeight: 550 }}>
        E14
        <Glyph name="chevronDown" size={10} color={pal.text2} weight={1.7} />
      </div>
      <div style={{ width: 1, height: 14, background: pal.dark ? "rgba(255,255,255,0.16)" : "rgba(14,24,48,0.15)" }} />
      <span style={{ padding: "0 10px", fontStyle: "italic", fontFamily: 'Georgia, "Times New Roman", serif', fontSize: 13, color: pal.text2 }}>fx</span>
      <span style={{ color: pal.text, fontVariantNumeric: "tabular-nums" }}>
        =SUM(<span style={{ color: pal.dark ? "#4DA3FF" : "#0068DA" }}>E2:E13</span>)
      </span>
    </div>
  );
};

const Grid: React.FC<{ w: number; h: number; focused: boolean }> = ({ w, h, focused }) => {
  const pal = usePal();
  const c = sheetColors(pal);
  const top = HEAD;
  const rh = h < 560 ? 20 : 22;
  const rows = Math.ceil((h - top) / rh) + 1;
  const accent = pal.accent;
  const rowTop = (r: number) => rh + (r - 1) * rh; // row r (1-based) below the letters
  const cols = COLS.filter((_, i) => COL_X[i] < w);

  const cell = (col: number, row: number, text: React.ReactNode, style?: React.CSSProperties) => (
    <div
      key={`${col}-${row}`}
      style={{
        position: "absolute",
        left: COL_X[col],
        width: COLS[col].w,
        top: rowTop(row),
        height: rh,
        padding: "0 7px",
        boxSizing: "border-box",
        display: "flex",
        alignItems: "center",
        justifyContent: col > 0 && col < 7 ? "flex-end" : "flex-start",
        whiteSpace: "nowrap",
        overflow: "hidden",
        ...style,
      }}
    >
      {text}
    </div>
  );

  const left = (r: Row) => r.plan * 3 - q4(r);
  const body: React.ReactNode[] = [];
  ["Category", "Plan", "Oct", "Nov", "Dec", "Q4", "Left", "Notes"].forEach((t, i) => body.push(cell(i, 1, t, { fontWeight: 650 })));
  ROWS.forEach((r, i) => {
    const row = i + 2;
    body.push(cell(0, row, r.cat));
    body.push(cell(1, row, money(r.plan)));
    body.push(cell(2, row, money(r.oct)));
    body.push(cell(3, row, money(r.nov)));
    body.push(cell(4, row, money(r.dec)));
    body.push(cell(5, row, money(q4(r))));
    body.push(cell(6, row, money(left(r)), { color: left(r) < 0 ? c.neg : undefined }));
    if (r.note) body.push(cell(7, row, r.note, { color: pal.text2 }));
  });
  const totalLeft = TOTAL.plan * 3 - TOTAL.oct - TOTAL.nov - TOTAL.dec;
  [
    "Total",
    money(TOTAL.plan),
    money(TOTAL.oct),
    money(TOTAL.nov),
    money(TOTAL.dec),
    money(TOTAL.oct + TOTAL.nov + TOTAL.dec),
    money(totalLeft),
  ].forEach((t, i) => body.push(cell(i, 14, t, { fontWeight: 650 })));

  return (
    <div style={{ position: "absolute", left: 0, right: 0, top, bottom: 0, background: pal.bg, overflow: "hidden", fontSize: 12.5, fontVariantNumeric: "tabular-nums", color: pal.text }}>
      {/* The header row's fill and the total row's rule. */}
      <div style={{ position: "absolute", left: GUTTER, right: 0, top: rowTop(1), height: rh, background: c.headRow }} />
      <div style={{ position: "absolute", left: GUTTER, width: COL_X[7] - GUTTER, top: rowTop(14) - 1, height: 1, background: pal.dark ? "rgba(255,255,255,0.32)" : "rgba(0,0,0,0.38)", zIndex: 1 }} />
      {/* Grid lines. */}
      {Array.from({ length: rows }, (_, r) => (
        <div key={`h${r}`} style={{ position: "absolute", left: 0, right: 0, top: rh + r * rh - 1, height: 1, background: c.grid }} />
      ))}
      {cols.map((_, i) => (
        <div key={`v${i}`} style={{ position: "absolute", top: 0, bottom: 0, left: COL_X[i + 1] - 1, width: 1, background: c.grid }} />
      ))}
      {/* Column letters and row numbers. */}
      <div style={{ position: "absolute", left: 0, right: 0, top: 0, height: rh, background: c.head, borderBottom: `1px solid ${c.grid}`, boxSizing: "border-box" }} />
      <div style={{ position: "absolute", left: 0, width: GUTTER, top: 0, bottom: 0, background: c.head, borderRight: `1px solid ${c.grid}`, boxSizing: "border-box" }} />
      {cols.map((col, i) => {
        const on = i === SEL.col;
        return (
          <div
            key={col.letter}
            style={{
              position: "absolute",
              left: COL_X[i],
              width: col.w - 1,
              top: 0,
              height: rh - 1,
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              fontSize: 11,
              fontWeight: on ? 650 : 450,
              color: on ? accent : c.headText,
              background: on ? tint(accent, pal.dark ? 0.24 : 0.14) : undefined,
              boxShadow: on ? `inset 0 -2px 0 ${accent}` : undefined,
            }}
          >
            {col.letter}
          </div>
        );
      })}
      {Array.from({ length: rows }, (_, r) => {
        const n = r + 1;
        const on = n === SEL.row;
        return (
          <div
            key={`n${n}`}
            style={{
              position: "absolute",
              left: 0,
              width: GUTTER - 1,
              top: rowTop(n),
              height: rh - 1,
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              fontSize: 11,
              fontWeight: on ? 650 : 450,
              color: on ? accent : c.headText,
              background: on ? tint(accent, pal.dark ? 0.24 : 0.14) : undefined,
              boxShadow: on ? `inset -2px 0 0 ${accent}` : undefined,
            }}
          >
            {n}
          </div>
        );
      })}
      <div style={{ position: "absolute", left: 0, top: 0, width: GUTTER - 1, height: rh - 1, background: c.head }} />
      {body}
      {/* The selected cell, E14, with its fill handle. */}
      <div
        style={{
          position: "absolute",
          left: COL_X[SEL.col] - 2,
          width: COLS[SEL.col].w + 2,
          top: rowTop(SEL.row) - 2,
          height: rh + 2,
          boxShadow: `inset 0 0 0 2px ${focused ? accent : tint(accent, 0.55)}`,
          zIndex: 2,
        }}
      >
        <div style={{ position: "absolute", right: -3, bottom: -3, width: 6, height: 6, background: focused ? accent : tint(accent, 0.55), boxShadow: `0 0 0 1px ${pal.bg}` }} />
      </div>
      <Chart left={COL_X[0] + 10} top={rowTop(16) + 4} width={Math.min(w - GUTTER - 40, 470)} />
    </div>
  );
};

/** A flat column chart floating over the grid: spent per month, with the monthly plan as a line. */
const Chart: React.FC<{ left: number; top: number; width: number }> = ({ left, top, width }) => {
  const pal = usePal();
  const c = sheetColors(pal);
  const H = 150;
  const max = 4000;
  const axisW = 46;
  const plotW = width - axisW - 34;
  const slot = plotW / MONTHS.length;
  const y = (v: number) => H - (v / max) * H;
  return (
    <div style={{ position: "absolute", left, top, width, height: H + 84, background: pal.bg, boxShadow: `0 0 0 0.75px ${pal.dark ? "rgba(255,255,255,0.18)" : "rgba(14,24,48,0.15)"}, 0 2px 8px rgba(14,24,48,0.07)`, borderRadius: 14, zIndex: 3, fontSize: 10.5, color: pal.text2 }}>
      <div style={{ display: "flex", alignItems: "center", gap: 12, padding: "10px 14px 0", whiteSpace: "nowrap" }}>
        <span style={{ fontSize: 12.5, fontWeight: 650, color: pal.text, flex: 1 }}>Spent per month, 2026</span>
        <span style={{ display: "flex", alignItems: "center", gap: 5 }}>
          <span style={{ width: 9, height: 9, background: c.bar, borderRadius: 1.5 }} />
          Spent
        </span>
        <span style={{ display: "flex", alignItems: "center", gap: 5 }}>
          <span style={{ width: 14, borderTop: `2px dashed ${c.line}` }} />
          Plan
        </span>
      </div>
      <div style={{ position: "absolute", left: axisW + 14, top: 40, width: plotW, height: H }}>
        {[0, 1000, 2000, 3000, 4000].map((v) => (
          <div key={v} style={{ position: "absolute", left: 0, right: 0, top: y(v), height: 1, background: v ? c.grid : pal.dark ? "rgba(255,255,255,0.3)" : "rgba(0,0,0,0.3)" }}>
            <span style={{ position: "absolute", right: plotW + 7, top: -7, fontVariantNumeric: "tabular-nums", whiteSpace: "nowrap" }}>{money(v).replace(".00", "")}</span>
          </div>
        ))}
        {MONTHS.map(([m, v], i) => (
          <div key={m} style={{ position: "absolute", left: i * slot + slot * 0.2, width: slot * 0.6, top: y(v), height: H - y(v), background: c.bar, borderRadius: "4px 4px 0 0" }}>
            <span style={{ position: "absolute", left: -10, right: -10, bottom: -17, textAlign: "center" }}>{m}</span>
          </div>
        ))}
        <div style={{ position: "absolute", left: 0, right: 0, top: y(TOTAL.plan) - 1, borderTop: `2px dashed ${c.line}` }} />
      </div>
    </div>
  );
};

/** The foot of the window: the sheet's tabs and the sum of the selection, floating; the rows fade out under them. */
const Foot: React.FC<{ focused: boolean }> = ({ focused }) => {
  const pal = usePal();
  return (
    <>
      <div style={{ position: "absolute", left: 0, right: 0, bottom: 0, height: 52, background: `linear-gradient(0deg, ${pal.bg} 0%, ${pal.bg} 62%, ${fade(pal.bg, 0.8)} 76%, ${fade(pal.bg, 0)} 100%)`, zIndex: 3 }} />
      <div style={{ position: "absolute", left: 10, right: 10, bottom: 9, display: "flex", alignItems: "center", gap: 8, zIndex: 4, opacity: focused ? 1 : 0.8 }}>
        <Segmented items={["Q3", "Q4", "Receipts"]} on={1} h={30} pad={11} />
        <GlassButton glyph="plus" size={30} />
        <div style={{ flex: 1 }} />
        <Glass pad={13} style={{ height: 30, borderRadius: 15, fontSize: 12, whiteSpace: "nowrap", color: pal.text, fontVariantNumeric: "tabular-nums", gap: 10 }}>
          <span>
            Sum: <b style={{ fontWeight: 650 }}>{money(TOTAL.dec)}</b>
          </span>
          <GlassDivider />
          <span>100%</span>
        </Glass>
      </div>
    </>
  );
};

// ---------------------------------------------------------------- toolbar glyphs Glyph lacks

const SumGlyph: React.FC<{ color: string }> = ({ color }) => (
  <svg width={17} height={17} viewBox="0 0 16 16" style={{ display: "block", flexShrink: 0 }}>
    <path d="M12.5 3.5V2.5H3.5l4.6 5.5-4.6 5.5h9v-1" fill="none" stroke={color} strokeWidth={1.4} strokeLinecap="round" strokeLinejoin="round" />
  </svg>
);

const ChartGlyph: React.FC<{ color: string }> = ({ color }) => (
  <svg width={17} height={17} viewBox="0 0 16 16" style={{ display: "block", flexShrink: 0 }}>
    <g fill="none" stroke={color} strokeWidth={1.4} strokeLinecap="round" strokeLinejoin="round">
      <rect x="2.2" y="8.5" width="2.8" height="5" rx="0.6" />
      <rect x="6.6" y="5" width="2.8" height="8.5" rx="0.6" />
      <rect x="11" y="2.5" width="2.8" height="11" rx="0.6" />
    </g>
  </svg>
);
