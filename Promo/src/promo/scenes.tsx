import React from "react";
import { useCurrentFrame } from "remotion";
import { easeOut, kf, lerp, path, ramp, type PathKey } from "../lib/anim";
import { contains, lerpRect, stackFrame, zones, type Rect } from "../lib/layout";
import { Window } from "../stage/Window";
import { Pill, TabBar, pillStyleButton, pillTabCenter, tabBarTabCenter } from "../stage/StackBars";
import { Divider, Ghost, LayoutMenu, Pointer, ZoneHighlight } from "../stage/Overlays";
import { APPS, type Kind } from "../stage/apps";
import { currentIndex, selectionPos, shownWindows, type Switch } from "../stage/stack";
import { draggedRect, smoothed, swap } from "../stage/motion";
import { DESK, PromoStage } from "./PromoStage";

// The promo's desktop scenes. Each scene starts in the state the previous one ends in, so the cuts
// between them are invisible except where windows are brought forward at the start of a scene.

const [L, R] = zones("equalHalves", DESK.w, DESK.h);

export const SCENES = {
  hook: 120,
  zones: 210,
  stacks: 240,
  tabBar: 210,
  tabDrag: 240,
  more: 180,
  end: 150,
} as const;

// ---------------------------------------------------------------- 1. Hook

const PILE: { kind: Kind; rect: Rect; at: number }[] = [
  { kind: "pdf", rect: { x: 150, y: 96, w: 600, h: 660 }, at: 0 },
  { kind: "browser", rect: { x: 420, y: 150, w: 780, h: 560 }, at: 22 },
  { kind: "notes", rect: { x: 820, y: 230, w: 480, h: 500 }, at: 40 },
  { kind: "terminal", rect: { x: 260, y: 430, w: 640, h: 380 }, at: 58 },
];

const HookBody: React.FC<{ f: number }> = ({ f }) => {
  const top = PILE.filter((w) => f >= w.at).pop()!;
  return (
    <>
      {PILE.map((w, i) => {
        const t = ramp(f, w.at, w.at + 9, easeOut);
        return <Window key={w.kind} kind={w.kind} rect={{ ...w.rect, y: w.rect.y + (1 - t) * 14 }} z={10 + i} opacity={w.at === 0 ? Math.max(t, 0.001) : t} scale={0.96 + 0.04 * t} focused={top.kind === w.kind} />;
      })}
    </>
  );
};

export const Hook: React.FC = () => {
  const f = useCurrentFrame();
  const top = PILE.filter((w) => f >= w.at).pop()!;
  return (
    <PromoStage app={APPS[top.kind].app} camera={{ zoom: kf(f, [[0, 1.28], [104, 1]]), x: kf(f, [[0, 450], [104, 720]]), y: kf(f, [[0, 430], [104, 450]]) }}>
      <HookBody f={f} />
    </PromoStage>
  );
};

// ---------------------------------------------------------------- 2. Zones

const Z = { pdfGrab: 26, pdfDrop: 70, brGrab: 112, brDrop: 156 };
const zonesPath: PathKey[] = [
  [0, 1100, 820],
  [24, 300, 111],
  [Z.pdfGrab + 4, 300, 111],
  [64, 340, 250],
  [Z.pdfDrop + 6, 340, 250],
  [108, 980, 165],
  [Z.brGrab + 4, 980, 165],
  [150, 1060, 250],
  [Z.brDrop + 6, 1060, 250],
  [200, 1080, 560],
];

const ZonesBody: React.FC<{ f: number }> = ({ f }) => {
  const pt = (k: number) => path(k, zonesPath);
  const p = pt(f);
  const pdf = draggedRect(f, PILE[0].rect, pt, Z.pdfGrab, Z.pdfDrop, L);
  const browser = draggedRect(f, PILE[1].rect, pt, Z.brGrab, Z.brDrop, R);
  const left = smoothed(f, (k) => k >= Z.pdfGrab + 4 && k < Z.pdfDrop && contains(L, pt(k).x, pt(k).y));
  const right = smoothed(f, (k) => k >= Z.brGrab + 4 && k < Z.brDrop && contains(R, pt(k).x, pt(k).y));
  const focus = f < Z.pdfGrab ? "terminal" : f < Z.brGrab ? "pdf" : "browser";
  return (
    <>
      <Window kind="pdf" rect={pdf} z={f >= Z.pdfGrab ? 15 : 10} focused={focus === "pdf"} />
      <Window kind="browser" rect={browser} z={f >= Z.brGrab ? 16 : 11} focused={focus === "browser"} />
      <Window kind="notes" rect={PILE[2].rect} z={12} />
      <Window kind="terminal" rect={PILE[3].rect} z={13} focused={focus === "terminal"} />
      <ZoneHighlight rect={L} opacity={left} label="Left Zone" />
      <ZoneHighlight rect={R} opacity={right} label="Right Zone" />
      <Pointer x={p.x} y={p.y} pressed={(f >= Z.pdfGrab && f < Z.pdfDrop) || (f >= Z.brGrab && f < Z.brDrop) ? 1 : 0} />
    </>
  );
};

