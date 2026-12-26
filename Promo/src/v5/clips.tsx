import React from "react";
import { AbsoluteFill, useCurrentFrame, type CalculateMetadataFunction } from "remotion";
import { FONT } from "../theme";
import { useT } from "../lib/time";
import { clamp, lerp, press, tween } from "../lib/motion";
import { RealLook } from "../explore/real/look";
import { WindowDetail } from "../stage/Window";
import { APPS } from "../stage/apps";
import { MotionBlur, sampleOffsets } from "./blur";
import { FULL, viewPath, type ViewKey } from "./camera";
import { Glass } from "./glass";
import { hintPose, Keycap, pointerPath, type PressSpan } from "./kit";
import { Stage3D, type View } from "./Stage3D";
import { SWITCH_PHOTOS, SWITCH_START, SWITCH_VIEW, switchApp, SwitchOver, switchUnder, WK, type SwitchLoop } from "./switch";
import { SHAPE_VIEW, shapeApp, shapeLife, shapeUnder, HK } from "./shape";
import { MK, MOVE_RED, MOVE_VIEW, moveApp, moveLife, movePointer, moveUnder, type MoveLoop } from "./move";
import { K as SC, STACK_CLIP_VIEW, stackClipApp, stackClipLens, stackClipOver, stackClipUnder } from "./stackclip";
import { LOOK } from "./V5Switch";
import { bar, BEAT } from "./timeline";
import { FPS, FRAME, TPS } from "./time";
import { onFrame } from "./win";
import { WORLDS } from "./worlds";

// The landing page's four silent clips (compositions `v5-clip-*`; what the page needs of them: Website/CLIPS.md). Three are chapters of the film as they
// are, scene, camera and springs, without the headline and the hint chips, whose words stand on the page. Stack has a scene of its own, which begins on an
// ordinary desktop (stackclip.tsx). Three things are the clips' own:
//
// - the picture is 1920 x 952: the film's full width, from `TOP` px down, since no headline needs the room above the MacBook;
// - they loop without a cut, a fade or a pause: each ends in something one does in the app that leads back to its first picture (a click on another tab,
//   the first layout chosen again, a window closed), and the camera comes home meanwhile;
// - Switch keeps the three keys that go down, larger and without words: they are the only sign of what changes the windows, and on a phone the clip is
//   as wide as a thumb is long.

export type ClipId = "stack" | "switch" | "shape" | "move";
export const CLIP_W = 1920;
export const CLIP_H = 952;
/** The film's picture above the clip (px). */
export const TOP = 98;

type Scene = {
  /** The stretch of the film's time it shows, and beyond the chapter its own ending (T; `to` is the first picture again). */
  from: number;
  to: number;
  view: ViewKey[];
  life?: (t: number) => number;
  app: (t: number) => string;
  under: (t: number, zoom: number) => React.ReactNode;
  over?: (t: number, zoom: number) => React.ReactNode;
  front?: (t: number) => React.ReactNode;
};
/** A whole number of T after `from`: the clip then has as many frames at 30 a second as it needs, and the small file's loop is exact too. */
const whole = (from: number, to: number) => from + Math.round(to - from);
/** The pointer down for a click whose answer comes at `t`. */
const tap = (t: number): PressSpan => [t - 2, t + 1.5];

// ---------------------------------------------------------------- Switch
//
// The whole chapter. It opens on Photos and closes its deck on Budget; so the pointer comes back and clicks Photos, and stands where it sets out from.

const W_FROM = Math.round(bar(15) / FRAME) * FRAME;
const W_CLICK = WK.full + 9;
const W_TO = whole(W_FROM, W_CLICK + 25);
const W_PTR = pointerPath([
  [WK.handover, 1010, 470, true],
  [W_CLICK - 5, SWITCH_PHOTOS.x, SWITCH_PHOTOS.y, true],
  [W_CLICK + 4, SWITCH_PHOTOS.x, SWITCH_PHOTOS.y, true],
  [W_TO - 1, SWITCH_START.x, SWITCH_START.y, true],
]);
const W_LOOP: SwitchLoop = { click: W_CLICK, shown: WK.handover + 1, at: W_PTR.at };

