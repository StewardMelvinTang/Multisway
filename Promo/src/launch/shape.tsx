import React from "react";
import { C, FONT, UI } from "../theme";
import { clamp, envelope, glide2, mixRect, press, S, spr, tween, type K2, type Rect } from "../lib/motion";
import { stackFrame, zones } from "../lib/layout";
import { Window } from "../stage/Window";
import { TabBar, tabBarTabCenter } from "../stage/StackBars";
import { Divider, ZoneHighlight } from "../stage/Overlays";
import type { Kind } from "../stage/apps";
import { DESK, depth, Layer, type View } from "./space";
import { FULL, Ptr, SnapPulse, type HintItem, type ViewKey } from "./kit";
import { LEFT2, RIGHT2 } from "./stack";
import { T } from "./timeline";
import { LEFT3, PageMove, PK } from "./move";

// 0:32–0:44 — Shape (bars 17–22), and the second display (bars 26–27). The layout changes four times, a bar each: the zones light up, the
// two stacks follow their zones and windows from the right stack snap into the new ones (an
// illustration: see README, "Simplifications"). Then a drag on the line between two windows resizes
// both, Split Below from a tab's menu makes a third zone, and a second display arrives with a layout
// of its own.

const h = T.shape;
const d = T.displays;
const SEAM0 = DESK.w * 0.4;
export const SEAM1 = 640;

export const HK = { lay: [h + 30, h + 60, h + 90, h + 120], back: h + 150, press: h + 180, release: h + 236, menu: h + 268, split: h + 300 };

export const zl = (seam: number): Rect => ({ x: 0, y: 24, w: seam, h: DESK.h - 24 });
const zr = (seam: number): Rect => ({ x: seam, y: 24, w: DESK.w - seam, h: DESK.h - 24 });
/** The right zone's halves after the split. */
export const RU: Rect = { x: SEAM1, y: 24, w: DESK.w - SEAM1, h: (DESK.h - 24) / 2 };
export const RL: Rect = { x: SEAM1, y: 24 + (DESK.h - 24) / 2, w: DESK.w - SEAM1, h: (DESK.h - 24) / 2 };
export const UPPER: Kind[] = ["mail", "notes", "terminal", "gallery", "calendar"];

// ---------------------------------------------------------------- layouts with windows

type U = [number, number, number, number];
const unit = ([x, y, w, hh]: U): Rect => ({ x: x * DESK.w, y: 24 + y * (DESK.h - 24), w: w * DESK.w, h: hh * (DESK.h - 24) });
const T3 = 1 / 3;
/**
 * Four built-in layouts (README, "Place and switch windows"), then back to the first. Each row gives
 * the zone of windows A–F; a window that has no zone yet is still in the right stack.
 */
const LAYOUTS: (U | null)[][] = [
  [[0, 0, 0.4, 1], [0.4, 0, 0.6, 1], null, null, null, null], // Narrow Left / Wide Right
  [[0, 0, T3, 1], [T3, 0, T3, 1], [2 * T3, 0, T3, 1], null, null, null], // Three Columns
  [[0, 0, 0.6, 1], [0.6, 0, 0.4, 0.5], [0.6, 0.5, 0.4, 0.5], null, null, null], // Wide Left / Two Right
  [[0, 0, 0.5, 0.5], [0.5, 0, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5], [0, 0.5, 0.5, 0.5], null, null], // Four Quarters
  [[0, 0, T3, 0.5], [2 * T3, 0, T3, 0.5], [2 * T3, 0.5, T3, 0.5], [0, 0.5, T3, 0.5], [T3, 0, T3, 0.5], [T3, 0.5, T3, 0.5]], // Six Grid
];
const STAGES = [-1e6, ...HK.lay, HK.back];
/** Windows A–F: the two stacks' front windows, then the windows that leave the right stack. */
const KINDS: Kind[] = ["chat", "sheet", "terminal", "notes", "gallery", "calendar"];
/** The right stack's tabs at each stage: it thins out as its windows take zones of their own. */
const RIGHT_TABS: { tabs: Kind[]; selected: number }[] = [
  { tabs: RIGHT2, selected: 2 },
  { tabs: ["mail", "notes", "sheet", "gallery", "calendar"], selected: 2 },
  { tabs: ["mail", "notes", "sheet", "gallery", "calendar"], selected: 2 },
  { tabs: ["mail", "sheet", "gallery", "calendar"], selected: 1 },
  { tabs: ["mail", "sheet"], selected: 1 },
  { tabs: RIGHT2, selected: 2 },
];
const MOVE = { w: 14, z: 1 };
/** A window that snaps in starts this much larger, kept below its zone's top edge (and the menu bar). */
const LIFT = 0.04;
const stageAt = (t: number) => STAGES.filter((c) => t >= c).length - 1;
const layoutOf = (stage: number) => LAYOUTS[stage === 5 ? 0 : stage];
/** The stage at which window `i` first has a zone of its own. */
const firstStage = (i: number) => LAYOUTS.findIndex((row) => row[i] !== null);

