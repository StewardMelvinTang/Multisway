import React from "react";
import { AbsoluteFill, getStaticFiles, staticFile, useCurrentFrame, useVideoConfig, type CalculateMetadataFunction } from "remotion";
import { Audio } from "@remotion/media";
import { useT } from "../lib/time";
import { RealLook } from "../explore/real/look";
import { WindowDetail } from "../stage/Window";
import { cameraStreak, MotionBlur, sampleOffsets, SAMPLES, SHUTTER, streakCount, type BlurMode } from "./blur";
import { CAMERA_EASE, viewPath, type ViewKey } from "./camera";
import { Header, Hints, type ChapterItem, type HintItem } from "./kit";
import { Stage3D, type View } from "./Stage3D";
import { LOOK } from "./V5Switch";
import { CHAPTERS, type Chapter } from "./chapters";
import { HAND } from "./open";
import { ROOM } from "./displays";
import { tween } from "../lib/motion";
import { CK } from "./card";
import { dipAt } from "./grid";
import { GridTitles, lidOf, WordMetrics } from "./titles";
import { WORLDS, type WorldId } from "./worlds";
import { FRAMES, T } from "./timeline";
import { FPS, framesOf, TPS } from "./time";

// Composition `v5`: the whole film (1920 x 1080, 60 fps, 90.6 s). The v5
// counterpart of the landing-page cut's Launch.tsx: one stage, one camera, one caption line, one row
// of hint chips, one audio file, and the chapters of chapters.ts on the timeline of timeline.ts.
//
// The tree: <MotionBlur> draws <Film> once per sub-frame sample, each under its own clock (blur.tsx).
// <Film> reads the film's time, and:
// - the camera: one path through every chapter's keys (camera.ts `viewPath`, the old cut's), so it
//   never jumps; the only place the stage leaves the frame is break 1, where the camera lifts off the
//   MacBook and comes back down;
// - the stage: the chapter whose scene is on the screen at that time draws `under` and `over` (a
//   chapter like the type screen has none and leaves the screen to the one before it), over the world
//   of the chapter, cross-fading the plates where a chapter changes worlds;
// - the captions (each chapter's, kept from overlapping: a caption leaves before the next arrives), the
//   three grid headlines that become captions (titles.tsx; the MacBook moves down for two of them,
//   `dipAt`), the hint chips;
// - the chapters' frame-space parts (the opening's lines, the end card) on top.
// The audio is outside the motion blur: one file, the offline mix if it exists, else the music bed.

export const V5_FRAMES = FRAMES;

const shiftKeys = (c: Chapter): ViewKey[] => c.view.map(([t, v, into]): ViewKey => [t + (c.offset ?? 0), v, into]);
const local = (c: Chapter, t: number) => t - (c.offset ?? 0);

const ORDERED = [...CHAPTERS].sort((a, b) => a.from - b.from);
/** The camera's keys: every chapter's, in film time, in order. */
export const KEYS: ViewKey[] = ORDERED.flatMap((c) =>
  // Break 1 owns the camera from its lift to the moment the MacBook is home again: the
  // other chapters' keys inside that span are left out (the next chapter starts its moves after it).
  shiftKeys(c).filter(([t]) => c.id === "card" || t <= CK.lift || t > CK.home),
).sort((a, b) => a[0] - b[0]);

const last = <X,>(pred: (c: Chapter) => X | undefined | false, t: number) => {
  let out: { c: Chapter; v: X } | null = null;
  for (const c of ORDERED) {
    if (c.from > t) break;
    const v = pred(c);
    if (v) out = { c, v };
  }
  return out;
};
/** The chapter at time t (the last one started), and the one whose scene is on the screen. */
const chapterAt = (t: number) => last((c) => c, t)?.c ?? ORDERED[0];
const sceneAt = (t: number) => last((c) => c.under, t)?.c ?? ORDERED[0];

/** The camera at film time t. */
const CAMERAS = ORDERED.filter((c) => c.camera);
export const viewAt = (t: number): View => {
  // A chapter's own camera applies whenever it returns a view, even before the chapter's `from` (the
  // end's move starts on stop hit 2, inside Displays).
  for (const c of CAMERAS) {
    const v = c.camera!(local(c, t));
    if (v) return v;
  }
  const c = chapterAt(t);
  const v = viewPath(t, KEYS, c.life?.(local(c, t)) ?? 1);
  // Lower in the frame while a grid headline is set above it (grid.ts): the whole picture moves down, nothing else changes.
  const dip = dipAt(t);
  return dip === 0 ? v : { ...v, sy: v.sy + dip };
};
/** The MacBook's outline once the camera is home after break 1: the last grid rectangle opens to it. */
const LID_HOME = lidOf(viewAt(CK.home));

