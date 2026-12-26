import React from "react";
import { FONT } from "../theme";
import { clamp, envelope, lerp, mixRect, press, S, spr, tween, type Rect } from "../lib/motion";
import { stackFrame } from "../lib/layout";
import { tabBarTabCenter } from "../stage/StackBars";
import { LightDivider } from "../stage/Overlays";
import { AppGlass, DEEP } from "../stage/appglass";
import { APPS, type Kind } from "../stage/apps";
import { WINDOW_CORNER } from "../explore/real/mac";
import { CHAT_LINES, ChatWin, onFrame, STEADY, Win } from "./win";
import { bezier, type ViewKey } from "./camera";
import { barTabs, StackBar, type BarTab } from "./bars";
import { click, pointerPath, Ptr, type ChapterItem, type HintItem, type PtrKey } from "./kit";
import { depth, Layer, type View } from "./Stage3D";
import { BEAT, bar } from "./timeline";
import { DESK_W, LEFT2, REST, RIGHT2, SCENE_H, SCENE_MB } from "./desk";
import { FRAME } from "./time";

// Shape (film bars 21 to 27:3, the B section without hi-hats), ported from the landing-page cut's
// src/launch/shape.tsx: several zones at once, in one flowing motion. The layout changes five times and comes back, on every second beat:
// the zones light up, the two stacks follow their zones on the old spring and windows from the right
// stack snap into the new ones, each seated on a beat. Then a drag on the line between the two
// windows resizes both, out and home again in two wide, steady legs, and Split Below from a tab's menu, in
// the light appearance, makes a third zone on the two stop hits of bar 26.
//
// Times are film T (timeline.ts). The old chapter's motion (springs, offsets between a layout change
// and its windows, the snap ring, the camera's ease) is kept; its beats moved onto the v5 grid.
// Restyled for light: zones are an accent outline over a faint accent wash (no glow), the divider
// is an accent hairline with a white grip, the menu is a light macOS menu. The chat is drawn as
// Switch draws it (stage/Window, laid out live), so the hand-over from Switch is the same picture.

/** The desktop as the scenes lay it out (desk.ts): 1440 wide, SCENE_H tall (924 on the 946 pt screen); zones keep x, y and width and the full-height ones take the extra height. */
const DESK = { w: DESK_W, h: SCENE_H };
const MB = SCENE_MB;
const h = bar(21);
const b = (n: number) => h + n * BEAT;
/** From a layout change to its first window seated: 7 T to start down, 5 T to seat (the old offsets). */
const SEAT = 12;
const SEAM0 = DESK.w * 0.4;
/** Where the divider is left: the left zone 640 wide (the old cut's SEAM1). */
export const SEAM1 = 640;

/**
 * Key times. A layout every two beats, all the way through, chosen 12 T before the beat so that its first new window is seated on the
 * beat (LAND_HITS), the second a quarter of a beat later: on 21:2, 21:4, 22:2, 22:4, 23:2 and back on 23:4, the song's claps. The first is chosen
 * as the camera comes to rest, so that there is no wait after it, and all of them stand equally long. The divider is pressed on the 808 hit 24:2, is out on
 * 24:4.5, rests half a beat, and is home on 25:3 (two legs: four quick ones were too restless). "Split Below" is clicked on
 * stop hit 1 (26:3.5); the sheet is seated in the lower half on stop hit 2 (26:4).
 */
export const HK = {
  lay: [b(1), b(3), b(5), b(7), b(9)].map((k) => k - SEAT),
  back: b(11) - SEAT,
  press: b(13),
  swings: [b(15.5), b(18)],
  /** The way home starts, on the downbeat of bar 25. */
  turn: b(16),
  release: b(18.5),
  menu: b(20.5),
  split: bar(26, 3.5),
  seated: bar(26, 4),
};
/** The chapter ends where the type screen starts (27:3, true silence). */
export const SHAPE_END = bar(27, 3);

