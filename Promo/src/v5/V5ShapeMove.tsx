import React from "react";
import { AbsoluteFill } from "remotion";
import { useT } from "../lib/time";
import { FONT } from "../theme";
import { RealLook } from "../explore/real/look";
import { WindowDetail } from "../stage/Window";
import { MotionBlur, SAMPLES } from "./blur";
import { viewPath } from "./camera";
import { Header, Hints, INK } from "./kit";
import { Stage3D } from "./Stage3D";
import { LOOK } from "./V5Switch";
import { SHAPE_CAPTION, SHAPE_END, SHAPE_HINTS, SHAPE_VIEW, shapeApp, shapeLife, shapeUnder } from "./shape";
import { MOVE_CAPTION, MOVE_END, MOVE_HINTS, MOVE_VIEW, moveApp, moveUnder } from "./move";
import { bar } from "./timeline";
import { FRAME, framesOf } from "./time";

// Composition `v5-shape-move`: Shape (film bars 21 to 27:3) and Move (29 to 34) on the light plate
// world, as V5Switch.tsx assembles Switch. The type screen between them (27:3 to 29)
// is stood in for by a plain light card with its sentence, so the slice runs in
// film time without a hole.

const MOVE_START = bar(29);
/** On the film's 1/60 s frame grid (FRAME), so the slice's frames are the film's frames (move.tsx `frameLayout`). */
export const SHAPE_MOVE_SLICE = { from: Math.round((bar(21) - 30) / FRAME) * FRAME, to: MOVE_END + 15 };
export const V5_SHAPE_MOVE_FRAMES = framesOf(SHAPE_MOVE_SLICE.to - SHAPE_MOVE_SLICE.from);

const StandIn: React.FC = () => (
  <AbsoluteFill style={{ background: "#ECEBEA", alignItems: "center", justifyContent: "center", fontFamily: FONT }}>
    <div style={{ fontSize: 84, fontWeight: 600, letterSpacing: "-0.035em", color: INK }}>Move and resize from anywhere.</div>
    <div style={{ position: "absolute", bottom: 40, fontSize: 18, color: "rgba(0,0,0,0.35)" }}>type screen stand-in (not part of this slice's work)</div>
  </AbsoluteFill>
);

const Film: React.FC = () => {
  const t = useT();
  if (t >= SHAPE_END && t < MOVE_START) return <StandIn />;
  const shape = t < SHAPE_END;
  const view = shape ? viewPath(t, SHAPE_VIEW, shapeLife(t)) : viewPath(t, MOVE_VIEW);
  return (
    <AbsoluteFill>
      <Stage3D view={view} app={shape ? shapeApp(t) : moveApp(t)} under={shape ? shapeUnder(t, view.zoom) : moveUnder(t, view.zoom)} />
      <Header t={t} items={[...SHAPE_CAPTION, ...MOVE_CAPTION]} />
      <Hints t={t} items={[...SHAPE_HINTS, ...MOVE_HINTS]} />
      <div style={{ position: "absolute", left: 0, top: 0, width: 2, height: 2, backdropFilter: "blur(0.5px)", WebkitBackdropFilter: "blur(0.5px)" }} />
    </AbsoluteFill>
  );
};

export const V5ShapeMove: React.FC<{ samples?: number }> = ({ samples = SAMPLES }) => (
  <WindowDetail.Provider value>
    <RealLook.Provider value={LOOK}>
      <AbsoluteFill style={{ background: "#000" }}>
        <MotionBlur samples={samples} origin={SHAPE_MOVE_SLICE.from}>
          <Film />
        </MotionBlur>
      </AbsoluteFill>
    </RealLook.Provider>
  </WindowDetail.Provider>
);
