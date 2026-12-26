import React from "react";
import { clamp, ease, glide2, lerp, press, S, spr, sprTo, tween, type K2 } from "../lib/motion";
import { stackFrame, STRIP, type Rect } from "../lib/layout";
import { Window } from "../stage/Window";
import { CloseGlyph, TabBar, tabBarTabCenter } from "../stage/StackBars";
import { APPS, type Kind } from "../stage/apps";
import { UI } from "../theme";
import { RealLook, useLook } from "../explore/real/look";
import { BAR_CORNER, PlacedAt, WINDOW_CORNER } from "../explore/real/mac";
import { bar } from "./timeline";
import { SWITCH_T } from "./grid";
import { FRAME } from "./time";
import { bezier, CAMERA_EASE, FULL, viewPath, type ViewKey } from "./camera";
import { BASE, depth, Layer, PERSPECTIVE, sceneY, type View } from "./Stage3D";
import { Ptr, type ChapterItem, type HintItem } from "./kit";
import { DESK_W, LEFT2, REST, RIGHT2, SCENE_H } from "./desk";
import { shapeUnder } from "./shape";
import { Around, onFrame } from "./win";

// Switch (the landing-page cut's bars 11-16), ported from src/launch/switch.tsx. Two tabs are clicked; then the camera
// tilts and the stack's windows fan out one behind another, so ⌃⌥E and ⌃⌥Q can be seen bringing the next one forward in
// place: three times Next, three times Previous, in one even step, and the deck closes on the window it opened on, which Shape starts from.
//
// Everything a card shows follows from where it is in the deck: its angle, its depth, the haze and the softness of
// things further back, and its shadow. Nothing about a card changes in one frame but which one is in front, and that
// changes on the key press, as in the app.

// ---------------------------------------------------------------- the desktop (src/launch/desk.ts)

/** The desktop as the scenes lay it out (desk.ts): 1440 wide, SCENE_H tall (924 on the 946 pt screen). */
const DW = DESK_W;
const DH = SCENE_H;
export const ZL: Rect = { x: 0, y: 24, w: DW * 0.4, h: DH - 24 };
export const ZR: Rect = { x: DW * 0.4, y: 24, w: DW * 0.6, h: DH - 24 };
export const WL = stackFrame(ZL, true);
export const WR = stackFrame(ZR, true);
/** The stacks as the Stack chapter leaves them (src/launch/stack.tsx). */
export { LEFT2, RIGHT2 };
const at = (kind: Kind) => RIGHT2.indexOf(kind);
/** The app clicked in the pill at the end of Stack (Photos): in front when Switch starts. */
const PICK = at("gallery");

/** The chapter starts on film bar 15 (timeline.ts): every time below is film time. */
const w = bar(15);
const N = RIGHT2.length;
const tab = (i: number) => tabBarTabCenter(ZR, N, i);
/**
 * The tabs clicked, from Photos (the pill pick) to the left: Terminal, and Budget (the sheet) beside it. (Two, not
 * three: each then stands long enough to be seen.) The deck opens on Budget, and
 * three Nexts and three Previous lead back to it, the window Shape starts from.
 */
const CLICK_TABS = [at("terminal"), at("sheet")];
/** The selection when the camera tilts (the last tab clicked). */
const DECK_START = CLICK_TABS[CLICK_TABS.length - 1];
/** Degrees between neighbouring windows of the fanned stack. */
const FAN = 5.4;
const GAP = 56;

/**
 * Key times. What touches or comes forward sits on an accent the ear hears (timeline.ts): the clicks on 15:3.5 and 16:2
 * (Terminal stands for 1.1 s between them), the camera lifts off on 16:3 and is round the deck on 17:2.
 *
 * The switches come in one even step of a beat and a half (0.66 s), Next and Previous alike, the first as the camera arrives: 17:2.5, 17:4, 18:1.5, and
 * back on 18:3, in the stop-time gap, on the push out of it (18:4.5) and on 19:2. The deck closes from 19:4 and lies flat again on 20:3.
 */
