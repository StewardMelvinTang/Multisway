import React from "react";
import type { ViewKey } from "./camera";
import { FULL } from "./camera";
import type { ChapterItem, HintItem } from "./kit";
import type { View } from "./Stage3D";
import type { WorldId } from "./worlds";
import { T } from "./timeline";
import { AbsoluteFill } from "remotion";
import { OK, OPEN_VIEW, openApp, openFade, OpeningLines, openMotion, openOver, openPlates, openStage, openUnder } from "./open";
import { STACK_CAPTION, STACK_HINTS, STACK_VIEW, stackApp, stackOver, stackUnder } from "./stack";
import { SWITCH_CAPTION, SWITCH_HINTS, SWITCH_VIEW, switchApp, SwitchOver, switchUnder } from "./switch";
import { SHAPE_CAPTION, SHAPE_HINTS, SHAPE_VIEW, shapeApp, shapeLife, shapeUnder } from "./shape";
import { MOVE_CAPTION, MOVE_HINTS, MOVE_VIEW, moveApp, moveLife, moveUnder } from "./move";
import { CARD_VIEW } from "./card";
import { FILES_CAPTION, FILES_FROM, FILES_HINTS, FILES_VIEW, filesApp, filesUnder } from "./files";
import { TOUCH_CAPTION, TOUCH_FROM, TOUCH_HINTS, TOUCH_VIEW, touchApp, touchUnder } from "./touch";
import { DISPLAYS_CAPTION, DISPLAYS_VIEW, displaysStage, ROOM, roomMotion, RoomShot } from "./displays";
import { E, END_VIEW, EndCard } from "./end";

// The film's chapters, in order (V5.tsx assembles them). Each chapter is one file in src/v5/ that
// exports what switch.tsx exports: its camera keys (ViewKey[]), caption, hint chips, the app named in
// the menu bar, and its scene in the screen's plane (`under`) and above it (`over`). Adding a chapter
// is one import above and one entry below.
//
// - `from`: the film T where its scene takes over the screen. A chapter without `under` (the type
//   screen, the end card) is drawn over the stage and leaves the screen to the chapter before it.
// - `offset`: film T minus the chapter's own T, for a chapter written on another clock (0 for every
//   chapter written in film time; its keys, captions, chips and scene are shifted by it).
// - `world`: the plate world it is shot over (worlds.ts; default A). On a change of world the plates
//   cross-fade over the first `worldFade` T of the chapter, while the camera is still on the MacBook,
//   whose screen registers in every world.
// - `screens`: the interfaces of the world's other screens (the Studio Display).
// - `frame`: drawn in frame space over everything (the type screen, the end card).
// - `stage`: false while a rendered camera move is the picture (plates.tsx: the opening's push-in, and
//   the room from Displays to the end), so the stage is not drawn at all.
// - `life`: the camera's drift (1 = the old cut's).

export type Chapter = {
  id: string;
  from: number;
  offset?: number;
  world?: WorldId;
  worldFade?: number;
  view: ViewKey[];
  caption?: ChapterItem[];
  hints?: HintItem[];
  app?: (t: number) => string;
  under?: (t: number, zoom: number) => React.ReactNode;
  over?: (t: number, zoom: number) => React.ReactNode;
  screens?: (t: number) => Partial<Record<string, React.ReactNode>>;
  frame?: (t: number, view: View, viewAt: (t: number) => View) => React.ReactNode;
  /** Draw `frame` under the captions and hints (the room's shot replaces the stage; its caption is drawn over it). */
  frameUnder?: boolean;
  stage?: (t: number) => boolean;
  life?: (t: number) => number;
  /** The fastest element's speed in the frame (px per T), for the motion blur's sample count (V5.tsx `samplesFor`). */
  motion?: (t: number, view: View) => number;
  /** A camera of its own: a view replaces the keyed path whenever it returns one, also before `from` (the end's move through the cut). */
  camera?: (t: number) => View | undefined;
};

/**
 * A chapter that is not written yet: the camera rests on the whole MacBook over an empty desktop.
 * Put `gap("id", from)` in the list in its place until the chapter's file exists.
 */
export const gap = (id: string, from: number): Chapter => ({
  id,
  from,
  view: [[from + 2, FULL]],
  app: () => "Finder",
  under: () => null,
});

export const CHAPTERS: Chapter[] = [
  {
    id: "open",
    from: T.open,
    view: OPEN_VIEW,
    app: openApp,
    under: (t) => openUnder(t),
    over: (t) => React.createElement(React.Fragment, null, ...openOver(t)),
    stage: openStage,
    motion: openMotion,
    // The rendered push-in until the stage takes over, the opening's lines and title, and the fade in from black.
    frame: (t, view) => {
      const fade = openFade(t);
      return React.createElement(
        React.Fragment,
        null,
        openPlates(t, view),
        React.createElement(OpeningLines, { t }),
        fade > 0.001 ? React.createElement(AbsoluteFill, { style: { background: "#000", opacity: fade } }) : null,
      );
    },
  },
  { id: "stack", from: OK.end, view: STACK_VIEW, caption: STACK_CAPTION, hints: STACK_HINTS, app: stackApp, under: stackUnder, over: (t, zoom) => React.createElement(React.Fragment, null, ...stackOver(t, zoom)) },
  {
    id: "switch",
    from: T.switch,
    view: SWITCH_VIEW,
    caption: SWITCH_CAPTION,
    hints: SWITCH_HINTS,
    app: switchApp,
    under: switchUnder,
    over: (t, zoom) => React.createElement(SwitchOver, { t, zoom }),
  },
  { id: "shape", from: T.shape, view: SHAPE_VIEW, caption: SHAPE_CAPTION, hints: SHAPE_HINTS, app: shapeApp, under: shapeUnder, life: shapeLife },
  // Break 1: the camera leaves the MacBook for the grid headline (titles.tsx, drawn over every chapter) and comes back.
  { id: "card", from: T.card, view: CARD_VIEW },
  { id: "move", from: T.move, view: MOVE_VIEW, caption: MOVE_CAPTION, hints: MOVE_HINTS, app: moveApp, under: moveUnder, life: moveLife },
  { id: "files", from: FILES_FROM, view: FILES_VIEW, caption: FILES_CAPTION, hints: FILES_HINTS, app: filesApp, under: filesUnder, life: moveLife },
  { id: "touch", from: TOUCH_FROM, view: TOUCH_VIEW, caption: TOUCH_CAPTION, hints: TOUCH_HINTS, app: touchApp, under: touchUnder },
  {
    id: "displays",
    // From the push into it: the stage, still Touch's, hands over to the rendered shot of the room,
    // which runs to the film's end (it is drawn under the hint chips, and under the end card).
    from: ROOM.hand.from,
    view: DISPLAYS_VIEW,
    caption: DISPLAYS_CAPTION,
    stage: displaysStage,
    motion: roomMotion,
    frame: (t, view) => React.createElement(RoomShot, { t, view }),
    frameUnder: true,
  },
  // The end starts as the shot's last camera move does (E.away), soon after the last window has locked.
  { id: "end", from: E.away, view: END_VIEW, stage: () => false, motion: roomMotion, frame: (t) => React.createElement(EndCard, { t }) },
];
