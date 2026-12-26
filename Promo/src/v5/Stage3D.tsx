import React from "react";
import { AbsoluteFill, Img, staticFile } from "remotion";
import { FONT } from "../theme";
import { MENU_BAR } from "../lib/layout";
import { RealLook, useLook, varsOf } from "../explore/real/look";
import { StudioMenuBar } from "../studio/menubar";
import { ISLAND } from "../studio/Stage";
import { PlacedAt } from "../explore/real/mac";
import { StageBloom } from "./bloom";
import { Wallpaper, WALLPAPER } from "./wallpaper";
import { WORLD, screenOf, type World, type WorldImage, type WorldScreen } from "../studio/world";

// The v5 stage: the landing-page cut's 3D `Space` (src/launch/space.tsx) with the plate world of the
// studio cut (src/studio/Stage.tsx, public/studio/plates/world.json) as the thing in that space.
//
// The whole world is one card. It is laid out in the MacBook screen's desk points (the screen's
// rectangle is desk 0..1440 x 0..desk.h, every plate placed and scaled from its millimetres), and
// the camera is the old one exactly: `translate3d(sx, sy, 0) rotateX rotateY scale3d translate3d(-x,
// -y, -z)` under a 2300 px perspective, with the screen 1536 px wide at zoom 1. So the old cut's
// camera keys port unchanged, with the MacBook's screen in the old display's place.
//
// Layering. The plates are drawn over the screen's interface with the screen cut out, so the bezel's
// edge, its rounded corners and the island lie over the interface. That is right for everything in
// the screen's plane, and wrong for anything that rises out of it (the Switch fan). So a scene is
// drawn in two passes:
// 1. `under`: what lies in the screen's plane. Drawn into one flat box (the screen, clipped to its
//    rounded rectangle), then the plates and the glare over it, all as ONE plane under the camera:
//    no depth sorting, so nothing in the plane can z-fight with the plate or with itself, whatever
//    the tilt. (Layer z offsets inside it are flattened: they are fractions of a point.)
// 2. `over`: what has left the plane (Layer z well above 0). Drawn after the plate in its own
//    preserve-3d space under the same camera, so it is never clipped by the screen or covered by the
//    bezel, and its layers sort among themselves by depth.
// A thing moves from `under` to `over` only at an instant when it is still flat inside the screen
// (the fan does it when the deck starts to open), so the move cannot be seen.
//
// Every world's screen is supported from world.json's `desk.h`: one of 1440 x 900 (a 38 pt menu bar
// over a squeezed desktop, as in the studio cut) and taller ones such as world4's 1440 x 922 (a
// 46 pt menu strip over an 876 pt work area, no squeeze). The scenes are laid out as before, in
// 1440 x 900 under a 24 pt menu bar; `sceneY` maps them into the screen.

export const W = 1920;
export const H = 1080;
/** The MacBook's screen as world.json gives it. */
export const SCREEN = screenOf("macbook");
export const DESK = SCREEN.desk;
/** At zoom 1 the screen is 1536 px wide (the old display's width). */
export const BASE = 1536 / DESK.w;
export const PERSPECTIVE = 2300;
/** The menu bar's height on this screen: a 46 pt strip on the 922 pt screen, 38 pt on the 900 pt one. */
export const MENU = DESK.h >= 922 ? 46 : 38;
/**
 * Desk points per scene point vertically: 1 on every screen with the 46 pt strip (922 and 946 pt; the
 * scene's height then comes from the desk, worlds.ts `SCENE_DESK`, and nothing is stretched), 0.984
 * on the old 900 pt one. The same rule as `worldGeometry`'s `sceneScale`.
 */
export const SCENE_SCALE = DESK.h >= 922 ? 1 : (DESK.h - MENU) / (900 - MENU_BAR);
/** Where scene height `y` (laid out under a 24 pt menu bar on a 900 pt desk) is on the screen. */
export const sceneY = (y: number) => MENU + (y - MENU_BAR) * SCENE_SCALE;

