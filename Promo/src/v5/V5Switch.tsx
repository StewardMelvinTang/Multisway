import React from "react";
import { AbsoluteFill } from "remotion";
import { useT } from "../lib/time";
import { RealLook, type Look } from "../explore/real/look";
import { WindowDetail } from "../stage/Window";
import { MotionBlur, SAMPLES } from "./blur";
import { viewPath } from "./camera";
import { Header, Hints } from "./kit";
import { Stage3D } from "./Stage3D";
import { SLICE, SWITCH_CAPTION, SWITCH_HINTS, SWITCH_VIEW, switchApp, SwitchOver, switchUnder } from "./switch";
import { FPS, framesOf } from "./time";
import { DESK_GLASS, WALLPAPER } from "./wallpaper";

// Composition `v5-switch`: the first slice of version 5. The Switch chapter of the landing-page cut
// (its 3D fan, its camera, its springs) on the light studio's plate world with the realistic MacBook.
// 1920x1080, 60 fps, one T = 1/30 s.
//
// The tree: <MotionBlur> draws <Film> once per sub-frame sample, each under its own clock
// (time.ts, `Clock`; the slice's clock starts at the old cut's T where the slice begins). <Film>
// reads the time with useT(), asks the camera for the view, draws the Stage3D (the plate world as
// one card in 3D space, the screen's interface in it, the fan over it), and over that in frame space
// the caption and the hint chips.

export const V5_FPS = FPS;
export const V5_SWITCH_FRAMES = framesOf(SLICE.to - SLICE.from);

/** The realistic interface in the light appearance (the studio cut's look), over version 5's desktop picture (wallpaper.tsx). */
export const LOOK: Look = { appearance: "light", wallpaper: WALLPAPER, desk: DESK_GLASS.macbook, clickRing: true, launchStage: true, subpixel: true };

const Film: React.FC = () => {
  const t = useT();
  const view = viewPath(t, SWITCH_VIEW);
  return (
    <AbsoluteFill>
      <Stage3D view={view} app={switchApp(t)} under={switchUnder(t, view.zoom)} over={<SwitchOver t={t} zoom={view.zoom} />} />
      <Header t={t} items={SWITCH_CAPTION} />
      <Hints t={t} items={SWITCH_HINTS} />
      {/* Keeps every motion-blur sample on one compositing path (src/studio/Studio.tsx). */}
      <div style={{ position: "absolute", left: 0, top: 0, width: 2, height: 2, backdropFilter: "blur(0.5px)", WebkitBackdropFilter: "blur(0.5px)" }} />
    </AbsoluteFill>
  );
};

export type V5Props = { samples?: number };

export const V5Switch: React.FC<V5Props> = ({ samples = SAMPLES }) => (
  <WindowDetail.Provider value>
    <RealLook.Provider value={LOOK}>
      <AbsoluteFill style={{ background: "#000" }}>
        <MotionBlur samples={samples} origin={SLICE.from}>
          <Film />
        </MotionBlur>
      </AbsoluteFill>
    </RealLook.Provider>
  </WindowDetail.Provider>
);
