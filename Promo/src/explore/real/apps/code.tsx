import React from "react";
import type { AppProps } from "../RealWindow";
import { Glass, glass, GlassButton, Glyph, Sidebar, Toolbar, TOOLBAR, usePal, type GlyphName } from "../mac";

// main.swift open in a code editor: a floating navigator with the package's files, a glass jump bar, and
// about thirty lines of Swift that run up under both and under the toolbar for a small zone utility, coloured with the editor's default light and dark
// themes (the values of the default themes' syntax colours, as flat colours). Long lines wrap at the
// editor's width with a hanging indent, as the editor wraps them. The navigator hides below 760 pt.

const SOURCE = `import CoreGraphics

/// A named region of a display that windows snap into.
struct Zone: Equatable {
    let name: String
    var frame: CGRect
}

extension Zone {
    /// The zone under \`point\`, if there is one.
    static func under(_ point: CGPoint, in list: [Zone]) -> Zone? {
        list.first { $0.frame.contains(point) }
    }
}

/// Splits \`rect\` into \`count\` columns of equal width.
func columns(of rect: CGRect, count: Int, gap: CGFloat) -> [CGRect] {
    guard count > 0 else { return [] }
    let n = CGFloat(count)
    let width = (rect.width - gap * (n - 1)) / n
    return (0..<count).map { index in
        CGRect(x: rect.minX + CGFloat(index) * (width + gap),
               y: rect.minY,
               width: width,
               height: rect.height)
    }
}

// Three columns on a 1512 × 944 display, as in the default layout.
let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)
let names = ["Reference", "Draft", "Notes"]
let zones = zip(names, columns(of: screen, count: 3, gap: 8))
    .map { Zone(name: $0, frame: $1) }

for zone in zones {
    print("\\(zone.name): \\(Int(zone.frame.width)) pt wide")
}`;

/** The file's header, scrolled up under the glass: its last line lies behind the jump bar. */
const HEAD = ["//", "//  main.swift", "//  Layouts", "//  Three zones side by side, as the command line tool prints them", "//", "//"];

/** The line (0-based) holding the insertion point, and the column after which it sits. */
const CARET_LINE = 31;
const CARET_COL = 51;
/** Lines changed since the last commit (the gutter's change bars). */
const CHANGED = new Set([28, 29, 30, 31, 32]);

// ---------------------------------------------------------------- syntax colouring

type K =
  | "plain"
  | "kw"
  | "str"
  | "num"
  | "com"
  | "declType"
  | "declOther"
  | "type"
  | "sysType"
  | "ident"
  | "sysIdent";
type Tok = [text: string, kind: K];

const KEYWORDS = new Set([
  "import",
  "struct",
  "extension",
  "static",
  "func",
  "let",
  "var",
  "guard",
  "else",
  "return",
  "for",
  "in",
  "if",
  "nil",
  "true",
  "false",
  "self",
]);
const PROJECT_TYPES = new Set(["Zone"]);
const PROJECT_NAMES = new Set([
  "name",
  "frame",
  "columns",
  "under",
  "screen",
  "names",
  "zones",
]);
const SYSTEM_FUNCS = new Set(["zip", "print"]);

/** A small Swift colourer for the snippet above: enough to tell declarations, references to the
 *  project's own symbols and the system's symbols apart, as the editor does. */