/** World millimetres per desk point. */
const MM = { x: SCREEN.rect.w / DESK.w, y: SCREEN.rect.h / DESK.h };

export type View = {
  /** Desk point at the focus. */
  x: number;
  y: number;
  zoom: number;
  /** Height of the focus above the screen (desk points); 0 when omitted. */
  z?: number;
  /** Tilt (degrees). */
  rx: number;
  ry: number;
  /** Where the focus sits in the frame (px). */
  sx: number;
  sy: number;
};

/** The camera's transform (the old `Space`'s, unchanged). */
export const cameraOf = (view: View) => {
  const k = BASE * view.zoom;
  return `translate3d(${view.sx}px, ${view.sy}px, 0) rotateX(${view.rx}deg) rotateY(${view.ry}deg) scale3d(${k}, ${k}, ${k}) translate3d(${-view.x}px, ${-view.y}px, ${-(view.z ?? 0)}px)`;
};

/**
 * True inside a flat interface (MacbookInterface, for the rendered moves of plates.tsx): the layers lie
 * in the screen's plane in their drawing order, without a 3D transform. A 3D transform would give each
 * a compositing layer of its own, rasterised at full size and shrunk unfiltered with the plate.
 */
export const FlatLayers = React.createContext(false);

/** A layer `z` desk points above the screen. */
export const Layer: React.FC<{ z: number; children: React.ReactNode; style?: React.CSSProperties }> = ({ z, children, style }) => {
  const flat = React.useContext(FlatLayers);
  const lift: React.CSSProperties = flat ? { zIndex: 0 } : { transformStyle: "preserve-3d", transform: `translateZ(${z}px)` };
  return <div style={{ position: "absolute", left: 0, top: 0, width: 0, height: 0, ...lift, ...style }}>{children}</div>;
};

/** Depth of the n-th layer: a hair apart when flat (keeps the stacking order), `gap` apart when exploded. */
export const depth = (order: number, explode: number, gap = 90) => order * (0.6 + explode * gap);

/** Where a desk point lands in the frame for a view without tilt. */
export const toScreen = (view: View, x: number, y: number) => {
  const k = BASE * view.zoom;
  return { x: view.sx + (x - view.x) * k, y: view.sy + (y - view.y) * k };
};

/** The glare images' strength (src/studio/Stage.tsx, `GLARE_GAIN`), for the linear files. */
const GLARE_GAIN = 3;
/**
 * The strength of the sRGB glare files (world5). 1 is the render's own reflection: its peak, 0.56 %
 * linear, is about 17 sRGB levels over black, already about three times what GLARE_GAIN made of the
 * 8-bit linear files.
 */
export const GLARE_GAIN_SRGB = 1;
/** How a world's glare file is drawn. */
export const glareOf = (world: StageWorld, file: string) =>
  world.srgbGlare
    ? { file: file.replace(/\.png$/, "-srgb.png"), blend: "screen" as const, gain: GLARE_GAIN_SRGB }
    : { file, blend: "plus-lighter" as const, gain: GLARE_GAIN };

/**
 * A world the stage can be shot over: a world.json (studio/world.ts schema) and the folder its plates
 * are served from. Every world is laid out in its own MacBook screen's desk points, so a camera view
 * frames the same part of the MacBook in any world that has the same screen (worlds/a and worlds/b
 * both have the 1440 x 922 screen), and a chapter can change worlds.
 */
export type StageWorld = {
  json: World;
  /** Folder under public/ holding the plates. */
  dir: string;
  /** The part of the world (MacBook desk points) any view of it can show; outside it the fill colour shows. */
  clip?: { x: number; y: number; w: number; h: number };
  /**
   * The glare as sRGB-encoded files (`<name>-srgb.png`, world5) drawn with a screen blend at their own
   * strength, instead of the linear files added (plus-lighter) at GLARE_GAIN: added in the browser's
   * sRGB space the linear glare left a 14.8-level step at the screen's border edge, the screen blend
   * of the sRGB file 0.05.
   */
  srgbGlare?: boolean;
};
/** The installed world (public/studio/plates). */
export const DEFAULT_WORLD: StageWorld = { json: WORLD, dir: "studio/plates" };

