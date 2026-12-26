import React from "react";
import { FONT } from "../theme";
import { clamp, lerp } from "../lib/motion";
import { MENU_BAR } from "../lib/layout";
import { MenuBar } from "../stage/Screen";
import { LaptopBase, MonitorStand } from "./devices";
import { realStage, useLook, varsOf } from "../explore/real/look";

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

/**
 * The main display is the laptop's screen for the whole film, so its menu bar is taller than a bare
 * display's, to hold the camera capsule (about 1.9 : 1, with the same 6 pt above and below it). The
 * scenes are laid out under a 24 pt menu bar; the desktop below the taller one is squeezed by the
 * difference, 1.6 %, so every zone, window and pointer moves down with the usable area. The
 * monitor keeps a 24 pt menu bar and has no camera.
 */
export const LAPTOP_MENU = 38;
/**
 * On for the landing page's loops (src/launch/page.tsx): the display sits on the page's own colour,
 * so it casts only its neutral shadow, without the coloured light round its edges.
 */
export const PageLook = React.createContext(false);
const CAPSULE = { w: 50, h: 26, top: 6 };
/** Height of the capsule's layer: above every flat layer (windows, pointer, highlights), so nothing on the desktop is drawn over the camera. */
const CAPSULE_Z = 12;
/** Where desk height `y` is drawn on the laptop's screen, under its taller menu bar. */
export const laptopY = (y: number) =>
  DESK.h - ((DESK.h - y) * (DESK.h - LAPTOP_MENU)) / (DESK.h - MENU_BAR);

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

/**
 * An original wallpaper: a low sun over violet dunes under a blue evening sky. It is the brightest
 * thing in the frame, far from the backdrop's ink blue.
 */