export const Zones: React.FC = () => {
  const f = useCurrentFrame();
  return (
    <PromoStage
      app={f < Z.pdfGrab ? "Terminal" : f < Z.brGrab ? "Viewer" : "Browser"}
      keys={[
        { at: Z.pdfGrab + 4, keys: ["⇧"], label: "Shift", hold: Z.pdfDrop - Z.pdfGrab - 4 },
        { at: Z.brGrab + 4, keys: ["⇧"], label: "Shift", hold: Z.brDrop - Z.brGrab - 4 },
      ]}
    >
      <ZonesBody f={f} />
    </PromoStage>
  );
};

// ---------------------------------------------------------------- 3. Stacks and the pill

const S = { notesGrab: 36, notesDrop: 72, termGrab: 112, termDrop: 148, click: 184, next1: 212, next2: 228 };
const STACK: Kind[] = ["browser", "notes", "terminal"];
const STACK_SWITCHES: Switch[] = [
  [0, 0],
  [S.notesDrop, 1],
  [S.termDrop, 2],
  [S.click, 1],
  [S.next1, 2],
  [S.next2, 0],
];
const NOTES_START: Rect = { x: 860, y: 170, w: 440, h: 440 };
const TERM_START: Rect = { x: 200, y: 440, w: 560, h: 360 };

const StacksBody: React.FC<{ f: number }> = ({ f }) => {
  const notesTab = pillTabCenter(R, 3, 1, 1);
  const keys: PathKey[] = [
    [0, 1080, 560],
    [32, 1080, 185],
    [S.notesGrab + 2, 1080, 185],
    [66, 1080, 250],
    [S.notesDrop + 6, 1080, 250],
    [108, 480, 455],
    [S.termGrab + 2, 480, 455],
    [142, 1000, 250],
    [S.termDrop + 6, 1000, 250],
    [166, notesTab.x + 40, 70],
    [180, notesTab.x - 6, notesTab.y + 4],
    [S.click + 4, notesTab.x - 6, notesTab.y + 4],
    [206, 1080, 600],
  ];
  const pt = (k: number) => path(k, keys);
  const p = pt(f);
  const notes = draggedRect(f, NOTES_START, pt, S.notesGrab, S.notesDrop, R);
  const term = draggedRect(f, TERM_START, pt, S.termGrab, S.termDrop, R);
  const highlight = smoothed(f, (k) => ((k >= S.notesGrab + 2 && k < S.notesDrop) || (k >= S.termGrab + 2 && k < S.termDrop)) && contains(R, pt(k).x, pt(k).y));
  const pop = (at: number) => ramp(f, at, at + 9, easeOut);
  const members = f >= S.termDrop ? 3 : 2;
  const expansion = Math.min(ramp(f, 168, 176), 1 - ramp(f, 196, 204));
  const hover = f >= 178 && f < 190 ? 1 : null;
  return (
    <>
      <Window kind="pdf" rect={L} z={10} />
      {f < S.notesDrop + 8 ? (
        <Window kind="browser" rect={R} z={11} />
      ) : (
        shownWindows(f, STACK_SWITCHES)
          .filter(({ index }) => index < 2 || f >= S.termDrop + 8)
          .map(({ index, opacity }) => <Window key={index} kind={STACK[index]} rect={R} z={11 + (opacity < 1 ? 1 : 0)} opacity={opacity} focused={f >= S.termDrop + 8 || index === 1} />)
      )}
      {f < S.notesDrop + 8 && <Window kind="notes" rect={notes} z={f >= S.notesGrab ? 22 : 20} opacity={pop(0)} scale={0.96 + 0.04 * pop(0)} focused={f >= S.notesGrab} />}
      {f < S.termDrop + 8 && <Window kind="terminal" rect={term} z={f >= S.termGrab ? 23 : 21} opacity={pop(4)} scale={0.96 + 0.04 * pop(4)} focused={f < S.notesGrab || f >= S.termGrab} />}
      {f >= S.notesDrop && (
        <Pill
          zone={R}
          tabs={STACK.slice(0, members)}
          count={members === 3 ? kf(f, [[S.termDrop, 2], [S.termDrop + 8, 3]]) : 2}
          lastTabOpacity={members === 3 ? ramp(f, S.termDrop + 2, S.termDrop + 8) : 1}
          selected={selectionPos(f, STACK_SWITCHES)}
          expansion={expansion}
          z={30}
          opacity={ramp(f, S.notesDrop, S.notesDrop + 8, easeOut)}
          hover={hover}
          closeOpacity={hover !== null ? ramp(f, 178, 182) : 0}
        />
      )}
      <ZoneHighlight rect={R} opacity={highlight} label="Right Zone" />
      <Pointer x={p.x} y={p.y} clicks={[S.click]} pressed={(f >= S.notesGrab && f < S.notesDrop) || (f >= S.termGrab && f < S.termDrop) || (f >= S.click && f < S.click + 4) ? 1 : 0} />
    </>
  );
};