/** A world's measurements in its MacBook screen's desk points (the module constants above are the installed world's). */
export function worldGeometry(world: StageWorld) {
  const screen = world.json.screens.find((x) => x.id === "macbook");
  if (!screen) throw new Error("world.json has no macbook screen");
  const desk = screen.desk;
  const mm = { x: screen.rect.w / desk.w, y: screen.rect.h / desk.h };
  const menu = desk.h >= 922 ? 46 : 38;
  // On the 922 and 946 pt screens the scene is not scaled: the menu strip keeps its height and the
  // desktop under it is the scene's own height (worlds.ts, SCENE_DESK). A 900 pt screen
  // squeezes a 900 pt scene under its taller bar, as in the studio cut.
  const sceneScale = desk.h >= 922 ? 1 : (desk.h - menu) / (900 - MENU_BAR);
  const sceneDy = menu - MENU_BAR * sceneScale;
  /** A world rect (mm) in desk points. */
  const toDesk = (r: { x: number; y: number; w: number; h: number }) => ({ x: (r.x - screen.rect.x) / mm.x, y: (r.y - screen.rect.y) / mm.y, w: r.w / mm.x, h: r.h / mm.y });
  return { screen, desk, mm, menu, sceneScale, sceneDy, toDesk };
}
export type WorldGeometry = ReturnType<typeof worldGeometry>;

/** A plate (world mm) in desk points. */
const Plate: React.FC<{ img: WorldImage; blend?: React.CSSProperties["mixBlendMode"]; gain?: number; g?: WorldGeometry; dir?: string; opacity?: number }> = ({ img, blend, gain = 1, g, dir = "studio/plates", opacity }) => {
  const sr = g ? g.screen.rect : SCREEN.rect;
  const mm = g ? g.mm : MM;
  const x = (img.rect.x - sr.x) / mm.x;
  const y = (img.rect.y - sr.y) / mm.y;
  const sx = img.rect.w / mm.x / img.px.w;
  const sy = img.rect.h / mm.y / img.px.h;
  return (
    <Img
      src={staticFile(`${dir}/${img.file}`)}
      style={{
        position: "absolute",
        left: 0,
        top: 0,
        width: img.px.w,
        height: img.px.h,
        maxWidth: "none",
        transformOrigin: "0 0",
        transform: `translate(${x}px, ${y}px) scale(${sx}, ${sy})`,
        mixBlendMode: blend,
        filter: gain !== 1 ? `brightness(${gain})` : undefined,
        opacity,
        pointerEvents: "none",
      }}
    />
  );
};

/** A world's plates (clipped) and glare, for a second world cross-fading over the first. */
const Plates: React.FC<{ world: StageWorld; opacity?: number; view?: View; under?: React.ReactNode; glare?: number }> = ({ world, opacity = 1, view, under, glare = 1 }) => {
  const g = worldGeometry(world);
  const clip = world === DEFAULT_WORLD || !view ? (world.clip ?? CLIP) : visibleClip(view, world.clip ?? CLIP);
  return (
    <>
      <div style={{ position: "absolute", left: clip.x, top: clip.y, width: clip.w, height: clip.h, overflow: "hidden", opacity: opacity < 1 ? opacity : undefined }}>
        <div style={{ ...zero, transform: `translate(${-clip.x}px, ${-clip.y}px)` }}>
          {/* A cross-fading world's other screens fade in with its plates, under them. */}
          {under}
          {world.json.plates.map((p) => (
            <Plate key={p.file} img={p} g={g} dir={world.dir} />
          ))}
        </div>
      </div>
      {world.json.glare.map((gl) => {
        const how = glareOf(world, gl.file);
        return <Plate key={gl.file} img={{ ...gl, file: how.file }} blend={how.blend} gain={how.gain} g={g} dir={world.dir} opacity={opacity * glare < 1 ? opacity * glare : undefined} />;
      })}
    </>
  );
};

