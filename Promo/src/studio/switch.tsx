import React from "react";
import { clamp } from "../lib/motion";
import { tabBarTabCenter } from "../stage/StackBars";
import { barTabs, StackBar } from "./bars";
import { APPS } from "../stage/apps";
import { cutAt, depth, DUR, go, IO, Layer, pressOf, Ptr, ptrPath, Slot, span, type HintItem, type PathKey, Win } from "./kit";
import { DESK, WL, WR, ZL, ZR } from "./desk";
import { introGlow, LEFT2, PICK, RIGHT2, SWITCH_INTRO } from "./stack";
import { T } from "./timeline";
import { shapeIntro } from "./shape";

// 0:18–0:28 — Switch (bars 11–16), forked from src/launch/switch.tsx. Tabs are clicked on the beats;
// then the stack's windows fan out, so ⌃⌥E and ⌃⌥Q can be seen bringing the next one forward (a
// diagram); then the ⌃⌥W picker chooses one by typing.
//
// The fan. The old cut tilted the whole display and spread the windows like a hand of cards. The
// studio's screen is flat, so the stack itself turns in depth INSIDE the screen: its windows stand
// one behind the other in the right zone, turned 26° about a vertical axis, so their right edges
// read as a deck (the tab bar above them names each one). Each ⌃⌥E takes the front window off to
// the left and back round to the end of the deck while the whole deck steps forward one place, and
// the tab bar's selection moves with it: same zone, same windows, the next one in front. Then the
// deck closes up into the zone again. Everything is a 2D-flattened perspective transform per window
// (no preserve-3d, so the windows' z-index alone orders them), and the deck stays inside the zone.

const w = T.switch;
const N = RIGHT2.length;
const tab = (i: number) => tabBarTabCenter(ZR, N, i);
/** The selection when the fan opens (the last tab clicked). */
const DECK_START = 3;

/** Key times of the chapter (T). */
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

/** The chapter's opening beat (stack.tsx, `SWITCH_INTRO`): the right stack's tabs ripple. */
export const INTRO = SWITCH_INTRO;