function colour(src: string): Tok[][] {
  const blocks: ("type" | "func" | "local")[] = [];
  let pending: "type" | "func" | null = null;
  let last = "";
  const local = () => blocks.some((b) => b !== "type");

  const code = (line: string, out: Tok[]) => {
    const add = (s: string, k: K) => {
      const prev = out[out.length - 1];
      if (prev && prev[1] === k && k === "plain") prev[0] += s;
      else out.push([s, k]);
      if (s.trim()) last = s.trim();
    };
    let i = 0;
    while (i < line.length) {
      const rest = line.slice(i);
      const ch = line[i];
      if (rest.startsWith("//")) {
        add(rest, "com");
        break;
      }
      if (ch === '"') {
        let j = i + 1;
        let buf = '"';
        while (j < line.length) {
          if (line[j] === "\\" && line[j + 1] === "(") {
            add(buf + "\\(", "str");
            buf = "";
            let depth = 1;
            let k = j + 2;
            while (k < line.length && depth > 0) {
              if (line[k] === "(") depth++;
              if (line[k] === ")") depth--;
              k++;
            }
            code(line.slice(j + 2, k - 1), out);
            buf = ")";
            j = k;
            continue;
          }
          buf += line[j];
          j++;
          if (line[j - 1] === '"') break;
        }
        add(buf, "str");
        i = j;
        continue;
      }
      const dollar = /^\$\d+/.exec(rest);
      if (dollar) {
        add(dollar[0], "plain");
        i += dollar[0].length;
        continue;
      }
      const num = /^\d+(\.\d+)?/.exec(rest);
      if (num) {
        add(num[0], "num");
        i += num[0].length;
        continue;
      }
      const id = /^[A-Za-z_]\w*/.exec(rest);
      if (id) {
        const word = id[0];
        const next = line.slice(i + word.length).trimStart()[0] ?? "";
        let k: K;
        if (KEYWORDS.has(word)) {
          k = "kw";
          if (word === "struct" || word === "extension") pending = "type";
          if (word === "func") pending = "func";
        } else if (last === "import") k = "plain";
        else if (last === "struct") k = "declType";
        else if (last === "func") k = "declOther";
        else if (last === "let" || last === "var")
          k = local() ? "plain" : "declOther";
        else if (last === ".")
          k = PROJECT_NAMES.has(word) ? "ident" : "sysIdent";
        else if (next === ":" && (last === "(" || last === ",")) k = "plain";
        else if (/^[A-Z]/.test(word))
          k = PROJECT_TYPES.has(word) ? "type" : "sysType";
        else if (SYSTEM_FUNCS.has(word)) k = "sysIdent";
        else if (PROJECT_NAMES.has(word)) k = "ident";
        else k = "plain";
        add(word, k);
        i += word.length;
        continue;
      }
      if (ch === "{") {
        blocks.push(pending ?? "local");
        pending = null;
      }
      if (ch === "}") blocks.pop();
      add(ch, "plain");
      i++;
    }
  };

  return src.split("\n").map((line) => {
    const out: Tok[] = [];
    code(line, out);
    return out;
  });
}

const LINES = SOURCE.split("\n");
const TOKENS = colour(SOURCE);

// The default themes' syntax colours.
const THEME = {
  light: {
    bg: "#FFFFFF",
    current: "#E8F2FF",
    gutter: "rgba(0,0,0,0.32)",
    caret: "#000000",
    change: "#9CC3F0",
    weight: 600,
    k: {
      plain: "rgba(0,0,0,0.85)",
      kw: "#9B2393",
      str: "#C41A16",
      num: "#1C00CF",
      com: "#5D6C79",
      declType: "#0B4F79",
      declOther: "#0F68A0",
      type: "#1C464A",
      sysType: "#3900A0",
      ident: "#326D74",
      sysIdent: "#6C36A9",
    } as Record<K, string>,
  },
  dark: {
    bg: "#1F1F24",
    current: "#23252B",
    gutter: "rgba(255,255,255,0.3)",
    caret: "#FFFFFF",
    change: "#3F6A9E",
    weight: 700,
    k: {
      plain: "rgba(255,255,255,0.85)",
      kw: "#FC5FA3",
      str: "#FC6A5D",
      num: "#D0BF69",
      com: "#6C7986",
      declType: "#5DD8FF",
      declOther: "#41A1C0",
      type: "#9EF1DD",
      sysType: "#D0A8FF",
      ident: "#67B7A4",
      sysIdent: "#A167E6",
    } as Record<K, string>,
  },
};

const FONT = 12;
const LINE_H = 16;
/** The jump bar: its height, and the room it takes under the toolbar. */
const JUMP_H = 28;
const JUMP = 30;
const NAV_W = 236;

// ---------------------------------------------------------------- the window