/** The world at time t, and a second one cross-fading over it while a chapter changes worlds. */
function worldsAt(t: number): { world: WorldId; fade?: { world: WorldId; opacity: number } } {
  const i = ORDERED.findIndex((c) => c === chapterAt(t));
  const c = ORDERED[i];
  const world = c.world ?? "A";
  const prev = i > 0 ? (ORDERED[i - 1].world ?? "A") : world;
  if (c.worldFade && prev !== world && t < c.from + c.worldFade) {
    return { world: prev, fade: { world, opacity: CAMERA_EASE((t - c.from) / c.worldFade) } };
  }
  return { world };
}

/** The captions, in film time. */
const CAPTIONS: ChapterItem[] = (() => {
  const out = ORDERED.flatMap((c) =>
    (c.caption ?? []).map((item): ChapterItem => {
      const o = c.offset ?? 0;
      return { ...item, at: item.at + o, out: item.out + o, from: item.from === undefined ? undefined : item.from + o };
    }),
  );
  // A caption leaves before the next arrives.
  return out.map((c, i) => (out[i + 1] ? { ...c, out: Math.min(c.out, (out[i + 1].from ?? out[i + 1].at) - 8) } : c));
})();
/**
 * Samples for an output frame of a render that starts at film T `origin`: from the camera's travel
 * during the shutter (blur.tsx, `cameraStreak`) and the fastest element's, which a chapter reports
 * (`motion`, px per T); a chapter that does not report it gets at least FLOOR samples.
 */
const FLOOR = 9;
export function samplesFor(origin: number, frame: number, mode: BlurMode, max: number): number {
  if (mode === "fixed") return max;
  const t = origin + (frame * TPS) / FPS;
  const c = chapterAt(t);
  const owner = c.motion ? c : sceneAt(t).motion ? sceneAt(t) : null;
  const shutterT = (SHUTTER * TPS) / FPS;
  const element = owner ? owner.motion!(local(owner, t), viewAt(t)) * shutterT : 0;
  const n = streakCount(Math.max(cameraStreak(viewAt, t), element), max);
  return owner ? n : Math.max(n, Math.min(FLOOR, max));
}

const HINTS: HintItem[] = ORDERED.flatMap((c) =>
  (c.hints ?? []).map((h) => {
    const o = c.offset ?? 0;
    return { ...h, at: h.at + o, out: h.out + o, presses: h.presses?.map((p) => p + o), holds: h.holds?.map(([down, up]): [number, number] => [down + o, up + o]) };
  }),
);

/** The stage's glass reflection: eased in after the opening's hand-over and out before the room's, so it never appears or goes in the few frames of the cross-fade. */
const glareAt = (t: number) => tween(t, HAND.from, HAND.to + 36) * (1 - tween(t, ROOM.hand.from - 50, ROOM.hand.from));

const Film: React.FC = () => {
  const t = useT();
  const view = viewAt(t);
  const scene = sceneAt(t);
  const now = chapterAt(t);
  const st = local(scene, t);
  const screensFrom = last((c) => c.screens, t)?.c;
  const { world, fade } = worldsAt(t);
  const stage = now.stage?.(local(now, t)) ?? true;
  return (
    <AbsoluteFill>
      {stage && (
        <Stage3D
          view={view}
          app={scene.app?.(st) ?? "Finder"}
          under={scene.under?.(st, view.zoom)}
          over={scene.over?.(st, view.zoom)}
          world={WORLDS[world]}
          fade={fade && { world: WORLDS[fade.world], opacity: fade.opacity }}
          screens={screensFrom?.screens?.(local(screensFrom, t))}
          glare={glareAt(t)}
          bloom
        />
      )}
      {ORDERED.filter((c) => c.frame && c.frameUnder && t >= c.from - 2).map((c) => (
        <React.Fragment key={c.id}>{c.frame!(local(c, t), view, viewAt)}</React.Fragment>
      ))}
      <Header t={t} items={CAPTIONS} />
      <GridTitles t={t} view={view} home={LID_HOME} />
      <Hints t={t} items={HINTS} />
      {ORDERED.filter((c) => c.frame && !c.frameUnder && t >= c.from - 2).map((c) => (
        <React.Fragment key={c.id}>{c.frame!(local(c, t), view, viewAt)}</React.Fragment>
      ))}
      {/* Keeps every motion-blur sample on one compositing path (src/studio/Studio.tsx). */}
      <div style={{ position: "absolute", left: 0, top: 0, width: 2, height: 2, backdropFilter: "blur(0.5px)", WebkitBackdropFilter: "blur(0.5px)" }} />
    </AbsoluteFill>
  );
};

