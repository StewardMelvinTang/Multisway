import React from "react";
import { clamp, type Rect } from "../lib/motion";
import type { AppProps } from "../explore/real/RealWindow";
import { CAPSULE, CAPSULE_GAP, Glass, GlassButton, GlassDivider, Glyph, QUIET, SideHeading, SideRow, SidebarGround, SIDE_ROW, TOOLBAR, ToolbarGround, TrafficLights, usePal } from "../explore/real/mac";
import { HERO, Photo, PHOTOS, photoRadius, RATIO } from "./photo";

// ---------------------------------------------------------------- the folder of photographs
//
// The inside of the free window that Move carries and resizes and from which Files takes a photograph, so that no
// new window has to open for it. It is a file window, "Coast walk": six photographs in two columns.
//
// The window has three sizes in the film (move.tsx): 360 x 250, 478 x 514, 616 x 744. In the first pull the photographs grow with it.
// In the second they keep their size, and the room that opens is the sidebar's: it comes in from the left exactly as fast as
// the window gets wider, so nothing changes its arrangement and no name is ever set anew. All of it follows from the width alone.

/** The widths between which the sidebar comes in: the window's sizes before and after Move's second pull, so it starts and stops with the hand. */
const SIDE_FROM = 478, SIDE_TO = 616;
/** The sidebar's right edge when it is in. */
const SIDE = 156;
const PAD = 18, GAP = 16;
/** The first row's upper edge; the room for a name under a photograph, and to the next row. */
const TOP = TOOLBAR + 8, NAME = 26, ROWS = 18;

const sideOf = (w: number) => SIDE * clamp((w - SIDE_FROM) / (SIDE_TO - SIDE_FROM));

/** Where each photograph lies in the window (points from its upper left corner; `r`: its corner radius), for a window of this size. */
export function photoRect(w: number): (Rect & { r: number })[] {
  const side = sideOf(w);
  const col = (w - side - 2 * PAD - GAP) / 2;
  const tall = col / RATIO;
  return PHOTOS.map((_, i) => ({ x: side + PAD + (i % 2) * (col + GAP), y: TOP + Math.floor(i / 2) * (tall + NAME + ROWS), w: col, h: tall, r: photoRadius(col) }));
}

/**
 * What the pointer does to the photograph it takes. `chosen` 0 to 1: it is selected, as a click does (a plate behind it, its name on the
 * accent). `held` 0 to 1: it is in the hand, and its place in the folder is dimmed. Give it round the window: `<FolderHand.Provider value={...}>`.
 */
export type Hand = { chosen: number; held: number };
export const FolderHand = React.createContext<Hand>({ chosen: 0, held: 0 });

const smooth = (v: number, a: number, b: number) => {
  const u = clamp((v - a) / (b - a));
  return u * u * (3 - 2 * u);
};

const PLACES = [["clock", "Recents"], ["grid", "Desktop"], ["doc", "Documents"], ["tray", "Downloads"], ["photo", "Pictures"]] as const;
const TAGS = [["#0A84FF", "Trips"], ["#30B95C", "Home"], ["#F5A524", "To print"]] as const;

