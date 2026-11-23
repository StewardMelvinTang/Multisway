import React from "react";
import { Composition, Folder } from "remotion";
import "./fonts";
import { Hero, HERO } from "./loops/Hero";
import { StackSwitch, STACK_SWITCH } from "./loops/StackSwitch";
import { TabDrag, TAB_DRAG } from "./loops/TabDrag";
import { ShiftSnap, SHIFT_SNAP } from "./loops/ShiftSnap";
import { LinkedResize, LINKED_RESIZE } from "./loops/LinkedResize";
import { EndCardScene, Promo, PROMO_FRAMES, sceneComposition } from "./promo/Promo";
import { Hook, More, SCENES, Stacks, TabBarScene, TabDragScene, Zones } from "./promo/scenes";

// Page loops are 16:10 to match Website/CLIPS.md; the promo is 1920×1080. All at 30 fps.
const promoScenes: [string, React.FC, number][] = [
  ["promo-1-hook", sceneComposition(Hook), SCENES.hook],
  ["promo-2-zones", sceneComposition(Zones), SCENES.zones],
  ["promo-3-stacks", sceneComposition(Stacks), SCENES.stacks],
  ["promo-4-tab-bar", sceneComposition(TabBarScene), SCENES.tabBar],
  ["promo-5-tab-drag", sceneComposition(TabDragScene), SCENES.tabDrag],
  ["promo-6-layouts", sceneComposition(More), SCENES.more],
  ["promo-7-end", sceneComposition(EndCardScene), SCENES.end],
];

export const RemotionRoot: React.FC = () => {
  return (
    <>
      <Composition id="promo" component={Promo} width={1920} height={1080} fps={30} durationInFrames={PROMO_FRAMES} />
      <Folder name="Promo-Scenes">
        {promoScenes.map(([id, Scene, frames]) => (
          <Composition key={id} id={id} component={Scene} width={1920} height={1080} fps={30} durationInFrames={frames} />
        ))}
      </Folder>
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