/**
 * The part of the plane a view can show (desk points): the frame unprojected without tilt, widened on every side by
 * 10 % plus 2 % per degree of tilt, inside the world's `clip`. The clipped plates
 * are one layer under the 3D camera; World B's whole desk at a close view would be a layer of over
 * 10 000 px to rasterise in every sample, so for the new worlds the layer follows the view and stays
 * about 1.2 to 1.6 frames wide. (Stills from scripts/v5-stills.mjs sometimes came out with the
 * screen's windows and menu bar missing at --scale 0.5; renders with render-v5.sh drew the same
 * frames correctly at 0.5 and 1, 40 of 40, so that is the stills script's fresh page, not this.)
 */
function visibleClip(view: View, outer: { x: number; y: number; w: number; h: number }) {
  const k = BASE * view.zoom;
  const x0 = view.x - view.sx / k;
  const x1 = view.x + (W - view.sx) / k;
  const y0 = view.y - view.sy / k;
  const y1 = view.y + (H - view.sy) / k;
  const tilt = Math.max(Math.abs(view.rx), Math.abs(view.ry));
  const margin = 0.1 + 0.02 * tilt + (view.z ? 0.1 : 0);
  const mx = (x1 - x0) * margin;
  const my = (y1 - y0) * margin;
  const l = Math.max(outer.x, x0 - mx);
  const t = Math.max(outer.y, y0 - my);
  const r = Math.min(outer.x + outer.w, x1 + mx);
  const b = Math.min(outer.y + outer.h, y1 + my);
  return { x: Math.floor(l), y: Math.floor(t), w: Math.max(1, Math.ceil(r - l)), h: Math.max(1, Math.ceil(b - t)) };
}

/**
 * Another screen of the world (the Studio Display): a black underlay, then its interface in its own
 * desk points placed into its rectangle, under the plates like the MacBook's.
 */
const OtherScreen: React.FC<{ scr: WorldScreen; g: WorldGeometry; wallpaper: string; children: React.ReactNode }> = ({ scr, g, wallpaper, children }) => {
  const look = useLook();
  const r = g.toDesk(scr.rect);
  const pad = 1 / g.mm.x;
  const radius = scr.radius / g.mm.x;
  return (
    <>
      <div style={{ position: "absolute", left: r.x - pad, top: r.y - pad, width: r.w + 2 * pad, height: r.h + 2 * pad, borderRadius: radius + pad, background: "#000" }} />
      <div style={{ position: "absolute", left: r.x, top: r.y, width: r.w, height: r.h, borderRadius: radius, overflow: "hidden" }}>
        <div
          style={{
            position: "absolute",
            left: 0,
            top: 0,
            width: scr.desk.w,
            height: scr.desk.h,
            transformOrigin: "0 0",
            transform: `scale(${r.w / scr.desk.w}, ${r.h / scr.desk.h})`,
            overflow: "hidden",
            background: wallpaper,
            fontFamily: FONT,
            ...(look ? varsOf(look) : {}),
          }}
        >
          <Wallpaper screen="studio" />
          {children}
        </div>
      </div>
    </>
  );
};

/**
 * The Dynamic Island of a MacBook without a notch (src/studio/Stage.tsx), centred in this screen's
 * menu bar. With a notch in world.json the plate draws it instead.
 */
