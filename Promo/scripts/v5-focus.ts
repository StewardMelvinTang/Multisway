// The lens focus of every film frame that has one (src/v5/focus.ts), for v5-focus.py:
//   bun scripts/v5-focus.ts [clip] > focus.json        { "1104": { soft, c, r, reach, chips }, ... }
// (Outside a browser the font loader fails after the line is printed; the exit status says nothing.)
import { focusAt } from "../src/v5/focus";
import { FPS, TPS } from "../src/v5/time";
import { FRAMES } from "../src/v5/timeline";
import { clipFocus, clipFrames, CLIPS, type ClipId } from "../src/v5/clips";

const round = (_: string, v: unknown) => (typeof v === "number" ? +v.toFixed(3) : v);
const out: Record<string, unknown> = {};
const clip = process.argv[2] as ClipId | undefined;
for (let f = 0; f < (clip ? clipFrames(clip) : FRAMES); f++) {
  const t = (f * TPS) / FPS, q = clip ? clipFocus(clip, CLIPS[clip].from + t) : focusAt(t);
  if (q) out[f] = q;
}
console.log(JSON.stringify(out, round));
