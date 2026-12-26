import React from "react";
import { FONT } from "../theme";
import { clamp, envelope, tween, type Rect, type SpringCfg } from "../lib/motion";
import { MENU_BAR, zones } from "../lib/layout";
import { TimeOverride } from "../lib/time";
import { APPS, type Kind } from "../stage/apps";
import type { ChapterItem } from "./kit";
import { RealLook, useLook, varsOf } from "../explore/real/look";
import { ASSISTANT_REST, AssistantContext, type AssistantState } from "../explore/real/apps/assistant";
import { StudioMenuBar } from "../studio/menubar";
import { SnapPulse } from "../studio/kit";
import { CAMERA_EASE, type ViewKey } from "./camera";
import { moveOf, moveSpeed, onStage, PlateMove } from "./plates";
import { MacbookInterface, type View } from "./Stage3D";
import { FRAME } from "./time";
import { onHit, shade, TOUCH_LEAVE, TOUCH_REST, touchApp, touchUnder } from "./touch";
import { T } from "./timeline";
import { DESK_GLASS, Wallpaper } from "./wallpaper";
import { onFrame, Win } from "./win";
import { MACBOOK_DESK, screenIn, WORLDS } from "./worlds";
import roomMove from "../../public/studio/room9/move.json";

// Displays (film bars 38 to 41), its headline above the monitor in the same shot, without a screen of type before it. Ported from the
// landing-page cut's reveal (src/launch/shape.tsx `SecondDisplay`): the camera pulls back from the MacBook, the second
// display comes into the frame, and its three windows snap into its own layout (three columns) one after another, each
// on a hit. The three stand for a moment, then the camera leaves for the end card. The laptop keeps the layout
// Touch left on it and nothing happens there: one screen is laid out, the other stays as it is, which is what the headline says.
//
// The two devices: the MacBook stands in front at the left over 21 % of the monitor's width, seen from low and nearly from
// the front, in a tight frame; the end card keeps that overlap and moves the pair left. All of it is the rendered scene: the
// monitor comes in from the right behind the MacBook while the camera pulls back. The frame is wide enough that the
// monitor's upper edge stands about 35 px clear of the headline.
//
// One continuous shot from Touch's last frame to the film's last: a real camera move rendered step by step
// (public/studio/room9, plates.tsx). It starts square to the MacBook's screen, where the stage hands over by a short registered cross-fade; pulls back to
// the desk with the MacBook and the Apple Studio Display; drifts slowly round them while the layout
// lands; and once the last window stands pulls back a little more, sliding the pair to the left for the end card
// (end.tsx). `ROOM` holds its times, `roomAt` its clock.
//
// The Studio Display's interface is at a natural scale: 2048 x 1152 points (its 2560 x 1440 at 1.25,
// one of the display's own scaled settings) drawn on its 1600 x 900 desk.

/**
 * Key times (film T): the pull-back, from the first beat of 38 to its wide shot in 39 (it takes over a camera that is already
 * leaving, `DISPLAYS_VIEW`). All of it is one phrase of the song, bar 39, which goes boom - boom, boom, clap: the zones run up together
 * on the first (39:2), and a window lands on each of the other three (39:3, 39:3.5, 39:4). 1 s from the first light to the last window,
 * quick enough to be one gesture. The song keeps all its bars; the time that is won goes to the end card.
 */
export const DK = {
  pull: TOUCH_LEAVE,
  wide: TOUCH_LEAVE + 91,
  /** The three zones light up in one quick run from left to right, on one hit, on the still empty screen as the camera settles. */
  zones: [onHit(39, 2) - 3, onHit(39, 2), onHit(39, 2) + 3],
  snaps: [onHit(39, 3), onHit(39, 3.5), onHit(39, 4)],
  /** The camera sets out for the end card, a bar and a half after the zones lit: until then the layout stands under its headline. */
  away: T.away,
};