const STEP = 1.5;
export const WK = {
  clicks: [bar(15, 3.5), bar(16, 2)],
  tilt: bar(16, 3),
  deck: bar(17, 2),
  next: [0, 1, 2].map((i) => bar(17, 2.5 + i * STEP)),
  prev: [3, 4, 5].map((i) => bar(17, 2.5 + i * STEP)),
  flat: bar(19, 4),
  /** (The last card is home a moment before: `CLOSE` is within a point of flat on the accent.) */
  flatEnd: bar(20, 3) + 3,
  /** The camera goes home from the deck in one long move while the deck closes. */
  back: bar(19, 4),
  full: bar(21),
  /**
   * From here (the deck flat, the camera still on its way home) the screen is drawn by Shape's own scene in the
   * screen's plane, so bar 21 hands over the same picture. The step this costs (the right stack leaves the raised pass,
   * the chat its plain layout) falls in camera motion.
   */
  handover: onFrame(bar(20, 3) + 4),
};

/** The slice: 1.5 s before the chapter's first camera move, to 1 s after the camera's return. */
/** On the film's 1/60 s frame grid (time.ts FRAME), so the slice's frames are the film's. */
export const SLICE = { from: Math.round((w + 4 - 45) / FRAME) * FRAME, to: WK.full + 30 };

/** The right stack's selection over time. */
const SEL: [number, number][] = [
  [0, PICK],
  ...WK.clicks.map((k, i): [number, number] => [k, CLICK_TABS[i]]),
  ...WK.next.map((k, i): [number, number] => [k, (DECK_START + 1 + i) % N]),
  ...WK.prev.map((k, i): [number, number] => [k, (DECK_START + WK.next.length - 1 - i + N) % N]),
];
const selAt = (t: number) => SEL.filter((k) => t >= k[0]).pop() ?? SEL[0];
export const switchApp = (t: number) => APPS[RIGHT2[selAt(t)[1]]].app;

/** The deck closes more evenly than the camera moves, so the last cards are seen going in and it lies flat on the accent. */
const CLOSE = bezier(0.5, 0, 0.35, 1);
/** 0 flat, 1 the stack drawn in depth. */
export const deckAt = (t: number) => (t < WK.flat ? CAMERA_EASE((t - WK.tilt) / (WK.deck - WK.tilt)) : 1 - CLOSE((t - WK.flat) / (WK.flatEnd - WK.flat)));

/**
 * Left edge at desk x 402, just before the left stack's last tab. The lid's rim rises to 23 px under the caption's descenders on the
 * way in and rests 29 px under them.
 */
const TABS: Partial<View> = { x: 1036, y: 298, zoom: 1.42, rx: 0, ry: 0, z: 0, sx: 960, sy: 634 };
const DECK: Partial<View> = { x: 890, y: 400, zoom: 0.72, rx: 12, ry: -21, z: 120, sx: 960, sy: 640 };
/**
 * While the deck stays open the camera keeps travelling, a slow
 * orbit a few degrees round and a little closer, so the long hold never sits still.
 */
const DECK_B: Partial<View> = { x: 905, y: 392, zoom: 0.76, rx: 10.5, ry: -16.5, z: 120, sx: 960, sy: 636 };

export const SWITCH_VIEW: ViewKey[] = [
  [w + 4, FULL],
  [w + 44, TABS],
  [WK.tilt, TABS],
  [WK.deck, DECK],
  [WK.back, DECK_B],
  // Home at the rest framing Shape continues in (desk.ts REST: the screen at 70 % of the frame).
  [WK.full, REST],
];

/** Taken over from the grid headline (grid.ts). */
export const SWITCH_CAPTION: ChapterItem[] = [{ at: SWITCH_T.docked - 60, from: SWITCH_T.docked, out: bar(20, 4.5) - 16, word: "Switch", rest: "in place" }];

export const SWITCH_HINTS: HintItem[] = [
  { at: WK.next[0] - 15, out: WK.next[WK.next.length - 1] + 4, keys: ["⌃", "⌥", "E"], label: "Next window", presses: WK.next },
  { at: WK.prev[0] - 7.5, out: WK.prev[WK.prev.length - 1] + 14, keys: ["⌃", "⌥", "Q"], label: "Previous window", presses: WK.prev },
];