export const CodeApp: React.FC<AppProps> = ({ w, focused, t }) => {
  const pal = usePal();
  const th = pal.dark ? THEME.dark : THEME.light;
  const nav = w >= 760;
  const left = nav ? NAV_W : 0;
  const caretOn = focused && Math.floor(t / 15) % 2 === 0;
  const header = (
    <div style={{ position: "absolute", left, right: 0, top: TOOLBAR + JUMP - 3 - HEAD.length * LINE_H, fontFamily: "var(--mono-font)", fontSize: FONT, lineHeight: `${LINE_H}px`, color: th.k.com, whiteSpace: "pre" }}>
      {HEAD.map((line, i) => (
        <div key={i} style={{ height: LINE_H, paddingLeft: 50, position: "relative" }}>
          <span style={{ position: "absolute", left: 0, width: 34, textAlign: "right", fontSize: 11, color: th.gutter }}>{i + 1}</span>
          {line}
        </div>
      ))}
    </div>
  );
  return (
    <>
      <>
        <div
          style={{
            position: "absolute",
            left,
            right: 0,
            top: 0,
            bottom: 0,
            background: th.bg,
          }}
        />
        {header}
        <div
          style={{
            position: "absolute",
            left,
            right: 0,
            top: TOOLBAR + JUMP + 6,
            fontFamily: "var(--mono-font)",
            fontSize: FONT,
            lineHeight: `${LINE_H}px`,
            fontVariantLigatures: "none",
          }}
        >
          {TOKENS.map((toks, i) => {
            const raw = LINES[i];
            const indent = raw.length - raw.trimStart().length;
            const current = i === CARET_LINE;
            let col = indent;
            return (
              <div
                key={i}
                style={{
                  position: "relative",
                  display: "flex",
                  minHeight: LINE_H,
                  background: current ? th.current : undefined,
                }}
              >
                {CHANGED.has(i) && (
                  <div
                    style={{
                      position: "absolute",
                      left: 40,
                      top: 0,
                      bottom: 0,
                      width: 3,
                      background: th.change,
                    }}
                  />
                )}
                <div
                  style={{
                    width: 34,
                    flexShrink: 0,
                    textAlign: "right",
                    color: current ? th.k.plain : th.gutter,
                    fontSize: 11,
                    fontVariantNumeric: "tabular-nums",
                  }}
                >
                  {HEAD.length + i + 1}
                </div>
                <div
                  style={{
                    flex: 1,
                    minWidth: 0,
                    paddingLeft: `calc(16px + ${indent + 4}ch)`,
                    textIndent: "-4ch",
                    paddingRight: 12,
                    whiteSpace: "pre-wrap",
                    overflowWrap: "anywhere",
                    color: th.k.plain,
                  }}
                >
                  {toks.map(([s, k], j) => {
                    const text = j === 0 ? s.trimStart() : s;
                    const start = col;
                    col += s.length - (j === 0 ? s.length - text.length : 0);
                    const caretHere =
                      current && CARET_COL > start && CARET_COL <= col;
                    const style: React.CSSProperties = {
                      color: th.k[k],
                      fontWeight: k === "kw" ? th.weight : undefined,
                    };
                    if (!caretHere)
                      return (
                        <span key={j} style={style}>
                          {text}
                        </span>
                      );
                    const cut = CARET_COL - start;
                    return (
                      <span key={j} style={style}>
                        {text.slice(0, cut)}
                        <span
                          style={{
                            display: "inline-block",
                            width: 0,
                            height: LINE_H,
                            verticalAlign: "top",
                            position: "relative",
                          }}
                        >
                          <span
                            style={{
                              position: "absolute",
                              left: -0.75,
                              top: 1,
                              width: 1.5,
                              height: LINE_H - 2,
                              background: th.caret,
                              opacity: caretOn ? 1 : 0,
                            }}
                          />
                        </span>
                        {text.slice(cut)}
                      </span>
                    );
                  })}
                </div>
              </div>
            );
          })}
        </div>
      </>
      <JumpBar left={left} />
      {nav && (
        <Sidebar w={NAV_W} focused={focused} buttons={<GlassButton glyph="sidebar" />}>
          <Navigator />
        </Sidebar>
      )}
      <Toolbar
        focused={focused}
        controls={!nav}
        from={nav ? NAV_W + 12 : 92}
        bg={th.bg}
        solid
        title="Layouts"
        subtitle="main"
        left={
          <>
            {!nav && <GlassButton glyph="sidebar" />}
            <Glass pad={11}>
              <Glyph name="play" size={16} color={pal.text} />
              <Stop color={pal.text2} />
            </Glass>
          </>
        }
        right={
          <>
            {w >= 760 && (
              <Glass
                pad={14}
                style={{ gap: 8, fontSize: 12, color: pal.text2, minWidth: 0 }}
              >
                <Glyph name="hammer" size={14} color={pal.text} />
                <span style={{ color: pal.text, whiteSpace: "nowrap" }}>
                  Build complete
                </span>
                <span style={{ whiteSpace: "nowrap" }}>Today at 10:23</span>
              </Glass>
            )}
            <Glass>
              <Glyph name="plus" size={17} color={pal.text} />
              {w >= 520 && <Inspector color={pal.text} />}
            </Glass>
          </>
        }
      />
    </>
  );
};

// ---------------------------------------------------------------- jump bar

