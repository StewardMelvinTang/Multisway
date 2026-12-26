import React from "react";
import { clamp, ease, glide2, press, S, spr, sprTo, tween, type K2 } from "../lib/motion";
import { Window } from "../stage/Window";
import { TabBar, tabBarTabCenter } from "../stage/StackBars";
import { APPS } from "../stage/apps";
import { depth, Layer, type View } from "./space";
import { CAMERA_EASE, FULL, Ptr, type HintItem, type ViewKey } from "./kit";
import { WL, WR, ZL, ZR } from "./desk";
import { LEFT2, PICK, RIGHT2 } from "./stack";
import { T } from "./timeline";

// 0:20–0:32 — Switch (bars 11–16). Tabs are clicked on the beats; then the camera tilts and the
// stack's windows are drawn one behind another, so ⌃⌥E and ⌃⌥Q can be seen bringing the next one
// forward (a diagram: see README, "Simplifications"); then the ⌃⌥W picker chooses one by typing.

const w = T.switch;
const N = RIGHT2.length;
const tab = (i: number) => tabBarTabCenter(ZR, N, i);
/** The selection when the camera tilts (the last tab clicked). */
const DECK_START = 3;
/** Degrees between neighbouring windows of the fanned stack. */
const FAN = 5.4;
const GAP = 56;

export const WK = {
  clicks: [w + 45, w + 60, w + 75],
  next: [w + 120, w + 135, w + 150, w + 165],
  prev: [w + 185],
  tilt: w + 80,
  deck: w + 118,
  flat: w + 204,
  flatEnd: w + 242,
  picker: w + 246,
  typing: [w + 264, w + 274],
  choose: w + 304,
};

/** The right stack's selection over time. */
const SEL: [number, number][] = [
  // The app picked in the pill at the end of the Stack chapter.
  [0, PICK],
  [WK.clicks[0], 1],
  [WK.clicks[1], 2],
  [WK.clicks[2], 3],
  [WK.next[0], 4],
  [WK.next[1], 5],
  [WK.next[2], 0],
  [WK.next[3], 1],
  [WK.prev[0], 0],
  [WK.choose, 2],
];
const selAt = (t: number) => SEL.filter((k) => t >= k[0]).pop() ?? SEL[0];
export const switchApp = (t: number) => APPS[RIGHT2[selAt(t)[1]]].app;

/** 0 flat, 1 the stack drawn in depth. */
export const deckAt = (t: number) => (t < WK.flat ? CAMERA_EASE((t - WK.tilt) / (WK.deck - WK.tilt)) : 1 - CAMERA_EASE((t - WK.flat) / (WK.flatEnd - WK.flat)));

/** Left edge at desk x 402, just before the left stack's last tab. */
const TABS: Partial<View> = { x: 1036, y: 298, zoom: 1.42, rx: 0, ry: 0, z: 0, sx: 960, sy: 612 };
const DECK: Partial<View> = { x: 890, y: 400, zoom: 0.72, rx: 12, ry: -21, z: 120, sx: 960, sy: 640 };
export const SWITCH_VIEW: ViewKey[] = [
  [w + 4, FULL],
  [w + 44, TABS],
  [WK.tilt, TABS],
  [WK.deck, DECK],
  [WK.flat, DECK],
  [WK.flatEnd, TABS],
  [w + 316, TABS],
  [w + 358, FULL],
];

export const SWITCH_HINTS: HintItem[] = [
  { at: w + 106, out: w + 176, keys: ["⌃", "⌥", "E"], label: "Next window", presses: WK.next },
  { at: w + 178, out: w + 212, keys: ["⌃", "⌥", "Q"], label: "Previous window", presses: WK.prev },
  { at: WK.picker - 8, out: w + 258, keys: ["⌃", "⌥", "W"], label: "Pick a window", presses: [WK.picker] },
  { at: w + 260, out: w + 296, keys: ["B", "U"], label: "Type part of its title", presses: WK.typing },
  { at: w + 298, out: w + 330, keys: ["↩"], label: "Return", presses: [WK.choose] },
];

const PTR: K2[] = [
  [w + 18, 1180, 560],
  [w + 40, tab(1).x + 6, tab(1).y + 10, true],
  [w + 49, tab(1).x + 6, tab(1).y + 10, true],
  [w + 57, tab(2).x + 6, tab(2).y + 10, true],
  [w + 64, tab(2).x + 6, tab(2).y + 10, true],
  [w + 72, tab(3).x + 6, tab(3).y + 10, true],
  [w + 79, tab(3).x + 6, tab(3).y + 10, true],
  [w + 98, 900, 330],
];

/**
 * How many steps the stack has turned: +1 for each Next, −1 for each Previous, each on a spring with
 * no overshoot. Every window's place follows from this one number, so Next and Previous are the same
 * move run forwards and backwards.
 */
