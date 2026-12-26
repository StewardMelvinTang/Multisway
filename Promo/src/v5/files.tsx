import React from "react";
import { clamp, ease, glide2, lerp, press, S, spr, tween, type K2, type Rect } from "../lib/motion";
import { stackFrame } from "../lib/layout";
import { APPS } from "../stage/apps";
import { tabBarTabCenter } from "../stage/StackBars";
import { ANSWER_PIECES, ASSISTANT_REST, AssistantContext, fieldRect, slotRect, type AssistantState } from "../explore/real/apps/assistant";
import { barTabs, StackBar } from "./bars";
import { BrowserWin, CHAT_LINES, ChatWin, onFrame, STEADY, Win } from "./win";
import { bezier, type ViewKey } from "./camera";
import { carried, pointerPath, Ptr, type ChapterItem, type HintItem } from "./kit";
import { depth, Layer, type View } from "./Stage3D";
import { RL, RU, SEAM1, UPPER, UPPER_FRONT, zl } from "./shape";
import { LEFT2 } from "./switch";
import { DARK_K, frameLayout, kick, MK, Mouse, MOUSE_R2, MOVE_END, movePointer, moveRect, settling, TERMINAL_BODY } from "./move";
import { FolderHand, photoRect } from "./folder";
import { HERO, Photo, RATIO } from "./photo";
import { FRAME } from "./time";
import { bar, BEAT, more, T } from "./timeline";

// Files (film 32:4.5 to 35:1, with the two bars that were added after 34). A file is dragged out of a folder and into a message, through a stack: what the app's guide says about
// dragging files. The tab under the pointer is marked, after about half a second its window comes to the front without a click, and
// the file is dropped in the window itself.
//
// The screen stays as Move leaves it, so that nothing changes without a reason: the tab bars stay tab bars, and
// the window that was carried and resized is itself the folder the file comes from. The hand lets go of its corner on the push, goes up
// to a photograph in one stroke and takes it (33:3), carries it to the upper right stack and waits on the Assistant's tab (34:1); the
// Assistant comes to the front (34:2); the photograph falls into its message field on the hit out of the drop-out (34:3.5), and after a
// breath a line is typed under it. The pointer goes to the send button and clicks it (X1:3.5; X1 and X2 are the added bars): the photograph and
// the line fly up into the conversation, the Assistant thinks for a moment and begins its answer (X2:2), the one the second display shows later. Touch
// goes on from there. (The two bars give the line, the click and the answer time to be read before the next chapter.)

/** Files takes the screen over from Move 5 T before the push into bar 33 (`T.files`), while the last pull is still arriving there. */
export const FILES_FROM = MOVE_END;
/** Key times (film T). */
export const FK = {
  /** The photograph is taken. */
  grab: bar(33, 3),
  /** The pointer rests on the Assistant's tab, which is marked. */
  tab: bar(34, 1),
  /** About half a second later the Assistant's window comes to the front. */
  front: bar(34, 2),
  /** The photograph is in the field (the button is let go a moment earlier, `RELEASE`: it falls into its place). */
  drop: bar(34, 3.5),
  /** The first and the last letter of the line under it: a moment after the photograph, and no faster than one can read. */
  type: bar(34, 3.5) + 7.5,
  typed: bar(34, 3.5) + 26,
  /** The send button comes on. */
  send: more(1, 1.5) + 0.5,
  /** It is clicked, on the bass stroke X1:3.5. */
  click: more(1, 3.5),
  /** The message leaves the field, and is in its place in the conversation (X1:4.5). */
  fly: more(1, 3.5) + 1.8,
  flown: more(1, 4.5),
  /** The answer: its first word (X2:2), then the day and its stops, an eighth apart. */
  answer: more(2, 2),
  // Three times of an earlier version of the scene that only the sound list still asks for (cues.ts). Nothing happens on them any more.
  style: T.files - 3,
  open: T.files,
  rise: bar(33, 2),
};
/** Files ends where Touch starts. */
export const FILES_END = bar(35);
/** The button comes up, and the photograph falls for this long. */
const RELEASE = FK.drop - 3.5;

// ---------------------------------------------------------------- the Assistant

