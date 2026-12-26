import React from "react";
import type { AppProps } from "../RealWindow";
import { DeskGlass, Glass, glass, GlassButton, Glyph, CAPSULE, QUIET, Toolbar, TOOLBAR, usePal, type Pal } from "../mac";

// The "Layouts" page of an invented product's documentation in a web browser: a frosted top
// with the address field in the middle and the open tabs under it, through which the desktop's own colours show, so that it goes with the
// wallpaper (over the page's own green it did not), and a docs page in its own typeface with a side navigation,
// a table, a note and a code sample. The page follows the Mac's appearance, as most docs sites do.
// Like a responsive site, it drops its side navigation and header links as the window narrows.

const PAGE_FONT = '"Avenir Next", "Helvetica Neue", Helvetica, sans-serif';
const CODE_FONT = 'Menlo, "SF Mono", monospace';

type Page = {
  bg: string;
  text: string;
  text2: string;
  line: string;
  soft: string;
  brand: string;
  brandSoft: string;
  num: string;
  str: string;
};

const PAGE: Record<"light" | "dark", Page> = {
  light: {
    bg: "#FFFFFF",
    text: "#1D2024",
    text2: "#5C626B",
    line: "#E5E7EA",
    soft: "#F5F6F8",
    brand: "#0C7A6C",
    brandSoft: "#E7F3F1",
    num: "#B4561B",
    str: "#0C7A6C",
  },
  dark: {
    bg: "#17191D",
    text: "#E5E7EA",
    text2: "#9CA2AB",
    line: "#2B2E34",
    soft: "#1F2226",
    brand: "#4FC1AF",
    brandSoft: "#1A2C2A",
    num: "#E39A62",
    str: "#4FC1AF",
  },
};

const NAV: [string, string[]][] = [
  ["Getting started", ["Installation", "Quick start", "Project structure"]],
  [
    "Guides",
    ["Pages", "Layouts", "Partials", "Images", "Deploying"],
  ],
  ["Reference", ["Configuration file", "Command line", "Release notes"]],
];

const LAYOUTS: [string, string, string][] = [
  ["base", "3", "Most pages: header, content, footer"],
  ["post", "4", "Articles, with a table of contents"],
  ["landing", "2", "A full-width hero above the content"],
  ["docs", "3", "Navigation beside the content"],
];

/** The strip of tabs under the toolbar: their height, and where the page's own first line starts. */
const TAB_H = 28;
const PAGE_TOP = TOOLBAR + TAB_H + 8;

const TABS: { title: string; color: string }[] = [
  { title: "Layouts · Example Docs", color: "#0C7A6C" },
  { title: "Chapter 3 outline", color: "#D9822B" },
  { title: "City Library", color: "#5B63C9" },
];