export const zl = (seam: number): Rect => ({ x: 0, y: MB, w: seam, h: DESK.h - MB });
export const zr = (seam: number): Rect => ({ x: seam, y: MB, w: DESK.w - seam, h: DESK.h - MB });
/** The right zone's halves after the split. */
export const RU: Rect = { x: SEAM1, y: MB, w: DESK.w - SEAM1, h: (DESK.h - MB) / 2 };
export const RL: Rect = { x: SEAM1, y: MB + (DESK.h - MB) / 2, w: DESK.w - SEAM1, h: (DESK.h - MB) / 2 };
/** The upper right stack after the split (the sheet has left it for the lower half). */
export const UPPER: Kind[] = RIGHT2.filter((k) => k !== "sheet");
/** Its front window: Terminal, which waited under the sheet. */
export const UPPER_FRONT = UPPER.indexOf("terminal");

// ---------------------------------------------------------------- light overlays

const ACCENT = "var(--ms-accent, #0088FF)";

/** A zone lit while a layout is chosen: an accent outline on a faint wash, inset 4 pt (ZonePreview). */
export const Zone: React.FC<{ rect: Rect; opacity: number }> = ({ rect, opacity }) =>
  opacity <= 0.002 ? null : (
    <div
      style={{
        position: "absolute",
        left: rect.x + 4,
        top: rect.y + 4,
        width: rect.w - 8,
        height: rect.h - 8,
        borderRadius: 14,
        opacity,
        background: "color-mix(in srgb, var(--ms-accent, #0088FF) 13%, transparent)",
        boxShadow: `inset 0 0 0 2.5px ${ACCENT}, inset 0 0 0 3.5px rgba(255,255,255,0.55)`,
      }}
    />
  );

/** The ring that runs round a window's frame as it is seated (the old SnapPulse, in the accent). */
const Seat: React.FC<{ t: number; at: number; rect: Rect }> = ({ t, at, rect }) => {
  const u = t - at;
  if (u < 0 || u > 22) return null;
  const grow = tween(u, 0, 20, (x) => 1 - (1 - x) ** 3);
  const o = (1 - tween(u, 3, 22)) * tween(u, 0, 2);
  const d = 10 * grow;
  return <div style={{ position: "absolute", left: rect.x - d, top: rect.y - d, width: rect.w + 2 * d, height: rect.h + 2 * d, borderRadius: WINDOW_CORNER + d, boxShadow: `inset 0 0 0 ${2.5 - 1.2 * grow}px ${ACCENT}`, opacity: o * 0.9 }} />;
};

/** A tab's menu: the app's entries, in groups (no symbols: macOS 27 hides them), and its measures (points). */
const TAB_MENU = { w: 170, h: 163, pad: 5, row: 24, r: 12, groups: [["Split Right", "Split Below"], ["Merge with Left Zone"], ["Close Window"], ["Edit Zones…"]] };
/**
 * That menu on macOS 27's glass, as in the app: what lies behind it shows as a soft
 * shade and no more. `hover`: the row the accent lies on. (Glass and words fade each for itself; see stage/appglass.tsx.)
 */
const ContextMenu: React.FC<{ x: number; y: number; reveal: number; hover: number | null }> = ({ x, y, reveal, hover }) => {
  const show = clamp(reveal * 2);
  const rows = TAB_MENU.groups.flat();
  return (
    <div style={{ ...DEEP, position: "absolute", left: x, top: y, width: TAB_MENU.w, height: TAB_MENU.h, transformOrigin: "0 0", scale: String(0.9 + 0.1 * clamp(reveal, 0, 1.05)) }}>
      <AppGlass w={TAB_MENU.w} h={TAB_MENU.h} r={TAB_MENU.r} show={show} />
      <div style={{ position: "absolute", inset: 0, borderRadius: TAB_MENU.r, background: "rgba(253,253,255,0.32)", opacity: show }} />
      <div style={{ position: "absolute", inset: 0, padding: `${TAB_MENU.pad}px`, boxSizing: "border-box", opacity: show, fontFamily: FONT, fontSize: 13, color: "#1D1D1F" }}>
        {TAB_MENU.groups.map((group, g) => (
          <React.Fragment key={g}>
            {g > 0 && <div style={{ height: 1, margin: "5px 11px", background: "rgba(0,0,0,0.12)" }} />}
            {group.map((label) => {
              const on = hover === rows.indexOf(label);
              return <div key={label} style={{ height: TAB_MENU.row, padding: "0 11.5px", display: "flex", alignItems: "center", whiteSpace: "nowrap", borderRadius: 7, background: on ? ACCENT : undefined, color: on ? "#FFFFFF" : undefined }}>{label}</div>;
            })}
          </React.Fragment>
        ))}
      </div>
    </div>
  );
};

