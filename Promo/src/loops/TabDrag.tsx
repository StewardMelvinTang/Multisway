import React from "react";
import { easeOut, lerp, path, ramp, type PathKey } from "../lib/anim";
import { contains, stackFrame, zones } from "../lib/layout";
import { Window } from "../stage/Window";
import { TabBar, tabBarTabCenter } from "../stage/StackBars";
import { Ghost, Pointer, ZoneHighlight } from "../stage/Overlays";
import type { Kind } from "../stage/apps";
import { smoothed, swap } from "../stage/motion";
import { LoopFrame } from "./LoopFrame";

// tab-drag (9 s): Equal Halves, tab bar style.
// 1. Pull the Terminal tab out, carry it toward the left zone, bring it back over its own tab bar
//    and let go: the icon goes back and nothing changes (README, "Drag a tab to another zone").
// 2. Pull it out again and drop it on the left zone: Terminal joins that zone's stack.
// 3. Drag it from the left tab bar back onto the right zone: back to frame 0.

export const TAB_DRAG = { w: 1120, h: 700, frames: 270 };

const RIGHT3: Kind[] = ["browser", "notes", "terminal"];
const RIGHT2: Kind[] = ["browser", "notes"];
const LEFT2: Kind[] = ["pdf", "terminal"];

const CANCEL = { press: 38, lift: 46, release: 96 };
const JOIN = { press: 110, lift: 116, drop: 156 };
const BACK = { press: 202, lift: 208, drop: 244 };

