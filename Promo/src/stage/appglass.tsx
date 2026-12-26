import React, { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { continueRender, delayRender } from "remotion";
import { ACCENT, FONT, UI } from "../theme";

// The glass Multisway's own bars are made of since December 2026: macOS's Liquid Glass with no colour of its own (Opacity 0 %),
// its lit edge on, light appearance. Drawn from pictures of the real one:
//
// - It lifts what is behind it: a dark window (0.16) comes out as 0.51, a middle grey (0.54) as 0.74, white as white. That is even light
//   (`LIGHT`) and the rest of what is behind: a part of it seen through (`NEAR`), a larger part as a wide, soft glow of the surroundings
//   (`WIDE`), its colours kept as strong as they are (the lift alone would wash them out).
// - Over the last nine points towards the rim it looks up to fourteen points further in (`BEVEL`, `REACH`), as a round edge does.
// - A bright line runs along its upper and lower edge and thins out at the ends; outside it lies a hair of shade.
//
// The film shows it at an Opacity of 25 %, which is calmer than fully clear glass: the light grey the app then lays under a pill's glass and
// over a tab bar's (`PALE`), and a calmer lit edge (`SHINE`).
//
// Two things blind a backdrop filter, and it then shows a clear sheet:
// - a faded parent: whatever draws glass fades glass and words each for itself (`show`);
// - a plain box between the glass and the stage's Layer (Stage3D.tsx): the browser draws such a box as a picture of its own. Every
//   box round a piece of glass, up to the Layer, takes `DEEP`.

const NEAR = 0.24;
const WIDE = 0.33;
const LIGHT = 0.43;
/** The app's Opacity setting at 25 %, as a pale sheet over the glass: how dense on a tab bar and on a pill (StackBar.swift: 0.76 o over the one, 0.88 o (2 - o) under the other). */
const PALE = { strip: 0.19, pill: 0.385 };
/** The strength of the lit edge. */
const SHINE = 0.78;
/** How soft the seen-through part is (points). The real glass is clearer; in the film no letter behind a bar may be readable, only colours and shapes. */
const SOFT = 5.5;
const BEVEL = 9;
const REACH = 14;
/** The radius of the pieces beside the round top corners of the window under a tab bar (StackBar.swift, `TabStripShape`). */
export const FILLER = 16;

/** For every box between a Layer and a piece of glass (see above). */
export const DEEP: React.CSSProperties = { transformStyle: "preserve-3d" };

const maps = new Map<string, string>();

/**
 * Where each point of the glass looks (red: to the right, green: down; 128: straight through; full scale `REACH` points).
 * `open`: the lower edge is no edge (a tab bar, which lies on its window).
 */
function bend(w: number, h: number, top: number, bottom: number, open: boolean): string {
  const key = [w, h, top.toFixed(1), bottom.toFixed(1), open].join(" ");
  const known = maps.get(key);
  if (known) return known;
  const c = document.createElement("canvas");
  c.width = w;
  c.height = h;
  const g = c.getContext("2d")!;
  const im = g.createImageData(w, h);
  const low = open ? h + 200 : h;
  const bevel = Math.min(BEVEL, h / 2);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const px = x + 0.5, py = y + 0.5;
      const r = Math.max(bevel, py < low / 2 ? top : bottom);
      // The nearest point of the flat middle, and the way out from it.
      const mx = Math.min(w - r, Math.max(r, px)), my = Math.min(low - r, Math.max(r, py));
      const dx = px - mx, dy = py - my;
      const d = Math.hypot(dx, dy) || 1e-6;
      const u = Math.min(1, Math.max(0, (r - d) / bevel)); // 0 at the rim, 1 where the glass is flat
      const steep = d < 1e-5 ? 0 : 1 - Math.sqrt(1 - (1 - u) ** 2);
      const k = (y * w + x) * 4;
      im.data[k] = Math.round(128 - (dx / d) * steep * 127);
      im.data[k + 1] = Math.round(128 - (dy / d) * steep * 127);
      im.data[k + 2] = 128;
      im.data[k + 3] = 255;
    }
  }
  g.putImageData(im, 0, 0);
  const url = c.toDataURL();
  if (maps.size > 400) maps.clear();
  maps.set(key, url);
  return url;
}

/**
 * True once the browser has the map. It loads even a picture that is written out in the page a moment later than the page itself, and in
 * a layer with depth it then goes on filtering without it (the glass is a clear sheet): so the frame waits for the map, and the
 * filter gets a new name when it is there, which makes the browser look again.
 */
