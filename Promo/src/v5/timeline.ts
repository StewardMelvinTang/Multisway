// Version 5 music timeline. Pure data, no imports.
// Film time unit T = 1/30 s. Track: "Try Me", 136 BPM; one film bar = one bar of music.
// The film's first downbeat (film bar 1) is at T 3 (0.1 s): the bed fades in from zero over the first 80 ms.
// Film bars 1 to 34:4.5 play file bars 4 to 37:4.5; one edit (push to identical push, 8 bars) at 34:4.5;
// film bars 35 to 42 play file bars 46 to 53 (A', B'). B' closes on two stop hits (42:3.5, 42:4), and the song rings out from
// there to the film's end: the band's own last hits are the film's.
//
// Where the ear hears the beat: the song's strongest accents are the pushes, an eighth before the bar (x:4.5), and 2, 3, 3.5 inside
// it, seldom the downbeat. What touches, lands or locks sits on one of them.

export const BAR = 52.941176; // T per bar (1.764706 s)
export const BEAT = BAR / 4; // 13.235294 T
export const FIRST_DOWNBEAT = 3; // T of film bar 1, beat 1

const counted = (n: number, beat: number) => FIRST_DOWNBEAT + (n - 1) * BAR + (beat - 1) * BEAT;
/**
 * Bars are added in two places, so that every later hit keeps its place under the picture. The bars keep their numbers: what lies after a cut
 * simply comes later. (The song itself is whole.)
 *
 * - After film bar 12, four bars (`added`), for the scene in which an app is taken out of its stack. The song plays one whole phrase again
 *   there, bars 9 to 12, so that each step of the scene has time to be followed.
 *   It goes back at 12:2, so from there on bar 12 has bar 8's accents: 2, 3.5 and the push 4.5.
 * - After film bar 34, two bars (`more`), for the message that is sent before Touch, and for a pause after it. The song goes
 *   on through its own next bar there, and then plays bar 34 again.
 */
export const CUT = counted(13, 1);
export const ADDED = 4 * BAR;
const CUT2 = counted(35, 1);
export const MORE = 2 * BAR;
/** T at which film bar n (1-based) beat `beat` (1-based, fractional allowed: 4.5 = the "and" of 4) starts. */
export const bar = (n: number, beat = 1) => {
  const t = counted(n, beat);
  return t < CUT - 1e-6 ? t : t < CUT2 - 1e-6 ? t + ADDED : t + ADDED + MORE;
};
/** The same in the bars added after bar 12, and in those added after bar 34. */
export const added = (n: 1 | 2 | 3 | 4, beat = 1) => CUT + (n - 1) * BAR + (beat - 1) * BEAT;
export const more = (n: 1 | 2, beat = 1) => CUT2 + ADDED + (n - 1) * BAR + (beat - 1) * BEAT;
/** Where time was put in (T of the film as it is now), and how much: the camera's drift stands still there (camera.ts). */
export const GAPS: [at: number, long: number][] = [[CUT, ADDED], [CUT2 + ADDED, MORE]];

export const T = {
  open: 0,
  launch: bar(4, 2), // 808 + crash in the stop-time bar
  drop: bar(4, 4.5), // the 808 push into the first full-band bar: the drop the ear hears (the windows land)
  title: bar(5, 3), // the title is complete: "This is" stood on 5:2, the icon on 5:2.5
  stack: bar(7),
  switch: bar(15),
  shape: bar(21), // B section, hats out
  card: bar(27, 3), // type screen "Move and resize from anywhere." starts in true silence
  move: bar(29), // band back
  files: bar(32, 4.5), // the push into bar 33: the tab bars become pills, the Files demo starts
  touch: bar(35),
  displays: bar(39),
  away: bar(40, 3.5), // the last camera move sets out, on the hit; it takes 66 T
  end: bar(42, 4), // the song's last stop hit (it sounds 26 ms early: end.tsx): the end card is complete
  click: bar(44, 3), // the button is pressed, in the ring-out
  stop: 2718, // last frame boundary of the film (90.6 s)
} as const;

export const FRAMES = 5436; // film length at 60 fps
export const LAST_HIT = bar(42, 4); // T: from here the music only rings out


/** Musical moments a picture event should land on, in order. t in T. */
export const HOOKS: { t: number; what: string }[] = [
  { t: bar(4), what: "stop hit: pile-up freezes" },
  { t: bar(4, 2), what: "808 + crash: windows launch" },
  { t: bar(4, 3), what: "silence: windows in the air" },
  { t: bar(4, 4.5), what: "808 push, the loudest sound so far: the windows land" },
  { t: bar(5, 3), what: "808 hit: the title is complete" },
  { t: bar(6, 2), what: "808 hit: the MacBook leaves the title" },
  { t: bar(6, 4), what: "hit out of the drop-out" },
  { t: bar(6, 4.5), what: "push into Stack" },
  { t: bar(14, 4.5), what: "push into Switch" },
  { t: bar(18, 2.5), what: "stop-time gap (Switch): the fan turns round, from Next to Previous" },
  { t: bar(18, 4.5), what: "push out of the gap: Previous again" },
  { t: bar(20, 4.5), what: "push into B, hats gone" },
  { t: bar(26, 3.5), what: "stop hit 1: the split lands" },
  { t: bar(26, 4), what: "stop hit 2" },
  { t: bar(27, 3), what: "true silence" },
  { t: bar(28, 3), what: "pickup kick 1 out of true silence: the pointer takes the divider" },
  { t: bar(28, 3.5), what: "pickup kick 2: a harder pull" },
  { t: bar(28, 4), what: "pickup kick 3: and another" },
  { t: bar(28, 4.5), what: "push: the divider is let go at the left edge" },
  { t: bar(29), what: "band back" },
  { t: bar(30, 4), what: "hit out of the drop-out: the carried window is set down" },
  { t: bar(32, 4.5), what: "push into Files" },
  { t: bar(34, 3.5), what: "hit out of the drop-out: the file is dropped" },
  { t: bar(36, 4.5), what: "push into B' (hats leave)" },
  { t: bar(38, 4.5), what: "push into Displays" },
  { t: bar(39, 2), what: "808 hit: the three zones of the second display light up" },
  { t: bar(39, 3), what: "808 hit: its first window" },
  { t: bar(39, 3.5), what: "808 hit: second" },
  { t: bar(39, 4), what: "clap: third, and the phrase is over" },
  { t: bar(40, 3.5), what: "808 hit: the camera sets out for the end card" },
  { t: bar(41, 2), what: "808 hit: the app's icon stands" },
  { t: bar(41, 3.5), what: "808 hit: its last window swings in, and the name comes out" },
  { t: bar(42, 3.5), what: "stop hit 1: the end card's name and line are there" },
  { t: bar(42, 4), what: "stop hit 2, the last: the button has landed" },
];
