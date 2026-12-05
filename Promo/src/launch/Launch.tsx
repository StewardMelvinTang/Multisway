import React from "react";
import { AbsoluteFill, Sequence, staticFile, useVideoConfig } from "remotion";
import { Audio } from "@remotion/media";
import { CameraMotionBlur } from "@remotion/motion-blur";
import { C } from "../theme";
import { ease, tween } from "../lib/motion";
import { BASE_FPS, useT } from "../lib/time";
import { MUSIC } from "../promo/Promo";
import { Space } from "./space";
import { WindowDetail } from "../stage/Window";
import { view2At, viewAt } from "./camera";
import { Backdrop, CAMERA_EASE, Header, Hints, pushOf } from "./kit";
import { OpeningLines, PileLayers, TidyLanding, titleCard } from "./open";
import { STACK_HINTS, stackApp, StackScene } from "./stack";
import { SWITCH_HINTS, switchApp, SwitchScene } from "./switch";
import { SecondDisplay, SHAPE_HINTS, ShapeScene } from "./shape";
import { MOVE_APP, MOVE_HINTS, MK, MoveScene, PAGE_MOVE_HINTS, PageMove, PageMoveScene } from "./move";
import {
  Hand,
  TOUCH_HINTS,
  touchApp,
  TouchScene,
  UK,
  type HandStyle,
} from "./touch";
import { EndCard } from "./end";
import { CHAPTERS, MUSIC_SKIP_SECONDS, T } from "./timeline";
import { CUES } from "./sound";
import { SFX } from "./sfx.gen";

// The launch cut: 1920×1080 at 60 fps, about 69 s, to the same track as the 80 s promo (which stays
// as composition `promo`). A pile of windows turns into two stacks within five seconds, behind the
// title; then four chapters, one sentence each (Stack, Switch, Shape, Move); then the display becomes
// a laptop and a monitor joins it, a hand works the laptop's stacks by touch, and both devices step aside
// for the end card.

export const LAUNCH_FPS = 60;
export const LAUNCH_T = T.stop;
export const LAUNCH_FRAMES = Math.ceil((LAUNCH_T * LAUNCH_FPS) / BASE_FPS);

export const HINTS = [
  ...STACK_HINTS,
  ...SWITCH_HINTS,
  ...SHAPE_HINTS,
  ...MOVE_HINTS,
  ...TOUCH_HINTS,
];

/** One gain for every sound effect (sound.ts holds each cue's own level). */
export const SFX_GAIN = 0.8;
/** The music's level, as in the earlier cuts. It peaks near -6 dBFS, so the effects have room above it. */
const MUSIC_GAIN = 0.92;

/**
 * The sound effects: one short file per cue, started so that its hit lands on the cue's time. They
 * are mounted at the top level, outside the motion blur, which renders its children several times a
 * frame.
 */
const Effects: React.FC = () => {
  const { fps } = useVideoConfig();
  return (
    <>
      {CUES.map((c, i) => {
        const file = SFX[c.s];
        const from = Math.max(
          0,
          Math.round((c.t / BASE_FPS - file.lead) * fps),
        );
        return (
          <Sequence
            key={i}
            from={from}
            durationInFrames={Math.ceil(file.dur * fps) + 2}
            layout="none"
          >
            <Audio src={staticFile(`sfx/${c.s}.wav`)} volume={c.g * SFX_GAIN} />
          </Sequence>
        );
      })}
    </>
  );
};

/**
 * `audio` picks what is heard: everything, or the music or the effects alone (for checking the mix).
 * `blur` turns the flip's motion-blur wrapper off, which the 4K render needs: the wrapper draws each
 * frame ten times, and at 4K that runs the browser out of memory (and spoils frames before it does).
 * Turning it off does not change the picture. The scenes take their time as a prop from this
 * component, not from a hook inside the wrapper, so all ten of its samples are the same frame and
 * the flip has never actually been blurred.
 */
export type LaunchProps = {
  audio?: "all" | "music" | "sfx";
  blur?: boolean;
  hand?: HandStyle;
};
/**
 * The motion-blur wrapper round the flip. It has no visible effect here (see `LaunchProps`), and it
 * is left in so the 1080p render stays exactly as approved.
 */