function useLoaded(url: string): boolean {
  const [have, setHave] = useState("");
  const wait = useRef<number | null>(null);
  const go = () => {
    if (wait.current !== null) continueRender(wait.current);
    wait.current = null;
  };
  useLayoutEffect(() => {
    if (!url || have === url) return;
    let live = true;
    if (wait.current === null) wait.current = delayRender("the glass's map");
    const im = new Image();
    im.onload = im.onerror = () => live && setHave(url);
    im.src = url;
    return () => {
      live = false;
    };
  }, [url, have]);
  useEffect(() => {
    if (!url || have === url) go();
  });
  useEffect(() => go, []);
  return have === url;
}

/** The filter of a piece of glass `w` x `h`: what is behind it, bent, softened and lifted. `children`: gives the picture `bent`. */
const Lens: React.FC<{ id: string; w: number; h: number; children: React.ReactNode }> = ({ id, w, h, children }) => (
  <filter id={id} x={0} y={0} width={w} height={h} filterUnits="userSpaceOnUse" primitiveUnits="userSpaceOnUse" colorInterpolationFilters="sRGB">
    {children}
    <feColorMatrix in="bent" type="saturate" values="2.1" result="rich" />
    <feGaussianBlur in="rich" stdDeviation={SOFT} result="n" />
    <feGaussianBlur in="rich" stdDeviation={16} result="w" />
    {/* A blur is half empty at the rim, where the sharp picture would show through: made whole again. */}
    <feComponentTransfer in="n" result="near">
      <feFuncA type="linear" slope={4} intercept={0} />
    </feComponentTransfer>
    <feComponentTransfer in="w" result="wide">
      <feFuncA type="linear" slope={4} intercept={0} />
    </feComponentTransfer>
    <feComposite in="near" in2="wide" operator="arithmetic" k1={0} k2={NEAR} k3={WIDE} k4={LIGHT} />
  </filter>
);

/**
 * The piece of a tab bar beside its window's upper corner: a square with a round bite out of it (`corner-shape: scoop`; a mask or a
 * clip-path is not cut out of glass on a leaning screen). It is made of the colour at its own outer corner, the only part of it
 * that is always outside the window.
 */
const Piece: React.FC<{ id: string; x: number; y: number; f: number; right?: boolean; show: number }> = ({ id, x, y, f, right = false, show }) => (
  <>
    <svg width={0} height={0} style={{ position: "absolute" }}>
      <Lens id={id} w={f} h={f}>
        <feFlood x={right ? f - 2 : 0} y={0} width={2} height={2} floodColor="#fff" result="corner" />
        <feComposite in="SourceGraphic" in2="corner" operator="in" result="spot" />
        <feGaussianBlur in="spot" stdDeviation={f * 0.6} result="spread" />
        <feComponentTransfer in="spread" result="bent">
          <feFuncA type="linear" slope={4000} intercept={0} />
        </feComponentTransfer>
      </Lens>
    </svg>
    <div style={{ position: "absolute", left: x, top: y, width: f, height: f, opacity: show, backdropFilter: `url(#${id})`, borderRadius: right ? `0 0 0 ${f}px` : `0 0 ${f}px 0`, cornerShape: "scoop", background: `rgba(246,247,250,${PALE.strip})` } as React.CSSProperties} />
  </>
);

export type AppGlassProps = {
  w: number;
  h: number;
  /** Corner radius; the upper and the lower corners may differ while a tab bar becomes a pill. */
  r: number | { top: number; bottom: number };
  /** 0..1: how far it is there. */
  show?: number;
  /** The tab bar's pieces beside the window's corners: 1 there, 0 gone. */
  fillers?: number;
  /** How much of those pieces is to be seen (they keep their size): none under a bar that does not lie on its window. */
  pieces?: number;
  /** The shade under it (the pill: 1, the tab bar: 0). (On a Mac with a touchscreen the app's pill has none. The film keeps it: on white windows the pill was hardly to be seen without.) */
  shadow?: number;
};