/**
 * The landing page's clip (clips.tsx) does not go on to Move: at this time (film T) the first layout is chosen again, the split and the divider go
 * home as every layout changes, and the picture is the one the chapter starts with. (Its chat has capped lines from the start: nothing re-wraps.)
 */
export type ShapeLoop = number;
/** How far that has come. */
const backAt = (t: number, loop?: ShapeLoop) => (loop === undefined ? 0 : clamp(spr(t, onFrame(loop), MOVE)));

/**
 * The chat window. Drawn as Switch draws it until the first layout change; from then on its lines are
 * capped (win.tsx, CHAT_LINES), so it re-wraps once, as it starts to move, and not again at any width of
 * the layouts and the swings, nor after (or its text would re-wrap in jumps). Its channel list is
 * uncovered under the messages as they slide off it, on the layout's own spring, when the window becomes
 * wide enough for it, and covered again when it is narrow (switched at 600 pt, the list and the
 * messages jumped in one frame).
 */
const Chat: React.FC<{ t: number; rect: Rect; shadow?: number; loop?: ShapeLoop }> = ({ t, rect, shadow, loop }) => (
  <ChatWin rect={rect} z={10} squareTop shadow={shadow} list={listAt(t) * (1 - backAt(t, loop))} lines={loop !== undefined || t >= onFrame(HK.lay[0] + 3) ? CHAT_LINES : undefined} />
);

// ---------------------------------------------------------------- layouts with windows (old cut)

type U = [number, number, number, number];
const unit = ([x, y, w, hh]: U): Rect => ({ x: x * DESK.w, y: MB + y * (DESK.h - MB), w: w * DESK.w, h: hh * (DESK.h - MB) });
const T3 = 1 / 3;
/**
 * Narrow Left / Wide Right, Three Columns, Wide Left / Two Right, Four Quarters, one that is drawn by hand (a column beside a wide window over two
 * smaller ones), Six Grid. From each to the next every window has a short way, and none passes over another.
 */
const LAYOUTS: (U | null)[][] = [
  [[0, 0, 0.4, 1], [0.4, 0, 0.6, 1], null, null, null, null],
  [[0, 0, T3, 1], [T3, 0, T3, 1], [2 * T3, 0, T3, 1], null, null, null],
  [[0, 0, 0.6, 1], [0.6, 0, 0.4, 0.5], [0.6, 0.5, 0.4, 0.5], null, null, null],
  [[0, 0, 0.5, 0.5], [0.5, 0, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5], [0, 0.5, 0.5, 0.5], null, null],
  [[0, 0, T3, 1], [T3, 0, 2 * T3, 0.55], [2 * T3, 0.55, T3, 0.45], [T3, 0.55, T3, 0.45], null, null],
  [[0, 0, T3, 0.5], [2 * T3, 0, T3, 0.5], [2 * T3, 0.5, T3, 0.5], [0, 0.5, T3, 0.5], [T3, 0, T3, 0.5], [T3, 0.5, T3, 0.5]],
];
/** Each layout takes over on a frame boundary, so no frame's motion blur mixes two of them. */
const STAGES = [-1e6, ...HK.lay.map(onFrame), onFrame(HK.back)];
/** The last stage is the first layout again. */
const HOME = STAGES.length - 1;
const BACK = STAGES[HOME];
/** The layout with the wide left zone, which uncovers the chat's list, and the drawn one, which covers it again. */
const WIDE = 2, LIST_OFF = 4;
/** Windows A-F: the two stacks' front windows (the sheet is in front as Switch leaves it), then the windows that leave the right stack. */
const KINDS: Kind[] = ["chat", "sheet", "terminal", "notes", "gallery", "assistant"];
/** The right stack in each layout, without the windows that have a zone of their own there; the sheet stays in front. */
const GONE: Kind[][] = [[], ["terminal"], ["terminal"], ["terminal", "notes"], ["terminal", "notes"], ["terminal", "notes", "gallery", "assistant"], []];
const smooth = (x: number) => x * x * (3 - 2 * x);
/**
 * The right stack's tabs, one bar through every layout: the tab of a window that gets a zone of its own closes as the layout is chosen
 * and the others slide over; on the way back it opens again. (Two bars fading into each other would not do: on glass both sets of names are read.)
 */