export const Stacks: React.FC = () => {
  const f = useCurrentFrame();
  const app = f < S.notesGrab ? "Terminal" : f < S.termGrab ? "Notes" : f < S.termDrop + 8 ? "Terminal" : APPS[STACK[currentIndex(f, STACK_SWITCHES)]].app;
  return (
    <PromoStage
      app={app}
      camera={{ zoom: kf(f, [[150, 1], [172, 1.7], [200, 1.7], [220, 1]]), x: 1080, y: 160 }}
      keys={[
        { at: S.notesGrab + 2, keys: ["⇧"], label: "Shift", hold: S.notesDrop - S.notesGrab - 2 },
        { at: S.termGrab + 2, keys: ["⇧"], label: "Shift", hold: S.termDrop - S.termGrab - 2 },
        { at: S.next1, keys: ["⌃", "⌥", "E"], hold: 12 },
        { at: S.next2, keys: ["⌃", "⌥", "E"] },
      ]}
    >
      <StacksBody f={f} />
    </PromoStage>
  );
};

// ---------------------------------------------------------------- 4. Pill or tab bar

const T = { styleClick: 48, termClick: 132, notesClick: 160 };
const TB_SWITCHES: Switch[] = [
  [0, 0],
  [T.termClick, 2],
  [T.notesClick, 1],
];

const tabBarCamera = (f: number) => ({ zoom: kf(f, [[62, 1], [92, 1.8], [170, 1.8], [198, 1]]), x: 1080, y: 140 });

const TabBarBody: React.FC<{ f: number }> = ({ f }) => {
  const style = pillStyleButton(R, 3);
  const notesTab = tabBarTabCenter(R, 3, 1);
  const termTab = tabBarTabCenter(R, 3, 2);
  const keys: PathKey[] = [
    [0, 1080, 600],
    [22, style.x - 70, style.y + 8],
    [40, style.x, style.y + 2],
    [T.styleClick + 6, style.x, style.y + 2],
    [70, style.x - 40, 90],
    [108, notesTab.x - 20, notesTab.y + 3],
    [114, notesTab.x - 20, notesTab.y + 3],
    [128, termTab.x - 20, termTab.y + 3],
    [T.termClick + 6, termTab.x - 20, termTab.y + 3],
    [156, notesTab.x - 20, notesTab.y + 3],
    [T.notesClick + 8, notesTab.x - 20, notesTab.y + 3],
    [204, 1080, 500],
  ];
  const p = path(f, keys);
  const morph = ramp(f, T.styleClick + 2, T.styleClick + 10, easeOut);
  const frame = lerpRect(R, stackFrame(R, true), morph);
  const hover = f >= 106 && f < 124 ? 1 : f >= 126 && f < 150 ? 2 : f >= 154 && f < 172 ? 1 : null;
  const hoverStart = hover === 1 && f < 124 ? 106 : hover === 2 ? 126 : 154;
  return (
    <>
      <Window kind="pdf" rect={L} z={10} />
      {shownWindows(f, TB_SWITCHES).map(({ index, opacity }) => (
        <Window key={index} kind={STACK[index]} rect={frame} z={11 + (opacity < 1 ? 1 : 0)} opacity={opacity} focused squareTop={morph > 0.5} />
      ))}
      {morph < 1 && (
        <Pill zone={R} tabs={STACK} selected={0} expansion={Math.min(ramp(f, 16, 24), 1)} z={30} opacity={1 - ramp(f, T.styleClick, T.styleClick + 7)} styleHover={f >= 38 && f < T.styleClick + 2} />
      )}
      {morph > 0 && (
        <TabBar zone={R} tabs={STACK} selected={selectionPos(f, TB_SWITCHES)} z={31} opacity={morph} hover={hover} closeOpacity={hover !== null ? ramp(f, hoverStart, hoverStart + 5) : 0} />
      )}
      <Pointer x={p.x} y={p.y} clicks={[T.styleClick, T.termClick, T.notesClick]} pressed={[T.styleClick, T.termClick, T.notesClick].some((c) => f >= c && f < c + 4) ? 1 : 0} />
    </>
  );
};