/** When each window that leaves the right stack starts to drop into its new zone. */
const landAt = (i: number) => {
  const first = firstStage(i);
  return STAGES[first] + 7 + LAYOUTS[first].filter((u, j) => u !== null && firstStage(j) === first && j < i).length * 5;
};
/** The moments those windows are seated (for the snap sound). */
export const LAND_HITS = [2, 3, 4, 5].map((i) => landAt(i) + 5);

/** Window `i`'s zone at time t: it follows its zone from layout to layout on a spring. */
function zoneOf(i: number, t: number): Rect {
  const first = firstStage(i);
  let r = unit(LAYOUTS[first][i]!);
  for (let k = first + 1; k < STAGES.length; k++) {
    // Back in the first layout, the windows that left the right stack return to its zone.
    const target = layoutOf(k)[i] ?? LAYOUTS[0][1]!;
    r = mixRect(r, unit(target), spr(t, STAGES[k] + (i > 1 ? 2 : 0), MOVE));
  }
  return r;
}

/** The layout step-through: zones, both stacks and the windows that snap into the new zones. */
const LayoutSteps: React.FC<{ t: number }> = ({ t }) => {
  const stage = stageAt(t);
  const change = STAGES[stage];
  const zoneA = zoneOf(0, t);
  const zoneB = zoneOf(1, t);
  const bars = stage === 0 ? 1 : tween(t, change, change + 8);
  return (
    <>
      <Layer z={depth(1, 0)}>
        <Window kind="chat" rect={stackFrame(zoneA, true)} z={10} squareTop />
        <TabBar zone={zoneA} tabs={LEFT2} selected={3} z={12} />
      </Layer>
      <Layer z={depth(2, 0)}>
        <Window kind="sheet" rect={stackFrame(zoneB, true)} z={11} squareTop focused />
        {stage > 0 && bars < 1 && <TabBar zone={zoneB} tabs={RIGHT_TABS[stage - 1].tabs} selected={RIGHT_TABS[stage - 1].selected} z={12} opacity={1 - bars} />}
        <TabBar zone={zoneB} tabs={RIGHT_TABS[stage].tabs} selected={RIGHT_TABS[stage].selected} z={13} opacity={bars} />
      </Layer>
      {KINDS.map((kind, i) => {
        if (i < 2) return null;
        const first = firstStage(i);
        if (stage < first) return null;
        // New windows of a stage snap in one after another.
        const land = landAt(i);
        const a = spr(t, land, S.ui);
        const gone = tween(t, HK.back + 3, HK.back + 13);
        if (a <= 0 || gone >= 1) return null;
        const r = zoneOf(i, t);
        return (
          <Layer key={kind} z={depth(2 + i, 0) + 34 * (1 - clamp(a))}>
            <Window kind={kind} rect={{ ...r, y: r.y + (1 - clamp(a, 0, 1.03)) * LIFT * r.h * 0.5 }} z={10 + i} opacity={clamp(a * 2) * (1 - gone)} scale={1 + LIFT * (1 - clamp(a, 0, 1.03))} />
            <SnapPulse t={t} at={land + 5} rect={unit(LAYOUTS[first][i]!)} />
          </Layer>
        );
      })}
      {/* The zones of the new layout light up as it is chosen, the way they do during a drag. They
          sit above a window that is still on its way down, so the two never swap places. */}
      {stage > 0 && (
        <Layer z={48}>
          {layoutOf(stage).map((u, i) => {
            if (!u) return null;
            const fresh = stage < 5 && firstStage(i) === stage;
            const order = fresh ? LAYOUTS[stage].filter((x, j) => x !== null && firstStage(j) === stage && j < i).length : 0;
            const off = fresh ? change + 9 + order * 5 : change + 9;
            return <ZoneHighlight key={i} rect={unit(u)} opacity={envelope(t, change, off, 4, 9) * 0.9} z={2500} />;
          })}
        </Layer>
      )}
    </>
  );
};