function rightTabs(t: number): { tabs: BarTab[]; room: number } {
  const weights = RIGHT2.map((kind) => GONE.reduce((w, gone, k) => (k === 0 ? w : lerp(w, gone.includes(kind) ? 0 : 1, tween(t, STAGES[k], STAGES[k] + 10, smooth))), 1));
  return { tabs: barTabs(RIGHT2, weights), room: weights.reduce((x, w) => x + w, 0) };
}
const MOVE = { w: 14, z: 1 };
const LIFT = 0.04;
const stageAt = (t: number) => STAGES.filter((c) => t >= c).length - 1;
/**
 * How far the chat's channel list is uncovered: in with the wide left zone (the second layout), out with the
 * drawn one, in which the chat is a narrow column, in again by the room the divider's way out makes for it (the drag itself uncovers it), then
 * for good.
 */
function listAt(t: number): number {
  const s = (at: number, w = 14) => spr(t, at, { w, z: 1 });
  const made = seamAt(Math.min(t, HK.swings[0])) - SEAM0;
  return clamp(s(STAGES[WIDE]) * (1 - s(STAGES[LIST_OFF]))) + tween(made, 0, 250, (x) => x * x * (3 - 2 * x));
}
const layoutOf = (stage: number) => LAYOUTS[stage === HOME ? 0 : stage];
/** Between the grid's two new windows: a quarter of a beat, so neither cell shows the desktop for long and the full grid holds. */
const STAGGER = BEAT / 4;
const firstStage = (i: number) => LAYOUTS.findIndex((row) => row[i] !== null);
/** Each window that leaves the right stack starts down 5 T after the one before it. */
const landAt = (i: number) => {
  const first = firstStage(i);
  return STAGES[first] + 7 + LAYOUTS[first].filter((u, j) => u !== null && firstStage(j) === first && j < i).length * STAGGER;
};
/** The moments those windows are seated (for the snap sound): the old offsets. */
export const LAND_HITS = [2, 3, 4, 5].map((i) => landAt(i) + 5);

/** The window of the lower left zone of the grid (Notes): it stays where it is while the chat grows down over it. */
const COVERED = 3;
function zoneOf(i: number, t: number): Rect {
  const first = firstStage(i);
  let r = unit(LAYOUTS[first][i]!);
  for (let k = first + 1; k < STAGES.length; k++) {
    if (k === HOME && i === COVERED) break;
    const target = unit(layoutOf(k)[i] ?? LAYOUTS[0][1]!);
    // (Back in the stack a window lies under its tab bar, not behind it: the bar is glass, and stood white until the window had faded.)
    r = mixRect(r, k === HOME && i > 1 ? stackFrame(target, true) : target, spr(t, STAGES[k] + (i > 1 ? 2 : 0), MOVE));
  }
  return r;
}

