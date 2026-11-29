// Per-frame activity of a rendered video: mean absolute change between consecutive frames, at
// 160×90 grayscale. A frame whose change is several times both neighbours' is a pop (a one-frame
// jump); planned cuts are allowed and listed separately.
//   node scripts/smoothness.mjs <video.mp4> [--cuts 12.2,24.3] [--fps 60]
import { execFileSync } from "node:child_process";

const file = process.argv[2];
const arg = (name, def) => {
  const i = process.argv.indexOf(name);
  return i > 0 ? process.argv[i + 1] : def;
};
const fps = Number(arg("--fps", 60));
const cuts = String(arg("--cuts", "")).split(",").filter(Boolean).map(Number);
const Wd = 160, Ht = 90, N = Wd * Ht;
const raw = execFileSync("ffmpeg", ["-v", "error", "-i", file, "-vf", `scale=${Wd}:${Ht},format=gray`, "-f", "rawvideo", "-"], { maxBuffer: 2e9 });
const frames = Math.floor(raw.length / N);
const act = new Float64Array(frames);
for (let f = 1; f < frames; f++) {
  let s = 0;
  const a = (f - 1) * N, b = f * N;
  for (let i = 0; i < N; i++) s += Math.abs(raw[b + i] - raw[a + i]);
  act[f] = s / N;
}
const pops = [];
for (let f = 2; f < frames - 1; f++) {
  const nb = Math.max(act[f - 1], act[f + 1]);
  if (act[f] > 1.5 && act[f] > 3 * Math.max(nb, 0.3)) pops.push(f);
}
const nearCut = (f) => cuts.some((c) => Math.abs(f / fps - c) < 0.05);
console.log(`${frames} frames, mean activity ${(act.reduce((x, y) => x + y, 0) / frames).toFixed(2)}`);
console.log(`pops (one-frame jumps): ${pops.filter((f) => !nearCut(f)).map((f) => `f${f} ${(f / fps).toFixed(2)}s ${act[f].toFixed(1)}`).join(", ") || "none"}`);
console.log(`at planned cuts: ${pops.filter(nearCut).map((f) => `f${f}`).join(", ") || "none"}`);
// Per-second activity chart.
for (let s = 0; s < frames / fps; s++) {
  let m = 0;
  for (let f = Math.floor(s * fps); f < Math.min(frames, Math.floor((s + 1) * fps)); f++) m = Math.max(m, act[f]);
  console.log(`${String(s).padStart(3)}s ${"#".repeat(Math.min(60, Math.round(m * 2)))}`);
}