/** The keys: Next, then Previous. Their letters are 44 px high in a picture 1440 wide. */
const KEYS = [
  { at: WK.next[0] - 15, out: WK.next[2] + 4, keys: ["⌃", "⌥", "E"], presses: WK.next },
  { at: WK.prev[0] - 7.5, out: WK.prev[2] + 14, keys: ["⌃", "⌥", "Q"], presses: WK.prev },
];
const KEY = { size: 116, h: 156, y: TOP + CLIP_H - 28 - 78 };
const Keys: React.FC<{ t: number }> = ({ t }) => (
  <>
    {KEYS.filter((h) => t >= h.at - 1 && t < h.out + 14).map((h) => {
      const { show, dy, scale } = hintPose(t, h);
      const held = clamp(Math.max(0, ...h.presses.map((k) => press(t, k, k + 4))));
      return (
        <div key={h.at} style={{ position: "absolute", left: 0, right: 0, top: KEY.y, translate: "0 -50%", display: "flex", justifyContent: "center", fontFamily: FONT, zIndex: 20 }}>
          <div style={{ position: "relative", translate: `0 ${dy}px`, scale: String(scale) }}>
            <div style={{ position: "absolute", inset: 0, borderRadius: KEY.h / 2, boxShadow: "0 18px 40px rgba(0,0,0,0.16), 0 3px 10px rgba(0,0,0,0.10)", opacity: show }} />
            <Glass id={`keys-${Math.round(h.at * 10)}`} height={KEY.h} padding="0 38px" gap={18} show={show}>
              {h.keys.map((k) => <Keycap key={k} label={k} press={held} size={KEY.size} />)}
            </Glass>
          </div>
        </div>
      );
    })}
  </>
);

// ---------------------------------------------------------------- Shape
//
// The whole chapter, 27 beats: after Split Below the first layout is chosen again, in the same step of two beats as the others.

const H_FROM = Math.round(bar(21) / FRAME) * FRAME;
const H_TO = whole(H_FROM, H_FROM + 27 * BEAT);
const H_HOME = HK.lay[0] + 25 * BEAT;

// ---------------------------------------------------------------- Move
//
// The chapter from the folder's opening to the last release; then its red button closes it.

const M_FROM = Math.round(MK.open - 6);
const M_CLOSE = MK.r2up + 40;
const M_TO = whole(M_FROM, M_CLOSE + 34);
const handAt = movePointer(MK.r2up + 0.01);
const M_PTR = pointerPath(
  [
    [MK.r2up, handAt.x, handAt.y, true],
    [M_CLOSE - 7, MOVE_RED.x + 1, MOVE_RED.y + 1.5, true],
    [M_CLOSE + 8, MOVE_RED.x + 1, MOVE_RED.y + 1.5, true],
    [M_CLOSE + 30, 330, 330, true],
  ],
  [tap(M_CLOSE)],
);
const M_LOOP: MoveLoop = { from: MK.r2up + 8, close: M_CLOSE, gone: M_CLOSE + 10, at: M_PTR.at, press: M_PTR.press };

// ---------------------------------------------------------------- the four

export const CLIPS: Record<ClipId, Scene> = {
  stack: {
    from: 0,
    to: SC.end,
    view: STACK_CLIP_VIEW,
    app: stackClipApp,
    under: stackClipUnder,
    over: (t, zoom) => <>{stackClipOver(t, zoom)}</>,
  },
  switch: {
    from: W_FROM,
    to: W_TO,
    view: SWITCH_VIEW,
    app: (t) => (t >= onFrame(W_CLICK) ? APPS.gallery.app : switchApp(t)),
    under: (t, zoom) => switchUnder(Math.min(t, WK.handover - 1), zoom),
    over: (t, zoom) => <SwitchOver t={t} zoom={zoom} loop={W_LOOP} />,
    front: (t) => <Keys t={t} />,
  },
  shape: { from: H_FROM, to: H_TO, view: SHAPE_VIEW, life: shapeLife, app: shapeApp, under: (t, zoom) => shapeUnder(t, zoom, H_HOME) },
  move: {
    from: M_FROM,
    to: M_TO,
    view: [...MOVE_VIEW, [M_CLOSE + 2, MOVE_VIEW[MOVE_VIEW.length - 1][1]], [M_TO - 3, FULL]],
    life: moveLife,
    app: (t) => moveApp(t, M_LOOP),
    under: (t, zoom) => moveUnder(t, zoom, M_LOOP),
  },
};
export const clipFrames = (id: ClipId) => Math.round((CLIPS[id].to - CLIPS[id].from) / FRAME);