function layoutSteps(t: number, loop?: ShapeLoop): React.ReactNode {
  const stage = stageAt(t);
  const change = STAGES[stage];
  const zoneA = zoneOf(0, t);
  const zoneB = zoneOf(1, t);
  const right = rightTabs(t);
  // Back to the first layout, the windows that had zones of their own go back into the right stack: whole
  // and opaque, under the chat and the sheet, which grow over them (cut to the
  // right zone, the lower left one vanished and the desktop flashed in its place). The two orders meet
  // without a step: the windows' shadows on their neighbours go just before, the neighbours' come just after.
  const back = t >= BACK;
  const over = back ? tween(t, BACK, BACK + 8) : 1;
  const leaving = 1 - tween(t, BACK - 8, BACK);
  return (
    <>
      {back && t < BACK + 30 && (
        <Layer z={0}>
          {/* They fade once they are covered: the tab bar over them is glass, and would change its colour in one frame when they went. */}
          {KINDS.map((kind, i) => (i < 2 ? null : <Win key={kind} kind={kind} rect={zoneOf(i, t)} z={10 + i} shadow={0} opacity={1 - tween(t, BACK + 14, BACK + 30)} content={STEADY[kind]} layout={{ w: Math.round(zoneOf(i, BACK).w), h: 0 }} />))}
        </Layer>
      )}
      <Layer z={depth(1, 0)}>
        <Chat t={t} rect={stackFrame(zoneA, true)} shadow={over} loop={loop} />
        <StackBar zone={zoneA} tabs={barTabs(LEFT2)} selected={3} style={0} z={12} />
      </Layer>
      <Layer z={depth(2, 0)}>
        <Win kind="sheet" rect={stackFrame(zoneB, true)} z={11} squareTop focused shadow={over} content={STEADY.sheet} />
        <StackBar zone={zoneB} tabs={right.tabs} selected={SHEET} style={0} fitCount={right.room} z={12} />
      </Layer>
      {KINDS.map((kind, i) => {
        if (i < 2) return null;
        const first = firstStage(i);
        if (stage < first) return null;
        const land = landAt(i);
        const a = spr(t, land, S.ui);
        // From the change back these windows are drawn under the sheet (above).
        if (a <= 0 || back) return null;
        const r = zoneOf(i, t);
        // The notes' lines re-wrap between frames, never inside one frame's motion blur.
        return (
          <Layer key={kind} z={depth(2 + i, 0)}>
            <Win kind={kind} rect={{ ...r, y: r.y + (1 - clamp(a, 0, 1.03)) * LIFT * r.h * 0.5 }} z={10 + i} opacity={clamp(a * 2)} scale={1 + LIFT * (1 - clamp(a, 0, 1.03))} shadow={leaving} content={STEADY[kind]} layout={kind === "notes" ? { w: Math.round(zoneOf(i, Math.round(t / FRAME) * FRAME).w), h: 0 } : undefined} />
            <Seat t={t} at={land + 5} rect={unit(LAYOUTS[first][i]!)} />
          </Layer>
        );
      })}
      {/* The zones of the new layout light up as it is chosen, over a window still on its way down. */}
      {stage > 0 && (
        <Layer z={48}>
          {layoutOf(stage).map((u, i) => {
            if (!u) return null;
            const fresh = stage < HOME && firstStage(i) === stage;
            const order = fresh ? LAYOUTS[stage].filter((x, j) => x !== null && firstStage(j) === stage && j < i).length : 0;
            const off = fresh ? change + 9 + order * STAGGER : change + 9;
            return <Zone key={i} rect={unit(u)} opacity={envelope(t, change, off, 4, 9)} />;
          })}
        </Layer>
      )}
    </>
  );
}

// ---------------------------------------------------------------- divider, menu, split

/** The grip's height: the middle of the divider, 8 pt low (470 on the 900 pt scene). */
const GRIP_Y = Math.round((MB + DESK.h) / 2) + 8;
/** The pointer takes the grip low on it, so the grip shows above the arrow. */
const HAND_Y = GRIP_Y + 18;
/** The sheet's tab. */
const SHEET = RIGHT2.indexOf("sheet");
const tabB = tabBarTabCenter(zr(SEAM1), RIGHT2.length, SHEET);
/** "Split Below": the menu's second row. */
const ITEM = { x: tabB.x + 8 + 96, y: tabB.y + 12 + TAB_MENU.pad + 1.5 * TAB_MENU.row };
/**
 * The pointer. It comes in from the sheet, takes the divider on the hit, and draws it out to 920 (the chat 920
 * wide, the sheet 520) and home to 640 (`dragged`). The divider follows its x exactly.
 */
const [out, home] = HK.swings;
const PTR: PtrKey[] = [
  [b(10.6), 1030, 650],
  [HK.press - 5, SEAM0 + 2, HAND_Y + 4, true],
  [HK.press, SEAM0, HAND_Y, true],
  [home, SEAM1, HAND_Y, true],
  [HK.release + 2, SEAM1, HAND_Y, true],
  [HK.menu - 4, tabB.x + 6, tabB.y + 9, true],
  [HK.menu + 3, tabB.x + 6, tabB.y + 9, true],
  // Straight to "Split Below" (Split Right is passed over, not dwelt on), well before the click.
  [HK.split - 20, ITEM.x, ITEM.y, true],
  [HK.split + 3, ITEM.x, ITEM.y, true],
  [HK.split + 34, 1090, 640, true],
];
/** The shared pointer (kit.tsx, `pointerPath`): its stop-to-stop moves bow and settle like a hand. */
const P = pointerPath(PTR, [[HK.press, HK.release], click(HK.menu), click(HK.split)]);
/**
 * The two legs of the drag: a steady pull, at a speed the two windows can be watched at (the shared path would
 * flick it across), slow out of the press and into each end, the hand a little higher at the far one.
 */
