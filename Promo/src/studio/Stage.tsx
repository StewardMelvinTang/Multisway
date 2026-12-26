import React from "react";
import { AbsoluteFill, Img, staticFile } from "remotion";
import { FONT } from "../theme";
import { MENU_BAR } from "../lib/layout";
import { RealLook, useLook, varsOf } from "../explore/real/look";
import { StudioMenuBar } from "./menubar";
import { WORLD, mmPerPoint, rectToFrame, scaleOf, screenOf, type Cam, type ScreenId, type WorldImage, type WorldScreen } from "./world";

// The stage of the studio cut: one rendered photograph of the studio with the
// interfaces drawn into its screens. A flat 2D picture moved by a 2D camera (camera.ts).
//
// Drawn in this order:
// 1. the world's fill colour (what a frame shows outside the plates, if ever);
// 2. per screen, a black underlay 1 mm larger than the lit area (the plates' antialiased screen edge
//    is partly transparent; behind it there must be the dark of a screen, not the fill), then the
//    interface: a plain DOM box of the screen's desk size, placed with translate and scale only and
//    clipped to the screen's rounded rectangle;
// 3. the plates, in the listed order, each with its lit screen cut out, so the bezel's edge, the
//    rounded corners and the notch come from the render and lie over the interface;
// 4. the glare images, added over the interface (plus-lighter).
//
// The plates are all drawn in every frame, whatever the camera's scale. The regional plates are
// renders of the same camera at higher density and register exactly with the whole-world plate,
// with a feathered outer edge, so drawing them always costs some fill rate but nothing can pop: no
// plate ever appears or disappears, and no opacity depends on the camera. (Choosing a plate by scale
// would need a cross-fade whose two images differ in sharpness, which shows as a softening in the
// middle of a move.) Images are drawn with Remotion's <Img>, which holds the frame until the image is
// decoded.

/**
 * The MacBook's menu bar is taller than a bare display's: it holds the camera notch. The old scenes
 * are laid out under a 24 pt bar; the desktop below the 38 pt bar is squeezed by the difference
 * (1.6 %), as in the old cut (src/launch/space.tsx). A seam: a later pass may lay the scenes out
 * under 38 pt instead.
 */
export const LAPTOP_MENU = 38;
const SQUEEZE = (900 - LAPTOP_MENU) / (900 - MENU_BAR);
/** Where desk height `y` of a MacBook scene is drawn on the MacBook's screen. */
export const laptopY = (y: number) => 900 - (900 - y) * SQUEEZE;

/**
 * The glare images' strength: their values (0 to 5 levels, a soft falloff from the top-left corner
 * of each screen, dithered) are multiplied by this before they are added over the interface.
 */
export const GLARE_GAIN = 3;

const PlateImg: React.FC<{ cam: Cam; img: WorldImage; blend?: React.CSSProperties["mixBlendMode"]; gain?: number }> = ({ cam, img, blend, gain = 1 }) => {
  const r = rectToFrame(cam, img.rect);
  return (
    <Img
      src={staticFile(`studio/plates/${img.file}`)}
      style={{
        position: "absolute",
        left: 0,
        top: 0,
        width: img.px.w,
        height: img.px.h,
        maxWidth: "none",
        transformOrigin: "0 0",
        transform: `translate(${r.x}px, ${r.y}px) scale(${r.w / img.px.w}, ${r.h / img.px.h})`,
        mixBlendMode: blend,
        filter: gain !== 1 ? `brightness(${gain})` : undefined,
        pointerEvents: "none",
      }}
    />
  );
};

/** One screen's interface: its desk in points, placed into the screen's rectangle. */
const ScreenBox: React.FC<{ cam: Cam; scr: WorldScreen; wallpaper: string; children: React.ReactNode }> = ({ cam, scr, wallpaper, children }) => {
  const look = useLook();
  const r = rectToFrame(cam, scr.rect);
  const s = scaleOf(cam);
  const pad = 1; // mm
  const u = rectToFrame(cam, { x: scr.rect.x - pad, y: scr.rect.y - pad, w: scr.rect.w + 2 * pad, h: scr.rect.h + 2 * pad });
  return (
    <>
      <div style={{ position: "absolute", left: 0, top: 0, width: u.w, height: u.h, transform: `translate(${u.x}px, ${u.y}px)`, borderRadius: (scr.radius + pad) * s, background: "#000" }} />
      <div
        style={{
          position: "absolute",
          left: 0,
          top: 0,
          width: scr.desk.w,
          height: scr.desk.h,
          transformOrigin: "0 0",
          transform: `translate(${r.x}px, ${r.y}px) scale(${r.w / scr.desk.w}, ${r.h / scr.desk.h})`,
          borderRadius: scr.radius / mmPerPoint(scr),
          overflow: "hidden",
          background: wallpaper,
          fontFamily: FONT,
          ...(look ? varsOf(look) : {}),
        }}
      >
        {/* The studio's windows resize while they travel: their content is laid out at fractional
            points so it glides with them (look.tsx, `subpixel`). */}
        <RealLook.Provider value={look ? { ...look, subpixel: true } : null}>{children}</RealLook.Provider>
      </div>
    </>
  );
};

/**
 * The Dynamic Island of a MacBook without a notch (world.json's macbook screen has no `notch`): a
 * black pill floating in the middle of the menu bar, drawn in the interface over everything on the
 * desktop, with a camera lens near its right end that only reads up close. Interface points.
 */