export const Dusk: React.FC<{ mirror?: boolean }> = ({ mirror = false }) => (
  <div
    style={{
      position: "absolute",
      inset: 0,
      scale: mirror ? "-1 1" : undefined,
    }}
  >
    <div
      style={{
        position: "absolute",
        inset: 0,
        background: [
          "radial-gradient(ellipse 62% 54% at 76% 74%, #FFF1CF 0%, rgba(255,204,150,0.96) 22%, rgba(255,160,134,0.7) 46%, rgba(255,150,130,0) 74%)",
          "radial-gradient(ellipse 70% 66% at 6% 102%, rgba(250,132,170,0.96), rgba(250,132,170,0) 68%)",
          "radial-gradient(ellipse 60% 52% at 56% 40%, rgba(176,146,255,0.8), rgba(176,146,255,0) 70%)",
          "radial-gradient(ellipse 56% 50% at 12% 4%, rgba(92,140,255,0.92), rgba(92,140,255,0) 70%)",
          "radial-gradient(ellipse 44% 40% at 92% 2%, rgba(118,206,255,0.6), rgba(118,206,255,0) 70%)",
          "linear-gradient(172deg, #2A3396 0%, #5A44C0 42%, #B862BE 100%)",
        ].join(","),
      }}
    />
    <svg
      width="100%"
      height="100%"
      viewBox="0 0 1440 900"
      preserveAspectRatio="none"
      style={{ position: "absolute", inset: 0, display: "block" }}
    >
      <defs>
        <radialGradient id="dusk-sun" cx="0.5" cy="0.5" r="0.5">
          <stop offset="0" stopColor="#FFFDF2" />
          <stop offset="0.55" stopColor="#FFE9BC" />
          <stop offset="1" stopColor="#FFD79A" stopOpacity="0" />
        </radialGradient>
        <linearGradient id="dune-far" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#8C6BE0" stopOpacity="0.55" />
          <stop offset="1" stopColor="#8C6BE0" stopOpacity="0" />
        </linearGradient>
        <linearGradient id="dune-mid" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#6A44C4" stopOpacity="0.6" />
          <stop offset="1" stopColor="#6A44C4" stopOpacity="0.05" />
        </linearGradient>
        <linearGradient id="dune-near" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#3D2A9A" stopOpacity="0.62" />
          <stop offset="1" stopColor="#2A1B6E" stopOpacity="0.2" />
        </linearGradient>
        <linearGradient id="dune-lit" x1="0" y1="0" x2="1" y2="0">
          <stop offset="0" stopColor="#FFFFFF" stopOpacity="0" />
          <stop offset="0.72" stopColor="#FFE6C4" stopOpacity="0.9" />
          <stop offset="1" stopColor="#FFFFFF" stopOpacity="0.1" />
        </linearGradient>
        <filter id="dusk-soft" x="-20%" y="-20%" width="140%" height="140%">
          <feGaussianBlur stdDeviation="14" />
        </filter>
      </defs>
      {/* A few faint stars where the sky is still dark, and thin cloud streaks near the sun. */}
      {[
        [96, 70, 1.6],
        [214, 150, 1.1],
        [330, 58, 1.3],
        [452, 122, 1],
        [540, 44, 1.5],
        [150, 236, 1],
        [668, 96, 1.1],
        [386, 214, 1.2],
        [786, 52, 1],
        [60, 170, 1.2],
      ].map(([x, y, r], i) => (
        <circle
          key={i}
          cx={x}
          cy={y}
          r={r}
          fill="#FFFFFF"
          opacity={0.5 + 0.3 * ((i * 7) % 3) * 0.5}
        />
      ))}
      <g filter="url(#dusk-soft)" opacity="0.55">
        <path
          d="M620 372 C 780 350, 960 360, 1180 338 S 1400 330, 1440 336 L 1440 356 C 1300 356, 1160 372, 980 378 S 740 384, 620 386 Z"
          fill="#FFD9C2"
        />
        <path
          d="M300 300 C 460 286, 600 296, 760 282 L 760 296 C 620 306, 470 304, 300 312 Z"
          fill="#E7C8FF"
        />
      </g>
      {/* The sun, half behind the far ridge. */}
      <circle cx="1090" cy="560" r="150" fill="url(#dusk-sun)" opacity="0.9" />
      <circle cx="1090" cy="560" r="62" fill="#FFFBEA" opacity="0.95" />
      {/* Three ridges, each lit along its crest on the sun's side. */}
      <path
        d="M0 560 C 220 500, 430 600, 700 548 S 1160 470, 1440 540 L 1440 900 L 0 900 Z"
        fill="url(#dune-far)"
      />
      <path
        d="M0 560 C 220 500, 430 600, 700 548 S 1160 470, 1440 540"
        fill="none"
        stroke="url(#dune-lit)"
        strokeWidth="2.2"
        opacity="0.8"
      />
      <path
        d="M0 668 C 280 580, 520 730, 850 640 S 1250 556, 1440 628 L 1440 900 L 0 900 Z"
        fill="url(#dune-mid)"
      />
      <path
        d="M0 668 C 280 580, 520 730, 850 640 S 1250 556, 1440 628"
        fill="none"
        stroke="url(#dune-lit)"
        strokeWidth="2"
        opacity="0.6"
      />
      <path
        d="M0 782 C 260 706, 600 842, 900 756 S 1290 676, 1440 742 L 1440 900 L 0 900 Z"
        fill="url(#dune-near)"
      />
      <path
        d="M0 782 C 260 706, 600 842, 900 756 S 1290 676, 1440 742"
        fill="none"
        stroke="url(#dune-lit)"
        strokeWidth="1.8"
        opacity="0.45"
      />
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
}> = ({
  view,
  app,
  opacity = 1,
  blur = 0,
  device = "laptop",
  frame = 0,
  mirror = false,
  children,
}) => {
  const k = BASE * view.zoom;
  const f = clamp(frame);
  const look = useLook();
  // The realistic stage round the screen, unless the launch cut's own stage is kept (launchStage).
  const real = realStage(look) ? look : null;
  const plain = real?.frame === "plain";
  // The dark bezel, and around it the silver shell of the lid.
  const b = lerp(plain ? 0 : 9, device === "monitor" ? 17 : 14, f);
  const rim = 6 * f;
  const outer = { x: -b, y: -b, w: DESK.w + 2 * b, h: DESK.h + 2 * b };
  const shell = {
    x: outer.x - rim,
    y: outer.y - rim,
    w: outer.w + 2 * rim,
    h: outer.h + 2 * rim,
  };
  const thick = device === "monitor" ? 30 : 12;
  const laptop = device === "laptop";
  // The realistic desktop has no coloured light round the display.
  const blooms = React.useContext(PageLook) || real ? 0 : 1 - f;
  const menu = laptop ? LAPTOP_MENU : MENU_BAR;
  const camera = `translate3d(${view.sx}px, ${view.sy}px, 0) rotateX(${view.rx}deg) rotateY(${view.ry}deg) scale3d(${k}, ${k}, ${k}) translate3d(${-view.x}px, ${-view.y}px, ${-(view.z ?? 0)}px)`;
  return (
    <div
      style={{
        position: "absolute",
        inset: 0,
        perspective: PERSPECTIVE,
        perspectiveOrigin: `${view.sx}px ${view.sy}px`,
        opacity: opacity < 1 ? opacity : undefined,
        filter: blur > 0.05 ? `blur(${blur}px)` : undefined,
        // The realistic interface's fonts and colours, for everything on this display.
        ...(look ? varsOf(look) : {}),
      }}
    >
      {/* The monitor's stand is drawn first: the screen hides the top of its neck. */}
      {device === "monitor" && (
        <MonitorStand view={view} bottom={shell.y + shell.h} f={f} />
      )}
      <div
        style={{
          position: "absolute",
          left: 0,
          top: 0,
          width: 0,
          height: 0,
          transformStyle: "preserve-3d",
          transformOrigin: "0 0",
          transform: camera,
        }}
      >
        {/* The lid's back and its silver shell: seen as an edge when the device is turned. */}
        {f > 0.001 && (
          <>
            <div
              style={{
                position: "absolute",
                left: shell.x + 3,
                top: shell.y + 3,
                width: shell.w - 6,
                height: shell.h - 6,
                transform: `translateZ(${-thick * f - 3}px)`,
                borderRadius: 14 + b + rim,
                background: "#9AA2AF",
              }}
            />
            <div
              style={{
                position: "absolute",
                left: shell.x,
                top: shell.y,
                width: shell.w,
                height: shell.h,
                transform: "translateZ(-3px)",
                borderRadius: 14 + b * 0.9 + rim,
                background: real ? "#CDD0D5" : SILVER,
                boxShadow: "inset 0 0 0 1px rgba(255,255,255,0.9)",
              }}
            />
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
            background: real ? "#0B0B0C" : "linear-gradient(180deg, #2A2E3A 0%, #12141B 100%)",
            // The floating display's drop shadows fade out as it becomes a device: a device stands on
            // its own contact shadows, and a large shadow in the lid's plane would be drawn across
            // the deck in front of it.
            boxShadow: plain && f < 0.001 ? (look?.screenShadow ?? "0 30px 90px rgba(0,0,0,0.28), 0 8px 24px rgba(0,0,0,0.14)") : [
              `inset 0 0 0 1.5px rgba(255,255,255,${plain ? 0.2 * f : 0.2})`,
              `inset 0 2px 0 rgba(255,255,255,${plain ? 0.16 * f : 0.16})`,
              `0 60px 150px rgba(0,0,0,${0.62 * (1 - f)})`,
              `0 16px 46px rgba(0,0,0,${0.45 * (1 - f)})`,
              `0 0 150px 10px rgba(168,150,255,${0.3 * blooms})`,
              `-50px -44px 170px rgba(104,150,255,${0.2 * blooms})`,
              `56px 52px 180px rgba(255,170,140,${0.17 * blooms})`,
            ].join(","),
          }}
        />
        <div
          style={{
            position: "absolute",
            left: 0,
            top: 0,
            width: DESK.w,
            height: DESK.h,
            borderRadius: 14,
            overflow: "hidden",
            background: real ? real.wallpaper : "#1A2168",
            fontFamily: FONT,
          }}
        >
          {!real && <Dusk mirror={mirror} />}
          <MenuBar app={app} height={menu} clear />
        </div>
        {/* Under the laptop's taller menu bar everything on the desktop moves down with the usable area. */}
        {laptop ? (
          <div
            style={{
              position: "absolute",
              left: 0,
              top: 0,
              width: 0,
              height: 0,
              transformStyle: "preserve-3d",
              transformOrigin: `0px ${DESK.h}px`,
              transform: `scale3d(1, ${(DESK.h - menu) / (DESK.h - MENU_BAR)}, 1)`,
            }}
          >
            {children}
          </div>
        ) : (
          children
        )}
        {/* The laptop's camera housing: a plain black capsule in the middle of the menu bar, drawn over
            everything on the desktop, as the hardware is. */}
        {laptop && !(plain && f < 0.3) && (
          <Layer z={CAPSULE_Z}>
            <div style={{ position: "absolute", left: 0, top: 0, width: 0, height: 0, transformOrigin: "0 0", transform: onScreenAt(view, k, CAPSULE_Z) }}>
              <div
                style={{
                  position: "absolute",
                  left: DESK.w / 2 - CAPSULE.w / 2,
                  top: CAPSULE.top,
                  width: CAPSULE.w,
                  height: CAPSULE.h,
                  borderRadius: CAPSULE.h / 2,
                  background: "#000",
                  opacity: plain ? clamp((f - 0.3) / 0.3) : undefined,
                }}
              />
            </div>
          </Layer>
        )}
      </div>
      {/* The laptop's base is drawn last, over the shadows the windows cast below the screen. */}
      {device === "laptop" && <LaptopBase view={view} rect={shell} f={f} />}
    </div>
  );
};