/** A piece of the app's glass, lying at its parent's upper left corner. */
export const AppGlass: React.FC<AppGlassProps> = ({ w, h, r, show = 1, fillers = 0, pieces = 1, shadow = 1 }) => {
  const name = `ag${useId().replace(/[^a-zA-Z0-9]/g, "")}`;
  const gone = show <= 0.001 || w < 2 || h < 2;
  const { top, bottom } = typeof r === "number" ? { top: r, bottom: r } : r;
  const foot = fillers > 0.02 ? FILLER * fillers : 0;
  const map = gone ? "" : bend(Math.round(w), Math.round(h), top, bottom, foot > 0);
  const id = `${name}${useLoaded(map) ? "b" : "a"}`;
  if (gone) return null;
  const round = `${top}px ${top}px ${bottom}px ${bottom}px`;
  const box: React.CSSProperties = { position: "absolute", left: 0, top: 0, width: w, height: h + foot };
  return (
    <>
      <svg width={0} height={0} style={{ position: "absolute" }}>
        <Lens id={id} w={w} h={h}>
          <feImage href={map} x={0} y={0} width={w} height={h} preserveAspectRatio="none" result="map" />
          <feDisplacementMap in="SourceGraphic" in2="map" scale={REACH * 2} xChannelSelector="R" yChannelSelector="G" result="bent" />
        </Lens>
      </svg>
      <div
        style={{
          ...box,
          height: h,
          opacity: show,
          borderRadius: round,
          backdropFilter: `url(#${id})`,
          background: `linear-gradient(180deg, rgba(255,255,255,0.05), rgba(255,255,255,0) 45%, rgba(24,34,58,0.035)), rgba(246,247,250,${(PALE.strip + (PALE.pill - PALE.strip) * Math.min(1, shadow)).toFixed(4)})`,
          boxShadow: shadow > 0.001 ? `0 0 0 0.5px rgba(20,26,40,${0.2 * shadow}), 0 2px 14px rgba(0,0,0,${0.2 * shadow}), 0 5px 22px rgba(0,0,0,${0.06 * shadow})` : undefined,
        }}
      />
      {foot > 0 && pieces > 0.002 && (
        <>
          <Piece id={`${name}l`} x={0} y={h} f={foot} show={show * pieces} />
          <Piece id={`${name}r`} x={w - foot} y={h} f={foot} right show={show * pieces} />
        </>
      )}
      {/* The lit edge. A tab bar has none below: there its window begins. */}
      <div style={{ ...box, overflow: foot > 0 ? "hidden" : undefined, opacity: show * SHINE }}>
        <div
          style={{
            position: "absolute",
            left: 0,
            top: 0,
            width: w,
            height: h + (foot > 0 ? 40 : 0),
            boxSizing: "border-box",
            borderRadius: foot > 0 ? `${top}px ${top}px 0 0` : round,
            padding: 0.75,
            background:
              foot > 0
                ? `linear-gradient(180deg, rgba(255,255,255,0.95) 0, rgba(255,255,255,0.4) ${top * 0.7}px, rgba(255,255,255,0.22) ${h}px, rgba(255,255,255,0) ${h + foot}px)`
                : "linear-gradient(180deg, rgba(255,255,255,1) 0%, rgba(255,255,255,0.34) 30%, rgba(255,255,255,0.3) 66%, rgba(255,255,255,0.95) 100%)",
            maskImage: "linear-gradient(#000, #000), linear-gradient(#000, #000)",
            maskClip: "content-box, border-box",
            maskComposite: "exclude",
          }}
        />
        {foot === 0 && <div style={{ position: "absolute", inset: 0, borderRadius: round, boxShadow: "inset 0 1.5px 2.5px rgba(255,255,255,0.35), inset 0 -1.5px 2.5px rgba(255,255,255,0.25)" }} />}
      </div>
    </>
  );
};

type Sign = "close" | "pill" | "strip";
/**
 * The signs on the round buttons, drawn round the middle in points: SF Symbols' `xmark`, and for the change of style a capsule on
 * the tab bar and a bar over a window on the pill (`capsule`, `menubar.rectangle`).
 */
const SignOf: React.FC<{ sign: Sign; d: number; size: number }> = ({ sign, d, size }) => {
  const s = size / 2;
  return (
    <svg viewBox={`${-d / 2} ${-d / 2} ${d} ${d}`} style={{ position: "absolute", inset: 0, width: "100%", height: "100%", overflow: "visible", stroke: UI.primary(sign === "close" ? 0.92 : 1) }} fill="none" strokeLinecap="round" strokeWidth={sign === "close" ? size * 0.165 : 1.15}>
      {sign === "close" && <path d={`M${-s * 0.84} ${-s * 0.84}L${s * 0.84} ${s * 0.84}M${s * 0.84} ${-s * 0.84}L${-s * 0.84} ${s * 0.84}`} />}
      {sign === "pill" && <rect x={-s} y={-s * 0.7} width={size} height={size * 0.7} rx={size * 0.35} />}
      {sign === "strip" && (
        <>
          <rect x={-s} y={-s * 0.82} width={size} height={size * 0.82} rx={size * 0.19} />
          <path d={`M${-s + 0.4} ${-s * 0.42}H${s - 0.4}`} />
        </>
      )}
    </svg>
  );
};