/** The path to the open file, on a plain row under the toolbar. */
const JumpBar: React.FC<{ left: number }> = ({ left }) => {
  const pal = usePal();
  const sep = (
    <Glyph name="chevronRight" size={8} color={pal.text3} weight={1.6} />
  );
  return (
    <div
      style={{
        position: "absolute",
        left,
        right: 0,
        top: TOOLBAR,
        height: JUMP_H,
        zIndex: 3,
        background: pal.dark ? THEME.dark.bg : THEME.light.bg,
        boxShadow: `inset 0 -1px 0 ${pal.sep}`,
        display: "flex",
        alignItems: "center",
        gap: 7,
        padding: "0 12px",
        fontSize: 12,
        color: pal.text,
        whiteSpace: "nowrap",
        overflow: "hidden",
      }}
    >
      <Glyph name="chevronLeft" size={12} color={pal.text2} />
      <Glyph name="chevronRight" size={12} color={pal.text3} />
      <div
        style={{ width: 1, height: 14, background: pal.sep, margin: "0 3px" }}
      />
      <PackageIcon size={14} />
      <span>Layouts</span>
      {sep}
      <Glyph name="folder" size={14} color={pal.accent} />
      <span>Sources</span>
      {sep}
      <Glyph name="folder" size={14} color={pal.accent} />
      <span>Layouts</span>
      {sep}
      <SwiftFile size={14} />
      <span>main.swift</span>
      {sep}
      <span style={{ color: pal.text2 }}>No Selection</span>
    </div>
  );
};

// ---------------------------------------------------------------- navigator

type Node = {
  name: string;
  depth: number;
  kind: "package" | "folder" | "swift" | "text";
  open?: boolean;
  status?: string;
  on?: boolean;
};

const TREE: Node[] = [
  { name: "Layouts", depth: 0, kind: "package", open: true },
  { name: "Sources", depth: 1, kind: "folder", open: true },
  { name: "Layouts", depth: 2, kind: "folder", open: true },
  { name: "Layout.swift", depth: 3, kind: "swift" },
  { name: "main.swift", depth: 3, kind: "swift", status: "M", on: true },
  { name: "Split.swift", depth: 3, kind: "swift" },
  { name: "Zone.swift", depth: 3, kind: "swift", status: "M" },
  { name: "Tests", depth: 1, kind: "folder", open: true },
  { name: "LayoutsTests", depth: 2, kind: "folder", open: true },
  { name: "SplitTests.swift", depth: 3, kind: "swift", status: "?" },
  { name: "ZoneTests.swift", depth: 3, kind: "swift" },
  { name: "Package.swift", depth: 1, kind: "swift" },
  { name: "README.md", depth: 1, kind: "text" },
];

const NAV_TABS: (GlyphName | "warn" | "diamond")[] = [
  "folder",
  "branch",
  "star",
  "search",
  "warn",
  "diamond",
  "list",
];

const Navigator: React.FC = () => {
  const pal = usePal();
  return (
    <>
      <div
        style={{
          height: 30,
          margin: "0 12px",
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          borderBottom: `1px solid ${pal.sep}`,
        }}
      >
        {NAV_TABS.map((g, i) => {
          const c = i === 0 ? pal.accent : pal.text2;
          if (g === "warn") return <Warn key={g} color={c} />;
          if (g === "diamond") return <Diamond key={g} color={c} />;
          return <Glyph key={g} name={g} size={14} color={c} />;
        })}
      </div>
      <div
        style={{
          position: "absolute",
          left: 0,
          right: 0,
          top: 31,
          bottom: 42,
          paddingTop: 6,
          overflow: "hidden",
        }}
      >
        {TREE.map((n, i) => (
          <div
            key={i}
            style={{
              height: 26,
              margin: "0 10px",
              padding: `0 8px 0 ${4 + n.depth * 14}px`,
              borderRadius: 7.5,
              display: "flex",
              alignItems: "center",
              gap: 5,
              background: n.on ? (pal.dark ? "rgba(255,255,255,0.13)" : "rgba(22,28,44,0.105)") : undefined,
              fontWeight: n.on ? 620 : undefined,
              fontSize: 13,
              color: pal.text,
              whiteSpace: "nowrap",
            }}
          >
            <div style={{ width: 10, flexShrink: 0 }}>
              {n.open && (
                <Glyph
                  name="chevronDown"
                  size={10}
                  color={pal.text2}
                  weight={1.8}
                />
              )}
            </div>
            {n.kind === "package" && <PackageIcon size={15} />}
            {n.kind === "folder" && (
              <Glyph name="folder" size={15} color={pal.accent} />
            )}
            {n.kind === "swift" && <SwiftFile size={15} />}
            {n.kind === "text" && (
              <Glyph name="doc" size={15} color={pal.text2} />
            )}
            <span
              style={{
                flex: 1,
                overflow: "hidden",
                textOverflow: "ellipsis",
                marginLeft: 1,
              }}
            >
              {n.name}
            </span>
            {n.status && (
              <span
                style={{ fontSize: 11.5, fontWeight: 600, color: pal.text2 }}
              >
                {n.status}
              </span>
            )}
          </div>
        ))}
      </div>
      <div
        style={{
          position: "absolute",
          left: 10,
          right: 10,
          bottom: 8,
          height: 28,
          display: "flex",
          alignItems: "center",
          gap: 8,
        }}
      >
        <Glyph name="plus" size={14} color={pal.text2} />
        <div style={{ flex: 1, height: 28, borderRadius: 14, display: "flex", alignItems: "center", gap: 6, padding: "0 10px", fontSize: 12, color: pal.text2, ...glass(pal) }}>
          <FilterIcon color={pal.text} />
          Filter
        </div>
      </div>
    </>
  );
};

