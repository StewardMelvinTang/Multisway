// Writes the studio cut's cue list (src/studio/cues.ts) as JSON for the offline mixer.
//
//   bun scripts/export-studio-cues.ts [out.json]        (default: stdout)
//
// Output: {"cues": [{"t": seconds, "s": effect name, "g": gain, ...}, ...], "music_lowpass": [[seconds, Hz], ...]},
// sorted by time, the format the mixer reads. Times are converted from T at 34 per second
// (src/studio/timeline.ts) and kept to 0.01 ms. A cue's optional fields pass through: "n" (what it
// marks), "x" (the picture's event time before the visible-frame bias, seconds), "v" (start, arrive, swell or music:
// how the cue relates to the picture), "duck" (the mixer's ducking key) and "hp" (a high-pass for that
// cue, Hz), "tail" (a fade over the file's last seconds), "fam" (the cue's family, for the level checks), "box" (a
// landing's object at rest, frame px x, y, w, h), "rest_f" (the frame cues.ts found it at rest, for the landing check)
// and "pbox" (frame px round the pointer at a press, for the frame check).
// Also "length": the film's length in seconds (timeline.ts FRAMES / FPS). Every effect name is checked against src/studio/sfx.gen.ts.
import { writeFileSync } from "node:fs";
import { CUES, LEVELS, MUSIC_LOWPASS } from "../src/studio/cues";
import { STUDIO_SFX } from "../src/studio/sfx.gen";
import { FPS, FRAMES, TPS, T } from "../src/studio/timeline";

const out = process.argv[2];
const bad = CUES.filter((c) => !(c.s in STUDIO_SFX));
if (bad.length) {
  console.error(`unknown effects: ${[...new Set(bad.map((c) => c.s))].join(", ")}`);
  process.exit(1);
}
const late = CUES.filter((c) => c.t < 0 || c.t > T.stop);
if (late.length) console.error(`warning: ${late.length} cue(s) outside the film (0..${T.stop} T)`);
const sec = (t: number) => Math.round((t / TPS) * 1e5) / 1e5;
const cues = [...CUES]
  .sort((a, b) => a.t - b.t)
  .map((c) => ({
    t: sec(c.t),
    s: c.s,
    g: Math.round(c.g * 1e4) / 1e4,
    ...(c.n ? { n: c.n } : {}),
    ...(c.x !== undefined ? { x: sec(c.x) } : {}),
    ...(c.v ? { v: c.v } : {}),
    ...(c.duck !== undefined ? { duck: c.duck } : {}),
    ...(c.hp ? { hp: c.hp } : {}),
    ...(c.tail ? { tail: c.tail } : {}),
    ...(c.fam ? { fam: c.fam } : {}),
    ...(c.box ? { box: c.box.map((v) => Math.round(v * 10) / 10) } : {}),
    ...(c.restF !== undefined ? { rest_f: c.restF } : {}),
    ...(c.pbox ? { pbox: c.pbox.map((v) => Math.round(v * 10) / 10) } : {}),
  }));
const music_lowpass = MUSIC_LOWPASS.map(([t, hz]) => [sec(t), hz]);
// The film's length in seconds (whole frames), so the mix ends exactly with the picture.
const length = FRAMES / FPS;
const json = JSON.stringify({ length, levels: LEVELS, cues, music_lowpass }, null, 1) + "\n";
if (out) {
  writeFileSync(out, json);
  console.error(`${cues.length} cues -> ${out}`);
} else process.stdout.write(json);
