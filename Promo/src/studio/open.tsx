import React from "react";
import { FONT } from "../theme";
import { clamp, type Rect } from "../lib/motion";
import { STRIP } from "../lib/layout";
import { TabBar, tabBarTabCenter } from "../stage/StackBars";
import { LightMark } from "./mark";
import type { Kind } from "../stage/apps";
import { LEFT, RIGHT, WL, WR, ZL, ZR } from "./desk";
import { CAPTION_SIZE, captionMotion, cutAt, depth, go, INK, IO, Layer, OUT, Slot, Win } from "./kit";
import { CAPTION_LINE, CAPTIONS, easeInOut, IMMERSE, TITLE_LAND } from "./camera";
import { BEAT, bar, bb, beat } from "./timeline";

/**
 * A window opening (shared: any scene can use it): it comes from the bottom centre of the screen,
 * where the Dock is, `toward` of the way from its place, growing from `scale` to full size on OUT
 * (it leaves fast and settles, like macOS's own open), over `dur` T. Desk points.
 *
 * Opaque from its first visible frame (a 2.6-frame fade showed text
 * double-exposed over the window below). It appears at the frame boundary nearest `at` (`cutAt`), so
 * every motion-blur sample of its first frame already holds it whole: no frame blends "there" and
 * "not there". `fade` is kept for the sound pass and is 0: no opacity ramp at all.
 */
export const OPEN = { dur: 12, fade: 0, scale: 0.8, toward: 0.35, dock: { x: 720, y: 900 } };
export function windowOpen(t: number, at: number, rect: Rect, dock = OPEN.dock): { rect: Rect; scale: number; opacity: number } {
  if (t >= at + OPEN.dur) return { rect, scale: 1, opacity: 1 };
  const p = OUT((t - at) / OPEN.dur);
  const k = OPEN.toward * (1 - p);
  const cx = rect.x + rect.w / 2;
  const cy = rect.y + rect.h / 2;
  return { rect: { ...rect, x: rect.x + (dock.x - cx) * k, y: rect.y + (dock.y - cy) * k }, scale: OPEN.scale + (1 - OPEN.scale) * p, opacity: t >= cutAt(at) ? 1 : 0 };
}

// 0:00–0:07 — the pile, the swap and the title (bars 1–4).
// The film opens on the MacBook's screen, its bezel framing the picture: one window, then eight more
// open on the beats (each from the bottom centre of the screen, where the Dock is, opaque after its
// first frame: `windowOpen`) while the camera pulls out to the MacBook from the stop hit (2:1)
// and the question comes in above it. The camera pushes in from 2:4 and the pile launches with it,
// a window at a time, farthest first: each flies on the film's curve from rest, fastest around the
// 808's push (2:4.5), and they all land on the drop (3:1) as two stacks, with the camera and the
// title: fully opaque, straight paths, each window only translated and scaled uniformly (its content
// laid out once); the two front windows on top (the buried one is raised as it launches), the tab
// bars growing out of them as they land. The camera then goes in onto the tab bars and every window,
// now a tab, lights up in turn (bar 4); on bar 5 the camera comes back out for Stack.

/**
 * The two front windows (the PDF and Mail) are opened with the shape of the stack frame they will
 * fill (WL, WR) and their content laid out at that frame's size, drawn smaller (`FRONT_SCALE`): so
 * their flight is a uniform scale and a translation, and they arrive as the very window the stack
 * shows, with nothing re-laid out. The others keep their own shapes and are tucked away uniformly
 * scaled to fit inside the stack's frame, under its front window.
 */
const FRONT_SCALE = { pdf: 0.9, mail: 0.75 };
export const PILE: { kind: Kind; rect: Rect; at: number }[] = [
  { kind: "pdf", rect: { x: 440, y: 108, w: Math.round(WL.w * FRONT_SCALE.pdf), h: Math.round(WL.h * FRONT_SCALE.pdf) }, at: -100 },
  // Several hang off the display's edges, as real windows do.
  { kind: "terminal", rect: { x: -80, y: 140, w: 640, h: 420 }, at: beat(0.75) },
  { kind: "browser", rect: { x: 650, y: 50, w: 860, h: 540 }, at: beat(1.5) },
  { kind: "chat", rect: { x: 1020, y: 390, w: 420, h: 560 }, at: beat(2.25) },
  { kind: "sheet", rect: { x: 220, y: 480, w: 640, h: 480 }, at: beat(2.75) },
  { kind: "gallery", rect: { x: -60, y: 510, w: 520, h: 430 }, at: beat(3.25) },
  { kind: "notes", rect: { x: 700, y: 176, w: 480, h: 500 }, at: beat(3.75) },
  { kind: "code", rect: { x: 290, y: 66, w: 560, h: 440 }, at: beat(4.25) },
  { kind: "mail", rect: { x: 480, y: 236, w: Math.round(WR.w * FRONT_SCALE.mail), h: Math.round(WR.h * FRONT_SCALE.mail) }, at: beat(4.75) },
];
const N = PILE.length;