const PULL = bezier(0.38, 0, 0.44, 1);
const FAR = { x: 920, y: HAND_Y - 16 };
function dragged(t: number): { x: number; y: number } {
  const far = t < HK.turn ? PULL((t - HK.press - 2) / (out - HK.press - 2)) : 1 - PULL((t - HK.turn) / (home - HK.turn));
  return { x: lerp(t < HK.turn ? SEAM0 : SEAM1, FAR.x, far), y: lerp(HAND_Y, FAR.y, far) + (t < HK.turn ? 0 : 7 * Math.sin(Math.PI * far)) };
}
export const shapePointer = (t: number) => (t > HK.press && t < home ? dragged(t) : P.at(t));
const seamAt = (t: number) => (t < HK.press ? SEAM0 : t < HK.release ? clamp(shapePointer(t).x, 560, 940) : SEAM1);
const hoverItem = (t: number) => (t >= HK.split - 21 ? 1 : null);

/** The desktop from the divider on: the two stacks, the divider, the menu, the split. Also Move's background (it holds its last state). */
/** The split sets out three frames after its click: its spring first reaches the lower half on the hit (`HK.seated`). */
const SPLITS = HK.split + 1.4;
export function shapeDesk(t: number, opts: { sheetFocused?: boolean; loop?: ShapeLoop } = {}): React.ReactNode {
  const { loop } = opts, back = backAt(t, loop);
  const seam = lerp(seamAt(t), SEAM0, back);
  const left = zl(seam);
  const right = zr(seam);
  // The click closes the menu, then the sheet leaves for the lower half, and is there on the second stop hit.
  const sp = t >= SPLITS ? spr(t, SPLITS, S.snap) : 0;
  const line = envelope(t, HK.press - 8, HK.release + 8, 6, 8);
  const grip = t < HK.press ? 0 : t < HK.release ? spr(t, HK.press, S.ui) : 1 - tween(t, HK.release, HK.release + 6);
  const menu = t < HK.menu ? 0 : t < HK.split ? spr(t, HK.menu, S.pop) : 1 - tween(t, HK.split, HK.split + 2.5);
  // The sheet's tab closes as the sheet leaves for a zone of its own, and the light slides over to Terminal, which it uncovers: one bar all the way.
  const gone = tween(t, SPLITS, SPLITS + 9, smooth) * (loop === undefined ? 1 : 1 - tween(t, loop, loop + 10, smooth));
  const sheetRect = sp > 0 ? mixRect(mixRect(stackFrame(right, true), RL, sp), stackFrame(right, true), back) : stackFrame(right, true);
  // (Terminal goes back under the sheet as every window goes back into its stack in `layoutSteps`: whole, and away once it is covered.)
  const under = loop === undefined ? 1 : 1 - tween(t, loop + 11, loop + 24);
  // The new edge lights as the sheet's upper edge comes to it, not while the sheet is still sliding across it.
  const seamSplit = envelope(t, HK.split + 2, HK.split + 40, 8, 14) * clamp((sheetRect.y - (RL.y - 20)) / 17);
  return (
    <>
      <Layer z={depth(1, 0)}>
        <Chat t={t} rect={stackFrame(left, true)} loop={loop} />
        <StackBar zone={left} tabs={barTabs(LEFT2)} selected={3} style={0} z={12} />
      </Layer>
      <Layer z={depth(2, 0)}>
        {/* Terminal waits in the upper half under the sheet and is uncovered as the sheet slides down. */}
        {sp > 0 && under > 0 && <Win kind="terminal" rect={mixRect(stackFrame(RU, true), stackFrame(right, true), back)} z={10} squareTop opacity={under} />}
        <Win kind="sheet" rect={sheetRect} z={11} square={1 - clamp(sp) * (1 - back)} anchor="bottom" focused={opts.sheetFocused ?? true} content={STEADY.sheet} />
      </Layer>
      <Layer z={depth(3, 0)}>
        <StackBar zone={right} tabs={barTabs(RIGHT2, { [SHEET]: 1 - gone })} selected={lerp(SHEET, RIGHT2.indexOf(UPPER[UPPER_FRONT]), gone)} style={0} fitCount={RIGHT2.length - gone} z={12} hover={t >= HK.menu - 8 && t < HK.split ? SHEET : null} />
      </Layer>
      <Layer z={depth(6, 0)}>
        <LightDivider x={seam} top={MB} bottom={DESK.h} opacity={line} grip={grip} gripY={GRIP_Y} held={press(t, HK.press, HK.release)} />
        {seamSplit > 0 && <div style={{ position: "absolute", left: RU.x + 40, top: RL.y - 1.25, width: RU.w - 80, height: 2.5, borderRadius: 1.25, background: ACCENT, opacity: seamSplit }} />}
        {menu > 0 && <ContextMenu x={tabB.x + 8} y={tabB.y + 12} reveal={menu} hover={hoverItem(t)} />}
        <Seat t={t} at={HK.seated} rect={RL} />
      </Layer>
      {loop !== undefined && <Layer z={48}>{LAYOUTS[0].map((u, i) => u && <Zone key={i} rect={unit(u)} opacity={envelope(t, onFrame(loop), onFrame(loop) + 9, 4, 9)} />)}</Layer>}
    </>
  );
}