export const TabBarScene: React.FC = () => {
  const f = useCurrentFrame();
  return (
    <PromoStage app={APPS[STACK[currentIndex(f, TB_SWITCHES)]].app} camera={tabBarCamera(f)}>
      <TabBarBody f={f} />
    </PromoStage>
  );
};

// ---------------------------------------------------------------- 5. Drag a tab; cancel by bringing it back

const D = { press: 24, lift: 32, drop: 76, cPress: 120, cLift: 128, cRelease: 194 };
const R3: Kind[] = ["browser", "notes", "terminal"];
const R2: Kind[] = ["browser", "notes"];

const TabDragBody: React.FC<{ f: number }> = ({ f }) => {
  const t2 = tabBarTabCenter(R, 3, 2);
  const b0 = tabBarTabCenter(R, 2, 0);
  const keys: PathKey[] = [
    [0, 1080, 500],
    [20, t2.x - 20, t2.y + 3],
    [D.press + 2, t2.x - 20, t2.y + 3],
    [36, t2.x - 50, 100],
    [70, 360, 250],
    [D.drop + 6, 360, 250],
    [116, b0.x - 20, b0.y + 3],
    [D.cPress + 2, b0.x - 20, b0.y + 3],
    [132, b0.x - 40, 110],
    [160, 400, 280],
    [188, b0.x - 20, b0.y + 4],
    [D.cRelease + 4, b0.x - 20, b0.y + 4],
    [228, 1080, 520],
  ];
  const pt = (k: number) => path(k, keys);
  const p = pt(f);
  const [out, inn] = swap(f, D.drop);
  const joined = f >= D.drop;
  const dragging = (k: number) => (k >= D.lift && k < D.drop) || (k >= D.cLift && k < D.cRelease);
  const highlight = smoothed(f, (k) => dragging(k) && contains(L, pt(k).x, pt(k).y));
  const titleOpacity = smoothed(f, (k) => dragging(k) && !contains(R, pt(k).x, pt(k).y), 4);
  const returning = f >= D.cRelease && f < D.cRelease + 9;
  const backT = ramp(f, D.cRelease, D.cRelease + 8, easeOut);
  const lift = f >= D.lift && f < D.drop ? ramp(f, D.lift, D.lift + 6, easeOut) : f >= D.cLift && f < D.cRelease ? ramp(f, D.cLift, D.cLift + 6, easeOut) : returning ? 1 - backT : 0;
  const ghostKind: Kind = f < D.drop + 6 ? "terminal" : "browser";
  const ghostShown = dragging(f) || returning || (f >= D.drop && f < D.drop + 5);
  const ghostOpacity = returning ? 1 - ramp(f, D.cRelease + 4, D.cRelease + 9) : f >= D.drop && f < D.drop + 5 ? 1 - ramp(f, D.drop, D.drop + 5) : 1;
  const ghostPos = returning ? { x: lerp(pt(D.cRelease).x, b0.x - 40, backT), y: lerp(pt(D.cRelease).y, b0.y, backT) } : p;
  return (
    <>
      <Window kind="pdf" rect={L} z={10} opacity={joined && inn >= 1 ? 0 : 1} />
      {joined && <Window kind="terminal" rect={stackFrame(L, true)} z={11} opacity={inn} squareTop />}
      {joined && <TabBar zone={L} tabs={["pdf", "terminal"]} selected={1} z={12} opacity={inn} />}
      <Window kind="notes" rect={stackFrame(R, true)} z={20} focused squareTop />
      {f < D.drop + 5 && <TabBar zone={R} tabs={R3} selected={1} z={30} opacity={joined ? out : 1} lifted={f >= D.lift && f < D.drop ? 2 : null} />}
      {joined && <TabBar zone={R} tabs={R2} selected={1} z={31} opacity={inn} lifted={(f >= D.cLift && f < D.cRelease) || returning ? 0 : null} />}
      <ZoneHighlight rect={L} opacity={highlight} label="Left Zone" />
      {ghostShown && <Ghost x={ghostPos.x} y={ghostPos.y} kind={ghostKind} lift={lift} titleOpacity={returning ? 0 : titleOpacity} opacity={ghostOpacity} />}
      <Pointer x={p.x} y={p.y} pressed={(f >= D.press && f < D.drop) || (f >= D.cPress && f < D.cRelease) ? 1 : 0} />
    </>
  );
};