// ---------------------------------------------------------------- the Studio Display's interface

/** The Studio Display: 2560 x 1440 points at 1.25 (2048 x 1152). */
export const STUDIO_UI = { scale: 1.25, w: 2560 / 1.25, h: 1440 / 1.25 };
const STUDIO_DESK = screenIn(WORLDS.B, "studio").desk;
/** Interface points to desk units of the Studio Display's screen. */
const UI_K = STUDIO_DESK.w / STUDIO_UI.w;
const COLS = zones("threeColumns", STUDIO_UI.w, STUDIO_UI.h);
/** (The first one is the Assistant, with its answer to what was sent in Files.) */
const SECOND: Kind[] = ["assistant", "map", "player"];
const ANSWERED: AssistantState = { ...ASSISTANT_REST, answered: true };
/**
 * A window comes down into its column over FALL T, gathering speed, and stops on its accent: that stop is what the eye takes for
 * the hit (on a spring it was all there a tenth of a second early). It starts this much larger and this much higher (shares of
 * its size), and its shadow closes under it after it has touched down. The speed it comes with carries it past its place, and it
 * springs back (`GIVE`): about a fifth of the way it came.
 */
const FALL = 7;
const LIFT = { scale: 0.075, y: 0.02 };
const GIVE: SpringCfg = { w: 19, z: 0.7 };
/** How far a window that lands at `at` is off its place: 1 as it sets out, 0 on `at`, then below 0 and back. */
function offPlace(t: number, at: number): number {
  const s = t - at;
  if (s <= 0) return 1 - clamp(1 + s / FALL) ** 2;
  const w = GIVE.w / 30, wd = w * Math.sqrt(1 - GIVE.z ** 2);
  return s > 24 ? 0 : (-2 / FALL / wd) * Math.exp(-GIVE.z * w * s) * Math.sin(wd * s);
}

/**
 * A zone of the Studio Display, lit: the app's blue edge, wider than on the MacBook, because the whole screen is only half the frame wide.
 * Inside it the bright desktop picture gets lighter under a faint blue: a wash of blue alone turned a warm picture grey.
 */
const LitZone: React.FC<{ rect: Rect; opacity: number }> = ({ rect, opacity }) =>
  opacity <= 0.002 ? null : (
    <div
      style={{
        position: "absolute",
        left: rect.x + 9,
        top: rect.y + 9,
        width: rect.w - 18,
        height: rect.h - 18,
        borderRadius: 22,
        opacity,
        background: "color-mix(in srgb, color-mix(in srgb, var(--ms-accent, #0088FF) 24%, #FFFFFF) 44%, transparent)",
        boxShadow: "inset 0 0 0 7px color-mix(in srgb, var(--ms-accent, #0088FF) 88%, #0033AA), inset 0 0 0 9.5px rgba(255,255,255,0.75)",
      }}
    />
  );

