import React from "react";
import { FONT } from "../theme";
import { clamp, lerp } from "../lib/motion";
import { MenuBar } from "../stage/Screen";
import { LaptopBase, MonitorStand } from "./devices";

// A desktop in 3D space. The display is a plane; windows and overlays sit on layers above it, so the
// camera can tilt and orbit and the layers can be pulled apart in depth (the "exploded" views).
// Everything inside is positioned in desk points, as in stage/Screen. The display has its own
// wallpaper and a bezel with a rim light, so it stands out from the video's dark backdrop, and it can
// grow into a laptop or a monitor: the lid's shell here, the base and the stand in devices.tsx.

export const W = 1920;
export const H = 1080;
export const DESK = { w: 1440, h: 900 };
/** At zoom 1 the display is 1536 px wide. */
export const BASE = 1536 / DESK.w;
export const PERSPECTIVE = 2300;

export type View = {
  /** Desk point at the focus. */
  x: number;
  y: number;
  zoom: number;
  /** Height of the focus above the display (desk points); 0 when omitted. */
  z?: number;
  /** Tilt (degrees). */
  rx: number;
  ry: number;
  /** Where the focus sits in the frame (px). */
  sx: number;
  sy: number;
};

/** An original wallpaper: warm light over violet dunes, far from the backdrop's ink blue. */
export const Dusk: React.FC<{ mirror?: boolean }> = ({ mirror = false }) => (
  <div style={{ position: "absolute", inset: 0, scale: mirror ? "-1 1" : undefined }}>
    <div
      style={{
        position: "absolute",
        inset: 0,
        background: [
          "radial-gradient(ellipse 78% 62% at 80% 112%, #FFD3A1 0%, rgba(255,171,128,0.92) 28%, rgba(255,150,130,0) 72%)",
          "radial-gradient(ellipse 66% 64% at 8% 104%, rgba(240,112,150,0.95), rgba(240,112,150,0) 68%)",
          "radial-gradient(ellipse 58% 50% at 62% 44%, rgba(150,118,238,0.72), rgba(150,118,238,0) 70%)",
          "radial-gradient(ellipse 52% 46% at 14% 6%, rgba(70,104,226,0.85), rgba(70,104,226,0) 70%)",
          "linear-gradient(172deg, #1A2168 0%, #3B2E92 44%, #8A46A6 100%)",
        ].join(","),
      }}
    />
    <svg width="100%" height="100%" viewBox="0 0 1440 900" preserveAspectRatio="none" style={{ position: "absolute", inset: 0, display: "block" }}>
      <defs>
        <linearGradient id="dune-a" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#FFFFFF" stopOpacity="0.16" />
          <stop offset="1" stopColor="#FFFFFF" stopOpacity="0" />
        </linearGradient>
        <linearGradient id="dune-b" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#2A1B6E" stopOpacity="0.34" />
          <stop offset="1" stopColor="#2A1B6E" stopOpacity="0" />
        </linearGradient>
      </defs>
      <path d="M0 520 C 240 430, 470 600, 760 500 S 1230 380, 1440 470 L 1440 900 L 0 900 Z" fill="url(#dune-b)" />
      <path d="M0 640 C 300 540, 520 720, 860 620 S 1260 520, 1440 600 L 1440 900 L 0 900 Z" fill="url(#dune-a)" />
      <path d="M0 760 C 260 690, 600 820, 900 740 S 1290 660, 1440 720 L 1440 900 L 0 900 Z" fill="url(#dune-a)" />
    </svg>
  </div>
);

const SILVER = "linear-gradient(180deg, #F4F6F9 0%, #DDE1E8 52%, #C2C8D2 100%)";