/** The pointer: in from the photos, on each tab a moment before its click, and off again. It rests on Terminal, then goes over to Budget beside it, slowly. */
const [c1, c2] = WK.clicks;
const onTab = (i: number): [number, number] => [tab(i).x + 6, tab(i).y + 5];
const OVER: [number, number] = [c1 + 11, c2 - 4];
const PTR: K2[] = [
  [w + 8, 1190, 590],
  [c1 - 3, ...onTab(CLICK_TABS[0]), true],
  [OVER[0], ...onTab(CLICK_TABS[0]), true],
  [OVER[1], ...onTab(CLICK_TABS[1]), true],
  [c2 + 4, ...onTab(CLICK_TABS[1]), true],
  [c2 + 23, 900, 330],
];
/** When the pointer crosses from the one tab to the other (they lie side by side). */
const CROSSED = (() => {
  const edge = (tab(CLICK_TABS[0]).x + tab(CLICK_TABS[1]).x) / 2;
  let t = OVER[0];
  while (t < OVER[1] && glide2(t, PTR).x > edge) t += 0.25;
  return t;
})();
/** When each tab under the pointer begins to light, and when the pointer is off it again. */
const LIT: { tab: number; at: number; press: number; off: number }[] = [
  { tab: CLICK_TABS[0], at: c1 - 4, press: c1, off: CROSSED - 1 },
  { tab: CLICK_TABS[1], at: CROSSED, press: c2, off: c2 + 7 },
];

/**
 * The steps the stack turns: +1 for each Next, -1 for each Previous. Every card moves up or back by one place on the old
 * spring with no overshoot.
 */
const STEPS: [number, number][] = [
  ...WK.next.map((k): [number, number] => [k, 1]),
  ...WK.prev.map((k): [number, number] => [k, -1]),
].sort((a, b) => a[0] - b[0]);
const TURN = { w: 11.5, z: 1 };
/**
 * Next runs back through the deck: each card sets out this much (T) after the one in front of it. So the last place is
 * empty only when the travelling card is on its way there, and the lid's black corner never shows through the gap.
 */
const RIPPLE = 1.8;
const mod = (a: number, n: number) => ((a % n) + n) % n;

/**
 * The tab bar's selection. A click slides it on the interface's own spring. A step of the fan brings the window forward on
 * the frame of the key press, so there it is quick: most of the way over two frames later, and the eye finds the tab and
 * the window changing together.
 */
const STEP_TAB = { w: 40, z: 1 };
const selection = (t: number) =>
  t < WK.next[0] ? sprTo(t, SEL.slice(0, 1 + WK.clicks.length), S.ui) : sprTo(t, SEL.slice(WK.clicks.length).map(([at, i]) => [onFrame(at) - 0.25, i]), STEP_TAB);

/**
 * A card's looks at depth `d` (0 in front, N - 1 at the back; it may be between two places), which is all they follow from:
 * - `haze`: the light grey of the room between it and the eye. It takes the white of a light window down and lifts the
 *   black of a dark one, so Terminal at the back is a dark window far away and no black bar;
 * - `blur`: out of focus with depth (desk points), a little: the titles of the last windows can still be made out;
 * - `soft`: how strong its shadow is. `edge`: its hairline;
 * - `round`: its upper corners, tighter under the tab bar (mac.tsx, `BAR_CORNER`).
 */
const looks = (d: number, deck: number) => {
  const k = clamp(d / (N - 1), 0, 1.1);
  return { haze: 0.42 * k * deck, blur: 0.375 * Math.max(0, d - 0.5) * deck, soft: (1 - 0.4 * k) * deck, edge: deck, round: clamp(d) * clamp(deck * 2.5) };
};
/** `scale`, about the foot of the `eye`: a card that lies deeper than it looks (see `toBack`). */
type Pose = ReturnType<typeof looks> & { z: number; angle: number; x: number; y: number; lift?: number; scale?: number; eye?: { x: number; y: number } };
/** How far below the front card a depth is. */
const fall = (d: number, deck: number) => d * (0.12 + GAP * deck);
/** A card in its place `d` in the fan. */
const pose = (d: number, deck: number): Pose => ({ ...looks(d, deck), z: -fall(d, deck), angle: FAN * d * deck, x: 0, y: 0 });
/** A card taken off the pile by `k` (0..1): out to the right, only a little up (its title bar stays under the tab bar), its shadow deeper and wider. */
const lifted = (q: Pose, k: number, deck: number): Pose => {
  const out = 9 * k * deck, a = (q.angle * Math.PI) / 180;
  return { ...q, lift: k * deck, haze: q.haze * (1 - k), x: q.x + out * Math.sin(a) + 26 * k * deck, y: q.y - out * Math.cos(a) };
};
/** The window that Next brings to the front lifts for this long (T; four frames) before the key press, and comes down as it swings in. */
const RISE = 2;

