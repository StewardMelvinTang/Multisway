// The motion-blur sample count of every output frame of a v5 composition, from V5.tsx `samplesFor`
// (the camera's travel during the shutter and the fastest element's). Used by render-v5.sh
// --subframes to decide which sub-frames to render, and to project render times.
//
//   bun scripts/v5-samples.ts <origin T> <first frame> <last frame> [max samples]   -> one count per line
//   bun scripts/v5-samples.ts --stats                                              -> the whole film's distribution
//   bun scripts/v5-samples.ts camera <film|card|touch-displays|end|a clip> <first> <last> <max> -> the camera's own count per frame
import { samplesFor, V5_SLICES, viewAt } from "../src/v5/V5";
import { cameraStreak, streakCount } from "../src/v5/blur";
import { CLIPS, clipView, type ClipId } from "../src/v5/clips";
import { FRAMES } from "../src/v5/timeline";
import { FPS, TPS } from "../src/v5/time";

const args = process.argv.slice(2);
if (args[0] === "camera") {
  const slice = args[1] as keyof typeof V5_SLICES | "film" | ClipId;
  const clip = slice in CLIPS ? (slice as ClipId) : null;
  const origin = clip ? CLIPS[clip].from : slice === "film" ? 0 : V5_SLICES[slice as keyof typeof V5_SLICES].from;
  const view = clip ? (t: number) => clipView(clip, t) : viewAt;
  const [f0, f1, max] = args.slice(2).map(Number);
  const out: number[] = [];
  for (let f = f0; f <= f1; f++) out.push(streakCount(cameraStreak(view, origin + (f * TPS) / FPS), max || 21));
  console.log(out.join("\n"));
} else if (args[0] === "--stats") {
  const max = Number(args[1] ?? 21);
  const hist = new Map<number, number>();
  let sum = 0;
  for (let f = 0; f < FRAMES; f++) {
    const n = samplesFor(0, f, "adaptive", max);
    hist.set(n, (hist.get(n) ?? 0) + 1);
    sum += n;
  }
  console.log(`frames ${FRAMES}, samples total ${sum}, mean ${(sum / FRAMES).toFixed(2)} (fixed ${max}: ${FRAMES * max})`);
  [...hist.entries()].sort((a, b) => a[0] - b[0]).forEach(([n, c]) => console.log(`  ${n}: ${c} frames`));
} else {
  const [origin, f0, f1, max] = args.map(Number);
  const out: number[] = [];
  for (let f = f0; f <= f1; f++) out.push(samplesFor(origin, f, "adaptive", max || 21));
  console.log(out.join("\n"));
}