const Blur: React.FC<{ on: boolean; children: React.ReactNode }> = ({
  on,
  children,
}) =>
  on ? (
    <CameraMotionBlur samples={10} shutterAngle={220}>
      {children}
    </CameraMotionBlur>
  ) : (
    <>{children}</>
  );

/** The app named in the laptop's menu bar at time `t`. */
export const appAt = (t: number) =>
  t < T.stack
    ? "Mail"
    : t < T.switch
      ? stackApp(t)
      : t < T.shape
        ? switchApp(t)
        : t < MK.open
          ? "Tables"
          : t < UK.tap2
            ? MOVE_APP
            : touchApp(t);

/** The hints of the landing page's Move clip, which tells Move differently (move.tsx, PageMove). */
export const PAGE_HINTS = HINTS.filter((h) => !MOVE_HINTS.includes(h)).concat(PAGE_MOVE_HINTS);

/** What is on the laptop's screen at time `t`. */
export const LaptopScenes: React.FC<{ t: number; zoom: number }> = ({ t, zoom }) => {
  const pageMove = React.useContext(PageMove);
  return (
  <>
    {t < T.flip ? (
      <PileLayers t={t} />
    ) : t < T.stack ? (
      <TidyLanding t={t} />
    ) : t < T.switch ? (
      <StackScene t={t} zoom={zoom} />
    ) : t < T.shape ? (
      <SwitchScene t={t} zoom={zoom} />
    ) : t < UK.style - 2 ? (
      <ShapeScene t={t} zoom={zoom} />
    ) : (
      <TouchScene t={t} />
    )}
    {t >= T.move && (pageMove ? <PageMoveScene t={t} zoom={zoom} /> : <MoveScene t={t} zoom={zoom} focusUntil={UK.tap2} />)}
  </>
  );
};

export const Launch: React.FC<LaunchProps> = ({
  audio = "all",
  blur = true,
  hand = "dot",
}) => {
  const t = useT();
  const { fps } = useVideoConfig();
  const view = viewAt(t);
  const card = titleCard(t);
  const app = appAt(t);
  // The display grows its laptop body as the camera pulls back; the monitor arrives complete.
  const frame = CAMERA_EASE((t - T.displays - 2) / 42);
  return (
    <WindowDetail.Provider value>
      <AbsoluteFill style={{ backgroundColor: C.ink950 }}>
        <Backdrop t={t} push={t < T.flip ? 1 : pushOf(view)} />
        <Blur on={blur && t >= T.flip - 11 && t <= T.flip + 16}>
          <AbsoluteFill>
            {t >= T.displays + 4 && (
              <Space
                view={view2At(t)}
                app="Player"
                device="monitor"
                frame={1}
                mirror
              >
                <SecondDisplay t={t} />
              </Space>
            )}
            <Space
              view={view}
              app={app}
              blur={5 * card}
              device="laptop"
              frame={frame}
            >
              <LaptopScenes t={t} zoom={view.zoom} />
            </Space>
          </AbsoluteFill>
        </Blur>
        {card > 0 && (
          <AbsoluteFill style={{ background: `rgba(4,7,13,${0.44 * card})` }} />
        )}
        <Hand t={t} view={view} variant={hand} />
        <Header t={t} items={CHAPTERS} />
        <OpeningLines t={t} />
        <Hints t={t} items={HINTS} />
        <EndCard t={t} />
        {t < 12 && (
          <AbsoluteFill
            style={{
              background: C.ink950,
              opacity: 1 - tween(t, 0, 12, ease.outCubic),
            }}
          />
        )}
        {audio !== "sfx" && (
          <Audio
            src={staticFile(MUSIC)}
            trimBefore={MUSIC_SKIP_SECONDS * fps}
            volume={(frame) => {
              const time = (frame * BASE_FPS) / fps;
              return (
                MUSIC_GAIN *
                tween(time, 0, 5, ease.outCubic) *
                (1 - tween(time, LAUNCH_T - 75, LAUNCH_T, ease.inOutCubic))
              );
            }}
          />
        )}
        {audio !== "music" && <Effects />}
      </AbsoluteFill>
    </WindowDetail.Provider>
  );
};