const Island: React.FC<{ menu?: number; width?: number }> = ({ menu = MENU, width = DESK.w }) => {
  const { w, h, lens } = ISLAND;
  return (
    <div
      style={{
        position: "absolute",
        left: (width - w) / 2,
        top: (menu - h) / 2,
        width: w,
        height: h,
        borderRadius: h / 2,
        background: "#050506",
        boxShadow: "inset 0 0 0 0.6px rgba(255,255,255,0.09), inset 0 -0.9px 0.6px -0.3px rgba(255,255,255,0.13), inset 0 0 2.5px 0.5px rgba(0,0,0,0.9)",
        zIndex: 100000,
      }}
    >
      <div style={{ position: "absolute", left: w * lens.at - lens.d / 2, top: (h - lens.d) / 2, width: lens.d, height: lens.d, borderRadius: "50%", background: "#0C0D10", boxShadow: "inset 0 0 0 0.7px rgba(120,128,140,0.38), inset 0 0 0 1.7px #020203" }} />
    </div>
  );
};

/** The part of the world (desk points) a v5 view can show: the MacBook with a wide margin. */
const CLIP = { x: -1500, y: -1100, w: 1440 + 3000, h: 900 + 2600 };

const zero: React.CSSProperties = { position: "absolute", left: 0, top: 0, width: 0, height: 0 };
/** The installed world's geometry (the module constants above, as one value). */
const GEOM = worldGeometry(DEFAULT_WORLD);

export const Stage3D: React.FC<{
  view: View;
  /** The app named in the menu bar. */
  app: string;
  /** What lies in the screen's plane (scene points). */
  under: React.ReactNode;
  /** What has risen out of it (scene points, Layers above the screen). */
  over?: React.ReactNode;
  /** The world shot over (default: the installed one). */
  world?: StageWorld;
  /** A second world whose plates cross-fade over the first's (its MacBook screen registers with the first's). */
  fade?: { world: StageWorld; opacity: number };
  /** The interfaces of the world's other screens, by id, in their own desk points (drawn under the plates). */
  screens?: Partial<Record<string, React.ReactNode>>;
  /** The strength of the glass's reflection, 0 to 1 (it eases in and out at the hand-overs to the rendered moves, whose glass is darker). */
  glare?: number;
  /** The light of the lit screen on its border and the studio (bloom.tsx). */
  bloom?: boolean;
}> = ({ view, app, under, over, world = DEFAULT_WORLD, fade, screens, glare = 1, bloom = false }) => {
  const look = useLook();
  const camera = cameraOf(view);
  const g = world === DEFAULT_WORLD ? GEOM : worldGeometry(world);
  const pad = 1 / g.mm.x; // the black underlay reaches 1 mm under the bezel
  const radius = g.screen.radius / g.mm.x;
  const desk = g.desk;
  const persp: React.CSSProperties = { position: "absolute", inset: 0, perspective: PERSPECTIVE, perspectiveOrigin: `${view.sx}px ${view.sy}px` };
  const others = world.json.screens.filter((x) => x.id !== "macbook" && screens?.[x.id] !== undefined);
  const fadeOn = fade && fade.opacity > 0.001;
  return (
    <AbsoluteFill style={{ background: fadeOn && fade.opacity >= 0.999 ? fade.world.json.fill : world.json.fill, overflow: "hidden" }}>
      {/* 1. The plane: the screen's interface, then the plates over it, then the glare. */}
      <div style={persp}>
        <div style={{ ...zero, transformOrigin: "0 0", transform: camera }}>
          <div style={{ position: "absolute", left: -pad, top: -pad, width: desk.w + 2 * pad, height: desk.h + 2 * pad, borderRadius: radius + pad, background: "#000" }} />
          <div
            style={{
              position: "absolute",
              left: 0,
              top: 0,
              width: desk.w,
              height: desk.h,
              borderRadius: radius,
              overflow: "hidden",
              background: look?.wallpaper ?? WALLPAPER,
              fontFamily: FONT,
              ...(look ? varsOf(look) : {}),
            }}
          >
            <Wallpaper screen="macbook" />
            {look && <StudioMenuBar look={look} app={app} height={g.menu} width={desk.w} notch={g.screen.notch ? g.screen.notch.w / g.mm.x : ISLAND.w} clear={g.screen.notch ? 12 : ISLAND.clear} />}
            {!g.screen.notch && <Island menu={g.menu} width={desk.w} />}
            <div style={{ ...zero, transformOrigin: "0 0", transform: `translate(0px, ${g.sceneDy}px) scale(1, ${g.sceneScale})` }}>
              <PlacedAt x={0} y={g.sceneDy}>{under}</PlacedAt>
            </div>
          </div>
          {others.map((scr) => (
            <OtherScreen key={scr.id} scr={scr} g={g} wallpaper={look?.wallpaper ?? WALLPAPER}>
              {screens![scr.id]}
            </OtherScreen>
          ))}
          {/* The plates, clipped to the region round the MacBook that any v5 view can show (the
              world is 24 000 points wide and every motion-blur sample rasterises it under a 3D
              transform; the clip cut a fanned frame from 14 s to about 10 s at 21 samples). Outside
              it the backdrop's fill colour shows. A world can widen it (StageWorld.clip) for shots
              that show more of it. The glare is added over the interface: it stays outside the
              clip's box, whose transform isolates its blending (inside it the glare's black would
              cover the screen). */}
          <Plates world={world} view={view} glare={glare} />
          {fadeOn && (
            <Plates
              world={fade.world}
              opacity={fade.opacity}
              view={view}
              under={fade.world.json.screens
                .filter((x) => x.id !== "macbook" && screens?.[x.id] !== undefined)
                .map((scr) => (
                  <OtherScreen key={scr.id} scr={scr} g={worldGeometry(fade.world)} wallpaper={look?.wallpaper ?? WALLPAPER}>
                    {screens![scr.id]}
                  </OtherScreen>
                ))}
            />
          )}
          {bloom && <StageBloom />}
        </div>
      </div>
      {/* 2. What has left the plane, in depth, over the plate. */}
      {over && (
        <div style={{ ...persp, ...(look ? varsOf(look) : {}), fontFamily: FONT }}>
          <div style={{ ...zero, transformStyle: "preserve-3d", transformOrigin: "0 0", transform: camera }}>
            <div style={{ ...zero, transformStyle: "preserve-3d", transformOrigin: "0 0", transform: `translate3d(0px, ${g.sceneDy}px, 0px) scale3d(1, ${g.sceneScale}, 1)` }}>
              <PlacedAt x={0} y={g.sceneDy}>{over}</PlacedAt>
            </div>
          </div>
        </div>
      )}
    </AbsoluteFill>
  );
};