// ---------------------------------------------------------------- divider and split

const tabB = tabBarTabCenter(zr(SEAM1), 6, 2);
const PTR: K2[] = [
  [h + 156, 1020, 640],
  [h + 174, SEAM0, 470, true],
  [h + 183, SEAM0, 470, true],
  [h + 206, 770, 470, true],
  [h + 212, 770, 470, true],
  [h + 232, SEAM1, 470, true],
  [h + 240, SEAM1, 470, true],
  [h + 252, 800, 250],
  [h + 263, tabB.x + 6, tabB.y + 9, true],
  [h + 272, tabB.x + 6, tabB.y + 9, true],
  [h + 283, tabB.x + 96, tabB.y + 55, true],
  [h + 306, tabB.x + 96, tabB.y + 55, true],
  [h + 338, 1080, 640, true],
];
const ptr = (t: number) => glide2(t, PTR);
const seamAt = (t: number) => (t < HK.press ? SEAM0 : t < HK.release ? clamp(ptr(t).x, 300, 1100) : SEAM1);

/** Left edge at desk x 451, just before the left stack's last tab (its window's title is out of frame). */
const MENU: Partial<View> = { x: 1051, y: 282, zoom: 1.5 };
export const SHAPE_VIEW: ViewKey[] = [
  [h + 10, FULL],
  [h + 238, FULL],
  [h + 278, MENU],
  [h + 312, MENU],
  [h + 354, FULL],
];

export const SHAPE_HINTS: HintItem[] = [
  { at: h + 24, out: h + 152, label: "12 built-in layouts. Or draw your own." },
  { at: h + 164, out: h + 246, label: "One drag resizes both windows." },
  { at: h + 258, out: h + 338, label: "Split a zone from any tab." },
];

const ContextMenu: React.FC<{ x: number; y: number; reveal: number; hover: number | null }> = ({ x, y, reveal, hover }) => (
  <div style={{ position: "absolute", left: x, top: y, width: 210, padding: 5, borderRadius: 10, transformOrigin: "0 0", scale: String(0.9 + 0.1 * clamp(reveal, 0, 1.05)), opacity: clamp(reveal * 2), background: "rgba(30,37,51,0.96)", boxShadow: `inset 0 0 0 0.5px ${UI.materialStroke}, 0 18px 40px rgba(0,0,0,0.5)`, fontFamily: FONT, fontSize: 13, color: UI.primary(0.9) }}>
    {["Split Right", "Split Below", "Close Window", "Edit Zones…"].map((label, i) => (
      <React.Fragment key={label}>
        {i === 2 && <div style={{ height: 1, margin: "4px 8px", background: UI.separator }} />}
        <div style={{ height: 24, padding: "0 10px", display: "flex", alignItems: "center", borderRadius: 6, background: hover === i ? C.blue600 : "transparent", color: hover === i ? "#fff" : undefined }}>{label}</div>
      </React.Fragment>
    ))}
  </div>
);

