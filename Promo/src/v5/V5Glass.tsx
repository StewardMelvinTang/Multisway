import React from "react";
import { AbsoluteFill } from "remotion";
import { RealLook } from "../explore/real/look";
import { WindowDetail } from "../stage/Window";
import { barTabs, StackBar } from "./bars";
import { LEFT2, RIGHT2 } from "./desk";
import { MacbookInterface } from "./Stage3D";
import { LOOK } from "./V5Switch";
import { Win } from "./win";
import { WORLDS } from "./worlds";

// Composition `v5-glass`: not a scene of the film. The MacBook's desktop, flat, with the app's glass bars where they lie on the bare
// wallpaper: the tab bar of a stack at the left, above it nothing but the picture; the open pill, the closed one and the one for the
// finger at the right; a second tab bar low down. To judge a wallpaper and the names on the glass over it (`--props '{"wall":"lake"}'`).

/** Scene points: the menu bar ends at 24 (Stage3D.tsx, `SCENE_DESK`). */
const TOP = 24;
const LEFT = { x: 0, y: TOP, w: 560, h: 900 };
const RIGHT = { x: 560, y: TOP, w: 880, h: 900 };
const LOW = { x: 860, y: 588, w: 540, h: 290 };

export const V5Glass: React.FC = () => (
  <WindowDetail.Provider value>
    <RealLook.Provider value={LOOK}>
      <AbsoluteFill>
        <MacbookInterface app="Notes" world={WORLDS.A}>
          <Win kind="notes" rect={{ ...LEFT, y: TOP + 30, h: LEFT.h - 30 }} z={10} focused squareTop />
          <StackBar zone={LEFT} tabs={barTabs(["notes", "pdf", "browser", "chat"])} selected={0} style={0} z={11} />
          <StackBar zone={{ ...RIGHT, y: TOP + 12 }} tabs={barTabs(RIGHT2)} selected={2} style={1} expansion={1} z={12} />
          <StackBar zone={{ ...RIGHT, y: TOP + 74 }} tabs={barTabs(LEFT2)} selected={1} style={1} z={12} />
          <StackBar zone={{ ...RIGHT, y: TOP + 232 }} tabs={barTabs(["mail", "assistant", "gallery", "terminal"])} selected={1} style={1} expansion={1} touch={1} z={12} />
          <Win kind="calendar" rect={{ ...LOW, y: LOW.y + 30, h: LOW.h - 30 }} z={10} squareTop />
          <StackBar zone={LOW} tabs={barTabs(["calendar", "mail", "sheet"])} selected={0} style={0} z={11} />
        </MacbookInterface>
      </AbsoluteFill>
    </RealLook.Provider>
  </WindowDetail.Provider>
);