// ---------------------------------------------------------------- small icons drawn for this view

/** A source file: a page with a folded corner, tinted orange as the editor tints its source files. */
const SwiftFile: React.FC<{ size: number }> = ({ size }) => (
  <svg
    width={size}
    height={size}
    viewBox="0 0 16 16"
    style={{ display: "block", flexShrink: 0 }}
  >
    <path
      d="M9.5 1.8H4.2A1.2 1.2 0 0 0 3 3v10a1.2 1.2 0 0 0 1.2 1.2h7.6A1.2 1.2 0 0 0 13 13V5.3z"
      fill="#F07A3A"
    />
    <path d="M9.5 1.8v3.5H13z" fill="#F7B08A" />
    <path
      d="M5.4 8.6h5.2M5.4 11h3.6"
      stroke="#FFFFFF"
      strokeWidth="1.1"
      strokeLinecap="round"
    />
  </svg>
);

const PackageIcon: React.FC<{ size: number }> = ({ size }) => (
  <svg
    width={size}
    height={size}
    viewBox="0 0 16 16"
    style={{ display: "block", flexShrink: 0 }}
  >
    <path d="M8 1.6l6 3v6.8l-6 3-6-3V4.6z" fill="#C8955A" />
    <path
      d="M2 4.6l6 3 6-3M8 7.6v6.8"
      stroke="#8E6431"
      strokeWidth="0.9"
      fill="none"
      strokeLinejoin="round"
    />
  </svg>
);

const Stop: React.FC<{ color: string }> = ({ color }) => (
  <svg width={15} height={15} viewBox="0 0 16 16" style={{ display: "block" }}>
    <rect x="3.5" y="3.5" width="9" height="9" rx="1.6" fill={color} />
  </svg>
);

const Inspector: React.FC<{ color: string }> = ({ color }) => (
  <svg width={17} height={17} viewBox="0 0 16 16" style={{ display: "block" }}>
    <rect
      x="1.5"
      y="2.5"
      width="13"
      height="11"
      rx="2.5"
      fill="none"
      stroke={color}
      strokeWidth="1.4"
    />
    <path d="M10 2.5v11" stroke={color} strokeWidth="1.4" />
  </svg>
);

const Warn: React.FC<{ color: string }> = ({ color }) => (
  <svg width={14} height={14} viewBox="0 0 16 16" style={{ display: "block" }}>
    <path
      d="M8 2.2l6.2 11H1.8z"
      fill="none"
      stroke={color}
      strokeWidth="1.4"
      strokeLinejoin="round"
    />
    <path
      d="M8 6.6v3.2M8 11.6v.1"
      stroke={color}
      strokeWidth="1.5"
      strokeLinecap="round"
    />
  </svg>
);

const Diamond: React.FC<{ color: string }> = ({ color }) => (
  <svg width={14} height={14} viewBox="0 0 16 16" style={{ display: "block" }}>
    <path
      d="M8 1.8L14.2 8 8 14.2 1.8 8z"
      fill="none"
      stroke={color}
      strokeWidth="1.4"
      strokeLinejoin="round"
    />
  </svg>
);

const FilterIcon: React.FC<{ color: string }> = ({ color }) => (
  <svg width={12} height={12} viewBox="0 0 16 16" style={{ display: "block" }}>
    <path
      d="M2.5 4h11M4.5 8h7M6.5 12h3"
      stroke={color}
      strokeWidth="1.6"
      strokeLinecap="round"
    />
  </svg>
);