export const ASSISTANT_AT = UPPER.indexOf("assistant");
/** The upper right stack's window under its tab bar. */
const UNDER_BAR = stackFrame(RU, true);
const LINE = "Plan a weekend here";
/** When the scene stops drawing the photograph and the Assistant's window has it: field and picture are at rest. */
const HANDED = FK.drop + 12;
const arrivalAt = (t: number) => (t < RELEASE - 0.5 ? 0 : spr(t, RELEASE - 0.5, { w: 26, z: 0.84 }));
const seatAt = (t: number) => (t < FK.drop ? 0 : 1 - tween(t, FK.drop, FK.drop + 9));

/** The message's flight: there for the first time on `FK.flown`, and hardly past its place. */
const FLY = { w: 13.2, z: 0.85 };
export const flownAt = (t: number) => (t > FK.fly + 45 ? 1 : spr(t, FK.fly, FLY));
/** When each piece of the answer comes: the first line's words quickly one after the other, then the day and its stops on eighths of the song. */
const TOLD = [...Array.from({ length: ANSWER_PIECES.words }, (_, i) => FK.answer + 1.7 * i), ...Array.from({ length: 1 + ANSWER_PIECES.stops }, (_, i) => FK.answer + BEAT * (1 + i / 2))];
/** For the sound list: when the answer's first line and its day come. */
export const ANSWERS = [TOLD[0], TOLD[ANSWER_PIECES.day], TOLD[ANSWER_PIECES.day + 1]];

/** What the Assistant's window shows (Touch asks for it too, until another app is tapped). */
export function assistantAt(t: number): AssistantState {
  // Letters and the caret change between frames, never inside one frame's motion blur.
  const q = Math.round(t / FRAME) * FRAME;
  const typed = clamp((q - FK.type) / (FK.typed - FK.type));
  const n = q < FK.type ? 0 : 1 + Math.floor((LINE.length - 1) * typed + 1e-6);
  return {
    ...ASSISTANT_REST,
    target: tween(t, RELEASE - 8, RELEASE - 3) * (1 - tween(t, FK.drop + 1, FK.drop + 10)),
    arrival: arrivalAt(t),
    own: t >= HANDED,
    seat: seatAt(t),
    text: LINE.slice(0, n),
    // It blinks, on for half a second and off for half a second, but not while it writes.
    caret: q >= FK.drop && q < FK.click && (q < FK.typed || Math.floor((q - FK.typed) / 16) % 2 === 0),
    send: t < FK.send ? 0 : spr(t, FK.send, S.pop),
    pressed: clamp(BUTTON.press(t)) * Number(t > FK.click - 3),
    sent: flownAt(t),
    think: tween(t, FK.flown + 1, FK.flown + 7) * (1 - tween(t, FK.answer - 6, FK.answer - 0.5)),
    clock: t - FK.flown,
    told: TOLD.map((at) => tween(t, at, at + 6, (x) => 1 - (1 - x) ** 3)),
  };
}
/** The Assistant's window in the upper right stack. */
export const AssistantWin: React.FC<{ t: number; rect: Rect; z: number; square: number; focused?: boolean; cast?: string }> = ({ t, rect, z, square, focused = true, cast }) => (
  <AssistantContext.Provider value={assistantAt(t)}>
    <Win kind="assistant" rect={rect} z={z} square={square} anchor="bottom" focused={focused} cast={cast} />
  </AssistantContext.Provider>
);

/** A window's shadow between lying behind (0) and having the focus (1), as `Win` draws the two: it deepens after the window has come forward. */
const shadeOf = (k: number) =>
  `0 0 0 0.5px rgba(0,0,0,${lerp(0.18, 0.22, k)}), 0 ${lerp(8, 16, k)}px ${lerp(24, 44, k)}px rgba(0,0,0,${lerp(0.12, 0.2, k)}), 0 4px 12px rgba(0,0,0,${0.1 * k})`;

// ---------------------------------------------------------------- the pointer and the photograph in its hand

