import { MENU_BAR } from "../lib/layout";
import type { World } from "../studio/world";
import { DEFAULT_WORLD, worldGeometry, type StageWorld } from "./Stage3D";
// The plate sets the film can be shot over. world5 (used): MacBook screen 1440 x 946 points (the
// panel's true 302.4 x 198.6 mm), camera 15 degrees above the screen's plane with the lid at 105, so
// one set serves the opening and the demo; sRGB glare files. world4 (kept for before/after frames):
// 1440 x 922 points. Set PLATES to switch; everything else (the scene's desktop height, desk.ts,
// every chapter's full-height rects, the end card's plate) follows from the files.
import a5 from "../../public/studio/worlds/a/world.json";
import b5 from "../../public/studio/worlds/b/world.json";
import hero5 from "../../public/studio/hero/hero.json";
import a4 from "../../public/studio/worlds/a4/world.json";
import b4 from "../../public/studio/worlds/b4/world.json";
import hero4 from "../../public/studio/hero4/hero.json";

const SETS = {
  world5: { a: a5 as World, b: b5 as World, hero: hero5, dir: { a: "studio/worlds/a", b: "studio/worlds/b", hero: "studio/hero" }, srgbGlare: true },
  world4: { a: a4 as World, b: b4 as World, hero: hero4, dir: { a: "studio/worlds/a4", b: "studio/worlds/b4", hero: "studio/hero4" }, srgbGlare: false },
};
/** The plate set in use. */
export const PLATES: keyof typeof SETS = "world5";
const SET = SETS[PLATES];

/** The whole of a world (its size in mm) in its MacBook desk points: Stage3D clips to what each view shows inside it. */
function whole(json: World) {
  const g = worldGeometry({ json, dir: "" });
  return g.toDesk({ x: 0, y: 0, w: json.size.w, h: json.size.h });
}

// The worlds of the v5 film (rendered in Blender, copied unchanged into
// public/studio/worlds/). Each is laid out in its own MacBook screen's desk points (Stage3D.tsx,
// `worldGeometry`), and both have the same MacBook screen, so the camera's views are the same in
// either and the film can change worlds while the camera is on the MacBook.
//
// - A: the Space Black MacBook alone in the light studio. Every chapter but Displays.
// - B: the MacBook and the Studio Display on one seamless desk-to-wall surface in a light room.
//   Displays and the move away to the end card.
//
// To add a world: render it with the same world.json schema, copy its folder to
// public/studio/worlds/<id>/, import its world.json here and add it to WORLDS; a chapter names it
// in chapters.ts (`world`).

export const WORLDS = {
  /** The installed world (public/studio/plates): what the chapter slices are shot over. */
  installed: DEFAULT_WORLD,
  A: { json: SET.a, dir: SET.dir.a, clip: whole(SET.a), srgbGlare: SET.srgbGlare },
  B: { json: SET.b, dir: SET.dir.b, clip: whole(SET.b), srgbGlare: SET.srgbGlare },
} satisfies Record<string, StageWorld>;
export type WorldId = keyof typeof WORLDS;

/** The end card's cut-out of both devices (hero.json) and the folder its images are served from. */
export const HERO = { json: SET.hero as typeof hero5, dir: SET.dir.hero, srgbGlare: SET.srgbGlare };

const FILM = worldGeometry(WORLDS.A);
/** The MacBook desktop of the plates the film is shot over (desk points): 1440 x 922 on world4, 1440 x 946 on world5. desk.ts reads it. */
export const MACBOOK_DESK = { w: FILM.desk.w, h: FILM.desk.h };
/**
 * The MacBook desktop every chapter lays out in, in scene points (the one place its size is read
 * from): 1440 wide, a 24 pt menu bar at its top, then the area below, which is as tall as the
 * screen allows: 900 on world4's 1440 x 922 screen, 924 on world5's 1440 x 946 screen. Stage3D
 * draws the scene unscaled under the screen's own 46 pt menu strip, so on a taller screen the menu
 * strip keeps its height, everything keeps its x, y and width, and only what reaches the bottom
 * (full-height zones and windows) grows.
 */
export const SCENE_DESK = { w: FILM.desk.w, h: FILM.desk.h - (FILM.menu - MENU_BAR) };

/** A screen of a world in its MacBook desk points (rect), with its own desk. */
export function screenIn(world: StageWorld, id: string) {
  const g = worldGeometry(world);
  const scr = world.json.screens.find((s) => s.id === id);
  if (!scr) throw new Error(`world has no screen ${id}`);
  return { rect: g.toDesk(scr.rect), desk: scr.desk };
}

/** A device's bounds in a world's MacBook desk points. */
export function deviceIn(world: StageWorld, id: string) {
  const g = worldGeometry(world);
  const d = world.json.devices.find((x) => x.id === id);
  if (!d) throw new Error(`world has no device ${id}`);
  return g.toDesk(d.bounds);
}