/** The Studio Display's desktop: menu bar and the three windows landing in their columns. */
const StudioDesk: React.FC<{ t: number }> = ({ t }) => {
  const look = useLook();
  // The menu bar names the app of the last window that landed; the one on its way down is already in front.
  const landed = DK.snaps.filter((s) => t >= onFrame(s)).length;
  const falling = DK.snaps.filter((s) => t >= onFrame(s - FALL)).length;
  const app = landed === 0 ? "Finder" : APPS[SECOND[landed - 1]].app;
  return (
    <div style={{ position: "absolute", left: 0, top: 0, width: STUDIO_UI.w, height: STUDIO_UI.h, transformOrigin: "0 0", scale: String(UI_K) }}>
      {look && <StudioMenuBar look={look} app={app} height={MENU_BAR} width={STUDIO_UI.w} notch={0} />}
      {COLS.map((r, i) => (
        // Lit until its window comes down on it, and out as that touches down: it goes a little past its place, and the rim showed above it.
        <LitZone key={`z${i}`} rect={r} opacity={envelope(t, DK.zones[i], DK.snaps[i] - 5, 7, 5)} />
      ))}
      {SECOND.map((k, i) => {
        const q = clamp((t - (DK.snaps[i] - FALL)) / FALL);
        if (q <= 0) return null;
        const r = COLS[i];
        const up = offPlace(t, DK.snaps[i]);
        // Lifted it casts the longer shadow; then it is in front until the next one has landed, and its shadow goes back with it.
        const front = i + 1 < DK.snaps.length ? 1 - tween(t, DK.snaps[i + 1] - 2, DK.snaps[i + 1] + 8) : 1;
        const lifted = 1 - tween(t, DK.snaps[i] - 2, DK.snaps[i] + 7);
        const win = <Win key={k} kind={k} rect={{ ...r, y: r.y - up * LIFT.y * r.h }} z={10 + i} opacity={tween(q, 0.12, 0.95)} scale={1 + LIFT.scale * up} focused={i === falling - 1} cast={shade(front + 1.4 * lifted)} />;
        return k === "assistant" ? <AssistantContext.Provider key={k} value={ANSWERED}>{win}</AssistantContext.Provider> : win;
      })}
      {/* A pale ring runs round each window as it lands. */}
      {COLS.map((r, i) => (
        <SnapPulse key={i} t={t} at={onFrame(DK.snaps[i])} rect={r} />
      ))}
    </div>
  );
};

/** The Studio Display's whole screen: its desktop picture, and the interface over it. */
const StudioScreen: React.FC<{ t: number }> = ({ t }) => {
  const look = useLook();
  return (
    <div style={{ position: "absolute", inset: 0, overflow: "hidden", background: look?.wallpaper ?? "#27324A", fontFamily: FONT, ...(look ? varsOf(look) : {}) }}>
      <Wallpaper screen="studio" />
      {/* (Its windows let its own picture through.) */}
      <RealLook.Provider value={look?.desk ? { ...look, desk: DESK_GLASS.studio } : look}>
        <StudioDesk t={t} />
      </RealLook.Provider>
    </div>
  );
};

// ---------------------------------------------------------------- the camera move

export const MOVE = moveOf("studio/room9", roomMove);
/** The move's key steps: both devices on the desk; the end of the slow drift round them; the end card's framing is the last step. */
const STEP = { wide: 90, drifted: 130, card: MOVE.last };

/** The shot's times (film T). */
export const ROOM = {
  /** The stage hands over to the move's first step, under the camera's slow start: done as the pull itself begins. */
  hand: { from: DK.pull - 10, to: DK.pull - 1 },
  /** The last camera move, to the end card. It is at rest before the card is complete. */
  away: DK.away,
  awayEnd: T.away + 66,
};

/**
 * Travel at an even speed between `from` and `to`, 0 to 1, its speed growing from nothing and dying
 * away over `ramp` T at each end (smoothstep), so it can start and stop under another move unseen.
 */
function cruise(t: number, from: number, to: number, ramp: number): number {
  const u = clamp(t - from, 0, to - from);
  const s = (x: number) => ramp * (x ** 3 - x ** 4 / 2);
  const span = to - from;
  const at = u < ramp ? s(u / ramp) : u > span - ramp ? span - ramp - s((span - u) / ramp) : u - ramp / 2;
  return at / (span - ramp);
}

const pulled = (t: number) => CAMERA_EASE(clamp((t - DK.pull) / (DK.wide - DK.pull)));
/** The drift starts under the pull's settle and ends once the last move has taken over. */
const drifted = (t: number) => cruise(t, DK.wide - 24, ROOM.away + 29, 26);

/** The step at time t. */
export const roomStep = (t: number) =>
  STEP.wide * pulled(t) +
  (STEP.drifted - STEP.wide) * drifted(t) +
  (STEP.card - STEP.drifted) * CAMERA_EASE(clamp((t - ROOM.away) / (ROOM.awayEnd - ROOM.away)));