/** The first display from the Shape chapter to the end. */
export const ShapeScene: React.FC<{ t: number; zoom: number }> = ({ t, zoom }) => {
  if (t < HK.press - 4) return <LayoutSteps t={t} />;
  const seam = seamAt(t);
  const left = zl(seam);
  const right = zr(seam);
  const p = ptr(t);
  const sp = t >= HK.split ? spr(t, HK.split, S.soft) : 0;
  const line = envelope(t, HK.press - 8, HK.release + 8, 6, 8);
  const grip = envelope(t, HK.press, HK.release, 5, 6);
  const menu = t < HK.menu ? 0 : t < HK.split ? spr(t, HK.menu, S.pop) : 1 - tween(t, HK.split, HK.split + 6);
  const seamSplit = envelope(t, HK.split + 2, HK.split + 40, 8, 14);
  const bars5 = 1 - tween(t, HK.split, HK.split + 8);
  // The landing page's Move clip takes the Browser tab out of the left stack.
  const pageMove = React.useContext(PageMove);
  const tabOut = pageMove && t >= PK.drop;
  const tabGone = tabOut ? tween(t, PK.drop, PK.drop + 9) : 0;
  return (
    <>
      <Layer z={depth(1, 0)}>
        <Window kind="chat" rect={stackFrame(left, true)} z={10} squareTop />
        {tabGone < 1 && <TabBar zone={left} tabs={LEFT2} selected={3} z={12} opacity={1 - tabGone} lifted={pageMove && t >= PK.lift && t < PK.drop ? 1 : null} hover={pageMove && t >= PK.press - 8 && t < PK.lift ? 1 : null} />}
        {tabOut && <TabBar zone={left} tabs={LEFT3} selected={2} z={13} opacity={tabGone} />}
      </Layer>
      <Layer z={depth(2, 0)}>
        {sp > 0 && <Window kind="terminal" rect={stackFrame(RU, true)} z={10} squareTop opacity={clamp(sp * 1.6)} />}
        <Window kind="sheet" rect={sp > 0 ? mixRect(stackFrame(right, true), RL, sp) : stackFrame(right, true)} z={11} squareTop={sp < 0.5} focused={t < T.move + 14} />
      </Layer>
      <Layer z={depth(3, 0)}>
        {bars5 > 0 && <TabBar zone={right} tabs={RIGHT2} selected={2} z={12} opacity={bars5} hover={t >= HK.menu - 8 && t < HK.split ? 2 : null} />}
        {sp > 0 && <TabBar zone={RU} tabs={UPPER} selected={2} z={13} opacity={tween(t, HK.split, HK.split + 9)} />}
      </Layer>
      <Layer z={depth(6, 0)}>
        <Divider x={seam} top={24} bottom={DESK.h} opacity={line} grip={grip} />
        {seamSplit > 0 && <div style={{ position: "absolute", left: RU.x + 40, top: RL.y - 1, width: RU.w - 80, height: 2, borderRadius: 1, background: "rgba(106,155,242,0.8)", opacity: seamSplit }} />}
        {menu > 0 && <ContextMenu x={tabB.x + 8} y={tabB.y + 12} reveal={menu} hover={t >= h + 281 ? 1 : null} />}
        <SnapPulse t={t} at={HK.split + 8} rect={RL} />
      </Layer>
      <Ptr x={p.x} y={p.y} zoom={zoom} clicks={[HK.menu, HK.split]} opacity={Math.min(tween(t, h + 156, h + 166), 1 - tween(t, h + 326, h + 338))} pressed={Math.max(press(t, HK.press, HK.release), press(t, HK.menu, HK.menu + 4), press(t, HK.split, HK.split + 4))} />
    </>
  );
};

// ---------------------------------------------------------------- the second display

const COLS = zones("threeColumns", DESK.w, DESK.h);
const SECOND: Kind[] = ["design", "map", "player"];
export const SNAPS = [d + 60, d + 75, d + 90]; // bar 24, beats 1–3

export const SecondDisplay: React.FC<{ t: number }> = ({ t }) => (
  <>
    <Layer z={depth(1, 0)}>
      {COLS.map((r, i) => (
        <ZoneHighlight key={i} rect={r} opacity={envelope(t, d + 40, SNAPS[i] + 3, 10, 9) * 0.9} z={5} />
      ))}
    </Layer>
    {SECOND.map((k, i) => {
      const a = spr(t, SNAPS[i] - 4, S.ui);
      if (a <= 0) return null;
      const r = COLS[i];
      return (
        <Layer key={k} z={depth(2 + i, 0) + 34 * (1 - clamp(a))}>
          <Window kind={k} rect={{ ...r, y: r.y + (1 - clamp(a, 0, 1.03)) * LIFT * r.h * 0.5 }} z={10 + i} opacity={clamp(a * 2)} scale={1 + LIFT * (1 - clamp(a, 0, 1.03))} focused={i === 2} />
          <SnapPulse t={t} at={SNAPS[i] + 1} rect={r} />
        </Layer>
      );
    })}
  </>
);

/** The pointer path, for the style exploration's cameras (src/explore/film/focus.ts). */
export const shapePointer = ptr;
