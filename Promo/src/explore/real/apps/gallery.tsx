import React from "react";
import { Img, staticFile } from "remotion";
import type { AppProps } from "../RealWindow";
import { fade, Glass, GlassButton, GlassDivider, Glyph, secondLine, Sidebar, SideHeading, SideRow, Toolbar, TOOLBAR, ToolbarGround, usePal, type GlyphName } from "../mac";

// A photo library, laid out as the Mac's own: the sidebar with Library, the pinned places and the albums; a tight square grid that runs up under
// the frosted toolbar, no day headings; the title with the days in view, and the round buttons. The crops vary, and the same picture never sits
// beside itself.

/** The photographs (public/studio/library, squares), in the order they were taken. Sources and licences: THIRD-PARTY.md. */
const SHOTS = ["latte", "street", "dahlias", "pancakes", "harbour", "lane", "berries", "boat", "gerbera", "cup", "kayaks", "treetops", "mist", "glacier", "falls", "canopy", "poppies", "clouds", "canoe", "evening", "blossom", "lake", "cocoa", "woods", "masts", "shore", "salad", "cortado"];

/** Crop (percent) and zoom of a picture when it comes round again. */
const CROPS: [number, number, number][] = [
  [50, 50, 1],
  [22, 60, 1.35],
  [80, 40, 1.5],
];

/** The film's day is Thursday 17 December 2026: the days in view. */
const DAYS = "15–17 Dec 2026";
const PINNED: [GlyphName, string][] = [["heart", "Favourites"], ["saved", "Recently Saved"], ["map", "Map"], ["video", "Videos"], ["capture", "Screenshots"], ["face", "People"], ["trash", "Recently Deleted"]];
/** An album shows its first picture. */
const ALBUMS: [string, string][] = [["harbour", "Coast walk"], ["lane", "Lisbon, May"], ["blossom", "Spring"], ["latte", "Coffee"], ["glacier", "Mountains"]];

const GAP = 1.5;