export const Space: React.FC<{
  view: View;
  app: string;
  opacity?: number;
  /** Blurs the whole scene (behind the opening title). */
  blur?: number;
  /** What the display grows into, and how far (0 a bare display, 1 the device). */
  device?: "laptop" | "monitor";
  frame?: number;
  mirror?: boolean;
  children: React.ReactNode;
}> = ({ view, app, opacity = 1, blur = 0, device = "laptop", frame = 0, mirror = false, children }) => {
  const k = BASE * view.zoom;
  const f = clamp(frame);
  // The dark bezel, and around it the silver shell of the lid.
  const b = lerp(9, device === "monitor" ? 17 : 14, f);
  const rim = 6 * f;
  const outer = { x: -b, y: -b, w: DESK.w + 2 * b, h: DESK.h + 2 * b };
  const shell = { x: outer.x - rim, y: outer.y - rim, w: outer.w + 2 * rim, h: outer.h + 2 * rim };
  const thick = device === "monitor" ? 30 : 12;
  return (
    <div style={{ position: "absolute", inset: 0, perspective: PERSPECTIVE, perspectiveOrigin: `${view.sx}px ${view.sy}px`, opacity: opacity < 1 ? opacity : undefined, filter: blur > 0.05 ? `blur(${blur}px)` : undefined }}>
      {/* The monitor's stand is drawn first: the screen hides the top of its neck. */}
      {device === "monitor" && <MonitorStand view={view} bottom={shell.y + shell.h} f={f} />}
      <div
        style={{
          position: "absolute",
          left: 0,
          top: 0,
          width: 0,
          height: 0,
          transformStyle: "preserve-3d",
          transformOrigin: "0 0",
          transform: `translate3d(${view.sx}px, ${view.sy}px, 0) rotateX(${view.rx}deg) rotateY(${view.ry}deg) scale3d(${k}, ${k}, ${k}) translate3d(${-view.x}px, ${-view.y}px, ${-(view.z ?? 0)}px)`,
        }}
      >
        {/* The lid's back and its silver shell: seen as an edge when the device is turned. */}
        {f > 0.001 && (
          <>
            <div style={{ position: "absolute", left: shell.x + 3, top: shell.y + 3, width: shell.w - 6, height: shell.h - 6, transform: `translateZ(${-thick * f - 3}px)`, borderRadius: 14 + b + rim, background: "#9AA2AF" }} />
            <div style={{ position: "absolute", left: shell.x, top: shell.y, width: shell.w, height: shell.h, transform: "translateZ(-3px)", borderRadius: 14 + b * 0.9 + rim, background: SILVER, boxShadow: "inset 0 0 0 1px rgba(255,255,255,0.9)" }} />
          </>
        )}
        {/* Bezel with a rim light. */}
        <div
          style={{
            position: "absolute",
            left: outer.x,
            top: outer.y,
            width: outer.w,
            height: outer.h,
            transform: "translateZ(-1.5px)",
            borderRadius: 14 + b * 0.9,
            background: "linear-gradient(180deg, #2A2E3A 0%, #12141B 100%)",
            // The floating display's drop shadows fade out as it becomes a device: a device stands on
            // its own contact shadows, and a large shadow in the lid's plane would be drawn across
            // the deck in front of it.
            boxShadow: ["inset 0 0 0 1.5px rgba(255,255,255,0.2)", "inset 0 2px 0 rgba(255,255,255,0.16)", `0 60px 150px rgba(0,0,0,${0.62 * (1 - f)})`, `0 16px 46px rgba(0,0,0,${0.45 * (1 - f)})`, `0 0 110px 4px rgba(150,140,255,${0.16 * (1 - f)})`].join(","),
          }}
        />
        <div style={{ position: "absolute", left: 0, top: 0, width: DESK.w, height: DESK.h, borderRadius: 14, overflow: "hidden", background: "#1A2168", fontFamily: FONT }}>
          <Dusk mirror={mirror} />
          <MenuBar app={app} />
        </div>
        {children}
      </div>
      {/* The laptop's base is drawn last, over the shadows the windows cast below the screen. */}
      {device === "laptop" && <LaptopBase view={view} rect={shell} f={f} />}
    </div>
  );
};

/** A layer `z` desk points above the display. */
export const Layer: React.FC<{ z: number; children: React.ReactNode }> = ({ z, children }) => (
  <div style={{ position: "absolute", left: 0, top: 0, width: 0, height: 0, transformStyle: "preserve-3d", transform: `translateZ(${z}px)` }}>{children}</div>
);

/** Depth of the n-th layer: a hair apart when flat (keeps the stacking order), `gap` apart when exploded. */
export const depth = (order: number, explode: number, gap = 90) => order * (0.6 + explode * gap);

/** Where a desk point lands in the frame for a view without tilt. */
export const toScreen = (view: View, x: number, y: number) => {
  const k = BASE * view.zoom;
  return { x: view.sx + (x - view.x) * k, y: view.sy + (y - view.y) * k };
};