export const FolderInside: React.FC<AppProps> = ({ w, focused }) => {
  const pal = usePal();
  const { chosen, held } = React.useContext(FolderHand);
  const side = sideOf(w);
  const rects = photoRect(w);
  // The toolbar's own start: behind the window's controls, then pushed on by the sidebar's edge.
  const from = Math.max(87, side + 12);
  // What the toolbar has no room for in the small window opens out of its neighbours as the window gets wider.
  const list = smooth(w, 366, 420), share = smooth(w, 396, 462);
  const quiet = focused ? 1 : QUIET;
  return (
    <>
      <div style={{ position: "absolute", inset: 0, background: pal.bg }}>
        {rects.map((r, i) => {
          const on = i === HERO ? clamp(chosen) : 0;
          const p = PHOTOS[i];
          return (
            <React.Fragment key={p.name}>
              {on > 0.001 && <div style={{ position: "absolute", left: 0, top: 0, width: r.w + 14, height: r.h + 14, borderRadius: r.r + 7, transform: `translate(${r.x - 7}px, ${r.y - 7}px)`, background: pal.selSoft, opacity: on }} />}
              <Photo i={i} x={r.x + r.w / 2} y={r.y + r.h / 2} w={r.w} dim={i === HERO ? held : 0} />
              <div style={{ position: "absolute", left: 0, top: 0, width: 0, height: 0, transform: `translate(${r.x + r.w / 2}px, ${r.y + r.h + 17}px)` }}>
                <div style={{ position: "absolute", translate: "-50% -50%", whiteSpace: "nowrap", fontSize: 13.5, lineHeight: "18px", fontWeight: 510, letterSpacing: "-0.005em", color: on > 0.5 ? "#FFFFFF" : pal.text }}>
                  {on > 0.001 && <div style={{ position: "absolute", inset: "-1px -7px", borderRadius: 6, background: pal.accent, opacity: on }} />}
                  <span style={{ position: "relative" }}>{p.name}</span>
                </div>
              </div>
            </React.Fragment>
          );
        })}
      </div>

      {side > 0 && (
        <div style={{ position: "absolute", left: 0, top: 0, bottom: 0, width: SIDE, transform: `translateX(${side - SIDE}px)`, overflow: "hidden" }}>
          <SidebarGround x={side - SIDE} />
          {/* (Its words come on when most of it is in: until then they would be cut by the window's edge.) */}
          <div style={{ position: "absolute", left: 0, right: 0, top: TOOLBAR - 6, opacity: smooth(side / SIDE, 0.64, 0.97) }}>
            <SideHeading>Favourites</SideHeading>
            {PLACES.map(([glyph, label]) => (
              <SideRow key={label} glyph={glyph} label={label} on={label === "Pictures"} />
            ))}
            <SideHeading>Tags</SideHeading>
            {TAGS.map(([colour, label]) => (
              <div key={label} style={{ height: SIDE_ROW, margin: "0 10px", padding: "0 6px", display: "flex", alignItems: "center", gap: 7, fontSize: 13, color: pal.text, whiteSpace: "nowrap" }}>
                <div style={{ width: 17, display: "flex", justifyContent: "center" }}>
                  <div style={{ width: 11, height: 11, borderRadius: 6, background: colour }} />
                </div>
                {label}
              </div>
            ))}
          </div>
        </div>
      )}
      <ToolbarGround bg="transparent" left={side} />
      <TrafficLights focused={focused} cy={TOOLBAR / 2} />

      <div style={{ position: "absolute", left: 0, top: 0, height: TOOLBAR, transform: `translateX(${from}px)`, display: "flex", alignItems: "center", gap: 10, whiteSpace: "nowrap", opacity: quiet }}>
        <Glass>
          <Glyph name="chevronLeft" size={17} color={pal.text} />
          <GlassDivider />
          <Glyph name="chevronRight" size={17} color={pal.text3} />
        </Glass>
        <span style={{ fontSize: 14.5, fontWeight: 700, letterSpacing: "-0.01em" }}>Coast walk</span>
      </div>
      <div style={{ position: "absolute", right: 10, top: 0, height: TOOLBAR, display: "flex", alignItems: "center", opacity: quiet }}>
        <Glass pad={4} style={{ gap: 0 }}>
          <div style={{ width: 28 + 10 * list, height: 28, borderRadius: 14, background: "rgba(14,24,48,0.12)", boxShadow: "inset 0 0.75px 0 rgba(14,24,48,0.10), inset 0 -0.75px 0 rgba(255,255,255,0.55)", display: "flex", alignItems: "center", justifyContent: "center" }}>
            <Glyph name="grid" size={16} color={pal.text} />
          </div>
          <div style={{ width: 38 * list, height: 28, overflow: "hidden", display: "flex", alignItems: "center", justifyContent: "center", opacity: list }}>
            <Glyph name="list" size={17} color={pal.text} />
          </div>
        </Glass>
        {/* (It grows out of the gap; nothing of it is drawn while there is no room for it.) */}
        <div style={{ width: (CAPSULE + CAPSULE_GAP) * share, height: CAPSULE, position: "relative" }}>
          {share > 0.001 && (
            <div style={{ position: "absolute", right: 0, top: 0, scale: String(0.6 + 0.4 * share), opacity: smooth(share, 0.55, 1), transformOrigin: "100% 50%" }}>
              <GlassButton glyph="share" />
            </div>
          )}
        </div>
        <div style={{ marginLeft: CAPSULE_GAP }}>
          <GlassButton glyph="search" />
        </div>
      </div>
    </>
  );
};