export const BrowserApp: React.FC<AppProps> = ({ w, focused }) => {
  const pal = usePal();
  const pg = pal.dark ? PAGE.dark : PAGE.light;
  const sideButton = w >= 560;
  const wideRight = w >= 640;
  const shareButton = w >= 450;
  // The address field sits in the middle of the window when there is room, otherwise it fills the
  // space between the buttons.
  const leftEnd = 92 + (sideButton ? CAPSULE + 8 : 0) + 68 + 8;
  const rightStart = w - 10 - (wideRight ? 3 : shareButton ? 2 : 1) * 31 - 5 - 8;
  const want = Math.min(w * 0.46, 560);
  const half = Math.min(w / 2 - leftEnd, rightStart - w / 2, want / 2);
  const [fieldX, fieldW] =
    half * 2 >= want - 1
      ? [w / 2 - half, half * 2]
      : [leftEnd, rightStart - leftEnd];
  return (
    <>
      <div
        style={{
          position: "absolute",
          inset: 0,
          background: pg.bg,
          overflow: "hidden",
          fontFamily: PAGE_FONT,
          color: pg.text,
        }}
      >
        {/* The desktop, out of focus, behind the toolbar and the tabs. */}
        <div style={{ position: "absolute", left: 0, right: 0, top: 0, height: PAGE_TOP }}>
          <DeskGlass kind="soft" />
          <div style={{ position: "absolute", left: 0, right: 0, bottom: 0, height: 1, background: pal.dark ? "rgba(255,255,255,0.10)" : "rgba(14,24,48,0.13)" }} />
        </div>
        <div style={{ position: "absolute", left: 0, right: 0, top: PAGE_TOP, bottom: 0 }}>
          <SiteHeader w={w} pg={pg} />
          <div style={{ display: "flex", padding: `0 ${w >= 560 ? 28 : 20}px` }}>
            {w >= 760 && <SideNav pg={pg} />}
            <Article pg={pg} />
          </div>
        </div>
      </div>
      <Toolbar
        focused={focused}
        bg="none"
        left={
          <>
            {sideButton && <GlassButton glyph="sidebar" />}
            <Glass>
              <Glyph name="chevronLeft" size={16} color={pal.text} />
              <Glyph name="chevronRight" size={16} color={pal.text3} />
            </Glass>
          </>
        }
        right={
          <Glass>
            {shareButton && <Glyph name="share" size={17} color={pal.text} />}
            {wideRight && <Glyph name="plus" size={17} color={pal.text} />}
            <Tabs color={pal.text} />
          </Glass>
        }
      />
      <div
        style={{
          position: "absolute",
          left: fieldX,
          width: fieldW,
          top: (TOOLBAR - CAPSULE) / 2,
          height: CAPSULE,
          zIndex: 4,
          borderRadius: CAPSULE / 2,
          ...glass(pal),
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          padding: fieldW >= 250 ? "0 32px" : "0 12px",
          gap: 6,
          fontSize: 13.5,
          color: pal.text,
          whiteSpace: "nowrap",
          opacity: focused ? 1 : QUIET,
        }}
      >
        <Glyph name="lock" size={12} color={pal.text2} weight={1.6} />
        <span
          style={{ overflow: "hidden", textOverflow: "ellipsis", minWidth: 0 }}
        >
          example.com/docs/layouts
        </span>
        {fieldW >= 250 && (
          <div style={{ position: "absolute", right: 11, top: (CAPSULE - 2 - 15) / 2 }}>
            <Glyph name="reload" size={15} color={pal.text} />
          </div>
        )}
      </div>
      <TabStrip w={w} pal={pal} focused={focused} />
    </>
  );
};

/** The open tabs: capsules on the frosted top, the one in front white. */
const TabStrip: React.FC<{ w: number; pal: Pal; focused: boolean }> = ({ w, pal, focused }) => (
  <div style={{ position: "absolute", left: 10, right: 10, top: TOOLBAR - 2, height: TAB_H, zIndex: 4, display: "flex", gap: 6, opacity: focused ? 1 : QUIET }}>
    {TABS.slice(0, w >= 560 ? 3 : 2).map((tab, i) => (
      <div
        key={tab.title}
        style={{
          flex: 1,
          minWidth: 0,
          height: TAB_H,
          borderRadius: TAB_H / 2,
          padding: "0 12px",
          boxSizing: "border-box",
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          gap: 7,
          fontSize: 12,
          fontWeight: i === 0 ? 600 : 450,
          color: i === 0 ? pal.text : pal.text2,
          whiteSpace: "nowrap",
          ...(i === 0 ? glass(pal) : { background: pal.dark ? "rgba(255,255,255,0.06)" : "rgba(255,255,255,0.34)" }),
        }}
      >
        <span style={{ width: 11, height: 11, borderRadius: 3.5, background: tab.color, flexShrink: 0 }} />
        <span style={{ overflow: "hidden", textOverflow: "ellipsis" }}>{tab.title}</span>
      </div>
    ))}
  </div>
);