export const GalleryApp: React.FC<AppProps> = ({ w, h, focused }) => {
  const pal = usePal();
  const side = w >= 560;
  const sideW = side ? (w >= 760 ? 216 : 190) : 0;
  const cw = w - sideW;
  const cols = Math.max(3, Math.round(cw / 128));
  const cell = (cw - (cols - 1) * GAP) / cols;
  // Scrolled a little: the first row runs up under the toolbar, to the window's upper edge.
  const first = TOOLBAR - cell * 0.44;
  const cells: { i: number; x: number; y: number }[] = [];
  for (let r = first > 0 ? -1 : 0; first + r * (cell + GAP) < h; r++) for (let c = 0; c < cols; c++) cells.push({ i: (r + 1) * cols + c + (r < 0 ? 17 : 0), x: sideW + c * (cell + GAP), y: first + r * (cell + GAP) });
  // One of the second row, away from the window's edges.
  const chosen = 2 * cols + Math.min(2, cols - 2);
  const deep = sideW >= 210;
  const row = (glyph: GlyphName, label: string, on = false, end?: React.ReactNode) => <SideRow key={label} icon={<Glyph name={glyph} size={deep ? 20 : 18} color={pal.accent} weight={1.25} />} label={label} on={on} end={end} indent={deep ? 12 : 0} />;
  const glyph = (name: GlyphName, size = 18) => <Glyph name={name} size={size} color={pal.text} />;
  return (
    <>
      {cells.map((c) => (
        <Thumb key={`${c.x}-${c.y}`} {...c} size={cell} selected={c.i === chosen} favourite={c.i === cols + 1 || c.i === 4 * cols + 1} focused={focused} />
      ))}
      {/* The frosted toolbar: the pictures under it out of focus and paler, palest where the title stands. */}
      <div style={{ position: "absolute", left: sideW, right: 0, top: 0, height: TOOLBAR, overflow: "hidden", background: pal.bg }}>
        <div style={{ position: "absolute", left: -sideW, top: 0, width: w, height: TOOLBAR + 60, filter: "blur(13px)" }}>
          {cells.filter((c) => c.y < TOOLBAR + 30).map((c) => (
            <Thumb key={`${c.x}-${c.y}`} {...c} size={cell + GAP} />
          ))}
        </div>
        <div style={{ position: "absolute", inset: 0, background: `linear-gradient(90deg, ${fade(pal.bg, 0.84)}, ${fade(pal.bg, 0.78)} ${side ? 120 : 200}px, ${fade(pal.bg, 0.58)} ${side ? 230 : 310}px)` }} />
        <ToolbarGround bg="transparent" />
      </div>
      {side && (
        <Sidebar w={sideW} focused={focused} buttons={deep && <GlassButton glyph="sidebar" />}>
          {row("photo", "Library", true)}
          {row("stack", "Collections")}
          <SideHeading>Pinned</SideHeading>
          {PINNED.map(([g, label]) => row(g, label, false, label === "Recently Deleted" ? <Glyph name="lock" size={12} color="rgba(0,0,0,0.34)" weight={1.8} /> : undefined))}
          <SideHeading>Albums</SideHeading>
          {row("stack", "All Albums")}
          {ALBUMS.map(([src, label]) => (
            <SideRow key={label} indent={deep ? 12 : 0} label={label} icon={<Img src={staticFile(`studio/library/${src}.jpg`)} style={{ width: deep ? 21 : 18, height: deep ? 21 : 18, borderRadius: 4.5, objectFit: "cover", display: "block", flexShrink: 0 }} />} />
          ))}
          <SideHeading>Sharing</SideHeading>
          {row("stack", "Shared Albums")}
        </Sidebar>
      )}
      <Toolbar
        focused={focused}
        controls={!side}
        from={side ? sideW + 12 : 92}
        bg="none"
        title="Library"
        subtitle={<span style={{ color: focused ? "rgba(0,0,0,0.62)" : secondLine(pal, focused) }}>{DAYS}</span>}
        right={
          <>
            {/* (All of them only in a wide window: the closed pill of a zone lies over the row's middle.) */}
            {w >= 1000 && (
              <Glass pad={11} style={{ gap: 13 }}>
                <svg width={15} height={16} viewBox="0 0 15 16"><path d="M1.5 8h12" stroke={pal.text} strokeWidth="1.5" strokeLinecap="round" /></svg>
                <GlassDivider />
                {glyph("plus", 16)}
              </Glass>
            )}
            {cw > 560 && (
              <Glass pad={13} style={{ gap: 6, fontSize: 13.5, fontWeight: 500, color: pal.text, whiteSpace: "nowrap" }}>
                All Photos
                <Glyph name="updown" size={12} color={pal.text} weight={1.8} />
              </Glass>
            )}
            {cw > 460 && (
              <Glass pad={10} style={{ gap: 17 }}>
                {glyph("aspect")}
                {glyph("filter")}
                {glyph("ellipsis")}
              </Glass>
            )}
            <GlassButton glyph="share" />
            {cw > 330 && <GlassButton glyph="search" />}
          </>
        }
      />
    </>
  );
};

const Thumb: React.FC<{ i: number; x: number; y: number; size: number; selected?: boolean; favourite?: boolean; focused?: boolean }> = ({ i, x, y, size, selected = false, favourite = false, focused = false }) => {
  const pal = usePal();
  const src = SHOTS[i % SHOTS.length];
  const [px, py, z] = CROPS[Math.floor(i / SHOTS.length) % CROPS.length];
  return (
    <div style={{ position: "absolute", left: x, top: y, width: size, height: size, borderRadius: 3, overflow: "hidden", background: pal.fill }}>
      <Img src={staticFile(`studio/library/${src}.jpg`)} style={{ width: "100%", height: "100%", objectFit: "cover", scale: String(z), transformOrigin: `${px}% ${py}%`, display: "block" }} />
      {favourite && (
        <svg width={14} height={14} viewBox="0 0 16 16" style={{ position: "absolute", left: 6, bottom: 6 }}>
          <path d="M8 13.6C3.4 10.4 1.8 8.1 1.8 5.7 1.8 3.8 3.3 2.4 5 2.4c1.3 0 2.3.7 3 1.8.7-1.1 1.7-1.8 3-1.8 1.7 0 3.2 1.4 3.2 3.3 0 2.4-1.6 4.7-6.2 7.9z" fill="#FFFFFF" stroke="rgba(0,0,0,0.25)" strokeWidth={0.6} />
        </svg>
      )}
      {selected && <div style={{ position: "absolute", inset: 0, borderRadius: 3, boxShadow: `inset 0 0 0 3px ${focused ? pal.accent : pal.dark ? "#6E6E73" : "#AEAEB2"}, inset 0 0 0 4.25px #FFFFFF` }} />}
    </div>
  );
};