/**
 * The swap. As the camera's push starts (2:4, `at`) the buried window, the one the question asked
 * about, is raised to the front of the pile, and the windows start to fly in FLIGHT order, `stagger`
 * T apart, the farthest travel first, the two front windows last and on top. Each flight runs on the
 * film's curve from rest to rest; the seven that become tabs behind the fronts land `matesEarly` T
 * before the drop, the two fronts on the drop itself (3:1, `land`), as the camera and the title do.
 * The flights' speed peaks fall round the 808's push (2:4.5, `peak`). `lands[i]`: when PILE[i] comes
 * to rest; `starts[i]`: when it leaves.
 */
const FRONT_L = PILE.findIndex((w) => w.kind === LEFT[0]);
const FRONT_R = PILE.findIndex((w) => w.kind === RIGHT[0]);
/** The order the windows leave in (indices into PILE). */
const FLIGHT: number[] = [...(["terminal", "browser", "gallery", "chat", "sheet", "code", "notes"] as Kind[]).map((k) => PILE.findIndex((w) => w.kind === k)), FRONT_R, FRONT_L];
const STAGGER = 0.45;
const MATES_EARLY = 0.75;
export const SWAP = {
  /** The launch: the first window leaves as the camera's push starts (2:4). */
  at: bb(2, 4),
  /** The 808's push (2:4.5): the flights are fastest round it. */
  peak: bb(2, 4.5),
  /** The first window's flight, T. */
  dur: TITLE_LAND - MATES_EARLY - bb(2, 4),
  stagger: STAGGER,
  /** The drop: the two front windows land (and the camera, and the title). */
  land: TITLE_LAND,
  matesEarly: MATES_EARLY,
  lands: PILE.map((_, i) => (i === FRONT_L || i === FRONT_R ? TITLE_LAND : TITLE_LAND - MATES_EARLY)),
  starts: PILE.map((_, i) => bb(2, 4) + FLIGHT.indexOf(i) * STAGGER),
};
const startOf = (i: number) => SWAP.starts[i];
const landOf = (i: number) => SWAP.lands[i];
/** Where window i is on its way to its stack, 0..1: the film's curve, from rest to rest. */
const flight = (i: number, t: number) => IO((t - startOf(i)) / (landOf(i) - startOf(i)));
/** A stack's tab bar grows out of its front window's top edge over these T round the landing, as the corners square. */
const BAR_IN = { before: 3, dur: 9 };
const barIn = (t: number, land: number) => easeInOut((t - (land - BAR_IN.before)) / BAR_IN.dur);
/** The stack each window of the pile belongs to, and its front window. */
const homeOf = (k: Kind) => (LEFT.includes(k) ? FRONT_L : FRONT_R);
/** When a window that joins a stack is hidden: it and its front window have both landed. */
const hiddenAt = (i: number) => Math.max(landOf(i), landOf(homeOf(PILE[i].kind)));
/** When the swap is over: every window landed (the others hidden) and both tab bars in. */
export const SWAP_END = Math.max(...PILE.map((w, i) => (i === FRONT_L || i === FRONT_R ? landOf(i) - BAR_IN.before + BAR_IN.dur : hiddenAt(i))));

const home = (k: Kind): { rect: Rect; front: number } => ({ rect: LEFT.includes(k) ? WL : WR, front: homeOf(k) });

/**
 * Window i's place in flight: its pile rect translated and scaled uniformly (aspect kept) to its
 * place in the stack: the front windows to the stack's frame itself (they have its shape), the others
 * to the largest rect of their own shape inside it, top-left on it, so the front window covers them.
 */
function flightRect(i: number, t: number): Rect {
  const w = PILE[i];
  const target = home(w.kind).rect;
  const s = Math.min(target.w / w.rect.w, target.h / w.rect.h);
  const to = { x: target.x, y: target.y, w: w.rect.w * s, h: w.rect.h * s };
  const k = flight(i, t);
  const scale = 1 + (s - 1) * k;
  return { x: w.rect.x + (to.x - w.rect.x) * k, y: w.rect.y + (to.y - w.rect.y) * k, w: w.rect.w * scale, h: w.rect.h * scale };
}
/** The size each pile window's content is laid out at, once, for the whole opening. */
const layoutOf = (i: number) => (i === FRONT_L ? { w: WL.w, h: WL.h } : i === FRONT_R ? { w: WR.w, h: WR.h } : { w: PILE[i].rect.w, h: PILE[i].rect.h });