/**
 * The inside of a MacBook screen box on its own (wallpaper, menu bar, Dynamic Island, the scene), in
 * a world's desk points, flat (FlatLayers): for a screen drawn somewhere else than the stage (plates.tsx).
 */
export const MacbookInterface: React.FC<{ app: string; world?: StageWorld; children: React.ReactNode }> = ({ app, world = DEFAULT_WORLD, children }) => {
  const look = useLook();
  const g = world === DEFAULT_WORLD ? GEOM : worldGeometry(world);
  return (
    <div style={{ position: "absolute", left: 0, top: 0, width: g.desk.w, height: g.desk.h, overflow: "hidden", background: look?.wallpaper ?? WALLPAPER, fontFamily: FONT, ...(look ? varsOf(look) : {}) }}>
      <Wallpaper screen="macbook" />
      {look && <StudioMenuBar look={look} app={app} height={g.menu} width={g.desk.w} notch={ISLAND.w} clear={ISLAND.clear} />}
      <Island menu={g.menu} width={g.desk.w} />
      <div style={{ ...zero, transformOrigin: "0 0", transform: `translate(0px, ${g.sceneDy}px) scale(1, ${g.sceneScale})` }}>
        <FlatLayers.Provider value>
          <PlacedAt x={0} y={g.sceneDy}>{children}</PlacedAt>
        </FlatLayers.Provider>
      </div>
    </div>
  );
};

export { RealLook };