/** The flat state before and after the fan and everything that stays in the screen's plane. */
export const switchUnder = (t: number, zoom: number) => t >= WK.handover ? shapeUnder(t, zoom) : (
  <Layer z={depth(1, 0)}>
    <Window kind="chat" rect={WL} z={10} squareTop />
    <TabBar zone={ZL} tabs={LEFT2} selected={3} z={12} />
  </Layer>
);


/**
 * A card's shadow, one shape from the fan (`fan` 1) to the window seated in its zone (`fan` 0): offset,
 * blur and strength move together. Fanned: light cards on a light studio, a soft, neutral shadow (a wide ambient one and
 * a tight contact one), cast onto the card behind. Seated: exactly the shadow Shape's own window has (RealWindow.tsx, `windowShadow`, focused),
 * which takes over at the hand-over. `lift`: the wider, deeper one under a card that is off the pile.
 */
const cardShadow = (fan: number, lift = 0) =>
  [
    ...(lift > 0.002 ? [`${-10 * lift}px ${34 * lift}px ${76 * lift}px rgba(0,0,0,${(0.26 * lift).toFixed(4)})`] : []),
    `0 ${lerp(20, 30, fan)}px ${lerp(54, 64, fan)}px rgba(8,14,32,${lerp(0.25, 0.22, fan)})`,
    `0 ${lerp(4, 10, fan)}px ${lerp(12, 22, fan)}px rgba(8,14,32,${lerp(0.12, 0.13, fan)})`,
    `0 2px 5px rgba(0,0,0,${0.1 * fan})`,
  ].join(", ");
/** The part of the desktop the seated window's shadow falls on: the left zone, reaching under the window's edge. */
const LEFT_OF = { x: 0, y: 24, w: WR.x + 14, h: DH - 24 };

/** What a window looks like along its upper edge, from left to right: its sidebar (216 pt of the zone), a line, its toolbar. */
const SIDE_OF = (216 / WR.w) * 100;
const EDGE: Partial<Record<Kind, string>> = {
  mail: `linear-gradient(90deg, #E9EAF1 ${SIDE_OF}%, #FFFFFF ${SIDE_OF}%)`,
  notes: `linear-gradient(90deg, #E9EAF1 ${SIDE_OF}%, #FFFFFF ${SIDE_OF}%)`,
  gallery: `linear-gradient(90deg, #E9EAF1 ${SIDE_OF}%, #EDEBEA ${SIDE_OF}%)`,
  sheet: "#FFFFFF",
  terminal: "linear-gradient(90deg, #54555C, #494B51 70%, #45464C)",
};
/** 1 while a card lies square under the tab bar, 0 as soon as it leans or is on its way. */
const home = ({ x, y, angle }: Pose) => clamp(1 - (Math.abs(x) + Math.abs(y) + 8 * Math.abs(angle)) / 3);
/**
 * The joint between the tab bar and the front card while the deck leans: the browser draws the bar's lower edge in steps there, which a
 * dark card shows as a dashed line. A soft line of the card's own colour lies over it, as high as three points, gone at both edges.
 */
const Joint: React.FC<{ kind: Kind; show: number }> = ({ kind, show }) =>
  show <= 0.002 || !EDGE[kind] ? null : (
    <div style={{ position: "absolute", left: WR.x + BAR_CORNER, top: WR.y - 1.6, width: WR.w - 2 * BAR_CORNER, height: 3.8, zIndex: 13, opacity: show, background: EDGE[kind], maskImage: "linear-gradient(180deg, transparent, #000 40%, #000 62%, transparent)" }} />
  );

/**
 * One window of the right stack, as a card: the same elements flat and fanned, so nothing changes when the
 * deck opens or closes. `seat` (0 fanned, 1 seated; undefined for a card that is not closing onto the screen): how far
 * the front card's shadow has become the seated window's. `scale`, `eye`: see `toBack`. That shadow stays on the left zone; the rest of it, which
 * would lie on the bezel, goes with the deck. The card turns about its lower right corner.
 */