/** The photograph in the folder, as Move leaves that window (desk points). */
const FOLDER = moveRect(T.files);
const LYING = (() => {
  const r = photoRect(Math.round(FOLDER.w))[HERO];
  return { x: FOLDER.x + r.x, y: FOLDER.y + r.y, w: r.w, h: r.h };
})();
/** Its width in the hand, and where its middle hangs from the pointer's tip: under it, so that the tab the pointer is on can be read. */
const HELD = 128;
const HANG = { x: -24, y: HELD / RATIO / 2 + 7 };
/** Where it is taken: in the sky beside the lighthouse. */
const GRIP = { x: LYING.x + LYING.w * 0.69, y: LYING.y + 44 };
/** On the Assistant's tab, right of its name, low. */
const TAB = tabBarTabCenter(RU, UPPER.length, ASSISTANT_AT);
const ON_TAB = { x: TAB.x + 42, y: TAB.y + 8 };
/** Over the message field, a little above and beside the place the photograph falls into. */
const SLOT = slotRect(UNDER_BAR.w, UNDER_BAR.h);
const OVER_FIELD = { x: UNDER_BAR.x + SLOT.x + SLOT.w / 2 + 30 - HANG.x, y: UNDER_BAR.y + SLOT.y + SLOT.h / 2 - 8 - HANG.y };

const start = movePointer(T.files);
/** The button: Move's last press ends on the push. */
const BUTTON = pointerPath([[FILES_FROM, 0, 0], [FILES_END, 0, 0]], [[MK.r2, MK.r2up], [FK.grab, RELEASE], [FK.click - 2, FK.click + 1.5]]);
type Pt = { x: number; y: number };
/** One stroke of a hand from `a` to `b`: it gathers speed once and slows down once, and bows to its right by `bow` points on the way. */
const stroke = (t: number, from: number, to: number, a: Pt, b: Pt, bow: number, way: (u: number) => number): Pt => {
  const e = way(clamp((t - from) / (to - from)));
  const d = Math.hypot(b.x - a.x, b.y - a.y), side = Math.sin(Math.PI * e) * bow;
  return { x: lerp(a.x, b.x, e) - ((b.y - a.y) / d) * side, y: lerp(a.y, b.y, e) + ((b.x - a.x) / d) * side };
};
const REACH = bezier(0.36, 0, 0.3, 1);
const CARRY = bezier(0.4, 0, 0.34, 1);
/** The send button in the field as it stands with the photograph and the line in it. */
const FULL_FIELD = fieldRect(UNDER_BAR.w, UNDER_BAR.h, 1);
const SEND = { x: UNDER_BAR.x + FULL_FIELD.x + FULL_FIELD.w - 29 + 2, y: UNDER_BAR.y + FULL_FIELD.y + FULL_FIELD.h - 29 + 4 };
/** After the tab: down over the field, a little aside with an empty hand while the line is typed, to the send button, and out of the way. */
const PATH: K2[] = [
  [FK.front + 2, ON_TAB.x, ON_TAB.y, true],
  [RELEASE - 3, OVER_FIELD.x, OVER_FIELD.y, true],
  [RELEASE + 0.5, OVER_FIELD.x, OVER_FIELD.y, true],
  [FK.drop + 14, OVER_FIELD.x + 118, OVER_FIELD.y + 46, true],
  [FK.click - 21, OVER_FIELD.x + 118, OVER_FIELD.y + 46, true],
  [FK.click - 5, SEND.x, SEND.y, true],
  [FK.click + 5, SEND.x, SEND.y, true],
  [FK.click + 28, SEND.x + 34, SEND.y + 150, true],
];
/** The pointer (desk points): the end of Move's last pull; up to the photograph; with it over the divider to the tab, there just as that is marked. */
export const filesPointer = (t: number): Pt =>
  t <= T.files ? movePointer(t) : t < FK.grab ? stroke(t, T.files, FK.grab - 3, start, GRIP, 40, REACH) : t < FK.front ? stroke(t, FK.grab + 1, FK.tab + 1, GRIP, ON_TAB, 26, CARRY) : glide2(t, PATH);

const swing = carried(filesPointer, FK.grab, RELEASE, { w: 1.7, z: 0.6, tilt: 0.2, maxTilt: 9 });

