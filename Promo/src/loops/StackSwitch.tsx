import React from "react";
import { kf, path, ramp, type PathKey } from "../lib/anim";
import { contains, zones } from "../lib/layout";
import { Window } from "../stage/Window";
import { Pill, pillTabCenter } from "../stage/StackBars";
import { Pointer, ZoneHighlight } from "../stage/Overlays";
import { APPS, type Kind } from "../stage/apps";
import { currentIndex, selectionPos, shownWindows, type Switch } from "../stage/stack";
import { draggedRect, smoothed } from "../stage/motion";
import { LoopFrame } from "./LoopFrame";

// stack-switch (7 s): Narrow Left / Wide Right, pill style. Terminal is Shift-dragged onto the right
// zone and joins its stack; the pill grows a third entry, opens on hover, a click picks Notes, and
// ⌃⌥Q goes back to the browser. Cross-fades to frame 0. (Assumes "Show tabs on every stack", so the
// pill stays visible while the loose Terminal window has focus.)

export const STACK_SWITCH = { w: 1120, h: 700, frames: 210 };

const TABS: Kind[] = ["browser", "notes", "terminal"];
const SWITCHES: Switch[] = [
  [0, 0],
  [84, 2], // Terminal joins and is selected
  [128, 1], // click Notes on the pill
  [168, 0], // ⌃⌥Q
];
const GRAB = 38;
const DROP = 84;

const Body: React.FC<{ f: number }> = ({ f }) => {
  const [left, right] = zones("narrowLeftWideRight", STACK_SWITCH.w, STACK_SWITCH.h);
  const notesTab = pillTabCenter(right, 3, 1, 1);
  const keys: PathKey[] = [
    [0, 560, 470],
    [14, 560, 470],
    [36, 470, 346],
    [GRAB + 2, 470, 346],
    [80, 800, 230],
    [DROP + 6, 800, 230],
    [112, notesTab.x + 30, 60],
    [124, notesTab.x - 6, notesTab.y + 4],
    [132, notesTab.x - 6, notesTab.y + 4],
    [156, 800, 470],
    [194, 560, 470],
  ];
  const pt = (frame: number) => path(frame, keys);
  const p = pt(f);
  const terminalStart = { x: 250, y: 330, w: 430, h: 300 };
  const terminal = draggedRect(f, terminalStart, pt, GRAB, DROP, right);
  const highlight = smoothed(f, (k) => k >= GRAB + 2 && k < DROP && contains(right, pt(k).x, pt(k).y));
  const joined = f >= DROP;
  const expansion = Math.min(ramp(f, 108, 116), 1 - ramp(f, 144, 152));
  const hoverNotes = f >= 122 && f < 136;
  return (
    <>
      <Window kind="pdf" rect={left} z={10} />
      {f < DROP + 8
        ? <Window kind="browser" rect={right} z={20} />
        : shownWindows(f, SWITCHES).map(({ index, opacity }) => (
            <Window key={index} kind={TABS[index]} rect={right} z={20 + (opacity < 1 ? 1 : 0)} opacity={opacity} focused />
          ))}
      {f < DROP + 8 && <Window kind="terminal" rect={terminal} z={40} focused />}
      <Pill
        zone={right}
        tabs={joined ? TABS : TABS.slice(0, 2)}
        count={joined ? kf(f, [[DROP, 2], [DROP + 8, 3]]) : 2}
        lastTabOpacity={joined ? ramp(f, DROP + 2, DROP + 8) : 1}
        selected={joined ? selectionPos(f, SWITCHES) : 0}
        expansion={expansion}
        z={30}
        hover={hoverNotes ? 1 : null}
        closeOpacity={hoverNotes ? ramp(f, 122, 126) : 0}
      />
      <ZoneHighlight rect={right} opacity={highlight} label="Right Zone" />
      <Pointer x={p.x} y={p.y} clicks={[128]} pressed={(f >= GRAB && f < DROP) || (f >= 128 && f < 132) ? 1 : 0} />
    </>
  );
};

export const StackSwitch: React.FC = () => (
  <LoopFrame
    w={STACK_SWITCH.w}
    h={STACK_SWITCH.h}
    crossfade={16}
    app={(f) => (f < DROP ? "Terminal" : APPS[TABS[currentIndex(f, SWITCHES)]].app)}
    keys={[
      { at: GRAB + 2, keys: ["⇧"], label: "Shift", hold: DROP - GRAB },
      { at: 168, keys: ["⌃", "⌥", "Q"] },
    ]}
    Body={Body}
  />
);
