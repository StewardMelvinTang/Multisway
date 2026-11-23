import React from "react";
import { AbsoluteFill, useCurrentFrame, useVideoConfig } from "remotion";
import { path, ramp, step } from "../lib/anim";
import { stackFrame, zones } from "../lib/layout";
import { Screen } from "../stage/Screen";
import { Window } from "../stage/Window";
import { TabBar, tabBarTabCenter } from "../stage/StackBars";
import { Keycaps, Pointer } from "../stage/Overlays";
import { APPS, type Kind } from "../stage/apps";
import { currentIndex, selectionPos, shownWindows, type Switch } from "../stage/stack";

// hero (10 s): Equal Halves, tab bar style. Reference.pdf stays on the left the whole time while
// the stack on the right switches by a tab click, ⌃⌥E twice and the ⌃⌥W picker. Ends on frame 0.

export const HERO = { w: 1440, h: 900, frames: 300 };

const TABS: Kind[] = ["browser", "notes", "terminal"];
const SWITCHES: Switch[] = [
  [0, 1],
  [84, 0], // click the browser tab
  [128, 1], // ⌃⌥E
  [164, 2], // ⌃⌥E
  [260, 1], // ⌃⌥W, type "Ide", Return
];

export const Hero: React.FC = () => {
  const f = useCurrentFrame();
  const { width } = useVideoConfig();
  const [left, right] = zones("equalHalves", HERO.w, HERO.h);
  const frame = stackFrame(right, true);
  const browserTab = tabBarTabCenter(right, 3, 0);
  const rest = { x: 1010, y: 560 };
  const p = path(f, [
    [0, rest.x, rest.y],
    [60, rest.x, rest.y],
    [82, browserTab.x - 10, browserTab.y + 2],
    [96, browserTab.x - 10, browserTab.y + 2],
    [120, 1080, 600],
    [268, 1080, 600],
    [294, rest.x, rest.y],
  ]);
  const overBrowserTab = f >= 80 && f < 98;
  const pickerOpen = f >= 200 && f < 262;
  const filter = step(f, [
    [0, ""],
    [222, "I"],
    [232, "Id"],
    [242, "Ide"],
  ]);
  const pickerIndex = step(f, [
    [0, 2],
    [222, 1],
  ]);
  const sel = currentIndex(f, SWITCHES);
  return (
    <AbsoluteFill style={{ backgroundColor: "#0A111E" }}>
      <Screen
        w={HERO.w}
        h={HERO.h}
        scale={width / HERO.w}
        app={APPS[TABS[sel]].app}
        overlay={null}
      >
        <Window kind="pdf" rect={left} z={10} />
        {shownWindows(f, SWITCHES).map(({ index, opacity }) => (
          <Window key={index} kind={TABS[index]} rect={frame} z={20 + (opacity < 1 ? 1 : 0)} opacity={opacity} focused squareTop />
        ))}
        <TabBar
          zone={right}
          tabs={TABS}
          selected={selectionPos(f, SWITCHES)}
          z={30}
          hover={overBrowserTab ? 0 : null}
          closeOpacity={overBrowserTab ? ramp(f, 80, 85) : 0}
          picker={pickerOpen ? { index: pickerIndex, filter } : null}
        />
        <Pointer x={p.x} y={p.y} clicks={[84]} pressed={f >= 84 && f < 88 ? 1 : 0} />
      </Screen>
      <Keycaps
        events={[
          { at: 128, keys: ["⌃", "⌥", "E"] },
          { at: 164, keys: ["⌃", "⌥", "E"] },
          { at: 200, keys: ["⌃", "⌥", "W"], hold: 14 },
          { at: 222, keys: ["I"], hold: 6 },
          { at: 232, keys: ["D"], hold: 6 },
          { at: 242, keys: ["E"], hold: 8 },
          { at: 258, keys: ["↩"], label: "Return", hold: 14 },
        ]}
      />
    </AbsoluteFill>
  );
};