export const ISLAND = {
  // Measured from photographs of the 14- and 16-inch machines: the cut-out is the same physical
  // size on both, about 12 x 6 mm (3.9 % of the 14-inch display's width, 2 : 1), centred, floating
  // in the menu bar. On this 1440-point display that is 56 x 28 points.
  w: 56,
  h: 28,
  /** Clear space between the pill and the menu titles / status items on each side. */
  clear: 14,
  /** The lens sits right of centre, at about 69 % of the pill's width, a quarter of its height across. */
  lens: { d: 7, at: 0.69 },
};

/**
 * The cut-out is hardware, not a black shape on the picture: near-black glass over a recess, with a
 * faint lighter lip round its edge (a little brighter along the bottom, where it catches the screen's
 * light) and a lens with a dark ring and a pin-point reflection. All of it only reads up close.
 */
const Island: React.FC<{ width: number }> = ({ width }) => {
  const { w, h, lens } = ISLAND;
  return (
    <div
      style={{
        position: "absolute",
        left: (width - w) / 2,
        top: (LAPTOP_MENU - h) / 2,
        width: w,
        height: h,
        borderRadius: h / 2,
        background: "#050506",
        boxShadow: "inset 0 0 0 0.6px rgba(255,255,255,0.09), inset 0 -0.9px 0.6px -0.3px rgba(255,255,255,0.13), inset 0 0 2.5px 0.5px rgba(0,0,0,0.9)",
        zIndex: 100000,
        pointerEvents: "none",
      }}
    >
      <div
        style={{
          position: "absolute",
          left: w * lens.at - lens.d / 2,
          top: (h - lens.d) / 2,
          width: lens.d,
          height: lens.d,
          borderRadius: "50%",
          background: "#0C0D10",
          boxShadow: "inset 0 0 0 0.7px rgba(120,128,140,0.38), inset 0 0 0 1.7px #020203",
        }}
      >
        <div style={{ position: "absolute", left: lens.d * 0.5 - 1.15, top: lens.d * 0.5 - 1.15, width: 2.3, height: 2.3, borderRadius: "50%", background: "#1B2230" }} />
        <div style={{ position: "absolute", left: lens.d * 0.38, top: lens.d * 0.33, width: 0.9, height: 0.9, borderRadius: "50%", background: "rgba(205,215,235,0.7)" }} />
      </div>
    </div>
  );
};

/**
 * The MacBook's desktop: wallpaper, the menu bar, and the scene squeezed under it. With a notch in
 * world.json the plate draws the notch and the bar leaves its width free; without one, the interface
 * draws the Dynamic Island and the bar leaves the island's width plus its clear space free.
 */
export const MacbookDesk: React.FC<{ app: string; children: React.ReactNode }> = ({ app, children }) => {
  const look = useLook();
  const scr = screenOf("macbook");
  const island = !scr.notch;
  const notch = scr.notch ? scr.notch.w / mmPerPoint(scr) : ISLAND.w;
  return (
    <>
      {look && <StudioMenuBar look={look} app={app} height={LAPTOP_MENU} width={scr.desk.w} notch={notch} clear={island ? ISLAND.clear : 12} />}
      {island && <Island width={scr.desk.w} />}
      <div style={{ position: "absolute", left: 0, top: 0, width: 0, height: 0, transformOrigin: `0px ${scr.desk.h}px`, transform: `scale(1, ${SQUEEZE})` }}>{children}</div>
    </>
  );
};

/**
 * The Studio Display's interface scale: it runs "larger text", 1142.9 x 642.9 points drawn 1.4 times
 * onto its 1600 x 900 desk, so its windows read when the screen is about 40 % of the frame's width
 * and a third of it (381 points) holds a window's toolbar untruncated (at 1.6, 333 points, the
 * design window's Share button and the player's title were cut).
 */
export const STUDIO_UI = { scale: 1.4, w: 1600 / 1.4, h: 900 / 1.4 };

/** The Studio Display's desktop: wallpaper and a plain 24 pt menu bar, in STUDIO_UI points. */
export const StudioDesk: React.FC<{ app: string; children: React.ReactNode }> = ({ app, children }) => {
  const look = useLook();
  return (
    <div style={{ position: "absolute", left: 0, top: 0, width: STUDIO_UI.w, height: STUDIO_UI.h, transformOrigin: "0 0", transform: `scale(${STUDIO_UI.scale})` }}>
      {look && <StudioMenuBar look={look} app={app} height={MENU_BAR} width={STUDIO_UI.w} notch={0} />}
      {children}
    </div>
  );
};

export const Stage: React.FC<{ cam: Cam; screens: Record<ScreenId, React.ReactNode> }> = ({ cam, screens }) => {
  const look = useLook();
  const wallpaper = look?.wallpaper ?? "#1A2168";
  return (
    <AbsoluteFill style={{ background: WORLD.fill, overflow: "hidden" }}>
      {WORLD.screens.map((scr) => (
        <ScreenBox key={scr.id} cam={cam} scr={scr} wallpaper={wallpaper}>
          {screens[scr.id]}
        </ScreenBox>
      ))}
      {WORLD.plates.map((p) => (
        <PlateImg key={p.file} cam={cam} img={p} />
      ))}
      {WORLD.glare.map((g) => (
        <PlateImg key={g.file} cam={cam} img={g} blend="plus-lighter" gain={GLARE_GAIN} />
      ))}
    </AbsoluteFill>
  );
};
