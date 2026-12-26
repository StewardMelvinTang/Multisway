import React from "react";
import { Composition, Folder } from "remotion";
import "./fonts";
import { Hero, HERO } from "./loops/Hero";
import { StackSwitch, STACK_SWITCH } from "./loops/StackSwitch";
import { TabDrag, TAB_DRAG } from "./loops/TabDrag";
import { ShiftSnap, SHIFT_SNAP } from "./loops/ShiftSnap";
import { LinkedResize, LINKED_RESIZE } from "./loops/LinkedResize";
import { Promo, PROMO_FPS, PROMO_FRAMES } from "./promo/Promo";
import { Launch, LAUNCH_FPS, LAUNCH_FRAMES } from "./launch/Launch";
import { LaunchReal } from "./launch/LaunchReal";
import { PageLoop, pageLoopFrames, pageLoopMetadata, type PageLoopProps } from "./launch/page";
import { Studio, STUDIO_FPS, STUDIO_FRAMES, type StudioProps } from "./studio/Studio";
import { V5Apps, type V5AppsProps } from "./v5/V5Apps";
import { V5Glass } from "./v5/V5Glass";
import { V5Switch, V5_FPS, V5_SWITCH_FRAMES, type V5Props } from "./v5/V5Switch";
import { V5ShapeMove, V5_SHAPE_MOVE_FRAMES } from "./v5/V5ShapeMove";
import { V5OpenStack, V5_OPEN_STACK_FRAMES } from "./v5/V5OpenStack";
import { Clip, CLIP_FPS, CLIP_H, CLIP_W, clipFrames, CLIPS, ClipSub, clipSubMetadata, type ClipId, type ClipSubProps } from "./v5/clips";
import { V5, V5_FRAMES, V5Slice, V5_SLICES, V5Sub, v5SubMetadata, sliceFrames, type V5FilmProps, type V5SubProps } from "./v5/V5";

