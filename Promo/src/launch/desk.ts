import { stackFrame, type Rect } from "../lib/layout";
import type { Kind } from "../stage/apps";
import { DESK } from "./space";

// The tidy desktop of the launch cut: Narrow Left / Wide Right, a stack in each zone, tab bar style.
export const ZL: Rect = { x: 0, y: 24, w: DESK.w * 0.4, h: DESK.h - 24 };
export const ZR: Rect = { x: DESK.w * 0.4, y: 24, w: DESK.w * 0.6, h: DESK.h - 24 };
export const WL = stackFrame(ZL, true);
export const WR = stackFrame(ZR, true);

export const LEFT: Kind[] = ["pdf", "browser", "code"];
export const RIGHT: Kind[] = ["mail", "notes", "sheet", "chat", "terminal", "gallery"];