export type V5FilmProps = {
  /** Most samples per frame (odd). */
  samples?: number;
  /**
   * "fixed" (default): `samples` in every frame. "adaptive": fewer where the camera is still (for
   * quick proxies only: stacked in the browser, a changing count shifts still areas by a level or
   * two; for delivery use render-v5.sh --subframes, which averages outside the browser).
   */
  blur?: BlurMode;
  /** Render one sub-frame sample only (index into the frame's samples), for averaging outside the browser (render-v5.sh --subframes). */
  sub?: number;
  /** "auto": the offline mix if present, else the music bed; "none" for silent renders. */
  audio?: "auto" | "none";
};

const MIX = "studio/audio/mix-v5.wav";
const MUSIC = "studio/audio/music-v5.wav";

/** The film from film time `origin` (a slice starts its clock there). */
const FilmFrom: React.FC<V5FilmProps & { origin: number }> = ({ origin, samples = SAMPLES, blur = "fixed", sub, audio = "auto" }) => {
  const { fps } = useVideoConfig();
  const files = getStaticFiles().map((f) => f.name);
  const src = audio === "none" ? null : files.includes(MIX) ? MIX : files.includes(MUSIC) ? MUSIC : null;
  return (
    <WindowDetail.Provider value>
      <RealLook.Provider value={LOOK}>
        <WordMetrics>
          <AbsoluteFill style={{ background: "#000" }}>
            <MotionBlur samples={samples} origin={origin} samplesAt={(f) => samplesFor(origin, f, blur, samples)} sub={sub}>
              <Film />
            </MotionBlur>
          </AbsoluteFill>
        </WordMetrics>
        {src && <Audio src={staticFile(src)} trimBefore={Math.round((origin / TPS) * fps)} />}
      </RealLook.Provider>
    </WindowDetail.Provider>
  );
};

export const V5: React.FC<V5FilmProps> = (props) => <FilmFrom {...props} origin={0} />;

/** Slices of the film for review: [from, to] in film T. */
export const V5_SLICES = {
  card: { from: T.card - 45, to: T.move + 75 },
  "touch-displays": { from: T.touch - 30, to: T.away + 12 },
  end: { from: T.away - 40, to: T.stop },
} as const;
export const sliceFrames = (s: { from: number; to: number }) => framesOf(s.to - s.from);
export const V5Slice: React.FC<V5FilmProps & { slice: keyof typeof V5_SLICES }> = ({ slice, ...props }) => <FilmFrom {...props} origin={V5_SLICES[slice].from} />;
export { FPS as V5_FPS };

// ---------------------------------------------------------------- sub-frames for offline averaging

/**
 * Composition `v5-sub`: renders a list of sub-frame jobs, one per output frame: job j draws film
 * frame `jobs[j][0]` (of the film or of a slice) at its `k`-th of `n` motion-blur sample times, with
 * nothing else stacked. render-v5.sh --subframes renders every frame's centre sample as a normal
 * render, measures how far things move from frame to frame, and gives this composition the extra
 * samples the moving frames need; then it averages each frame's samples in linear light.
 */
export type V5SubProps = { slice?: keyof typeof V5_SLICES | "film"; jobs: [frame: number, k: number, n: number][] };
const SubFrame: React.FC<V5SubProps> = ({ slice = "film", jobs }) => {
  const j = useCurrentFrame();
  const job = jobs[Math.min(j, jobs.length - 1)];
  if (!job) return null;
  const [frame, k, n] = job;
  const origin = slice === "film" ? 0 : V5_SLICES[slice].from;
  return (
    <WindowDetail.Provider value>
      <RealLook.Provider value={LOOK}>
        <WordMetrics>
          <AbsoluteFill style={{ background: "#000" }}>
            <MotionBlur samples={1} origin={origin} sub={0} subOffset={sampleOffsets(n)[k]} at={frame}>
              <Film />
            </MotionBlur>
          </AbsoluteFill>
        </WordMetrics>
      </RealLook.Provider>
    </WindowDetail.Provider>
  );
};
export const V5Sub = SubFrame;
/**
 * Its length covers the job list and the highest frame a job draws (Remotion clamps a frozen frame to
 * the composition's length); render only frames 0 to jobs.length - 1.
 */
export const v5SubMetadata: CalculateMetadataFunction<V5SubProps> = ({ props }) => ({ durationInFrames: Math.max(1, props.jobs.length, ...props.jobs.map((j) => Math.ceil(j[0]) + 2)) });
