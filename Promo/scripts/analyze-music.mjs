// Beat grid and section energy of the promo's music, so scene changes can land on bars.
//   node scripts/analyze-music.mjs public/music/<file>.mp3
// Prints the tempo, the first beat's offset, and a bar-by-bar energy chart.
import { execFileSync } from "node:child_process";

const file = process.argv[2];
const SR = 11025;
const raw = execFileSync("ffmpeg", ["-v", "error", "-i", file, "-ac", "1", "-ar", String(SR), "-f", "f32le", "-"], { maxBuffer: 1 << 30 });
const pcm = new Float32Array(raw.buffer, raw.byteOffset, raw.byteLength / 4);

const HOP = Math.round(SR * 0.005); // 5 ms
const n = Math.floor(pcm.length / HOP);
const env = new Float32Array(n);
for (let i = 0; i < n; i++) {
  let s = 0;
  for (let j = 0; j < HOP; j++) s += pcm[i * HOP + j] ** 2;
  env[i] = Math.sqrt(s / HOP);
}
// Onset strength: rectified log-energy rise, lightly smoothed.
const onset = new Float32Array(n);
for (let i = 1; i < n; i++) onset[i] = Math.max(0, Math.log(1e-4 + env[i]) - Math.log(1e-4 + env[i - 1]));
const fps = 1 / 0.005;

const sum = (lagFrames, from, to) => {
  let s = 0;
  for (let i = from; i < to; i++) {
    const j = i + lagFrames, k = Math.floor(j), f = j - k;
    if (k + 1 >= n) break;
    s += onset[i] * (onset[k] * (1 - f) + onset[k + 1] * f);
  }
  return s;
};
const from = Math.floor(10 * fps), to = Math.min(n, Math.floor(70 * fps));
let best = 0, bpm = 0;
for (let b = 90; b <= 160; b += 0.05) {
  const s = sum((60 / b) * fps, from, to);
  if (s > best) { best = s; bpm = b; }
}
const period = (60 / bpm) * fps;
// Phase: offset in [0, period) whose comb collects the most onset energy over the whole track.
let bestPhase = 0, bestP = 0;
for (let p = 0; p < period; p += 0.25) {
  let s = 0;
  for (let t = p; t < n; t += period) s += onset[Math.round(t)] || 0;
  if (s > bestP) { bestP = s; bestPhase = p; }
}
const beat0 = bestPhase / fps;
console.log(`tempo ${bpm.toFixed(2)} BPM, beat ${(60 / bpm).toFixed(4)} s = ${((60 / bpm) * 30).toFixed(2)} frames at 30 fps, first beat at ${beat0.toFixed(3)} s`);

// Bar energy (4 beats), relative to the median bar.
const barS = (4 * 60) / bpm;
const bars = [];
for (let t = beat0; t + barS <= n / fps; t += barS) {
  let s = 0, c = 0;
  for (let i = Math.floor(t * fps); i < Math.floor((t + barS) * fps); i++) { s += env[i]; c++; }
  bars.push(s / c);
}
const med = [...bars].sort((a, b) => a - b)[Math.floor(bars.length / 2)];
bars.forEach((e, i) => {
  const t = beat0 + i * barS;
  console.log(`bar ${String(i + 1).padStart(2)}  ${t.toFixed(2).padStart(6)} s  f${String(Math.round(t * 30)).padStart(4)}  ${"#".repeat(Math.round((e / med) * 20))}`);
});

// Per-beat energy around chosen times (seconds), to confirm a lift lands on a downbeat.
const around = (process.argv[3] || "").split(",").filter(Boolean).map(Number);
const beatS = 60 / bpm;
for (const centre of around) {
  const line = [];
  for (let k = -4; k <= 4; k++) {
    const t = centre + k * beatS;
    let s = 0, c = 0;
    for (let i = Math.floor(t * fps); i < Math.floor((t + beatS) * fps); i++) { s += env[i] || 0; c++; }
    line.push(`${k === 0 ? "[" : ""}${(s / c / med).toFixed(2)}${k === 0 ? "]" : ""}`);
  }
  console.log(`beats around ${centre}s (−4…+4): ${line.join(" ")}`);
}
