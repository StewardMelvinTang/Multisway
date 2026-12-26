// The studio cut's clock and chapter grid. A pure module (no React, no Remotion), so the camera and
// the cue export can import it outside the renderer.
//
// The music is 136 BPM and one beat is 15 T, so one T is 1/34 s (the old cut ran T at 30 per
// second). Every scene keeps its old T constants and plays 13.3 % faster. Bar n starts at
// 7.41 + 60 (n - 1) T, the same numbers as the old cut: the music bed is edited so its beats land
// there (picture bar 3 = the drop = 3.747 s).

/** T per second. */
export const TPS = 34;
export const FPS = 60;
export const BEAT = 15;
export const BAR = 60;
export const HALF = BEAT / 2;
export const BEAT0 = 7.41;
/** Start of beat n (0-based) of the whole film. */
export const beat = (n: number) => BEAT0 + n * BEAT;
/** Start of bar n (1-based). */
export const bar = (n: number) => BEAT0 + (n - 1) * BAR;
/** Bar n, beat b, both counted from 1: bb(2, 4.5) is the "and" of beat 4 of bar 2. */
export const bb = (n: number, b: number) => bar(n) + (b - 1) * BEAT;
/** One output frame (60 fps) in T. */
export const FRAME = TPS / FPS;
/** Seconds of a time in T. */
export const sec = (t: number) => t / TPS;

/** Section starts in T. The grid is the old cut's: flip bar 3, Stack 5, Switch 11, Shape 17, Move 23. */
export const T = {
  flip: bar(3),
  stack: bar(5),
  switch: bar(11),
  shape: bar(17),
  move: bar(23),
  /** The camera pulls out and the Studio Display is revealed; its windows snap in on bar 27. */
  displays: bar(26),
  touch: bar(28),
  end: bar(31),
  click: bar(33),
  /**
   * The film's last T: bar 34 + 26 T = 2013.41 T = 59.218 s. The music has faded by 58.24 s,
   * so the picture holds the end card for about one second of silence.
   */
  stop: bar(34) + 26,
};

/** The film's length in frames at 60 fps. */
export const FRAMES = Math.ceil((T.stop / TPS) * FPS);

/** A chapter's sentence above the display: the first word emphasised. */
export type ChapterItem = { word: string; rest: string };

/**
 * The sentence of each chapter, wording as in the old cut. When each one comes and goes, and how,
 * is choreography: camera.ts, `CAPTIONS`.
 */
export const CHAPTERS = {
  stack: { word: "Stack", rest: "windows from any app." },
  switch: { word: "Switch", rest: "in place." },
  shape: { word: "Shape", rest: "the layout." },
  move: { word: "Move", rest: "and resize from anywhere." },
  displays: { word: "Each display", rest: "keeps its own layout." },
  touch: { word: "Tap and drag", rest: "on a touchscreen Mac." },
} satisfies Record<string, ChapterItem>;
