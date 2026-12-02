import { bar } from "../lib/time";

// The launch cut starts the music two bars (4 s) into the track, so the track's first lift lands at
// 0:04 instead of 0:08. The offset is a whole number of bars, so `beat()` and `bar()` from
// lib/time.ts still give the beat grid: bar n of this cut is bar n + 2 of the track.
export const MUSIC_SKIP_SECONDS = 4;

export type ChapterItem = { at: number; out: number; word: string; rest: string };

/** Section starts in T (30 fps frames). The track lifts at bars 3, 11 and 27 of this cut. */
// The landing page's feature clips and the poster are cut from fixed times in bars 3–25
// (scripts/render-page-media.sh). The Move section is three bars, so the display becomes a laptop at
// bar 26 and the monitor's three windows snap in on the biggest lift (bar 27). The end card arrives
// on the next four-bar phrase (bar 31) and the click two bars later.
export const T = {
  flip: bar(3),
  stack: bar(5),
  switch: bar(11),
  shape: bar(17),
  move: bar(23),
  /** The display becomes a laptop and the monitor joins it; its windows snap in on the biggest lift. */
  displays: bar(26),
  touch: bar(28),
  end: bar(31),
  click: bar(33),
  stop: bar(35) + 20,
};

/** The sentence above the display, chapter by chapter. */
export const CHAPTERS: ChapterItem[] = [
  { at: T.stack + 8, out: T.switch - 12, word: "Stack", rest: "windows from any app." },
  { at: T.switch + 2, out: T.shape - 12, word: "Switch", rest: "in place." },
  { at: T.shape + 2, out: T.move - 10, word: "Shape", rest: "the layout." },
  { at: T.move + 2, out: T.displays - 10, word: "Move", rest: "and resize from anywhere." },
  { at: T.displays + 4, out: T.touch - 14, word: "Each display", rest: "keeps its own layout." },
  { at: T.touch + 2, out: T.end - 16, word: "Tap and drag", rest: "on a touchscreen Mac." },
];
