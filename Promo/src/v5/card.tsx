import type { ViewKey } from "./camera";
import { FULL } from "./camera";
import type { View } from "./Stage3D";
import { bar } from "./timeline";

// Break 1 (27:3 to 29:3), the camera's part: on the first beat of true silence it lifts off the MacBook, which sinks out
// of the frame; it holds over the empty backdrop while "Move and resize from anywhere." is set on the grid (grid.ts,
// `resizeShot`; titles.tsx draws it); and it brings the MacBook back up under the sentence as that becomes the Move
// chapter's caption, into the outline the grid's rectangle has opened to.

/**
 * Key times (film T), for the other chapters and the sound: the lift off the stage, the push on which the grid's divider
 * is let go, and the moment the camera is home on the MacBook again.
 */
export const CK = {
  lift: bar(27, 3),
  leave: bar(28, 4.5),
  /** The camera starts down as the words leave the middle of the frame, takes 23 T, and is home on 29:3, where the Move chapter's window opens. */
  back: bar(29, 3) - 23.5,
  home: bar(29, 3) - 0.5,
};

/** From wherever the previous chapter left it (at rest on the whole MacBook) it lifts, with a slight tilt, and comes back. A chapter that follows starts its own moves after `CK.home`. */
const UP: Partial<View> = { ...FULL, zoom: 0.86, rx: 7, ry: 0, z: 0, sy: FULL.sy + 950 };
export const CARD_VIEW: ViewKey[] = [
  [CK.lift, FULL],
  // A long lift (on a faster one the empty backdrop read as a stop). It is silent, so its length moves no sound.
  [bar(28, 4), UP],
  [CK.back, UP],
  [CK.home, FULL],
];
