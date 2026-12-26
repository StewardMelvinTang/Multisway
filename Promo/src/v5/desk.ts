import type { Kind } from "../stage/apps";
import { MACBOOK_DESK, SCENE_DESK } from "./worlds";

// The two stacks as the Stack chapter leaves them (src/launch/stack.tsx), shared by Switch and
// Shape without an import cycle between those two (Switch draws Shape's opening desk once its deck
// has closed, so the hand-over at bar 21 is the same picture).

/** The right stack (tab bar), Photos in front after Stack. (Calendar has been there for a moment: Stack takes it out again.) */
export const RIGHT2: Kind[] = ["mail", "assistant", "notes", "sheet", "terminal", "gallery"];
/** The left stack (tab bar), Chat in front. */
export const LEFT2: Kind[] = ["pdf", "browser", "code", "chat"];

/**
 * The MacBook desktop's height in desk points, from the plates the film is shot over (worlds.ts,
 * `MACBOOK_DESK`, the one place it is read from): 922 on the world4 plates installed now, 946 on
 * world5's (the screen's true shape). Switching the plates in worlds.ts switches it. The menu strip
 * keeps its 46 points; everything below it grows.
 */
export const DESK_H = MACBOOK_DESK.h;
/** The desktop's width (desk points). */
export const DESK_W = MACBOOK_DESK.w;
/**
 * The height the scenes are laid out in: their own 24 pt menu bar plus the work area under the
 * screen's 46 pt menu strip (900 on the 922 pt desktop, 924 on the 946 pt one). Stage3D maps scene
 * y below 24 one to one onto the screen (its SCENE_SCALE must be 1: nothing is stretched).
 */
export const SCENE_H = SCENE_DESK.h;
/** The scenes' menu bar height. */
export const SCENE_MB = 24;

/**
 * The rest view for Switch's end, Shape and Move: the screen 1352 px wide
 * (70 % of the frame; the old FULL was 74 %; camera.ts FULL is now this view), the whole lid in frame, the desktop's top edge 182 px from the
 * frame's top (the lid's rim then sits a steady gap under the caption).
 */
const REST_ZOOM = 0.88;
const REST_TOP = 182;
export const REST = { x: DESK_W / 2, y: DESK_H / 2, zoom: REST_ZOOM, z: 0, rx: 0, ry: 0, sx: 960, sy: REST_TOP + (DESK_H / 2) * (1536 / DESK_W) * REST_ZOOM };
/** Where a desk y lands in the frame at rest (no tilt): for framing other views against REST. */
export const restTop = REST_TOP;
