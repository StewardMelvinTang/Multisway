import json from "../../public/studio/plates/world.json";

// The world the studio cut is shot over: one rendered photograph of the studio,
// described by public/studio/plates/world.json in millimetres (x right, y down, origin at the
// world's top-left). A pure module: no React, no Remotion.
//
// The film's camera is 2D: `Cam` is the frame's centre in world mm and the frame's width in world mm
// (the height follows from 16:9). Everything else maps through `scaleOf` and `toFrame`.

export type Rect = { x: number; y: number; w: number; h: number };
export type ScreenId = "macbook" | "studio";

export type WorldScreen = {
  id: ScreenId;
  /** The lit screen in world mm (an exact rectangle: the render's lens axis is normal to it). */
  rect: Rect;
  /** The interface drawn into it, in points. */
  desk: { w: number; h: number };
  /** Corner radius of the lit area, mm. */
  radius: number;
  /** The MacBook's camera notch (centred on the top edge), mm. */
  notch?: { w: number; h: number; radius: number };
};
export type WorldImage = { file: string; rect: Rect; px: { w: number; h: number } };
export type World = {
  version: number;
  unit: "mm";
  size: { w: number; h: number };
  fill: string;
  screens: WorldScreen[];
  /** Drawn in this order over the interfaces: the whole world first, the most detailed last. */
  plates: WorldImage[];
  glare: (WorldImage & { screen: ScreenId })[];
  devices: { id: ScreenId; bounds: Rect }[];
};

export const WORLD = json as World;

/** Output frame, px. */
export const FW = 1920;
export const FH = 1080;
export const ASPECT = FH / FW;

export type Cam = {
  /** Centre of the frame, world mm. */
  cx: number;
  cy: number;
  /** Width of the frame, world mm. */
  w: number;
};

export const screenOf = (id: ScreenId): WorldScreen => {
  const s = WORLD.screens.find((x) => x.id === id);
  if (!s) throw new Error(`world.json has no screen "${id}"`);
  return s;
};

export const deviceOf = (id: ScreenId): Rect => {
  const d = WORLD.devices.find((x) => x.id === id);
  if (!d) throw new Error(`world.json has no device "${id}"`);
  return d.bounds;
};

/** Frame px per world mm. */
export const scaleOf = (cam: Cam) => FW / cam.w;
export const heightOf = (cam: Cam) => cam.w * ASPECT;

/** A world point (mm) in frame px. */
export const toFrame = (cam: Cam, x: number, y: number) => {
  const s = scaleOf(cam);
  return { x: (x - cam.cx) * s + FW / 2, y: (y - cam.cy) * s + FH / 2 };
};

/** A frame point (px) in world mm. */
export const fromFrame = (cam: Cam, x: number, y: number) => {
  const s = scaleOf(cam);
  return { x: (x - FW / 2) / s + cam.cx, y: (y - FH / 2) / s + cam.cy };
};

/** A world rect in frame px. */
export const rectToFrame = (cam: Cam, r: Rect): Rect => {
  const s = scaleOf(cam);
  const p = toFrame(cam, r.x, r.y);
  return { x: p.x, y: p.y, w: r.w * s, h: r.h * s };
};

/** World mm per interface point of a screen. */
export const mmPerPoint = (scr: WorldScreen) => scr.rect.w / scr.desk.w;

/** A point of a screen's interface (desk points) in world mm. */
export const deskToWorld = (scr: WorldScreen, x: number, y: number) => ({
  x: scr.rect.x + x * mmPerPoint(scr),
  y: scr.rect.y + y * (scr.rect.h / scr.desk.h),
});

/** A point of a screen's interface (desk points) in frame px. */
export const deskToFrame = (cam: Cam, scr: WorldScreen, x: number, y: number) => {
  const p = deskToWorld(scr, x, y);
  return toFrame(cam, p.x, p.y);
};

/** A frame point (px) in a screen's desk points. */
export const frameToDesk = (cam: Cam, scr: WorldScreen, x: number, y: number) => {
  const p = fromFrame(cam, x, y);
  return { x: (p.x - scr.rect.x) / mmPerPoint(scr), y: (p.y - scr.rect.y) / (scr.rect.h / scr.desk.h) };
};

/** Frame px per desk point of a screen. */
export const deskScale = (cam: Cam, scr: WorldScreen) => scaleOf(cam) * mmPerPoint(scr);

export const union = (a: Rect, b: Rect): Rect => {
  const x = Math.min(a.x, b.x);
  const y = Math.min(a.y, b.y);
  return { x, y, w: Math.max(a.x + a.w, b.x + b.w) - x, h: Math.max(a.y + a.h, b.y + b.h) - y };
};