const Card: React.FC<{ kind: Kind; z: number; angle?: number; x?: number; y?: number; blur?: number; haze?: number; soft?: number; edge?: number; round?: number; lift?: number; scale?: number; eye?: { x: number; y: number }; seat?: number; seam?: number }> = ({ kind, z, angle = 0, x: dx = 0, y: dy = 0, blur = 0, haze = 0, soft = 0, edge = 0, round = 0, lift = 0, scale, eye, seat, seam = 0 }) => {
  const top = lerp(BAR_CORNER, WINDOW_CORNER, round);
  const box: React.CSSProperties = { position: "absolute", left: WR.x, top: WR.y, width: WR.w, height: WR.h, borderRadius: `${top}px ${top}px ${WINDOW_CORNER}px ${WINDOW_CORNER}px` };
  const cast = <div style={{ ...box, opacity: soft, boxShadow: cardShadow(1 - (seat ?? 0), lift) }} />;
  const { x, y, w: lw, h: lh } = LEFT_OF;
  return (
    <Layer z={z}>
      <div style={{ position: "absolute", left: 0, top: 0, transformOrigin: eye && `${eye.x}px ${eye.y}px`, scale: scale === undefined ? undefined : String(scale) }}>
        <div style={{ position: "absolute", left: 0, top: 0, transformOrigin: `${WR.x + WR.w}px ${WR.y + WR.h}px`, rotate: `${angle}deg`, translate: `${dx}px ${dy}px`, filter: blur > 0.02 ? `blur(${blur.toFixed(3)}px)` : undefined }}>
          {seat === undefined ? (
            soft > 0.001 && cast
          ) : (
            <>
              <div style={{ position: "absolute", left: x, top: y, width: lw, height: lh, overflow: "hidden" }}>
                <div style={{ position: "absolute", left: -x, top: -y }}>{cast}</div>
              </div>
              {seat < 1 && <Around hole={LEFT_OF} opacity={tween(1 - seat, 0.02, 0.6)}>{cast}</Around>}
            </>
          )}
          {edge > 0.001 && <div style={{ ...box, boxShadow: `0 0 0 0.75px rgba(0,0,0,${(0.13 * edge * (1 + lift)).toFixed(4)})` }} />}
          {/* The front card reaches a point up behind the tab bar: seen at an angle, the two edges left a broken dark line between them. */}
          {seam > 0.001 && <div style={{ position: "absolute", left: WR.x + top, top: WR.y - 1, width: WR.w - 2 * top, height: 3, background: EDGE[kind] ?? "#CFC4BB", opacity: seam }} />}
          <div style={{ ...box, overflow: "hidden" }}>
            <PlacedAt x={WR.x} y={WR.y}>
              <Window kind={kind} rect={{ x: 0, y: 0, w: WR.w, h: WR.h }} z={10} squareTop focused />
            </PlacedAt>
            {haze > 0.001 && <div style={{ position: "absolute", inset: 0, zIndex: 20, background: `rgba(120,120,125,${haze.toFixed(4)})` }} />}
          </div>
        </div>
      </div>
    </Layer>
  );
};

/**
 * The landing page's clip (clips.tsx) does not go on to Shape: the stack stays, and a click on Photos (`click`) brings back the picture the chapter
 * starts with. `at`: the pointer from `WK.handover` on, seen from `shown`; it ends where the chapter's own pointer starts (`SWITCH_START`).
 */
export type SwitchLoop = { click: number; shown: number; at: (t: number) => { x: number; y: number } };
export const SWITCH_START = { x: PTR[0][1], y: PTR[0][2] };
/** Photos' tab, where the pointer clicks it. */
export const SWITCH_PHOTOS = { x: onTab(PICK)[0], y: onTab(PICK)[1] };

/**
 * The right stack, flat and fanned, always drawn over the plate in depth (Stage3D's `over` pass), so
 * it never changes pass: a hand-over between the flat box and the 3D pass showed as a 1 px jump and a
 * re-rasterised frame of text when the deck closed. Flat, its windows lie 1.8 pt above the screen
 * (where the fan's front window starts), inside the screen's rectangle. The macOS shadow of these
 * windows is off (it would spill over the bezel now that the plate no longer covers them); the
 * cards' own soft shadow arrives with the deck, and as the deck closes the front card's becomes the
 * seated window's (`seat`), so the seam to the chat is never without one.
 */
