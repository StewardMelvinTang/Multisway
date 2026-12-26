import { stackFrame, type Rect } from "../lib/layout";
import type { Kind } from "../stage/apps";

// The MacBook's desktop (forked from src/launch/desk.ts): 1440 x 900 points, laid out under a 24 pt
// menu bar as the old scenes were (the Stage squeezes it under the MacBook's 38 pt menu bar, see
// Stage.tsx, `LAPTOP_MENU`). Narrow Left / Wide Right, a stack in each zone, tab bar style.
export const DESK = { w: 1440, h: 900 };
export const ZL: Rect = { x: 0, y: 24, w: DESK.w * 0.4, h: DESK.h - 24 };
export const ZR: Rect = { x: DESK.w * 0.4, y: 24, w: DESK.w * 0.6, h: DESK.h - 24 };
export const WL = stackFrame(ZL, true);
export const WR = stackFrame(ZR, true);

export const LEFT: Kind[] = ["pdf", "browser", "code"];
export const RIGHT: Kind[] = ["mail", "notes", "sheet", "chat", "terminal", "gallery"];