/**
 * For something drawn on a layer `z` desk points above the screen that should look as if it lay on
 * the screen itself: shrinks it towards the camera's eye, so each point sits on the line from the eye
 * to where it would be on the screen. Without it the camera's perspective lifts it off its place in
 * close-ups (the capsule rose about 2 pt above the middle of the menu bar). `k` is the view's scale.
 */
function onScreenAt(view: View, k: number, z: number) {
  const rx = (view.rx * Math.PI) / 180;
  const ry = (view.ry * Math.PI) / 180;
  const far = PERSPECTIVE / k; // the eye's distance from the frame's plane, in desk points
  const eye = {
    x: view.x - Math.sin(ry) * Math.cos(rx) * far,
    y: view.y + Math.sin(rx) * far,
    z: (view.z ?? 0) + Math.cos(ry) * Math.cos(rx) * far,
  };
  const r = (eye.z - z) / eye.z;
  return `translate(${eye.x}px, ${eye.y}px) scale(${r}) translate(${-eye.x}px, ${-eye.y}px)`;
}

/** A layer `z` desk points above the display. */
export const Layer: React.FC<{ z: number; children: React.ReactNode }> = ({
  z,
  children,
}) => (
  <div
    style={{
      position: "absolute",
      left: 0,
      top: 0,
      width: 0,
      height: 0,
      transformStyle: "preserve-3d",
      transform: `translateZ(${z}px)`,
    }}
  >
    {children}
  </div>
);

/** Depth of the n-th layer: a hair apart when flat (keeps the stacking order), `gap` apart when exploded. */
export const depth = (order: number, explode: number, gap = 90) =>
  order * (0.6 + explode * gap);

/** Where a desk point lands in the frame for a view without tilt. */
export const toScreen = (view: View, x: number, y: number) => {
  const k = BASE * view.zoom;
  return { x: view.sx + (x - view.x) * k, y: view.sy + (y - view.y) * k };
};