export const SwitchOver: React.FC<{ t: number; zoom: number; loop?: SwitchLoop }> = ({ t, zoom, loop }) => {
  const look = useLook();
  const after = loop && t >= WK.handover;
  if (t >= WK.handover && !loop) return null;
  // The pointer is drawn in this pass, over the right stack (which is always here): in the plane's
  // pass the stack would cover it.
  const p = after ? loop.at(t) : glide2(t, PTR);
  const deck = clamp(deckAt(t));
  const front = depth(2, 0) + fall(N - 1, deck);
  // The fan is drawn until Shape takes over, also once it is closed: the front card stays the same element.
  const body = after ? flat(t, t >= onFrame(loop.click) ? PICK : DECK_START, 1 - tween(t, WK.handover, WK.handover + 14)) : deck <= 0 && t < WK.tilt + 1 ? flat(t) : fan(t, deck, front);
  const top = deck > 0 ? nearest(fanCards(t, deck, front)) : null;
  return (
    <RealLook.Provider value={look ? { ...look, shadow: 0 } : null}>
      {body}
      {/* The tab bar rides on top of the deck, 1.2 pt above the front window (in the front window's own
          plane the two could z-fight under tilt). */}
      <Layer z={front + 1.2}>
        <TabBar zone={ZR} tabs={RIGHT2} selected={after ? sprTo(t, [[loop.click - 1, DECK_START], [loop.click, PICK]], S.ui) : selection(t)} z={12} corners={1 - clamp(4 * deck)} />
        {top && <Joint kind={top.kind} show={clamp(4 * deck) * home(top.pose)} />}
        {LIT.map((q) => <LitTab key={q.tab} t={t} {...q} />)}
        {after && <LitTab key="loop" t={t} tab={PICK} at={loop.click - 4} press={loop.click} off={loop.click + 7} />}
      </Layer>
      <Ptr x={p.x} y={p.y} zoom={zoom} z={front + 9} clicks={loop ? [...WK.clicks, loop.click] : WK.clicks} opacity={after ? tween(t, loop.shown, loop.shown + 8) : loop && t < w + 15 ? 1 : Math.min(tween(t, w + 8, w + 15), 1 - tween(t, c2 + 6, c2 + 18))} pressed={Math.max(...(loop ? [...WK.clicks, loop.click] : WK.clicks).map((k) => press(t, k, k + 4)))} />
    </RealLook.Provider>
  );
};

/** A tab under the pointer: its light and its × come up, it darkens a little more as it is pressed, and the light goes as the selection arrives. */
const LitTab: React.FC<{ t: number; tab: number; at: number; press: number; off: number }> = ({ t, tab: i, at, press: down, off }) => {
  const show = tween(t, at, at + 1) * (1 - tween(t, off, off + 3));
  if (show <= 0.002) return null;
  const c = tab(i), full = tab(1).x - tab(0).x;
  const light = show * (1 - tween(t, down, down + 5)), held = press(t, down - 1, down + 3);
  return (
    <div style={{ position: "absolute", left: c.x - full / 2, top: ZR.y, width: full, height: STRIP, zIndex: 13 }}>
      <div style={{ position: "absolute", left: 2, top: 3, width: full - 4, height: STRIP - 6, borderRadius: (STRIP - 6) / 2, background: UI.primary(0.1 + 0.08 * held), opacity: light }} />
      <div style={{ position: "absolute", right: 8, top: (STRIP - 16) / 2 }}>
        <CloseGlyph size={16} opacity={show} />
      </div>
    </div>
  );
};

/**
 * The flat stack. A clicked tab's window is there, whole and opaque, on the frame of the click, as macOS switches
 * (a fade showed two windows' content through each other).
 */
function flat(t: number, cur = SEL.filter((k) => t >= onFrame(k[0])).pop()?.[1] ?? PICK, seated = 0) {
  const z = depth(2, 0) + (N - 1) * 0.12;
  // Two cards, always mounted under the same keys: a card mounted or unmounted in this 3D pass changed how
  // the pass was composited, and the tab strip's hairline above landed 0.3 px off for that one frame.
  // The lower one is a copy, wholly covered. No pop: it moved the soft line just under the tab strip at every click.
  return (
    <>
      <Card key="under" kind={RIGHT2[cur]} z={z - 0.12} />
      <Card key="top" kind={RIGHT2[cur]} z={z} soft={seated} seat={seated > 0 ? 1 : undefined} />
    </>
  );
}