const SiteHeader: React.FC<{ w: number; pg: Page }> = ({ w, pg }) => (
  <div
    style={{
      height: 54,
      borderBottom: `1px solid ${pg.line}`,
      display: "flex",
      alignItems: "center",
      gap: 26,
      padding: `0 ${w >= 560 ? 28 : 20}px`,
      whiteSpace: "nowrap",
    }}
  >
    <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
      <svg
        width={20}
        height={20}
        viewBox="0 0 20 20"
        style={{ display: "block" }}
      >
        <rect
          x="1.5"
          y="2.5"
          width="17"
          height="15"
          rx="3.5"
          fill="none"
          stroke={pg.brand}
          strokeWidth="2"
        />
        <rect x="4.5" y="5.5" width="5" height="9" rx="1.2" fill={pg.brand} />
        <rect x="11.5" y="5.5" width="4" height="4" rx="1.1" fill={pg.brand} />
        <rect x="11.5" y="10.5" width="4" height="4" rx="1.1" fill={pg.brand} />
      </svg>
      <span style={{ fontSize: 17, fontWeight: 600, letterSpacing: "-0.01em" }}>
        Example
      </span>
      <span style={{ fontSize: 17, fontWeight: 500, color: pg.text2 }}>
        Docs
      </span>
    </div>
    {w >= 700 &&
      ["Guides", "Reference", "Examples", "Release notes"].map((l, i) => (
        <span
          key={l}
          style={{
            fontSize: 14,
            fontWeight: i === 0 ? 600 : 500,
            color: i === 0 ? pg.text : pg.text2,
          }}
        >
          {l}
        </span>
      ))}
    <div style={{ flex: 1 }} />
    {w >= 560 ? (
      <div
        style={{
          width: w >= 700 ? 190 : 170,
          height: 32,
          borderRadius: 8,
          border: `1px solid ${pg.line}`,
          background: pg.soft,
          display: "flex",
          alignItems: "center",
          gap: 7,
          padding: "0 6px 0 10px",
          boxSizing: "border-box",
          fontSize: 14,
          color: pg.text2,
        }}
      >
        <Glyph name="search" size={13} color={pg.text2} />
        <span style={{ flex: 1 }}>Search docs</span>
        <span
          style={{
            fontSize: 11.5,
            fontWeight: 500,
            padding: "1px 5px",
            borderRadius: 4,
            border: `1px solid ${pg.line}`,
            background: pg.bg,
          }}
        >
          ⌘K
        </span>
      </div>
    ) : (
      <>
        <Glyph name="search" size={17} color={pg.text2} />
        <svg
          width={18}
          height={18}
          viewBox="0 0 18 18"
          style={{ display: "block" }}
        >
          <path
            d="M3 5h12M3 9h12M3 13h12"
            stroke={pg.text}
            strokeWidth="1.6"
            strokeLinecap="round"
          />
        </svg>
      </>
    )}
  </div>
);

const SideNav: React.FC<{ pg: Page }> = ({ pg }) => (
  <div
    style={{
      width: 196,
      flexShrink: 0,
      paddingTop: 26,
      marginRight: 36,
      fontSize: 14,
    }}
  >
    {NAV.map(([group, items]) => (
      <div key={group} style={{ marginBottom: 20 }}>
        <div style={{ fontWeight: 600, marginBottom: 6, fontSize: 13.5 }}>
          {group}
        </div>
        {items.map((it) => {
          const on = it === "Layouts";
          return (
            <div
              key={it}
              style={{
                padding: "5px 10px",
                marginLeft: -10,
                borderRadius: 6,
                color: on ? pg.brand : pg.text2,
                fontWeight: on ? 600 : 500,
                background: on ? pg.brandSoft : undefined,
                whiteSpace: "nowrap",
              }}
            >
              {it}
            </div>
          );
        })}
      </div>
    ))}
  </div>
);

const Code: React.FC<{ pg: Page; children: React.ReactNode }> = ({
  pg,
  children,
}) => (
  <code
    style={{
      fontFamily: CODE_FONT,
      fontSize: "0.84em",
      padding: "1px 5px",
      borderRadius: 4,
      background: pg.soft,
      border: `1px solid ${pg.line}`,
      whiteSpace: "nowrap",
    }}
  >
    {children}
  </code>
);

