import { easeInOut, kf, ramp, type Key } from "../lib/anim";

/** A switch: at `frame`, the stack's selection becomes `index`. The first entry is the start state. */
export type Switch = [frame: number, index: number];

/** The selection highlight's position, sliding over `slide` frames at each switch. */
export function selectionPos(f: number, switches: Switch[], slide = 8): number {
  const keys: Key[] = [[switches[0][0], switches[0][1]]];
  for (let i = 1; i < switches.length; i++) {
    keys.push([switches[i][0], switches[i - 1][1]]);
    keys.push([switches[i][0] + slide, switches[i][1]]);
  }
  return kf(f, keys, easeInOut);
}

/**
 * Which window of the stack shows in the zone. The chosen window comes in over a few frames,
 * on top of the one it replaces (Multisway moves the chosen window in, then the previous out).
 */
export function shownWindows(f: number, switches: Switch[], fade = 4): { index: number; opacity: number }[] {
  let k = 0;
  for (let i = 0; i < switches.length; i++) if (f >= switches[i][0]) k = i;
  const current = switches[k][1];
  if (k === 0) return [{ index: current, opacity: 1 }];
  const prev = switches[k - 1][1];
  const t = ramp(f, switches[k][0], switches[k][0] + fade);
  if (t >= 1 || prev === current) return [{ index: current, opacity: 1 }];
  return [
    { index: prev, opacity: 1 },
    { index: current, opacity: t },
  ];
}

export function currentIndex(f: number, switches: Switch[]): number {
  let v = switches[0][1];
  for (const [frame, index] of switches) if (f >= frame) v = index;
  return v;
}