// ---------------------------------------------------------------- the way round the deck

/** The eye above the screen (scene points): where the camera's own point lies in the space the cards are laid out in. */
function eyeOf(v: View) {
  const k = BASE * v.zoom, rx = (v.rx * Math.PI) / 180, ry = (v.ry * Math.PI) / 180, far = PERSPECTIVE / k;
  return { x: v.x - far * Math.cos(rx) * Math.sin(ry), y: v.y + far * Math.sin(rx) - (sceneY(24) - 24), z: (v.z ?? 0) + far * Math.cos(rx) * Math.cos(ry) };
}

/**
 * Next: the front card's way to the back, `u` T after the key press: one stroke behind the others, like the hand of a clock.
 *
 * From the frame of the press it is drawn behind the whole fan (the new front window covers it anyway on that frame), so it
 * never passes through a card. It is seen where it stands out over them: it rises (`up`) until its title bar and a strip of
 * its body show above the others' tops, goes round behind them through every angle of the fan (`GO`), its edge coming out
 * at the right as its top passes the last card's, and sinks into the last place as it gets there. (`place`: that place, which moves up
 * by one if Next is pressed again while the card is still on its way.)
 */
export const TRIP = { for: 24, up: 6, out: 118 };
const GO = bezier(0.3, 0.12, 0.4, 1);
function toBack(u: number, place: number, deck: number, front: number, eye: { x: number; y: number; z: number }): Pose {
  const go = GO(u / TRIP.for);
  const q = pose(place * go, deck);
  const out = TRIP.out * tween(u, 0, TRIP.up, ease.outCubic) * (1 - go ** 3) * deck, a = (q.angle * Math.PI) / 180;
  // It looks as if it were at the depth `q.z` (so it leaves from exactly where it stood in front), and lies behind the last card.
  const z = -fall(place, deck) - 0.8 * (1 - go);
  return { ...q, z, x: out * Math.sin(a), y: -out * Math.cos(a), scale: (eye.z - front - z) / (eye.z - front - q.z), eye };
}
/** Previous: the last card is the front one on the frame of the press: a little to the left and tipped back, off the pile, and it swings in. Its shadow gathers under it, wide while the card is up. */
function fromBack(e: number, u: number, deck: number): Pose {
  const lead = 0.55 * Math.max(0, -e);
  const q = looks(0, deck);
  return { ...q, soft: q.soft * tween(u, 0, 5), lift: 1.6 * lead * deck, z: 0.4 + 0.6 * lead, angle: -7 * lead * deck, x: -90 * lead * deck, y: 22 * lead * deck };
}
/**
 * The deck gathers for that a moment earlier, from the back: from `LEAD` T before the press the last card draws in under its
 * neighbour, along its own side, while that neighbour already leans back into the last place, and the others follow one
 * after another (`EARLY`). So the window is gone at the back when it comes forward (none is ever seen twice), and the last
 * place is never empty: the lid's black corner would show through it.
 */
const LEAD = 3.5, EARLY = 1.1;
/** `from`: the card as it lies otherwise, in the last place or on the last stretch of its way there (`toBack`), if the Next before was a moment ago. */
function drawnIn(u: number, deck: number, from: Pose): Pose {
  const k = tween(u, -LEAD, 0, (x) => x * x * (3 - 2 * x));
  const last = pose(N - 1, deck), q = pose(N - 1 - 0.75 * k, deck);
  const angle = from.angle + q.angle - last.angle, down = 40 * k * deck, a = (angle * Math.PI) / 180;
  return {
    ...from, angle, haze: from.haze + q.haze - last.haze, blur: Math.max(0, from.blur + q.blur - last.blur), edge: q.edge, round: q.round,
    soft: from.soft * (1 - tween(u, -LEAD, -0.5)), z: lerp(from.z, -fall(N - 1, deck) - 0.8, k), x: from.x - down * Math.sin(a), y: from.y + down * Math.cos(a),
  };
}

/**
 * The fan's cards while the deck is open, from the front window's place `front` (scene points above the screen). Every card
 * is opaque, always. As in the app, the switch itself is the key press: on that frame the new window is the front one, and
 * only the cards still move. Pure numbers: the checks read them without a browser.
 */
