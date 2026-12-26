import React from "react";
import { AbsoluteFill, getStaticFiles, staticFile } from "remotion";
import { Audio } from "@remotion/media";
import { tween, ease } from "../lib/motion";
import { useT } from "../lib/time";
import { RealLook, type Look } from "../explore/real/look";
import { WindowDetail } from "../stage/Window";
import { MotionBlur, SAMPLES, SHUTTER } from "./blur";
import { camAt, camSpeed, CAPTIONS, fitToRests } from "./camera";
import { Header, Hints } from "./kit";
import { MacbookDesk, Stage, StudioDesk } from "./Stage";
import { deskScale, screenOf } from "./world";
import { OpeningLines, pileScene, SWAP_END, tidyScene } from "./open";
import { STACK_HINTS, stackApp, stackScene } from "./stack";
import { SWITCH_HINTS, switchApp, switchScene } from "./switch";
import { SecondDisplay, SHAPE_HINTS, shapeScene } from "./shape";
import { MOVE_APP, MOVE_FOCUS_AT, MOVE_HINTS, moveScene } from "./move";
import { Finger, TOUCH_HINTS, touchApp, touchScene, UK } from "./touch";
import { EndCard } from "./end";
import { FPS, FRAMES, T, TPS } from "./timeline";

// The studio cut (composition `studio`): the launch cut's story on a light photographic studio,
// shot by one 2D camera over one rendered world. 1920x1080, 60 fps, 59.2 s.
//
// The tree: <MotionBlur> draws <Film> once per sub-frame sample, each under its own clock (blur.tsx);
// <Film> reads the time with useT(), asks camera.ts for the camera, and draws the Stage (world
// plates with the two screens' interfaces) and, in frame space over it, the finger, the captions,
// the title, the hint chips and the end card. The audio is one file, outside the blur.

export const STUDIO_FPS = FPS;
export const STUDIO_FRAMES = FRAMES;

/**
 * The desktops' wallpaper: one flat colour, no gradient. A muted ink blue, chosen
 * on stills against the launch cut's saturated navy (#1A2168) and a mid slate (#4A5568) at the
 * opening, demo and duo framings: it keeps the light windows' edges crisp without the navy's
 * saturation fighting the grey studio.
 */
export const WALLPAPER = "#27324A";
/** The realistic interface of launch-real on both screens (src/launch/LaunchReal.tsx). */
const LOOK: Look = { appearance: "light", wallpaper: WALLPAPER, clickRing: true, launchStage: true };

/**
 * The hint chips, each kept to the camera's rests on the demo framing (camera.ts, `fitToRests`); a
 * chip that falls wholly inside an immersive visit is not shown.
 */
export const HINTS = [...STACK_HINTS, ...SWITCH_HINTS, ...SHAPE_HINTS, ...MOVE_HINTS, ...TOUCH_HINTS].map(fitToRests).filter((h) => h.shown);

/** The app named in the MacBook's menu bar at time `t`. */
export const appAt = (t: number) => (t < T.stack ? "Mail" : t < T.switch ? stackApp(t) : t < T.shape ? switchApp(t) : t < MOVE_FOCUS_AT ? "Tables" : t < UK.tap2 ? MOVE_APP : touchApp(t));

/**
 * What the MacBook's screen shows at time `t`. The chapters are plain functions called here, in one
 * component, so the windows and bars that carry over from one chapter to the next stay mounted
 * (kit.tsx, `Slot`).
 */
const MacbookScenes: React.FC<{ t: number; zoom: number }> = ({ t, zoom }) => {
  const scene = t < SWAP_END ? pileScene(t) : t < T.stack ? tidyScene(t) : t < T.switch ? stackScene(t, zoom) : t < T.shape ? switchScene(t, zoom) : t < UK.style - 2 ? shapeScene(t, zoom) : touchScene(t);
  const move = t >= T.move ? moveScene(t, zoom, UK.tap2) : [];
  return <>{[...scene, ...move]}</>;
};

/** The old cut's view zoom for the same scale (its pointer size and the like depend on it). */
const OLD_BASE = 1536 / 1440;

