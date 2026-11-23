// Screen geometry in logical points. Zones fill the usable area below the menu bar, edge to edge,
// as Multisway's zones do (the Dock is set to hide in these scenes).

export type Rect = { x: number; y: number; w: number; h: number };

export const MENU_BAR = 24;
/** Height of the tab bar strip; stacked windows sit directly below it (README, "Pill or tab bar"). */
export const STRIP = 30;
/** macOS 26 window corner radius (StackBar.swift, TabStripShape.windowCornerRadius). */
export const WINDOW_RADIUS = 16;

export type LayoutName =
  | "equalHalves"
  | "narrowLeftWideRight"
  | "threeColumns"
  | "fourQuarters"
  | "wideLeftTwoRight";

export function usable(W: number, H: number): Rect {
  return { x: 0, y: MENU_BAR, w: W, h: H - MENU_BAR };
}

export function zones(layout: LayoutName, W: number, H: number): Rect[] {
  const u = usable(W, H);
  const col = (x0: number, x1: number): Rect => ({ x: u.x + u.w * x0, y: u.y, w: u.w * (x1 - x0), h: u.h });
  switch (layout) {
    case "equalHalves":
      return [col(0, 0.5), col(0.5, 1)];
    case "narrowLeftWideRight":
      return [col(0, 0.4), col(0.4, 1)];
    case "threeColumns":
      return [col(0, 1 / 3), col(1 / 3, 2 / 3), col(2 / 3, 1)];
    case "fourQuarters":
      return [
        { x: u.x, y: u.y, w: u.w / 2, h: u.h / 2 },
        { x: u.x + u.w / 2, y: u.y, w: u.w / 2, h: u.h / 2 },
        { x: u.x, y: u.y + u.h / 2, w: u.w / 2, h: u.h / 2 },
        { x: u.x + u.w / 2, y: u.y + u.h / 2, w: u.w / 2, h: u.h / 2 },
      ];
    case "wideLeftTwoRight":
      return [
        col(0, 0.6),
        { x: u.x + u.w * 0.6, y: u.y, w: u.w * 0.4, h: u.h / 2 },
        { x: u.x + u.w * 0.6, y: u.y + u.h / 2, w: u.w * 0.4, h: u.h / 2 },
      ];
  }
}

/** Where a stack's windows sit: the zone, or the zone below its tab bar strip. */
export function stackFrame(zone: Rect, tabBar: boolean): Rect {
  return tabBar ? { x: zone.x, y: zone.y + STRIP, w: zone.w, h: zone.h - STRIP } : zone;
}

export function union(a: Rect, b: Rect): Rect {
  const x = Math.min(a.x, b.x);
  const y = Math.min(a.y, b.y);
  return { x, y, w: Math.max(a.x + a.w, b.x + b.w) - x, h: Math.max(a.y + a.h, b.y + b.h) - y };
}

export function lerpRect(a: Rect, b: Rect, t: number): Rect {
  return { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, w: a.w + (b.w - a.w) * t, h: a.h + (b.h - a.h) * t };
}

export function inset(r: Rect, d: number): Rect {
  return { x: r.x + d, y: r.y + d, w: r.w - 2 * d, h: r.h - 2 * d };
}

export const contains = (r: Rect, x: number, y: number) => x >= r.x && x <= r.x + r.w && y >= r.y && y <= r.y + r.h;