/** The photograph once it is taken: its middle (desk points), its width, how it is turned and how far it is lifted. */
function heldPhoto(t: number) {
  const at = (u: number) => {
    const s = swing(u);
    const k = clamp(spr(u, FK.grab + 1.5, S.ui), 0, 1.1);
    const a = (s.tilt * Math.PI) / 180;
    // From where it lay it comes to hang from the pointer, and swings about its tip.
    const hang = { x: HANG.x * Math.cos(a) - HANG.y * Math.sin(a), y: HANG.x * Math.sin(a) + HANG.y * Math.cos(a) };
    const from = { x: LYING.x + LYING.w / 2, y: LYING.y + LYING.h / 2 };
    return { x: s.dx + lerp(from.x, GRIP.x + hang.x, k), y: s.dy + lerp(from.y, GRIP.y + hang.y, k), turn: s.tilt * clamp(k), w: lerp(LYING.w, HELD, k), lift: clamp(k), down: 0 };
  };
  if (t <= RELEASE) return at(t);
  // It falls faster and faster and is in its place on the hit; that place still moves a little as the field grows round it.
  const q = clamp((t - RELEASE) / (FK.drop - RELEASE)) ** 1.8;
  const a = at(RELEASE);
  const slot = slotRect(UNDER_BAR.w, UNDER_BAR.h, arrivalAt(t));
  const seat = seatAt(t);
  const w = slot.w * (1 + 0.04 * (t < FK.drop ? 1 : seat));
  return {
    x: lerp(a.x, UNDER_BAR.x + slot.x + slot.w / 2, q),
    y: lerp(a.y, UNDER_BAR.y + slot.y + slot.h / 2, q),
    turn: lerp(a.turn, 0, q),
    w: lerp(a.w, w, q),
    lift: t < FK.drop ? lerp(a.lift, 0.7, q) : 0.7 * seat,
    down: q,
  };
}

// ---------------------------------------------------------------- the menu bar, caption, camera

export const filesApp = (t: number) => (t < onFrame(FK.front) ? "Finder" : APPS.assistant.app);
export const FILES_CAPTION: ChapterItem[] = [{ at: T.files + 2, out: FILES_END - 4, word: "Drag files", rest: "into any stack" }];
export const FILES_HINTS: HintItem[] = [];

/** Drawn back from the window's corner and turned to the folder: the whole laptop in the frame. */
const SOURCE: Partial<View> = { x: 700, y: 440, zoom: 0.9, rx: 2.5, ry: 4.5, z: 0, sx: 960, sy: 612 };
/** Turned the other way, to the message, and a little closer: the folder is still in the frame. */
const TARGET: Partial<View> = { x: 780, y: 390, zoom: 1.02, rx: 2, ry: -3, z: 0, sx: 960, sy: 616 };
/** Slowly closer while the message is written and sent: the conversation is what one reads until Touch. */
const TALK: Partial<View> = { x: 800, y: 352, zoom: 1.1, rx: 2, ry: -3, z: 0, sx: 960, sy: 646 };
/** The first move is at its fastest just after the push; it takes its time to settle. */
const TO_SOURCE = bezier(0.38, 0, 0.18, 1);
/** The camera sets out as the window's corner is let go, is on the folder before anything is touched, and turns over with the photograph in one long move. */
export const FILES_VIEW: ViewKey[] = [
  [bar(33, 2) + 1, SOURCE, TO_SOURCE],
  [FK.grab - 1, SOURCE],
  [FK.front, TARGET],
  [FK.drop + 2, TARGET],
  [FK.flown + 6, TALK, ease.inOutCubic],
];

// ---------------------------------------------------------------- the screen

/** The Assistant's tab as the bar marks one: a capsule in its cell. */
const TAB_BOX: Rect = { x: TAB.x - TAB.w / 2 + 2, y: TAB.y - 12, w: TAB.w - 4, h: 24 };
/**
 * The tab the photograph waits on: the app's ring in the accent, 2 pt, which jumps up as the pointer arrives, and a halo round it
 * that fills until the window comes forward. `show`: 0 to 1.
 */
const Marked: React.FC<{ t: number; show: number }> = ({ t, show }) => {
  if (show <= 0.002) return null;
  const d = 2.4 * kick(t, FK.tab, { w: 16, z: 0.5 });
  const halo = tween(t, FK.tab, FK.front, (x) => x);
  const accent = (a: number) => `color-mix(in srgb, var(--ms-accent, #0088FF) ${a}%, transparent)`;
  return <div style={{ position: "absolute", left: TAB_BOX.x - d, top: TAB_BOX.y - d, width: TAB_BOX.w + 2 * d, height: TAB_BOX.h + 2 * d, borderRadius: 12 + d, zIndex: 16, opacity: show, background: accent(14), boxShadow: `inset 0 0 0 2px var(--ms-accent, #0088FF), 0 0 0 ${3.5 * halo}px ${accent(30)}` }} />;
};
/** One pale ring in the Assistant's plum that runs outwards from its field as the photograph lands in it. */
const Landed: React.FC<{ t: number }> = ({ t }) => {
  const u = (t - FK.drop) / 18;
  if (u <= 0 || u >= 1) return null;
  const f = fieldRect(UNDER_BAR.w, UNDER_BAR.h, arrivalAt(t));
  const p = 1 - (1 - u) ** 3, d = 1 + 13 * p;
  return <div style={{ position: "absolute", left: UNDER_BAR.x + f.x - d, top: UNDER_BAR.y + f.y - d, width: f.w + 2 * d, height: f.h + 2 * d, borderRadius: f.r + d, boxShadow: `inset 0 0 0 ${3 - 1.8 * p}px rgb(116,40,90)`, opacity: 0.5 * clamp(u * 12) * (1 - tween(u, 0.2, 0.9)) }} />;
};