export function fanCards(t: number, deck: number, front: number): { key: string; kind: Kind; pose: Pose; seat?: number }[] {
  const done = STEPS.filter(([at]) => t >= onFrame(at));
  const pressed = done.reduce((sum, [, dir]) => sum + dir, 0);
  const [since, dir] = done[done.length - 1] ?? [-1e6, 0];
  const u = t - since;
  const after = STEPS[done.length];
  const gather = after?.[1] < 0 && t > after[0] - EARLY * (N - 2) ? t - after[0] : null;
  /**
   * What the card now at `place` still has to go from the steps before (places; more than 0: it is still too far back), step by step from the last one to
   * the one that took it round the end of the deck: `trip` T ago to the back (Next), or `swing` T ago to the front (Previous). The steps come
   * quicker than the last cards settle, so all of them count: nothing jumps when the next one starts.
   */
  const owed = (place: number, steps = done): { rest: number; trip?: number; swing?: number } => {
    let rest = 0;
    for (let j = steps.length - 1, p = place; j >= 0; j--) {
      const ago = t - steps[j][0];
      if (steps[j][1] > 0) {
        if (p === N - 1) return { rest, trip: ago };
        rest += 1 - spr(ago, RIPPLE * p, TURN);
        p++;
      } else {
        if (p === 0) return { rest, swing: ago };
        rest -= 1 - spr(ago, -EARLY * (p - 1), TURN);
        p--;
      }
    }
    return { rest };
  };
  // How far the card at `place` has already set out on the Previous to come. (Not the last one: that is the one drawn in, `drawnIn`.)
  const ahead = (place: number) => (gather === null || place === 0 || place === N - 1 ? 0 : spr(gather, -EARLY * place, TURN));
  const eye = eyeOf(viewPath(t, SWITCH_VIEW));
  // The window that Next will bring to the front, lifting before the press; it comes down on the spring that swings it in.
  const rise = after?.[1] > 0 ? tween(t, onFrame(after[0]) - RISE, onFrame(after[0]), ease.outCubic) : 0;
  /** A card behind the front one: in its place, or still on its way round the back. */
  const behind = (place: number, steps = done): Pose => {
    const { rest, trip } = owed(place, steps);
    return trip !== undefined && trip < TRIP.for ? toBack(trip, place + rest, deck, front, eye) : pose(place + rest + (steps === done ? ahead(place) : 0), deck);
  };
  // Keyed by its window, so a card keeps its element all the way round the deck.
  return RIGHT2.flatMap((kind, i) => {
    const place = mod(i - DECK_START - pressed, N);
    const card = (p: Pose, seat?: number, key: string = kind) => ({ key, kind, pose: p, seat });
    // While the deck closes, the front card's shadow turns into the seated window's at full strength, and the others' go
    // with the deck, so the seam's shade has one source by the time the cards lie flat.
    if (t >= WK.flat && place === 0) return [card({ ...pose(0, deck), z: 0.4, soft: 1 }, 1 - deck)];
    if (place === 0) {
      const { rest, swing } = owed(0);
      if (swing === undefined) return [card({ ...lifted(pose(rest, deck), dir > 0 ? 1 - spr(u, 0, TURN) : 0, deck), z: 0.4 })];
      const inFront = card(fromBack(-(1 - spr(swing, 0, TURN)), swing, deck));
      // (For a frame after the press it is still seen at the back as well, on the last of its way under its neighbour.)
      return u < 1 ? [inFront, card(drawnIn(u, deck, behind(N - 1, done.slice(0, -1))), undefined, `${kind} leaves`)] : [inFront];
    }
    if (gather !== null && place === N - 1) return [card(drawnIn(gather, deck, behind(place)))];
    const q = behind(place);
    return [card(place === 1 && rise > 0 ? lifted(q, rise, deck) : q)];
  });
}
const nearest = (cards: ReturnType<typeof fanCards>) => cards.reduce((a, b) => (b.pose.z > a.pose.z ? b : a));
const fan = (t: number, deck: number, front: number) => {
  const cards = fanCards(t, deck, front);
  const top = nearest(cards);
  return cards.map(({ key, kind, pose, seat }) => {
    const { z, ...rest } = pose;
    return <Card key={key} kind={kind} z={front + z} {...rest} seat={seat} seam={pose === top.pose ? clamp(3 * deck) * home(pose) : 0} />;
  });
};
