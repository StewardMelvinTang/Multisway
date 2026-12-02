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
import { PageLoop, pageLoopFrames, pageLoopMetadata, type PageLoopProps } from "./launch/page";

// Page loops are 16:10 at 30 fps to match Website/CLIPS.md; the promo is 1920×1080 at 60 fps.
export const RemotionRoot: React.FC = () => {
  return (
    <>
      <Composition id="launch" component={Launch} width={1920} height={1080} fps={LAUNCH_FPS} durationInFrames={LAUNCH_FRAMES} defaultProps={{ audio: "all" as const, blur: true }} />
      {/* The landing page's feature loops: one chapter of the launch cut on the page's light or dark background (src/launch/page.tsx). */}
      <Composition id="page-loop" component={PageLoop} width={1920} height={1080} fps={LAUNCH_FPS} durationInFrames={pageLoopFrames("stack")} defaultProps={{ clip: "stack", theme: "light" } as PageLoopProps} calculateMetadata={pageLoopMetadata} />
      <Composition id="promo" component={Promo} width={1920} height={1080} fps={PROMO_FPS} durationInFrames={PROMO_FRAMES} />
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