const LEFT_ZONE = zl(SEAM1);

export const filesUnder = (t: number, zoom: number) => {
  const front = t >= onFrame(FK.front);
  const settled = tween(t, FK.front, FK.front + 11);
  const p = filesPointer(t);
  const sized = settling(t, moveRect(t));
  const marked = tween(t, FK.tab - 0.5, FK.tab + 2.5) * (1 - tween(t, FK.front + 1, FK.front + 5));
  const photo = t >= FK.grab && t < HANDED ? heldPhoto(t) : null;
  // Its place in the folder dims while the photograph still covers it, so that one never sees two of it.
  // The file is copied: once it has landed, its place in the folder is whole again.
  const hand = { chosen: tween(t, FK.grab - 0.5, FK.grab + 1.5) * (1 - tween(t, FK.front, FK.front + 6)), held: tween(t, FK.grab, FK.grab + 2) * (1 - tween(t, FK.drop + 3, FK.drop + 13)) };
  return (
    <>
      <Layer z={depth(1, 0)}>
        <ChatWin rect={stackFrame(LEFT_ZONE, true)} z={10} square={1} anchor="bottom" list={1} lines={CHAT_LINES} />
        <StackBar zone={LEFT_ZONE} tabs={barTabs(LEFT2)} selected={3} style={0} z={12} />
      </Layer>
      <Layer z={depth(2, 0)}>
        {front ? <AssistantWin t={t} rect={UNDER_BAR} z={11} square={1} cast={shadeOf(settled)} /> : <Win kind="terminal" rect={UNDER_BAR} z={10} square={1} anchor="bottom" />}
        <Win kind="sheet" rect={RL} z={14} content={STEADY.sheet} />
      </Layer>
      <Layer z={depth(3, 0)}>
        <StackBar zone={RU} tabs={barTabs(UPPER)} selected={front ? lerp(UPPER_FRONT, ASSISTANT_AT, spr(t, FK.front, S.ui)) : UPPER_FRONT} style={0} fitCount={UPPER.length} z={15} />
        <Marked t={t} show={marked} />
        <Landed t={t} />
      </Layer>
      {/* The folder: the window Move left. */}
      <Layer z={depth(8, 0)}>
        <FolderHand.Provider value={hand}>
          <BrowserWin rect={sized.rect} scale={sized.scale} carry={sized.carry} z={30} focused={!front} dark={{ rect: TERMINAL_BODY, k: lerp(DARK_K, 1, settled) }} layout={frameLayout(t)} />
        </FolderHand.Provider>
      </Layer>
      {photo && (
        // (It comes down to the window's own height above the screen, or it would shift by half a pixel as the window takes it over.)
        <Layer z={lerp(depth(9, 0), depth(2, 0) + 0.05, photo.down)}>
          <Photo x={photo.x} y={photo.y} w={photo.w} turn={photo.turn} lift={photo.lift} />
        </Layer>
      )}
      <Layer z={9}>
        {/* Move's little mouse with its right button lit: it fades as the button comes up. */}
        <Mouse x={p.x + MOUSE_R2.x} y={p.y + MOUSE_R2.y} side="right" opacity={press(t, MK.r2, MK.r2up)} size={clamp(1.5 / Math.sqrt(zoom), 1, 1.7)} />
      </Layer>
      <Ptr x={p.x} y={p.y} zoom={zoom} opacity={1 - tween(t, FK.click + 22, FK.click + 34)} clicks={[FK.click]} pressed={BUTTON.press(t)} />
    </>
  );
};