export const TabDragScene: React.FC = () => {
  const f = useCurrentFrame();
  return (
    <PromoStage app="Notes" camera={{ zoom: kf(f, [[0, 1], [20, 1.2], [216, 1.2], [238, 1]]), x: 720, y: 250 }}>
      <TabDragBody f={f} />
    </PromoStage>
  );
};

// ---------------------------------------------------------------- 6. Layouts and linked resizing

const M = { menuClick: 22, menuClose: 84, press: 116, release: 156 };
const MENU_X = DESK.w - 270 - 8;
const GLYPH = { x: 1329, y: 12 };

export function moreSeam(f: number) {
  return kf(f, [[M.press + 4, 720], [150, 540]]);
}

const MoreBody: React.FC<{ f: number }> = ({ f }) => {
  const seam = moreSeam(f);
  const itemTop = 26 + 5 + 23;
  const keys: PathKey[] = [
    [0, 1080, 520],
    [20, GLYPH.x - 2, GLYPH.y + 2],
    [M.menuClick + 6, GLYPH.x - 2, GLYPH.y + 2],
    [40, 1290, itemTop + 10],
    [74, 1290, itemTop + 25 * 11 + 10],
    [M.menuClose, 1290, itemTop + 25 * 11 + 10],
    [108, 721, 480],
    [M.press + 4, 721, 480],
  ];
  const p = f >= M.press + 4 && f <= M.release ? { x: seam + 1, y: 480 } : f > M.release ? path(f, [[M.release, 541, 480], [164, 541, 480], [178, 760, 560]]) : path(f, keys);
  const menu = f < M.menuClick ? 0 : f < M.menuClose ? ramp(f, M.menuClick, M.menuClick + 12, easeOut) : 1 - ramp(f, M.menuClose, M.menuClose + 6);
  const hover = f >= 36 && f < M.menuClose ? Math.max(0, Math.min(11, Math.floor((p.y - itemTop) / 25))) : null;
  const left: Rect = { x: 0, y: L.y, w: seam, h: L.h };
  const right: Rect = { x: seam, y: R.y, w: DESK.w - seam, h: R.h };
  const line = Math.min(ramp(f, 104, 110), 1 - ramp(f, 166, 172));
  const grip = Math.min(ramp(f, M.press + 2, M.press + 8), 1 - ramp(f, M.release, M.release + 6));
  return (
    <>
      <Window kind="terminal" rect={stackFrame(left, true)} z={11} squareTop />
      <TabBar zone={left} tabs={["pdf", "terminal"]} selected={1} z={12} />
      <Window kind="notes" rect={stackFrame(right, true)} z={20} focused squareTop />
      <TabBar zone={right} tabs={R2} selected={1} z={21} />
      <Divider x={seam} top={L.y} bottom={DESK.h} opacity={line} grip={grip} />
      <LayoutMenu x={MENU_X} y={26} reveal={menu} hover={hover} checked={0} />
      <Pointer x={p.x} y={p.y} clicks={[M.menuClick]} pressed={(f >= M.menuClick && f < M.menuClick + 4) || (f >= M.press && f < M.release) ? 1 : 0} />
    </>
  );
};

export const More: React.FC = () => {
  const f = useCurrentFrame();
  return (
    <PromoStage app="Notes" camera={{ zoom: kf(f, [[6, 1], [28, 1.7], [80, 1.7], [100, 1]]), x: 1300, y: 190 }}>
      <MoreBody f={f} />
    </PromoStage>
  );
};

export const MoreFrozen: React.FC<{ opacity: number; scale: number }> = ({ opacity, scale }) => (
  <PromoStage app="Notes" opacity={opacity} scale={scale}>
    <MoreBody f={SCENES.more - 1} />
  </PromoStage>
);

