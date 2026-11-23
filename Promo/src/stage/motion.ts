import { easeOut, ramp, type Pt } from "../lib/anim";
import { lerpRect, type Rect } from "../lib/layout";

/**
 * A window dragged by its title bar and dropped into a zone: it follows the pointer from `grab` to
 * `drop`, then animates into `target` (pointer drops use a short snap animation).
 */
export function draggedRect(f: number, start: Rect, pointerAt: (frame: number) => Pt, grab: number, drop: number, target: Rect | null, snap = 7): Rect {
  if (f < grab) return start;
  const g = pointerAt(grab);
  const at = (frame: number): Rect => {
    const p = pointerAt(frame);
    return { ...start, x: start.x + p.x - g.x, y: start.y + p.y - g.y };
  };
  if (f < drop || !target) return at(Math.min(f, drop));
  return lerpRect(at(drop), target, ramp(f, drop, drop + snap, easeOut));
}

/** Smooths an on/off condition into a short linear fade by averaging it over the last `n` frames. */
export function smoothed(f: number, on: (frame: number) => boolean, n = 5): number {
  let sum = 0;
  for (let k = 0; k < n; k++) sum += on(f - k) ? 1 : 0;
  return sum / n;
}

/** Two states that cross-fade over `fade` frames at `at`: returns [outgoing opacity, incoming opacity]. */
export function swap(f: number, at: number, fade = 5): [number, number] {
  const t = ramp(f, at, at + fade, easeOut);
  return [1 - t, t];
}