const Article: React.FC<{ pg: Page }> = ({ pg }) => {
  const p: React.CSSProperties = {
    margin: "0 0 14px",
    fontSize: 15,
    lineHeight: 1.65,
  };
  const h2: React.CSSProperties = {
    margin: "28px 0 8px",
    fontSize: 21,
    fontWeight: 600,
    letterSpacing: "-0.01em",
  };
  const cell: React.CSSProperties = {
    padding: "8px 12px",
    borderBottom: `1px solid ${pg.line}`,
    textAlign: "left",
  };
  return (
    <div style={{ flex: 1, minWidth: 0, maxWidth: 660, paddingTop: 24 }}>
      <div
        style={{
          display: "flex",
          alignItems: "center",
          gap: 6,
          fontSize: 13,
          color: pg.text2,
          fontWeight: 500,
        }}
      >
        Guides
        <Glyph name="chevronRight" size={9} color={pg.text2} weight={1.6} />
        <span style={{ color: pg.text }}>Layouts</span>
      </div>
      <h1
        style={{
          margin: "8px 0 10px",
          fontSize: 34,
          lineHeight: 1.15,
          fontWeight: 600,
          letterSpacing: "-0.015em",
        }}
      >
        Layouts
      </h1>
      <p style={{ ...p, fontSize: 17, lineHeight: 1.55, color: pg.text2 }}>
        A layout is the frame around your pages: the header, the footer and the
        regions in between; each page names its layout, and the build fills in
        the rest
      </p>
      <h2 style={h2}>Built-in layouts</h2>
      <p style={p}>
        Every new site comes with four layouts: pick one in a page's front
        matter, or set a default in the configuration file
      </p>
      <table
        style={{
          width: "100%",
          borderCollapse: "collapse",
          fontSize: 14,
          lineHeight: 1.4,
          margin: "4px 0 18px",
          border: `1px solid ${pg.line}`,
        }}
      >
        <thead>
          <tr style={{ background: pg.soft }}>
            <th style={{ ...cell, fontWeight: 600 }}>Layout</th>
            <th style={{ ...cell, fontWeight: 600 }}>Regions</th>
            <th style={{ ...cell, fontWeight: 600 }}>Good for</th>
          </tr>
        </thead>
        <tbody>
          {LAYOUTS.map(([name, zones, use]) => (
            <tr key={name}>
              <td style={{ ...cell, whiteSpace: "nowrap" }}>
                <Code pg={pg}>{name}</Code>
              </td>
              <td style={cell}>{zones}</td>
              <td style={{ ...cell, color: pg.text2 }}>{use}</td>
            </tr>
          ))}
        </tbody>
      </table>
      <div
        style={{
          display: "flex",
          gap: 10,
          padding: "12px 14px",
          borderRadius: 8,
          background: pg.brandSoft,
          borderLeft: `3px solid ${pg.brand}`,
          fontSize: 14.5,
          lineHeight: 1.6,
          marginBottom: 6,
        }}
      >
        <div>
          <span style={{ fontWeight: 600, color: pg.brand }}>Note </span>
          Layouts are plain HTML templates: change one and every page that uses
          it updates on the next build
        </div>
      </div>
      <h2 style={h2}>Defining your own</h2>
      <p style={p}>
        Add a template to <Code pg={pg}>layouts/</Code> and list it under{" "}
        <Code pg={pg}>[[layout]]</Code> in <Code pg={pg}>site.toml</Code>;
        regions are the named slots a page can fill
      </p>
      <div
        style={{
          border: `1px solid ${pg.line}`,
          borderRadius: 8,
          overflow: "hidden",
          marginBottom: 16,
        }}
      >
        <div
          style={{
            display: "flex",
            justifyContent: "space-between",
            padding: "6px 14px",
            background: pg.soft,
            borderBottom: `1px solid ${pg.line}`,
            fontSize: 12.5,
            color: pg.text2,
            fontWeight: 500,
          }}
        >
          <span>site.toml</span>
          <span>Copy</span>
        </div>
        <pre
          style={{
            margin: 0,
            padding: "12px 14px",
            fontFamily: CODE_FONT,
            fontSize: 13,
            lineHeight: 1.6,
            color: pg.text,
            whiteSpace: "pre",
            overflow: "hidden",
          }}
        >
          <span style={{ color: pg.text2 }}>[[layout]]</span>
          {"\n"}name = <span style={{ color: pg.str }}>"notes"</span>
          {"\n"}file = <span style={{ color: pg.str }}>"layouts/notes.html"</span>
          {"\n"}regions = [<span style={{ color: pg.str }}>"header"</span>,{" "}
          <span style={{ color: pg.str }}>"main"</span>,{" "}
          <span style={{ color: pg.str }}>"aside"</span>]{"\n"}width ={" "}
          <span style={{ color: pg.num }}>720</span>
        </pre>
      </div>
      <p style={p}>
        Run <Code pg={pg}>example build</Code> and the pages that name it pick
        up the new layout
      </p>
      <h2 style={h2}>Regions</h2>
      <p style={p}>
        A page fills a region with a block of the same name; regions a page
        leaves empty are dropped from the output, with no gaps left behind
      </p>
    </div>
  );
};

const Tabs: React.FC<{ color: string }> = ({ color }) => (
  <svg width={16} height={16} viewBox="0 0 16 16" style={{ display: "block" }}>
    <rect
      x="1.8"
      y="4.2"
      width="9.6"
      height="9.6"
      rx="2"
      fill="none"
      stroke={color}
      strokeWidth="1.4"
    />
    <path
      d="M4.6 2.2h7.2a2 2 0 0 1 2 2v7.2"
      fill="none"
      stroke={color}
      strokeWidth="1.4"
      strokeLinecap="round"
    />
  </svg>
);