/**
 * A round button of the same glass lying on a bar: glass on glass is simply lighter, with its own edge.
 * `x`, `y`: its middle. `size`: its sign's width. `over`: it lies on an app icon, which must not shine through. `hot`: the pointer is on it.
 */
export const GlassDisc: React.FC<{ x: number; y: number; d: number; sign: Sign; size: number; show?: number; hot?: number; over?: boolean }> = ({ x, y, d, sign, size, show = 1, hot = 0, over = false }) =>
  show <= 0.002 ? null : (
    <div
      style={{
        position: "absolute",
        left: 0,
        top: 0,
        // (Not by `left` and `top`: those are put on whole points, and the button trembled in a pill that opens. v5/bars.tsx.)
        transform: `translate(${(x - d / 2).toFixed(4)}px, ${(y - d / 2).toFixed(4)}px)`,
        width: d,
        height: d,
        borderRadius: d / 2,
        opacity: show,
        background: over ? "linear-gradient(180deg, rgba(238,243,252,0.95), rgba(222,230,243,0.92))" : "linear-gradient(180deg, rgba(255,255,255,0.52), rgba(255,255,255,0.44))",
        boxShadow: `0 0 0 0.5px rgba(28,36,54,${over ? 0.34 : 0.3}), inset 0 0.75px 0.75px rgba(255,255,255,0.7), inset 0 -0.75px 0.75px rgba(255,255,255,0.55)`,
      }}
    >
      {hot > 0.002 && <div style={{ position: "absolute", inset: 0, borderRadius: "50%", background: UI.primary(0.16), opacity: hot }} />}
      <SignOf sign={sign} d={d} size={size} />
    </div>
  );

/** The soft white light behind a title on the glass, which keeps it readable over anything. */
export const TITLE_GLOW = "0 0 2px rgba(255,255,255,0.55), 0 0 5px rgba(255,255,255,0.8)";

/** SF Symbols' `rectangle.portrait.and.arrow.right`: a window on its way out. */
const Out: React.FC<{ size: number }> = ({ size }) => (
  <svg width={size * 1.15} height={size} viewBox="0 0 15 13" fill="none" style={{ display: "block", stroke: UI.primary(1) }} strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round">
    <path d="M8.2 3.6V2.7a1.8 1.8 0 0 0-1.8-1.8H2.7A1.8 1.8 0 0 0 .9 2.7v7.6a1.8 1.8 0 0 0 1.8 1.8h3.7a1.8 1.8 0 0 0 1.8-1.8v-.9M5.4 6.5h8.3M11.3 4l2.5 2.5L11.3 9" />
  </svg>
);

/**
 * A capsule of glass with a name in it: the title under a carried icon, a lit zone's name. `x`, `y`: the middle of its upper edge,
 * or with `centred` its middle. `ink` fades the words alone (never the glass: half gone, it lets sharp letters through under its own). `free`: outlined in the accent colour, with the symbol of a window on its way out.
 */
export const NameCapsule: React.FC<{ x: number; y: number; text: string; size?: number; weight?: number; pad?: [number, number]; show?: number; ink?: number; centred?: boolean; free?: boolean }> = ({ x, y, text, size = 13, weight = 700, pad = [13, 8], show = 1, ink = 1, centred = false, free = false }) => {
  const inside = useRef<HTMLDivElement>(null);
  const [room, setRoom] = useState({ w: 0, h: 0 });
  useLayoutEffect(() => {
    const el = inside.current;
    if (el && (el.offsetWidth !== room.w || el.offsetHeight !== room.h)) setRoom({ w: el.offsetWidth, h: el.offsetHeight });
  });
  if (show <= 0.001) return null;
  return (
    <div style={{ ...DEEP, position: "absolute", left: x, top: y, translate: centred ? "-50% -50%" : "-50% 0", width: "max-content", fontFamily: FONT }}>
      <AppGlass w={room.w} h={room.h} r={room.h / 2} show={show} shadow={0.75} />
      {free && <div style={{ position: "absolute", inset: 0, borderRadius: room.h / 2, boxShadow: `inset 0 0 0 1.5px ${ACCENT}`, opacity: 0.8 * show }} />}
      <div ref={inside} style={{ position: "relative", display: "flex", alignItems: "center", gap: size * 0.45, padding: `${pad[1]}px ${pad[0]}px`, fontSize: size, lineHeight: 1.22, fontWeight: weight, color: UI.primary(1), whiteSpace: "nowrap", textShadow: TITLE_GLOW, opacity: show * ink }}>
        {free && <Out size={size * 0.95} />}
        {text}
      </div>
    </div>
  );
};