/**
 * Stacking order. In the pile, the order the windows came in. From the drop, both front windows are
 * above all the others: the right one already is (it is the top of the pile); the left one, the
 * buried window the question asked about, is raised on the drop, as the flight begins.
 */
const orderOf = (i: number, t: number) => (i === FRONT_L && t >= SWAP.at ? N : i === FRONT_R ? N + 1 : i);

/**
 * The pile building up, then its windows travelling to their stacks (until SWAP_END). The two
 * windows that end up in front of their stacks live in the "L" and "R" layers, the same elements the
 * tidy desk and every later chapter use (kit.tsx, `Slot`).
 */
export function pileScene(t: number): React.ReactElement[] {
  // The newest window takes the focus on the frame boundary where it appears (windowOpen, `cutAt`).
  const top = PILE.filter((x) => t >= cutAt(x.at)).length - 1;
  return PILE.map((w, i) => {
    // A window opening: from the Dock, opaque after its first frames (`windowOpen`).
    const opened = windowOpen(t, w.at, w.rect);
    const h = home(w.kind);
    const isFront = i === h.front;
    const rect = t < SWAP.at ? opened.rect : flightRect(i, t);
    const layer = i === FRONT_L ? "L" : i === FRONT_R ? "R" : `pile-${w.kind}`;
    // The front window's tab bar, and every window of its stack squares its top corners with it, so
    // a window that has tucked in under the front one has exactly its shape.
    const bars = barIn(t, landOf(h.front));
    // Focus stays where the pile left it: the top window (the right stack's front one) is the key
    // window, so no shadow or title bar changes on the way.
    const focused = i === top;
    // A window that joins a stack is covered once both it and the front window have landed. Its
    // shadow fades over the last stretch before that (under the front window it would darken the
    // front window's own), and it is let go once it is hidden.
    const hidden = hiddenAt(i);
    const shadow = isFront ? 1 : 1 - go(t, hidden - 8, 8);
    let win: React.ReactNode = null;
    if (t >= w.at - 1 && (isFront || t < hidden)) {
      win = <Win kind={w.kind} rect={rect} z={10} focused={focused} opacity={opened.opacity} scale={opened.scale} square={bars} shadow={shadow} layout={layoutOf(i)} fit="scale" />;
    }
    return (
      <Layer key={layer} z={depth(orderOf(i, t) + 1)}>
        {win && (
          <Slot key={`win-${w.kind}`} z={10}>
            {win}
          </Slot>
        )}
        {isFront && bars > 0 && (
          <Slot key={i === FRONT_L ? "bar-LEFT" : "bar-RIGHT"} z={12} style={{ scale: `1 ${bars}`, transformOrigin: `0px ${ZL.y + STRIP}px` }}>
            <TabBar zone={i === FRONT_L ? ZL : ZR} tabs={i === FRONT_L ? LEFT : RIGHT} selected={0} z={12} opacity={clamp(bars * 2.5)} />
          </Slot>
        )}
      </Layer>
    );
  });
}

/** When the tabs start lighting up, one per sixteenth note: the downbeat of bar 4, with the camera in on the tab bars. */
export const COUNT_AT = bar(4);
const TABS = [...LEFT.map((_, i) => tabBarTabCenter(ZL, LEFT.length, i)), ...RIGHT.map((_, i) => tabBarTabCenter(ZR, RIGHT.length, i))];
/**
 * Each tab's light: on at `at[i]` (one per sixteenth, left stack first; in one step, on the frame
 * boundary nearest it, `on` = 0 T of fade), all off together from `off` over `fade` T, as the camera
 * pulls back out.
 */
