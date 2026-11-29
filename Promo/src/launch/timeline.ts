import { bar } from "../lib/time";

// The launch cut starts the music two bars (4 s) into the track, so the track's first lift lands at
// 0:04 instead of 0:08. The offset is a whole number of bars, so `beat()` and `bar()` from
// lib/time.ts still give the beat grid: bar n of this cut is bar n + 2 of the track.
export const MUSIC_SKIP_SECONDS = 4;

export type ChapterItem = { at: number; out: number; word: string; rest: string };

/** Section starts in T (30 fps frames). The track lifts at bars 3, 11 and 27 of this cut. */
// The end card arrives at bar 25, straight after the two displays, and the click lands on bar 27.
export const T = {
  flip: bar(3),
  stack: bar(5),
  switch: bar(11),
  shape: bar(17),
  displays: bar(23),
  end: bar(25),
  /** The cursor clicks the button on the biggest lift. */
  click: bar(27),
  stop: bar(29) + 20,
};

/** The sentence above the display, chapter by chapter. */
export const CHAPTERS: ChapterItem[] = [
  { at: T.stack + 8, out: T.switch - 12, word: "Stack", rest: "windows from any app." },
  { at: T.switch + 2, out: T.shape - 12, word: "Switch", rest: "in place." },
  { at: T.shape + 2, out: T.displays - 10, word: "Shape", rest: "the layout." },
  { at: T.displays + 4, out: T.displays + 94, word: "Each display", rest: "keeps its own layout." },
];