const Film: React.FC<{ wallpaper?: string }> = ({ wallpaper }) => {
  const t = useT();
  const cam = camAt(t);
  const zoom = deskScale(cam, screenOf("macbook")) / OLD_BASE;
  return (
    <RealLook.Provider value={wallpaper ? { ...LOOK, wallpaper } : LOOK}>
      <AbsoluteFill>
        <Stage
          cam={cam}
          screens={{
            macbook: (
              <MacbookDesk app={appAt(t)}>
                <MacbookScenes t={t} zoom={zoom} />
              </MacbookDesk>
            ),
            studio: (
              <StudioDesk app="Player">
                <SecondDisplay t={t} />
              </StudioDesk>
            ),
          }}
        />
        <Finger t={t} cam={cam} />
        <Header t={t} cues={CAPTIONS} />
        <OpeningLines t={t} />
        <Hints t={t} items={HINTS} />
        <EndCard t={t} />
        {/* Keeps every motion-blur sample on one compositing path. The samples' 8-bit running mean
            lifts still areas by about 1.5 levels (blur.tsx); during the end move Chrome dropped that
            lift in some frames (whole frame -2 levels at f3223-3225 and from f3231 on, measured on
            stills). A 2 px backdrop-filtered box in the corner, invisible, makes each sample a render
            surface in every frame: the levels stay put (231.0 at f3222-3231), and a demo frame (f600)
            is identical to the pixel with and without it. */}
        <div style={{ position: "absolute", left: 0, top: 0, width: 2, height: 2, backdropFilter: "blur(0.5px)", WebkitBackdropFilter: "blur(0.5px)" }} />
        {t < 12 && <AbsoluteFill style={{ background: "#000", opacity: 1 - tween(t, 0, 12, ease.outCubic) }} />}
      </AbsoluteFill>
    </RealLook.Provider>
  );
};

export type StudioProps = {
  /**
   * The film's one audio file. "auto": public/studio/audio/mix.wav (the offline mix) if it exists,
   * else the music bed (public/studio/audio/music-studio.wav), else silence.
   */
  audio?: "auto" | "mix" | "music" | "none";
  /**
   * Motion blur. "always" (the default): `samples` in every frame. "camera": one sample while the
   * camera rests, more while it moves (about one per 4 px of streak at the frame's corners); faster,
   * but measured to lift still areas by about 2 levels in the frames where it switches (blur.tsx), so
   * not for delivery. "off": one sample.
   */
  blur?: "camera" | "always" | "off";
  /** The most samples per frame (odd). */
  samples?: number;
  /** For look tests only: another wallpaper colour. */
  wallpaper?: string;
};

/** Samples for a frame: the camera's travel during the shutter, one sample per 2 px of it. */
export function samplesFor(frame: number, blur: NonNullable<StudioProps["blur"]>, samples: number): number {
  if (blur === "off") return 1;
  if (blur === "always") return samples;
  const t = (frame * TPS) / FPS;
  const streak = camSpeed(t) * SHUTTER;
  if (streak < 0.25) return 1;
  return Math.min(samples, 1 + 2 * Math.ceil(streak / 4));
}

const MIX = "studio/audio/mix.wav";
const MUSIC = "studio/audio/music-studio.wav";

export const Studio: React.FC<StudioProps> = ({ audio = "auto", blur = "always", samples = SAMPLES, wallpaper }) => {
  const files = getStaticFiles().map((f) => f.name);
  const src = audio === "none" ? null : audio === "mix" ? MIX : audio === "music" ? MUSIC : files.includes(MIX) ? MIX : files.includes(MUSIC) ? MUSIC : null;
  return (
    <WindowDetail.Provider value>
      <AbsoluteFill style={{ background: "#000" }}>
        <MotionBlur samplesAt={(f) => samplesFor(f, blur, samples)}>
          <Film wallpaper={wallpaper} />
        </MotionBlur>
        {src && <Audio src={staticFile(src)} />}
      </AbsoluteFill>
    </WindowDetail.Provider>
  );
};