export const TAB_LIGHTS = { at: TABS.map((_, i) => COUNT_AT + (i * BEAT) / 4), on: 0, off: IMMERSE.tabs.out.from, fade: 9 };
/** The tidy desk after the swap: both stacks under their tab bars, then the count. */
export function tidyScene(t: number): React.ReactElement[] {
  return [
    <Layer key="L" z={depth(1)}>
      <Slot key="win-pdf" z={10}>
        <Win kind={LEFT[0]} rect={WL} z={10} focused={false} square={1} />
      </Slot>
      <Slot key="bar-LEFT" z={12} style={{ scale: "1 1", transformOrigin: `0px ${ZL.y + STRIP}px` }}>
        <TabBar zone={ZL} tabs={LEFT} selected={0} z={12} />
      </Slot>
    </Layer>,
    <Layer key="R" z={depth(2)}>
      <Slot key="win-mail" z={10}>
        <Win kind={RIGHT[0]} rect={WR} z={10} focused square={1} />
      </Slot>
      <Slot key="bar-RIGHT" z={12} style={{ scale: "1 1", transformOrigin: `0px ${ZL.y + STRIP}px` }}>
        <TabBar zone={ZR} tabs={RIGHT} selected={0} z={12} />
      </Slot>
    </Layer>,
    <Layer key="glow" z={depth(3)}>
      {/* Every window of the pile is now a tab: each one lights up in turn and stays lit, so the
          two bars fill with light, nine tabs; all let go together as the camera pulls back out.
          A flat accent fill and a 2 pt ring, no glow; nothing overshoots. */}
      {TABS.map((tab, i) => {
        // On in one step, on a frame boundary (the motion table's "answer"): a fast fade-in curved
        // enough to read as a one-frame pop.
        const on = t >= cutAt(TAB_LIGHTS.at[i]) ? 1 : 0;
        const light = on * (1 - go(t, TAB_LIGHTS.off, TAB_LIGHTS.fade));
        if (light <= 0) return null;
        return (
          <div
            key={i}
            style={{
              position: "absolute",
              left: tab.x - tab.w / 2 + 3,
              top: tab.y - 13,
              width: tab.w - 6,
              height: 26,
              zIndex: 20,
              borderRadius: 8,
              opacity: light,
              background: "rgba(61,112,214,0.24)",
              boxShadow: "inset 0 0 0 2px rgba(61,112,214,0.95)",
            }}
          />
        );
      })}
    </Layer>,
  ];
}

// ---------------------------------------------------------------- the title

const QUESTION = CAPTIONS.find((c) => c.id === "question")!;
const TITLE_CUE = CAPTIONS.find((c) => c.id === "title")!;
/** When the question starts to come in (for the sound pass). */
export const Q_AT = QUESTION.in.at;
/**
 * The title's times (T): `in` is when it LANDS, complete, mark included (the drop, 3:1; it rises in
 * over the frames before), `out` when it starts to leave.
 */
export const TITLE = { in: TITLE_LAND, out: TITLE_CUE.out.at };

/**
 * The title sits on the caption line at the captions' size (it has to fit above the lid in the demo
 * framing, where it lands), a little heavier.
 */
const TITLE_SIZE = CAPTION_SIZE;
const TITLE_Y = CAPTION_LINE.y;

/**
 * "This is [mark] Multisway." above the MacBook from the drop until bar 5: it rises in as the
 * question leaves and lands on the drop, whole (the mark is drawn complete from its first frame), and
 * gives way to Stack in place, like every caption (kit.tsx, `captionMotion`). Dark type, no glow.
 */
export const OpeningLines: React.FC<{ t: number }> = ({ t }) => {
  const m = captionMotion(t, TITLE_CUE);
  if (!m) return null;
  const size = TITLE_SIZE;
  return (
    <div
      style={{
        position: "absolute",
        left: 960,
        top: TITLE_Y,
        translate: `calc(-50% + ${m.dx}px) calc(-50% + ${m.dy}px)`,
        opacity: m.opacity,
        display: "flex",
        alignItems: "center",
        gap: size * 0.25,
        fontFamily: FONT,
        fontVariationSettings: '"opsz" 32',
        letterSpacing: "-0.03em",
        lineHeight: 1.12,
        color: INK,
        whiteSpace: "pre",
        fontSize: size,
        fontWeight: 680,
      }}
    >
      <span>This</span>
      <span>is</span>
      <span style={{ display: "inline-flex", alignItems: "center", gap: size * 0.2 }}>
        <span style={{ display: "inline-block", translate: `0 ${size * 0.02}px` }}>
          <LightMark size={size * 0.76} id="title" />
        </span>
        <span>Multisway.</span>
      </span>
    </div>
  );
};

/** The caption size, re-exported for the box checks. */
export const OPEN_SIZES = { question: CAPTION_SIZE, title: TITLE_SIZE, titleY: TITLE_Y };

/** For the sound pass (read-only): window i's progress on its flight to its stack, 0..1 (cues.ts: the drop's landing). */
export { flight as pileFlight };