// ---------------------------------------------------------------- camera, caption, chips

/**
 * The old chapter held the whole screen for the layouts and pushed in on the tab for the menu. v5
 * keeps both and adds life: a slow quarter-orbit while the layouts change,
 * a push towards the divider for the drag (the screen's top edge stays below the caption), the
 * push on the menu, and home before the type screen. Every move is on CAMERA_EASE.
 */
const ORBIT: Partial<View> = { x: 720, y: 450, zoom: 0.95, rx: 4.5, ry: -6.5, sx: 960, sy: 626 };
const DRAG: Partial<View> = { x: 700, y: 425, zoom: 1.1, rx: 2.5, ry: 5, sx: 960, sy: 672 };
const MENU: Partial<View> = { x: 1051, y: 290, zoom: 1.35, rx: 0, ry: -3, sx: 960, sy: 604 };
export const SHAPE_VIEW: ViewKey[] = [
  [b(0.5), REST],
  [b(9.5), ORBIT],
  [b(12.5), DRAG],
  [HK.release + 2, DRAG],
  [b(20.8), MENU],
  // Still on the menu while "Split Below" is highlighted (from HK.split - 20: 19 frames
  // still), then out so the whole lower zone is in frame when the sheet is seated on the second stop hit.
  [HK.split - 10.5, MENU],
  [HK.seated - 1, REST],
];

/**
 * The camera's drift for Shape (chapters.ts `life`): none from just before the divider is taken
 * until just after it is let go, so the camera is wholly still for the swings.
 */
export const shapeLife = (t: number) => 1 - Math.min(tween(t, HK.press - 16, HK.press - 4), 1 - tween(t, HK.release + 2, HK.release + 14));

/** It stands on the push into the B section and leaves upwards as the MacBook goes down for the grid headline in the break. */
export const SHAPE_CAPTION: ChapterItem[] = [{ at: bar(20, 4.5) - 7, out: SHAPE_END - 1, lift: true, word: "Shape", rest: "the layout" }];

export const SHAPE_HINTS: HintItem[] = [
  { at: h + 14, out: b(10.2), label: "12 built-in layouts, or draw your own", shadow: 0.5 },
  { at: b(11.6), out: b(19.3), label: "One drag resizes both windows", shadow: 0.5 },
  // Gone (10 T fade) before the split, so it never covers the seated sheet.
  { at: b(19.9), out: HK.split - 12, label: "Split a zone from any tab", shadow: 0.5 },
];

/** The app named in the menu bar. */
export const shapeApp = (_t: number) => APPS.sheet.app;

/** Shape's scene, all in the screen's plane (Stage3D `under`), with its pointer. */
export const shapeUnder = (t: number, zoom: number, loop?: ShapeLoop) => {
  const p = shapePointer(t);
  return (
    <>
      {t < HK.press - 4 ? layoutSteps(t, loop) : shapeDesk(t, { loop })}
      <Ptr
        x={p.x}
        y={p.y}
        zoom={zoom}
        clicks={[HK.menu, HK.split]}
        opacity={Math.min(tween(t, b(10.6), b(10.6) + 10), 1 - tween(t, HK.split + 22, HK.split + 34))}
        pressed={P.press(t)}
      />
    </>
  );
};

/** Nothing of Shape leaves the screen's plane. */
export const ShapeOver: React.FC<{ t: number; zoom: number }> = () => null;