export const STEPS: [number, number][] = [...WK.next.map((k): [number, number] => [k, 1]), ...WK.prev.map((k): [number, number] => [k, -1])].sort((a, b) => a[0] - b[0]);
const turnsAt = (t: number) => STEPS.reduce((sum, [at, dir]) => sum + dir * spr(t, at, { w: 11.5, z: 1 }), 0);
const mod = (a: number, n: number) => ((a % n) + n) % n;

/**
 * A window's pose at place `d`: 0 is the front, N − 1 the back. Places below 0 are in front of the
 * stack, where the window that is leaving the front tips away and fades; places above N − 1 are
 * behind it, where the same window fades in at the back.
 */
function pose(d: number, deck: number) {
  const lead = Math.max(0, -d);
  const tail = Math.max(0, d - (N - 1));
  return {
    z: (N - 1 - d) * (0.12 + GAP * deck) + lead * 30 * deck,
    angle: (d >= 0 ? FAN * d : -7 * lead) * deck,
    shift: -90 * lead * deck,
    // Windows behind the front one fade in as the stack opens, so their shadows don't arrive at once.
    opacity: (1 - ease.inOutCubic(clamp(lead > 0 ? lead * 1.25 : tail * 1.25))) * (d > 0.5 ? clamp(deck * 5) : 1),
    shade: clamp(Math.max(0, d) * 0.07 * deck, 0, 0.36),
    blur: Math.max(0, d - 0.5) * 0.3 * deck,
  };
}

export const SwitchScene: React.FC<{ t: number; zoom: number }> = ({ t, zoom }) => {
  const deck = clamp(deckAt(t));
  const [at, cur] = selAt(t);
  const prev = SEL.filter((k) => k[0] < at).pop();
  const fade = prev ? tween(t, at, at + 5, ease.outCubic) : 1;
  const pop = prev ? spr(t, at, S.ui) : 1;
  const p = glide2(t, PTR);
  const filter = t >= WK.typing[1] ? "bu" : t >= WK.typing[0] ? "b" : "";
  const pickerOn = t >= WK.picker && t < WK.choose;
  const pickerIndex = filter === "bu" ? 2 : 0;
  const hover = t >= w + 36 && t < w + 52 ? 1 : t >= w + 52 && t < w + 67 ? 2 : t >= w + 67 && t < w + 86 ? 3 : null;
  const turns = turnsAt(t);
  return (
    <>
      <Layer z={depth(1, 0)}>
        <Window kind="chat" rect={WL} z={10} squareTop />
        <TabBar zone={ZL} tabs={LEFT2} selected={3} z={12} />
      </Layer>
      {deck <= 0 ? (
        <Layer z={depth(2, 0)}>
          {prev && fade < 1 && prev[1] !== cur && <Window kind={RIGHT2[prev[1]]} rect={WR} z={10} squareTop focused />}
          <Window kind={RIGHT2[cur]} rect={WR} z={11} squareTop focused opacity={fade} scale={0.985 + 0.015 * pop} />
        </Layer>
      ) : (
        RIGHT2.flatMap((kind, i) => {
          const u = mod(i - DECK_START - turns, N);
          // A window between the back and the front is drawn twice: fading out at one end of the
          // stack while it fades in at the other. Nothing ever passes through another window.
          const places = u > N - 1 ? [u, u - N] : [u];
          return places.map((d) => {
            const q = pose(d, deck);
            if (q.opacity <= 0.002) return null;
            return (
              <Layer key={`${kind}${d < 0 ? "-lead" : ""}`} z={depth(2, 0) + q.z}>
                <div style={{ position: "absolute", left: 0, top: 0, transformOrigin: `${WR.x + WR.w}px ${WR.y + WR.h}px`, rotate: `${q.angle}deg`, translate: `${q.shift}px ${-q.shift * 0.25}px` }}>
                  <Window kind={kind} rect={WR} z={10} squareTop={deck < 0.5} focused opacity={q.opacity} shade={q.shade} blur={q.blur} />
                </div>
              </Layer>
            );
          });
        })
      )}
      <Layer z={depth(3, 0) + (N - 1) * GAP * deck}>
        <TabBar zone={ZR} tabs={RIGHT2} selected={sprTo(t, SEL, S.ui)} z={12} hover={hover} closeOpacity={hover !== null ? 1 : 0} picker={pickerOn ? { index: pickerIndex, filter } : null} />
      </Layer>
      <Ptr x={p.x} y={p.y} zoom={zoom} clicks={WK.clicks} opacity={Math.min(tween(t, w + 18, w + 28), 1 - tween(t, w + 84, w + 96))} pressed={Math.max(...WK.clicks.map((k) => press(t, k, k + 4)))} />
    </>
  );
};

/** The pointer path, for the style exploration's cameras (src/explore/film/focus.ts). */
export const switchPointer = (t: number) => glide2(t, PTR);