/** The camera: the chapter's own; over its last second its slow drift comes to where it was on the first frame. */
const WAY_HOME = 30;
export function clipView(id: ClipId, t: number): View {
  const c = CLIPS[id];
  const at = (q: number) => viewPath(q, c.view, c.life?.(q) ?? 1);
  const v = at(t), k = tween(t, c.to - WAY_HOME, c.to);
  if (k <= 0) return v;
  const first = at(c.from);
  const mix = (a: number, b: number) => lerp(a, b, k);
  return { x: mix(v.x, first.x), y: mix(v.y, first.y), z: mix(v.z ?? 0, first.z ?? 0), rx: mix(v.rx, first.rx), ry: mix(v.ry, first.ry), sx: mix(v.sx, first.sx), sy: mix(v.sy, first.sy), zoom: v.zoom * (first.zoom / v.zoom) ** k };
}

/**
 * The film's lens (focus.ts) for Stack, a little weaker: once, on the left pill, while a window is picked in it. Numbers for scripts/v5-focus.py, in the clip's
 * own picture (it has no headline in front of the lens, and no chip).
 */
export function clipFocus(id: ClipId, t: number) {
  return id === "stack" ? stackClipLens(t, clipView(id, t), TOP) : null;
}

const Film: React.FC<{ clip: ClipId }> = ({ clip }) => {
  const t = useT();
  const c = CLIPS[clip];
  const view = clipView(clip, t);
  return (
    <AbsoluteFill style={{ overflow: "hidden" }}>
      <div style={{ position: "absolute", left: 0, top: -TOP, width: 1920, height: 1080 }}>
        <Stage3D view={view} app={c.app(t)} under={c.under(t, view.zoom)} over={c.over?.(t, view.zoom)} world={WORLDS.A} glare={1} bloom />
        {c.front?.(t)}
        {/* Keeps every motion-blur sample on one compositing path (V5.tsx). */}
        <div style={{ position: "absolute", left: 0, top: TOP, width: 2, height: 2, backdropFilter: "blur(0.5px)", WebkitBackdropFilter: "blur(0.5px)" }} />
      </div>
    </AbsoluteFill>
  );
};

/** `sub`: draw only that motion-blur sample of `samples` (render-v5.sh --subframes draws the middle one and averages the rest outside the browser). */
export type ClipProps = { clip: ClipId; samples?: number; sub?: number };
export const Clip: React.FC<ClipProps> = ({ clip, samples = 11, sub }) => (
  <WindowDetail.Provider value>
    <RealLook.Provider value={LOOK}>
      <AbsoluteFill style={{ background: "#000" }}>
        <MotionBlur samples={samples} origin={CLIPS[clip].from} sub={sub}>
          <Film clip={clip} />
        </MotionBlur>
      </AbsoluteFill>
    </RealLook.Provider>
  </WindowDetail.Provider>
);

/** The motion blur's extra samples, one picture a job (V5.tsx, `V5Sub`). */
export type ClipSubProps = { clip: ClipId; jobs: [frame: number, k: number, n: number][] };
export const ClipSub: React.FC<ClipSubProps> = ({ clip, jobs }) => {
  const [frame, k, n] = jobs[Math.min(useCurrentFrame(), jobs.length - 1)];
  return (
    <WindowDetail.Provider value>
      <RealLook.Provider value={LOOK}>
        <AbsoluteFill style={{ background: "#000" }}>
          <MotionBlur samples={1} origin={CLIPS[clip].from} sub={0} subOffset={sampleOffsets(n)[k]} at={frame}>
            <Film clip={clip} />
          </MotionBlur>
        </AbsoluteFill>
      </RealLook.Provider>
    </WindowDetail.Provider>
  );
};
export const clipSubMetadata: CalculateMetadataFunction<ClipSubProps> = ({ props }) => ({ durationInFrames: Math.max(1, props.jobs.length, ...props.jobs.map((j) => Math.ceil(j[0]) + 2)) });
export { FPS as CLIP_FPS, TPS as CLIP_TPS };
