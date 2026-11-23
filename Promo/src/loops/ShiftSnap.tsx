import React from "react";
import { path, type PathKey } from "../lib/anim";
import { contains, union, zones } from "../lib/layout";
import { Window } from "../stage/Window";
import { Pointer, ZoneHighlight } from "../stage/Overlays";
import { draggedRect, smoothed } from "../stage/motion";
import { LoopFrame } from "./LoopFrame";

// shift-snap (7 s): Three Columns. With Shift held, the browser is dragged over the middle zone,
// which lights up, and snaps into it. Then Notes: Shift over the middle zone, ⌘ added, moved to the
// right zone, and the highlight covers both; it drops across the two (README, "Drag to snap").
// Cross-fades to frame 0.

export const SHIFT_SNAP = { w: 1120, h: 700, frames: 210 };

const B = { grab: 32, drop: 66 };
const N = { grab: 102, command: 128, drop: 156 };

const Body: React.FC<{ f: number }> = ({ f }) => {
  const [z0, z1, z2] = zones("threeColumns", SHIFT_SNAP.w, SHIFT_SNAP.h);
  const span = union(z1, z2);
  const keys: PathKey[] = [
    [0, 640, 300],
    [14, 640, 300],
    [30, 560, 136],
    [B.grab + 2, 560, 136],
    [62, 560, 262],
    [B.drop + 8, 560, 262],
    [98, 800, 416],
    [N.grab + 2, 800, 416],
    [124, 560, 450],
    [N.command + 4, 560, 450],
    [150, 900, 450],
    [N.drop + 8, 900, 450],
    [194, 640, 300],
  ];
  const pt = (k: number) => path(k, keys);
  const p = pt(f);
  const browser = draggedRect(f, { x: 300, y: 120, w: 520, h: 380 }, pt, B.grab, B.drop, z1);
  const notes = draggedRect(f, { x: 420, y: 400, w: 440, h: 280 }, pt, N.grab, N.drop, span);
  const middle = smoothed(f, (k) => ((k >= B.grab + 2 && k < B.drop) || (k >= N.grab + 2 && k < N.command)) && contains(z1, pt(k).x, pt(k).y));
  const spanning = smoothed(f, (k) => k >= N.command && k < N.drop && !contains(z1, pt(k).x, pt(k).y));
  const firstOnly = smoothed(f, (k) => k >= N.command && k < N.drop && contains(z1, pt(k).x, pt(k).y));
  // Raise order: Notes starts on top; grabbing the browser raises it; grabbing Notes raises it again.
  const browserZ = f >= B.grab ? 40 : 20;
  const notesZ = f >= N.grab ? 50 : 30;
  return (
    <>
      <Window kind="pdf" rect={z0} z={10} />
      <Window kind="terminal" rect={z2} z={10} />
      <Window kind="browser" rect={browser} z={browserZ} focused={f >= B.grab && f < N.grab} />
      <Window kind="notes" rect={notes} z={notesZ} focused={f < B.grab || f >= N.grab} />
      <ZoneHighlight rect={z1} opacity={Math.max(middle, firstOnly)} />
      <ZoneHighlight rect={span} opacity={spanning} />
      <Pointer x={p.x} y={p.y} pressed={(f >= B.grab && f < B.drop) || (f >= N.grab && f < N.drop) ? 1 : 0} />
    </>
  );
};

export const ShiftSnap: React.FC = () => (
  <LoopFrame
    w={SHIFT_SNAP.w}
    h={SHIFT_SNAP.h}
    crossfade={16}
    app={(f) => (f >= B.grab && f < N.grab ? "Browser" : "Notes")}
    keys={[
      { at: B.grab + 2, keys: ["⇧"], label: "Shift", hold: B.drop - B.grab - 2 },
      { at: N.grab + 2, keys: ["⇧"], label: "Shift", hold: N.command - N.grab - 2 },
      { at: N.command, keys: ["⇧", "⌘"], hold: N.drop - N.command },
    ]}
    Body={Body}
  />
);