/** The move at time t: its step, and its placement: onto the stage's screen (Touch's resting view, a little tilted) until the pull carries that out. */
export const roomAt = (t: number, view: View) => {
  const f = roomStep(t);
  return { f, placement: onStage(MOVE, f, view, 1 - pulled(t)) };
};

/** The stage is gone once the move has taken over. */
export const displaysStage = (t: number) => t < ROOM.hand.to;

/**
 * The room, from the hand-over to the film's end. `view` is the stage's camera. Once the camera rests the screens' own clock (a caret,
 * the player's time) stands too: behind the finished card nothing changes.
 */
export const RoomShot: React.FC<{ t: number; view: View }> = ({ t, view }) =>
  t < ROOM.hand.from ? null : (
    <TimeOverride.Provider value={Math.min(t, ROOM.awayEnd)}>
      <RoomPicture t={t} view={view} opacity={tween(t, ROOM.hand.from, ROOM.hand.to)} />
    </TimeOverride.Provider>
  );

const RoomPicture: React.FC<{ t: number; view: View; opacity?: number }> = ({ t, view, opacity = 1 }) => {
  const { f, placement } = roomAt(t, view);
  return (
    <PlateMove
      move={MOVE}
      f={f}
      speed={roomStep(t + FRAME / 2) - roomStep(t - FRAME / 2)}
      placement={placement}
      opacity={opacity}
      screens={{
        // (The monitor first: the MacBook stands in front of it.)
        studio: { desk: STUDIO_DESK, soften: softAt(SOFTEN.studio, f), node: <StudioScreen t={t} /> },
        macbook: {
          desk: MACBOOK_DESK,
          soften: softAt(SOFTEN.macbook, f),
          node: (
            <MacbookInterface app={touchApp(t)} world={WORLDS.B}>
              {touchUnder(t, 0.5)}
            </MacbookInterface>
          ),
        },
      }}
    />
  );
};

/**
 * The interfaces' low-pass (plates.tsx, `PlateScreen`), by step: [from step, blur]. Every change falls
 * where the picture moves by 8 px a frame or more: in the pull, and in the middle of the last move.
 */
const SOFTEN = { macbook: [[58, 1.05], [165, 1.6]], studio: [[165, 1.05]] };
const softAt = (keys: number[][], f: number) => keys.filter(([from]) => f >= from).pop()?.[1];

/** The windows landing on the Studio Display move faster than the camera does then: at least this speed (px per T, nine samples). */
const LANDING = 120;
/** The shot's fastest motion (chapters.ts, `motion`). */
export const roomMotion = (t: number, view: View) =>
  Math.max(DK.snaps.some((s) => t > s - FALL - 1 && t < s + 8) ? LANDING : 0, moveSpeed(MOVE, (k) => roomAt(k, view), t));

// ---------------------------------------------------------------- the stage's camera

/**
 * The way out of Touch: from its last key the stage's camera draws back, slowly but at once (`GATHER`: no slow
 * start, no settling), and the room, which stands on the stage's screen (`onStage`), goes with it; the pull
 * grows out of that movement and lets go of it. So from the beat after the drop to the wide shot the speed on
 * the screen only rises to the pull's middle and falls to its end (the camera never comes back, waits
 * and sets out again). Drawn back further than this, the photograph's edges would come into the frame.
 */
const GATHER = (x: number) => clamp(x) ** 1.5;
export const DISPLAYS_VIEW: ViewKey[] = [[DK.pull + 30, { ...TOUCH_REST, zoom: 0.92 }, GATHER]];

/** In just after the third zone, once the monitor, still settling, has come down clear of the caption's line; out with the first visible movement of the pair to the end card. */
export const DISPLAYS_CAPTION: ChapterItem[] = [{ at: DK.zones[2] + 2, out: DK.away + 9, word: "Each display", rest: "keeps its own layout" }];
