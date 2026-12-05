import React from "react";
import { AbsoluteFill, useCurrentFrame, useVideoConfig, type CalculateMetadataFunction } from "remotion";
import { BASE_FPS, TimeOverride } from "../lib/time";
import { lerp } from "../lib/motion";
import { WindowDetail } from "../stage/Window";
import { viewAt } from "./camera";
import { CAMERA_EASE, Hints } from "./kit";
import { appAt, HINTS, LaptopScenes, LAUNCH_FPS, PAGE_HINTS } from "./Launch";
import { PageMove } from "./move";
import { PageLook, Space, type View } from "./space";
import { T } from "./timeline";

// The landing page's feature loops. Each is one chapter of the launch cut, drawn on the page's own
// background colour (light or dark), with no chapter header and no coloured light round the display,
// so the clip sits on the page as if it were part of it. It loops without a fade:
//   1. the chapter plays as in the launch cut, camera and all;
//   2. the picture holds while the camera eases back to where it was on the first frame;
//   3. with the camera still, the windows dissolve back to how they were on the first frame.
// The last frame is then the first, and the clip starts again. scripts/render-page-loops.sh renders
// them and cuts the header strip off the top, as for the earlier clips.

export type PageTheme = "light" | "dark";
export type PageClip = "stack" | "switch" | "shape" | "move";

/** The page's background (Website/styles.css, --bg). */
export const PAGE_BG: Record<PageTheme, string> = { light: "#F4F7FB", dark: "#0A111E" };

/**
 * Each clip's stretch of the launch cut, in T. Every stretch starts and ends while nothing on the
 * screen moves, so the loop neither freezes a moving picture nor jumps into one. Stack, Switch and
 * Shape run to one frame before the next chapter starts, after the camera has settled on that
 * chapter's framing; Switch starts on its chapter's first frame, so it opens with the camera moving
 * in. Move starts before its window opens, so the dissolve at the end reads as the window going away
 * and the loop opens it again.
 */
export const PAGE_CLIPS: Record<PageClip, { from: number; to: number }> = {
  stack: { from: 9.2 * 30, to: T.switch - 1 },
  switch: { from: T.switch, to: T.shape - 1 },
  shape: { from: 32.92 * 30, to: T.move - 1 },
  move: { from: 44.36 * 30, to: 49.9 * 30 },
};
/** How long the camera takes to go back, and how long the windows take to dissolve (T). */
const RETURN = 36;
const DISSOLVE = 18;

export type PageLoopProps = { clip: PageClip; theme: PageTheme };

export const pageLoopFrames = (clip: PageClip) => {
  const c = PAGE_CLIPS[clip];
  return Math.round(((c.to - c.from + RETURN + DISSOLVE) * LAUNCH_FPS) / BASE_FPS);
};

export const pageLoopMetadata: CalculateMetadataFunction<PageLoopProps> = ({ props }) => ({
  durationInFrames: pageLoopFrames(props.clip),
});

/** Between two views: zoom geometrically, everything else in a straight line. */
function mix(a: View, b: View, p: number): View {
  return {
    x: lerp(a.x, b.x, p),
    y: lerp(a.y, b.y, p),
    zoom: a.zoom * (b.zoom / a.zoom) ** p,
    z: lerp(a.z ?? 0, b.z ?? 0, p),
    rx: lerp(a.rx, b.rx, p),
    ry: lerp(a.ry, b.ry, p),
    sx: lerp(a.sx, b.sx, p),
    sy: lerp(a.sy, b.sy, p),
  };
}

/** The whole frame at launch-cut time `t`, seen from `view`: background, laptop screen and hint chip. */
const Frame: React.FC<{ t: number; view: View; bg: string; opacity?: number }> = ({ t, view, bg, opacity = 1 }) => (
  <TimeOverride.Provider value={t}>
    {/* isolate: windows and the hint chip carry z-indexes, which would otherwise paint the outgoing
        frame's over the incoming one during the dissolve and drop them only when the loop wraps. */}
    <AbsoluteFill style={{ background: bg, opacity, isolation: "isolate" }}>
      <Space view={view} app={appAt(t)} device="laptop" frame={0}>
        <LaptopScenes t={t} zoom={view.zoom} />
      </Space>
      <Hints t={t} items={React.useContext(PageMove) ? PAGE_HINTS : HINTS} />
    </AbsoluteFill>
  </TimeOverride.Provider>
);

export const PageLoop: React.FC<PageLoopProps> = ({ clip, theme }) => {
  const { fps } = useVideoConfig();
  const s = (useCurrentFrame() * BASE_FPS) / fps;
  const { from, to } = PAGE_CLIPS[clip];
  const bg = PAGE_BG[theme];
  const len = to - from;
  const first = viewAt(from);
  let body: React.ReactNode;
  if (s <= len) {
    body = <Frame t={from + s} view={viewAt(from + s)} bg={bg} />;
  } else if (s <= len + RETURN) {
    body = <Frame t={to} view={mix(viewAt(to), first, CAMERA_EASE((s - len) / RETURN))} bg={bg} />;
  } else {
    // Each layer is opaque (background included), so the dissolve is an exact mix of the two frames
    // and ends on exactly the first one.
    const p = Math.min(1, (s - len - RETURN) / DISSOLVE);
    const q = p * p * (3 - 2 * p);
    body = (
      <>
        <Frame t={to} view={first} bg={bg} />
        <Frame t={from} view={first} bg={bg} opacity={q} />
      </>
    );
  }
  return (
    <PageMove.Provider value={clip === "move"}>
    <PageLook.Provider value>
      <WindowDetail.Provider value>
        <AbsoluteFill style={{ background: bg }}>{body}</AbsoluteFill>
      </WindowDetail.Provider>
    </PageLook.Provider>
    </PageMove.Provider>
  );
};