// Page loops are 16:10 at 30 fps to match Website/CLIPS.md; the promo is 1920×1080 at 60 fps.
export const RemotionRoot: React.FC = () => {
  return (
    <>
      <Composition id="launch" component={Launch} width={1920} height={1080} fps={LAUNCH_FPS} durationInFrames={LAUNCH_FRAMES} defaultProps={{ audio: "all" as const, blur: true }} />
      {/* The same launch cut with the realistic macOS interface on its screens (src/launch/LaunchReal.tsx). */}
      <Composition id="launch-real" component={LaunchReal} width={1920} height={1080} fps={LAUNCH_FPS} durationInFrames={LAUNCH_FRAMES} defaultProps={{ audio: "all" as const, blur: true }} />
      {/* The landing page's feature loops: one chapter of the launch cut on the page's light or dark background (src/launch/page.tsx). */}
      <Composition id="page-loop" component={PageLoop} width={1920} height={1080} fps={LAUNCH_FPS} durationInFrames={pageLoopFrames("stack")} defaultProps={{ clip: "stack", theme: "light" } as PageLoopProps} calculateMetadata={pageLoopMetadata} />
      <Composition id="promo" component={Promo} width={1920} height={1080} fps={PROMO_FPS} durationInFrames={PROMO_FRAMES} />
      {/* The studio cut: the launch cut's story on a rendered light studio, one 2D camera (src/studio/). */}
      <Composition id="studio" component={Studio} width={1920} height={1080} fps={STUDIO_FPS} durationInFrames={STUDIO_FRAMES} defaultProps={{ audio: "auto", blur: "always", samples: 11 } as StudioProps} />
      {/* Version 5, first slice: the Switch chapter's 3D fan on the light plate world (src/v5/). */}
      <Composition id="v5-switch" component={V5Switch} width={1920} height={1080} fps={V5_FPS} durationInFrames={V5_SWITCH_FRAMES} defaultProps={{ samples: 21 } as V5Props} />
      {/* Version 5: the glass bars over the bare wallpaper, to judge a wallpaper (no scene of the film). */}
      <Composition id="v5-glass" component={V5Glass} width={1440} height={946} fps={V5_FPS} durationInFrames={1} />
      {/* Version 5: the stand-in apps' windows, flat, to judge their layout (no scene of the film). */}
      <Composition id="v5-apps" component={V5Apps} width={1440} height={946} fps={V5_FPS} durationInFrames={1} defaultProps={{ wins: [["gallery", 280, 46, 880, 860]] } as V5AppsProps} />
      {/* Version 5: the Shape and Move chapters (src/v5/shape.tsx, move.tsx). */}
      <Composition id="v5-shape-move" component={V5ShapeMove} width={1920} height={1080} fps={V5_FPS} durationInFrames={V5_SHAPE_MOVE_FRAMES} defaultProps={{ samples: 21 } as V5Props} />
      {/* Version 5: the opening, the drop, the title and the Stack chapter (src/v5/open.tsx, stack.tsx). */}
      <Composition id="v5-open-stack" component={V5OpenStack} width={1920} height={1080} fps={V5_FPS} durationInFrames={V5_OPEN_STACK_FRAMES} defaultProps={{ samples: 21 } as V5Props} />
      {/* Version 5: the whole film (src/v5/V5.tsx, chapters in src/v5/chapters.ts), and review slices of it. */}
      <Composition id="v5" component={V5} width={1920} height={1080} fps={V5_FPS} durationInFrames={V5_FRAMES} defaultProps={{ samples: 11, blur: "fixed" } as V5FilmProps} />
      <Composition id="v5-card" component={V5Slice} width={1920} height={1080} fps={V5_FPS} durationInFrames={sliceFrames(V5_SLICES.card)} defaultProps={{ slice: "card" as const, samples: 11, blur: "fixed" as const }} />
      <Composition id="v5-touch-displays" component={V5Slice} width={1920} height={1080} fps={V5_FPS} durationInFrames={sliceFrames(V5_SLICES["touch-displays"])} defaultProps={{ slice: "touch-displays" as const, samples: 11, blur: "fixed" as const }} />
      <Composition id="v5-sub" component={V5Sub} width={1920} height={1080} fps={V5_FPS} durationInFrames={1} defaultProps={{ slice: "film", jobs: [[0, 0, 1]] } as V5SubProps} calculateMetadata={v5SubMetadata} />
      <Composition id="v5-end" component={V5Slice} width={1920} height={1080} fps={V5_FPS} durationInFrames={sliceFrames(V5_SLICES.end)} defaultProps={{ slice: "end" as const, samples: 11, blur: "fixed" as const }} />
      {/* Version 5: the landing page's four clips, chapters of the film that loop (src/v5/clips.tsx). */}
      {(Object.keys(CLIPS) as ClipId[]).map((clip) => (
        <Composition key={clip} id={`v5-clip-${clip}`} component={Clip} width={CLIP_W} height={CLIP_H} fps={CLIP_FPS} durationInFrames={clipFrames(clip)} defaultProps={{ clip, samples: 11 }} />
      ))}
      <Composition id="v5-clip-sub" component={ClipSub} width={CLIP_W} height={CLIP_H} fps={CLIP_FPS} durationInFrames={1} defaultProps={{ clip: "stack", jobs: [[0, 0, 1]] } as ClipSubProps} calculateMetadata={clipSubMetadata} />
      <Folder name="Loops">
        <Composition id="hero" component={Hero} width={1920} height={1200} fps={30} durationInFrames={HERO.frames} />
        <Composition id="stack-switch" component={StackSwitch} width={1280} height={800} fps={30} durationInFrames={STACK_SWITCH.frames} />
        <Composition id="tab-drag" component={TabDrag} width={1280} height={800} fps={30} durationInFrames={TAB_DRAG.frames} />
        <Composition id="shift-snap" component={ShiftSnap} width={1280} height={800} fps={30} durationInFrames={SHIFT_SNAP.frames} />
        <Composition id="linked-resize" component={LinkedResize} width={1280} height={800} fps={30} durationInFrames={LINKED_RESIZE.frames} />
      </Folder>
    </>
  );
};
