import React from "react";
import { kf, path, ramp, type PathKey } from "../lib/anim";
import { MENU_BAR, stackFrame, type Rect } from "../lib/layout";
import { Window } from "../stage/Window";
import { TabBar } from "../stage/StackBars";
import { Divider, Pointer } from "../stage/Overlays";
import { LoopFrame } from "./LoopFrame";

// linked-resize (5 s): Equal Halves, tab bar style. Hovering where the two windows meet shows the
// line; dragging it resizes both windows and the right stack's tab bar, with the grip showing
// while dragging (README, "Create and resize layouts"). Dragged back, it ends on frame 0.

export const LINKED_RESIZE = { w: 1120, h: 700, frames: 150 };

const PRESS = 40;
const RELEASE = 120;

const Body: React.FC<{ f: number }> = ({ f }) => {
  const { w, h } = LINKED_RESIZE;
  const mid = w / 2;
  const seam = kf(f, [
    [PRESS + 4, mid],
    [80, mid - w * 0.2],
    [86, mid - w * 0.2],
    [118, mid],
  ]);
  const keys: PathKey[] = [
    [0, 700, 430],
    [10, 700, 430],
    [28, mid + 1, 400],
    [PRESS + 4, mid + 1, 400],
  ];
  const p0 = path(f, keys);
  const p = f >= PRESS + 4 && f <= RELEASE ? { x: seam + 1, y: 400 } : f > RELEASE ? path(f, [[RELEASE, mid + 1, 400], [126, mid + 1, 400], [146, 700, 430]]) : p0;
  const left: Rect = { x: 0, y: MENU_BAR, w: seam, h: h - MENU_BAR };
  const right: Rect = { x: seam, y: MENU_BAR, w: w - seam, h: h - MENU_BAR };
  const hover = Math.min(ramp(f, 28, 34), 1 - ramp(f, 128, 134));
  const grip = Math.min(ramp(f, PRESS + 2, PRESS + 8), 1 - ramp(f, RELEASE, RELEASE + 6));
  return (
    <>
      <Window kind="browser" rect={left} z={10} />
      <Window kind="notes" rect={stackFrame(right, true)} z={20} focused squareTop />
      <TabBar zone={right} tabs={["notes", "terminal"]} selected={0} z={30} />
      <Divider x={seam} top={MENU_BAR} bottom={h} opacity={hover} grip={grip} />
      <Pointer x={p.x} y={p.y} pressed={f >= PRESS && f < RELEASE ? 1 : 0} />
    </>
  );
};

export const LinkedResize: React.FC = () => <LoopFrame w={LINKED_RESIZE.w} h={LINKED_RESIZE.h} app={() => "Notes"} Body={Body} />;
