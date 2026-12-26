import React from "react";
import { AbsoluteFill } from "remotion";
import { useT } from "../lib/time";
import { RealLook } from "../explore/real/look";
import { WindowDetail } from "../stage/Window";
import { MotionBlur, SAMPLES } from "./blur";
import { viewPath } from "./camera";
import { Header, Hints } from "./kit";
import { Stage3D } from "./Stage3D";
import { LOOK, type V5Props } from "./V5Switch";
import { OK, OPEN_VIEW, openApp, openFade, OpeningLines, openOver, openUnder } from "./open";
import { STACK_CAPTION, STACK_HINTS, STACK_VIEW, stackApp, stackOver, stackUnder } from "./stack";
import { FPS, framesOf } from "./time";
import { bar } from "./timeline";

// Composition `v5-open-stack`: film bars 1 to 14 (0 to 24.8 s) of version 5, the opening, the drop,
// the title and the Stack chapter, on the light plate world, plus 1 s of
// the Switch chapter's start (the camera at rest) so the hand-over can be checked. Put together as
// V5Switch.tsx is: <MotionBlur> draws <Film> once per sub-frame sample under the v5 clock (film T).

export const OPEN_STACK_SLICE = { from: 0, to: bar(15) + 30 };
export const V5_OPEN_STACK_FRAMES = framesOf(OPEN_STACK_SLICE.to - OPEN_STACK_SLICE.from);
export const V5_OPEN_STACK_FPS = FPS;

const VIEW = [...OPEN_VIEW, ...STACK_VIEW];

const Film: React.FC = () => {
  const t = useT();
  const view = viewPath(t, VIEW);
  const opening = t < OK.end;
  const fade = openFade(t);
  return (
    <AbsoluteFill>
      <Stage3D
        view={view}
        app={opening ? openApp(t) : stackApp(t)}
        under={opening ? openUnder(t) : stackUnder(t, view.zoom)}
        over={<>{opening ? openOver(t) : stackOver(t, view.zoom)}</>}
      />
      <OpeningLines t={t} />
      <Header t={t} items={STACK_CAPTION} />
      <Hints t={t} items={STACK_HINTS} />
      {fade > 0.001 && <AbsoluteFill style={{ background: "#000", opacity: fade }} />}
      {/* Keeps every motion-blur sample on one compositing path (src/studio/Studio.tsx). */}
      <div style={{ position: "absolute", left: 0, top: 0, width: 2, height: 2, backdropFilter: "blur(0.5px)", WebkitBackdropFilter: "blur(0.5px)" }} />
    </AbsoluteFill>
  );
};

export const V5OpenStack: React.FC<V5Props> = ({ samples = SAMPLES }) => (
  <WindowDetail.Provider value>
    <RealLook.Provider value={LOOK}>
      <AbsoluteFill style={{ background: "#000" }}>
        <MotionBlur samples={samples} origin={OPEN_STACK_SLICE.from}>
          <Film />
        </MotionBlur>
      </AbsoluteFill>
    </RealLook.Provider>
  </WindowDetail.Provider>
);