const Body: React.FC<{ f: number }> = ({ f }) => {
  const [left, right] = zones("equalHalves", TAB_DRAG.w, TAB_DRAG.h);
  const t2 = tabBarTabCenter(right, 3, 2);
  const lt1 = tabBarTabCenter(left, 2, 1);
  const keys: PathKey[] = [
    [0, 840, 400],
    [12, 840, 400],
    [34, t2.x - 8, t2.y + 2],
    [CANCEL.press + 2, t2.x - 8, t2.y + 2],
    [52, t2.x - 30, 100],
    [74, 300, 220],
    [92, t2.x - 8, t2.y + 4],
    [JOIN.press, t2.x - 8, t2.y + 4],
    [122, t2.x - 40, 110],
    [150, 300, 230],
    [JOIN.drop + 4, 300, 230],
    [196, lt1.x - 8, lt1.y + 2],
    [BACK.press + 2, lt1.x - 8, lt1.y + 2],
    [214, lt1.x + 20, 110],
    [238, 840, 230],
    [BACK.drop + 4, 840, 230],
    [266, 840, 400],
  ];
  const pt = (k: number) => path(k, keys);
  const p = pt(f);

  const stateB = f >= JOIN.drop && f < BACK.drop;
  const [outJoin, inJoin] = swap(f, JOIN.drop);
  const [outBack, inBack] = swap(f, BACK.drop);
  // Opacity of the "Terminal in the left stack" state.
  const leftStack = f < BACK.drop ? (f >= JOIN.drop ? inJoin : 0) : outBack;
  const rightFrame = stackFrame(right, true);

  // Ghost: which drag is active, and how lifted it is.
  const inDrag = (k: number, d: { lift: number; end: number }) => k >= d.lift && k < d.end;
  const drag1 = inDrag(f, { lift: CANCEL.lift, end: CANCEL.release });
  const drag2 = inDrag(f, { lift: JOIN.lift, end: JOIN.drop });
  const drag3 = inDrag(f, { lift: BACK.lift, end: BACK.drop });
  const returning = f >= CANCEL.release && f < CANCEL.release + 9;
  const lift = drag1 ? ramp(f, CANCEL.lift, CANCEL.lift + 6, easeOut) : drag2 ? ramp(f, JOIN.lift, JOIN.lift + 6, easeOut) : drag3 ? ramp(f, BACK.lift, BACK.lift + 6, easeOut) : returning ? 1 - ramp(f, CANCEL.release, CANCEL.release + 8) : 0;
  const ghostVisible = drag1 || drag2 || drag3 || returning || (f >= JOIN.drop && f < JOIN.drop + 4) || (f >= BACK.drop && f < BACK.drop + 4);
  const ghostOpacity = returning ? 1 - ramp(f, CANCEL.release + 4, CANCEL.release + 9) : f >= JOIN.drop && f < JOIN.drop + 4 ? 1 - ramp(f, JOIN.drop, JOIN.drop + 4) : f >= BACK.drop && f < BACK.drop + 4 ? 1 - ramp(f, BACK.drop, BACK.drop + 4) : 1;
  const ghostPos = returning ? { x: lerp(pt(CANCEL.release).x, t2.x - 50, ramp(f, CANCEL.release, CANCEL.release + 8, easeOut)), y: lerp(pt(CANCEL.release).y, t2.y, ramp(f, CANCEL.release, CANCEL.release + 8, easeOut)) } : p;
  // Over another zone the zone picker shows and the ghost gets its title; over its own zone only the icon.
  const ownZone = (k: number) => (k >= BACK.lift && k < BACK.drop ? left : right);
  const otherZone = (k: number) => (k >= BACK.lift && k < BACK.drop ? right : left);
  const dragging = (k: number) => inDrag(k, { lift: CANCEL.lift, end: CANCEL.release }) || inDrag(k, { lift: JOIN.lift, end: JOIN.drop }) || inDrag(k, { lift: BACK.lift, end: BACK.drop });
  const overOther = (k: number) => dragging(k) && contains(otherZone(k), pt(k).x, pt(k).y);
  const leftHighlight = smoothed(f, (k) => overOther(k) && otherZone(k) === left);
  const rightHighlight = smoothed(f, (k) => overOther(k) && otherZone(k) === right);
  const titleOpacity = smoothed(f, (k) => dragging(k) && !contains(ownZone(k), pt(k).x, pt(k).y), 4);

  const hoverT2 = f >= 30 && f < CANCEL.lift;
  return (
    <>
      {/* Left zone: the PDF alone, or a stack of the PDF and Terminal. */}
      {/* The PDF is parked while Terminal is selected in the left stack; it stays under the cross-fades. */}
      <Window kind="pdf" rect={left} z={10} opacity={leftStack >= 1 ? 0 : 1} />
      {leftStack > 0 && <Window kind="terminal" rect={stackFrame(left, true)} z={11} opacity={leftStack} focused squareTop />}
      {leftStack > 0 && <TabBar zone={left} tabs={LEFT2} selected={1} z={12} opacity={leftStack} lifted={drag3 ? 1 : null} />}

      {/* Right zone: three tabs with Terminal selected, or two with the browser selected. When the selected
          last tab leaves, the selection wraps to the first window (WindowStacks.remove, then .next from the gap). */}
      <Window kind="browser" rect={rightFrame} z={20} focused squareTop opacity={f >= JOIN.drop && f < BACK.drop + 5 ? 1 : 0} />
      <Window kind="terminal" rect={rightFrame} z={21} focused squareTop opacity={f < JOIN.drop ? 1 : f >= BACK.drop ? inBack : outJoin} />
      {(f < JOIN.drop + 5 || f >= BACK.drop) && (
        <TabBar
          zone={right}
          tabs={RIGHT3}
          selected={2}
          z={30}
          opacity={f < JOIN.drop ? 1 : f >= BACK.drop ? inBack : outJoin}
          lifted={drag1 || returning || drag2 ? 2 : null}
          hover={hoverT2 ? 2 : null}
          closeOpacity={hoverT2 ? ramp(f, 30, 35) : 0}
        />
      )}
      {stateB || (f >= BACK.drop && f < BACK.drop + 5) ? <TabBar zone={right} tabs={RIGHT2} selected={0} z={31} opacity={f >= BACK.drop ? outBack : inJoin} /> : null}

      <ZoneHighlight rect={left} opacity={leftHighlight} label="Left Zone" />
      <ZoneHighlight rect={right} opacity={rightHighlight} label="Right Zone" />
      {ghostVisible && <Ghost x={ghostPos.x} y={ghostPos.y} kind="terminal" lift={lift} titleOpacity={returning ? 0 : titleOpacity} opacity={ghostOpacity} />}
      <Pointer
        x={p.x}
        y={p.y}
        pressed={(f >= CANCEL.press && f < CANCEL.release) || (f >= JOIN.press && f < JOIN.drop) || (f >= BACK.press && f < BACK.drop) ? 1 : 0}
      />
    </>
  );
};

export const TabDrag: React.FC = () => (
  <LoopFrame
    w={TAB_DRAG.w}
    h={TAB_DRAG.h}
    app={() => "Terminal"}
    Body={Body}
  />
);