/** The right stack's selection over time. */
const SEL: [number, number][] = [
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
/** Each change of the front window is answered within a frame of its key or click, on a frame boundary. */
const answerAt = (at: number) => cutAt(at + 0.5);
const selAt = (t: number) => SEL.filter((k, i) => (i === 0 ? true : t >= answerAt(k[0]))).pop() ?? SEL[0];
export const switchApp = (t: number) => APPS[RIGHT2[selAt(t)[1]]].app;

/** The changes made by a click or by Return in the picker: the selection is on the chosen tab at once. */
const INSTANT = new Set([...WK.clicks, WK.choose]);

/**
 * The tab bar's selection. A click (and Return in the picker) puts it on the chosen tab in the frame
 * that answers the press, as the window swaps. ⌃⌥E / ⌃⌥Q slide it to the neighbouring tab over 2 T
 * as the deck turns, and it jumps when the stack wraps round (last tab to first, or back):
 * sliding across the whole bar in 2 T swept over every tab between
 * in single frames (a pop at 22.32 s).
 */
function selection(t: number): number {
  let v = SEL[0][1];
  for (let i = 1; i < SEL.length; i++) {
    const [at, to] = SEL[i];
    if (INSTANT.has(at)) {
      if (t < answerAt(at)) break;
      v = to;
      continue;
    }
    if (t < at + 0.5) break;
    v = Math.abs(to - SEL[i - 1][1]) > 1 ? to : v + (to - v) * go(t, at + 0.5, 2);
  }
  return v;
}

/** The tab under the pointer's press: it darkens as the button goes down (1 T) and back up (1.5 T). */
const pressedTab = (t: number) => {
  const i = WK.clicks.findIndex((k) => t >= k - 0.5 && t < k + 4);
  return i < 0 ? null : { index: i + 1, amount: pressOf(t, WK.clicks[i], WK.clicks[i] + 2) };
};

/** 0 flat, 1 the stack fanned out. */
export const deckAt = (t: number) => (t < WK.flat ? IO((t - WK.tilt) / (WK.deck - WK.tilt)) : 1 - IO((t - WK.flat) / (WK.flatEnd - WK.flat)));

export const SWITCH_HINTS: HintItem[] = [
  { at: w + 106, out: w + 176, keys: ["⌃", "⌥", "E"], label: "Next window", presses: WK.next },
  { at: w + 178, out: w + 212, keys: ["⌃", "⌥", "Q"], label: "Previous window", presses: WK.prev },
  { at: WK.picker - 8, out: w + 258, keys: ["⌃", "⌥", "W"], label: "Pick a window", presses: [WK.picker] },
  { at: w + 260, out: w + 296, keys: ["B", "U"], label: "Type part of its title", presses: WK.typing },
  { at: w + 298, out: w + 330, keys: ["↩"], label: "Return", presses: [WK.choose] },
];

// Each tab is reached 1.5 T before its click and left 2 T after it.
const PTR: PathKey[] = [
  [w + 18, 1180, 560],
  [w + 43.5, tab(1).x + 6, tab(1).y + 10, true],
  [w + 47, tab(1).x + 6, tab(1).y + 10, true],
  [w + 58.5, tab(2).x + 6, tab(2).y + 10, true],
  [w + 62, tab(2).x + 6, tab(2).y + 10, true],
  [w + 73.5, tab(3).x + 6, tab(3).y + 10, true],
  [w + 77, tab(3).x + 6, tab(3).y + 10, true],
  [w + 98, 900, 330, true],
];
const ptr = ptrPath(PTR);
export const switchPointer = ptr;

/**
 * How many steps the stack has turned: +1 for each Next, −1 for each Previous, each on IO over STEP
 * (11 T of the 15 T between two presses, so the deck rests 4 T before the next). Every window's place
 * follows from this one number.
 */
export const STEPS: [number, number][] = [...WK.next.map((k): [number, number] => [k, 1]), ...WK.prev.map((k): [number, number] => [k, -1])].sort((a, b) => a[0] - b[0]);
const turnsAt = (t: number) => STEPS.reduce((sum, [at, dir]) => sum + dir * go(t, at + 0.5, DUR.STEP), 0);
const mod = (a: number, n: number) => ((a % n) + n) % n;

/** The deck's geometry, in desk points (the screen is 1440 points wide). */
const DECK = {
  /** Perspective distance: a long lens, so the windows stay readable. */
  persp: 1500,
  /** The turn about the vertical axis: the right edges go away from the viewer. */
  turn: 30,
  /** Where the front window sits: a little back and left, so the deck fits the zone. */
  front: { x: -55, z: -200 },
  /** How far the front window travels left as it leaves: clear of the zone's left edge. */
  exit: 900,
  /** From one window to the next one behind it. */
  step: { x: 54, y: -16, z: -80 },
};

/**
 * A window's transform at place `d` of the deck (0 the front, N − 1 the back; −1 < d < 0 the front
 * window leaving, N − 1 < d < N the same window arriving at the back) with the deck open by `k`.
 */
function pose(d: number, k: number) {
  const lead = clamp(-d);
  const tail = clamp(d - (N - 1));
  const back = Math.min(d, N - 1);
  // The front window leaving: it slides out of the zone to the left, fully opaque, like a carousel
  // card, and is cut off by the zone's edge (the deck is clipped to its zone, `DECK_CLIP`), so it
  // never dissolves over the window that takes its place nor over the left zone's window. (A fade
  // over the whole step left a grey, half-transparent dark window over the next one, 22.6 s.)
  // `lead` already follows the step's curve (turnsAt: IO over STEP); easing it again made the card
  // whip out at 2.4x its mean speed, faster than the shutter's samples can smear cleanly.
  // It leaves at 1/0.72 of the step's pace, so it is past the zone's edge (out of the clip) by about
  // two thirds of the step, while still fast (1/0.6 left it fast enough to comb into stepped copies): its last fragment crosses the edge as one streak instead of lingering,
  // blurred, over the window coming forward and vanishing in a frame as that window settles.
  // Once past the clip it is not seen, so stopping there shows nothing.
  const out = Math.min(1, lead / 0.72);
  const x = k * (DECK.front.x + DECK.step.x * Math.max(0, back) - DECK.exit * out);
  const y = k * (DECK.step.y * Math.max(0, back));
  const z = k * (DECK.front.z + DECK.step.z * Math.max(0, back));
  const turn = k * DECK.turn;
  const opacity = 1 - IO(tail);
  return {
    transform: `perspective(${DECK.persp}px) translate3d(${x}px, ${y}px, ${z}px) rotateY(${turn}deg)`,
    opacity,
    shade: k * clamp(Math.max(0, d) * 0.055, 0, 0.3),
  };
}
/** How far past the zone's left edge the right window's shadow reaches (points): the clip starts there. */
const DECK_CLIP = 60;
const ORIGIN = `${WR.x + WR.w / 2}px ${WR.y + WR.h / 2}px`;

/**
 * The ⌃⌥W picker is the stack's own tab bar (StackBar.swift): its tabs numbered 1–9 until typing
 * starts, a 2 pt accent ring on the highlighted tab, tabs that do not match what has been typed
 * dimmed to 35 %. The camera is in close on the bar for this passage, so the bar itself is the
 * picker: no magnified copy.
 */

/** The Switch chapter on the MacBook's desk (a plain function: see kit.tsx, `Slot`). */
export function switchScene(t: number, zoom: number): React.ReactElement[] {
  const deck = clamp(deckAt(t));
  const [, cur] = selAt(t);
  // A click or a key brings the chosen window forward at once (motion table, swap): it is in front
  // from the frame boundary just after the press, and the bar answers in the same frame.
  const p = ptr(t);
  const filter = t >= answerAt(WK.typing[1]) ? "bu" : t >= answerAt(WK.typing[0]) ? "b" : "";
  const pickerOn = t >= answerAt(WK.picker) && t < answerAt(WK.choose);
  const pickerIndex = filter === "bu" ? 2 : 0;
  const hover = t >= w + 42 && t < w + 50 ? 1 : t >= w + 57 && t < w + 65 ? 2 : t >= w + 72 && t < w + 86 ? 3 : null;
  const turns = turnsAt(t);
  const right: React.ReactElement[] = [];
  if (deck <= 0) {
    right.push(
      <Slot key={`win-${RIGHT2[cur]}`} z={11}>
        <Win kind={RIGHT2[cur]} rect={WR} z={11} squareTop focused />
      </Slot>,
    );
  } else {
    RIGHT2.forEach((kind, i) => {
      const u = mod(i - DECK_START - turns, N);
      // A window between the back and the front is drawn twice: leaving the front while it
      // arrives at the back. Nothing ever passes through another window.
      const places = u > N - 1 ? [u, u - N] : [u];
      places.forEach((d) => {
        const q = pose(d, deck);
        if (q.opacity <= 0.002) return;
        right.push(
          <Slot key={`win-${kind}${d < 0 ? "-lead" : ""}`} z={d < 0 ? 120 : Math.round(100 - 10 * d)} style={{ transformOrigin: ORIGIN, transform: q.transform }}>
            <Win kind={kind} rect={WR} z={10} square={1 - deck} focused={d < 0.5} opacity={q.opacity} shade={q.shade} />
          </Slot>,
        );
      });
    });
  }
  // The open deck is clipped to its zone (from the screen's top to below its bottom). The clip's left
  // edge closes in from where it cuts nothing (past the right window's shadow) to the zone's edge as
  // the deck opens, so nothing changes in the frame where it starts.
  const clipX = ZR.x - DECK_CLIP * (1 - deck);
  const rightLayer = deck <= 0 ? right : [
    <div key="deck" style={{ position: "absolute", left: 0, top: 0, width: DESK.w + 200, height: DESK.h + 200, zIndex: 150, clipPath: `inset(0px 0px 0px ${clipX}px)` }}>
      {right}
    </div>,
  ];
  return [
    <Layer key="L" z={depth(1)}>
      <Slot key="win-chat" z={11}>
        <Win kind="chat" rect={WL} z={10} squareTop />
      </Slot>
      <Slot key="bar-LEFT2" z={13}>
        <StackBar zone={ZL} tabs={barTabs(LEFT2)} selected={3} style={0} z={12} />
      </Slot>
    </Layer>,
    <Layer key="R" z={depth(2)}>
      {rightLayer}
      <Slot key="bar-RIGHT2" z={200}>
        <StackBar
          zone={ZR}
          tabs={barTabs(RIGHT2)}
          selected={selection(t)}
          style={0}
          z={12}
          hover={hover}
          closeOpacity={hover !== null ? 1 : 0}
          picker={pickerOn ? { index: pickerIndex, filter } : null}
          pressed={pressedTab(t)}
          glow={introGlow(t)}
        />
      </Slot>
    </Layer>,
    shapeIntro(t) ?? <React.Fragment key="shape-intro" />,
    <Ptr key="ptr" x={p.x} y={p.y} zoom={zoom} opacity={span(t, w + 18, w + 86, 8, 10)} pressed={Math.max(...WK.clicks.map((k) => pressOf(t, k, k + 2)))} />,
  ];
}
