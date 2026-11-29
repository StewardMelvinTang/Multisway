#!/usr/bin/env node
// Generates the launch cut's sound effects: every file in public/sfx is synthesised here from
// seeded noise and sine waves, so the effects are original, reproducible and need no download.
//   node scripts/make-sfx.mjs
// It also writes src/launch/sfx.gen.ts, which tells the composition each effect's length and its
// "lead": how far into the file the hit (or the loudest point of a swell) falls, so a cue can be
// placed by the moment it should be heard.
//
// Design rules: effects are short, or unpitched, so they cannot clash with the music's key; nothing
// is louder than a soft click; every family that repeats has variants (pitch, seed) so repeats do
// not sound stamped.
import { mkdirSync, writeFileSync } from "node:fs";

const SR = 48000;
const OUT = new URL("../public/sfx/", import.meta.url);
const MANIFEST = new URL("../src/launch/sfx.gen.ts", import.meta.url);
const TAU = 2 * Math.PI;

// ---------------------------------------------------------------- building blocks

function mulberry32(a) {
  return () => {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
const n = (sec) => Math.ceil(sec * SR);
const noise = (len, seed) => {
  const r = mulberry32(seed);
  const a = new Float32Array(len);
  for (let i = 0; i < len; i++) a[i] = r() * 2 - 1;
  return a;
};
const val = (v, t) => (typeof v === "function" ? v(t) : v);
/** One-pole low-pass; `fc` may vary with time. */
function lp(x, fc) {
  const y = new Float32Array(x.length);
  let s = 0;
  for (let i = 0; i < x.length; i++) {
    const a = 1 - Math.exp((-TAU * val(fc, i / SR)) / SR);
    s += a * (x[i] - s);
    y[i] = s;
  }
  return y;
}
const hp = (x, fc) => {
  const l = lp(x, fc);
  return x.map((v, i) => v - l[i]);
};
/** Band-pass (RBJ, 0 dB at the centre); centre and Q may vary with time. */
function bp(x, fc, q) {
  const y = new Float32Array(x.length);
  let x1 = 0, x2 = 0, y1 = 0, y2 = 0, b0 = 0, a1 = 0, a2 = 0;
  for (let i = 0; i < x.length; i++) {
    if (i % 16 === 0) {
      const f = Math.min(SR * 0.45, Math.max(20, val(fc, i / SR)));
      const w = (TAU * f) / SR;
      const al = Math.sin(w) / (2 * val(q, i / SR));
      b0 = al / (1 + al);
      a1 = (-2 * Math.cos(w)) / (1 + al);
      a2 = (1 - al) / (1 + al);
    }
    const v = b0 * x[i] - b0 * x2 - a1 * y1 - a2 * y2;
    x2 = x1;
    x1 = x[i];
    y2 = y1;
    y1 = v;
    y[i] = v;
  }
  return y;
}
/** A buffer from a function of time. */
const gen = (sec, fn) => {
  const a = new Float32Array(n(sec));
  for (let i = 0; i < a.length; i++) a[i] = fn(i / SR, i);
  return a;
};
/** Rises to 1 at `peak` (0…1 of the length) and falls back, on raised cosines. */
const bell = (u, peak) => (u <= 0 || u >= 1 ? 0 : u < peak ? Math.sin((Math.PI / 2) * (u / peak)) ** 2 : Math.cos((Math.PI / 2) * ((u - peak) / (1 - peak))) ** 2);
const decay = (t, tau) => (t < 0 ? 0 : Math.exp(-t / tau));
/** A sine whose frequency is a function of time (phase is integrated). */
const sweep = (sec, f) => {
  const a = new Float32Array(n(sec));
  let ph = 0;
  for (let i = 0; i < a.length; i++) {
    ph += (TAU * val(f, i / SR)) / SR;
    a[i] = Math.sin(ph);
  }
  return a;
};
const mul = (x, fn) => x.map((v, i) => v * fn(i / SR, i));
const mix = (len, ...parts) => {
  const y = new Float32Array(len);
  for (const [x, g = 1, at = 0] of parts) {
    const o = n(at);
    for (let i = 0; i < x.length && i + o < len; i++) y[i + o] += x[i] * g;
  }
  return y;
};
const expo = (a, b, u) => a * (b / a) ** u;

const sounds = {};
/** Registers a sound: mono (one buffer) or stereo ([left, right]), peak-normalised to `peak`. */
function add(name, data, { lead = 0, peak = 0.5 } = {}) {
  const [L, R] = Array.isArray(data) ? data : [data, data];
  let m = 0;
  for (let i = 0; i < L.length; i++) m = Math.max(m, Math.abs(L[i]), Math.abs(R[i]));
  const g = peak / (m || 1);
  const fade = n(0.006);
  const out = [new Float32Array(L.length), new Float32Array(L.length)];
  for (let i = 0; i < L.length; i++) {
    const f = Math.min(1, (L.length - 1 - i) / fade);
    out[0][i] = L[i] * g * f;
    out[1][i] = R[i] * g * f;
  }
  sounds[name] = { data: out, lead, dur: L.length / SR };
}
/** Two partly independent noise channels: a little width without a hole in the middle. */
const wide = (len, seed, width = 0.5) => {
  const a = noise(len, seed), b = noise(len, seed + 7919);
  return [a.map((v, i) => v * (1 - width / 2) + b[i] * (width / 2)), b.map((v, i) => v * (1 - width / 2) + a[i] * (width / 2))];
};

// ---------------------------------------------------------------- pointer and keys

// Mouse button: a tiny bright tick with a little body. Down is fuller than up.
const click = (seed, pitch, body) =>
  mix(
    n(0.05),
    [mul(hp(noise(n(0.05), seed), 3200), (t) => decay(t, 0.0011)), 0.8],
    [gen(0.05, (t) => Math.sin(TAU * 2100 * pitch * t) * decay(t, 0.0035)), 0.45],
    [gen(0.05, (t) => Math.sin(TAU * 300 * pitch * t) * decay(t, 0.009)), body],
  );
add("clickDown", click(11, 1, 0.4), { peak: 0.5 });
add("clickUp", click(12, 1.22, 0.18), { peak: 0.36 });

// Key: the press tick, then the bottom-out thock a few milliseconds later.
const key = (seed, f0, tail) => {
  const len = n(0.16);
  const thock = mix(
    len,
    [gen(0.16, (t) => Math.sin(TAU * (f0 + 30 * decay(t, 0.012)) * t) * decay(t, tail)), 0.9],
    [mul(bp(noise(len, seed), 1150, 2.2), (t) => decay(t, 0.007)), 1.3],
    [mul(hp(noise(len, seed + 1), 5200), (t) => decay(t, 0.0014)), 0.45],
  );
  const tick = mul(hp(noise(n(0.02), seed + 2), 4200), (t) => decay(t, 0.0012));
  return mix(len + n(0.008), [tick, 0.35], [thock, 1, 0.008]);
};
[150, 166, 141, 176, 158].forEach((f, i) => add(`key${i + 1}`, key(21 + i * 3, f, 0.022), { lead: 0.008, peak: 0.5 }));
add("keyReturn", key(41, 118, 0.034), { lead: 0.008, peak: 0.55 });

// ---------------------------------------------------------------- interface

// Pop: a short rising "bloop" for things that appear (chips, menus, the button).
const pop = (f1, seed) =>
  mix(
    n(0.22),
    [mul(sweep(0.22, (t) => f1 * (1 + 0.75 * (1 - Math.exp(-t / 0.02)))), (t) => Math.min(1, t / 0.003) * decay(t, 0.045)), 1],
    [mul(sweep(0.22, (t) => 2 * f1 * (1 + 0.75 * (1 - Math.exp(-t / 0.02)))), (t) => Math.min(1, t / 0.003) * decay(t, 0.025)), 0.16],
    [mul(hp(noise(n(0.02), seed), 2500), (t) => decay(t, 0.002)), 0.12],
  );
[392, 452, 518, 330].forEach((f, i) => add(`pop${i + 1}`, pop(f, 51 + i), { peak: 0.42 }));

// Swish: air moving past, for text that slides in and windows that move.
const swish = (seed, sec, f1, f2, peakAt) => {
  const [a, b] = wide(n(sec), seed, 0.6);
  const shape = (x) => mul(hp(bp(x, (t) => expo(f1, f2, t / sec), 1.3), 300), (t) => bell(t / sec, peakAt));
  return [shape(a), shape(b)];
};
add("swish1", swish(61, 0.2, 900, 3600, 0.5), { lead: 0.07, peak: 0.34 });
add("swish2", swish(62, 0.24, 700, 3000, 0.5), { lead: 0.09, peak: 0.34 });
add("swish3", swish(63, 0.17, 1200, 4400, 0.5), { lead: 0.06, peak: 0.3 });
add("swishDown", swish(64, 0.24, 3200, 800, 0.4), { lead: 0.08, peak: 0.34 });

// Snap: a window landing in a zone. A tight thunk with a tick on top.
const snap = (seed, f) =>
  mix(
    n(0.16),
    [gen(0.16, (t) => Math.sin(TAU * (f * (0.76 + 0.24 * decay(t, 0.012))) * t) * decay(t, 0.02)), 0.9],
    [mul(bp(noise(n(0.16), seed), 2400, 3), (t) => decay(t, 0.004)), 1.5],
    [mul(lp(noise(n(0.16), seed + 1), 2800), (t) => decay(t, 0.028)), 0.1],
  );
[232, 251, 214, 242].forEach((f, i) => add(`snap${i + 1}`, snap(71 + i * 2, f), { peak: 0.5 }));

// Land: a window dropping onto the pile. Softer and duller than a snap; later ones sit higher.
const land = (seed, f) =>
  mix(
    n(0.22),
    [mul(lp(lp(noise(n(0.22), seed), 620), 620), (t) => decay(t, 0.022)), 2.6],
    [gen(0.22, (t) => Math.sin(TAU * f * t) * decay(t, 0.036)), 0.7],
    [mul(hp(noise(n(0.05), seed + 1), 3000), (t) => decay(t, 0.006)), 0.1],
  );
for (let i = 0; i < 8; i++) add(`land${i + 1}`, land(81 + i * 2, 104 + i * 7), { peak: 0.5 });
add("thud", land(99, 78), { peak: 0.5 });

// Tab: a tiny glassy tick for each tab that lights up; nine, each a little higher.
for (let i = 0; i < 9; i++) {
  const f = 1500 * 2 ** (i / 10);
  add(
    `tab${i + 1}`,
    mix(n(0.09), [gen(0.09, (t) => Math.sin(TAU * f * t) * decay(t, 0.013)), 0.6], [gen(0.09, (t) => Math.sin(TAU * f * 2.76 * t) * decay(t, 0.006)), 0.22], [mul(hp(noise(n(0.01), 110 + i), 4000), (t) => decay(t, 0.0009)), 0.25]),
    { peak: 0.34 },
  );
}

// Card: one window of the fanned stack flicking forward (or back).
const card = (seed, forward) => {
  const sec = 0.17;
  const [a, b] = wide(n(sec), seed, 0.5);
  const body = (x) => mul(bp(x, (t) => (forward ? expo(1700, 5200, t / sec) : expo(5200, 1700, t / sec)), 1.5), (t) => bell(t / sec, forward ? 0.62 : 0.38));
  const tick = mul(hp(noise(n(0.02), seed + 3), 3000), (t) => decay(t, 0.0016));
  const at = forward ? 0.115 : 0.012;
  return [mix(n(sec), [body(a), 1], [tick, 0.5, at]), mix(n(sec), [body(b), 1], [tick, 0.5, at])];
};
add("card1", card(121, true), { lead: 0.1, peak: 0.36 });
add("card2", card(123, true), { lead: 0.1, peak: 0.36 });
add("cardBack", card(125, false), { lead: 0.03, peak: 0.36 });

// Riffle: the stack fanning open, a run of soft ticks that slows down.
{
  const len = n(0.34);
  const parts = [];
  let at = 0.01;
  for (let i = 0; i < 7; i++) {
    parts.push([mix(n(0.03), [mul(hp(noise(n(0.03), 131 + i), 2600), (t) => decay(t, 0.002)), 1], [gen(0.03, (t) => Math.sin(TAU * (2300 + 140 * i) * t) * decay(t, 0.004)), 0.4]), 1 - i * 0.09, at]);
    at += 0.028 + i * 0.006;
  }
  add("riffle", mix(len, ...parts), { lead: 0.01, peak: 0.3 });
}

// ---------------------------------------------------------------- camera

// Whoosh: band-passed noise that swells and passes. `f` is the band's centre over the move.
const whoosh = (seed, sec, f, peakAt, { pan = null, sub = 0, q = 0.9, swirl = false } = {}) => {
  const len = n(sec);
  const [a, b] = wide(len, seed, 0.7);
  const shape = (x) => {
    // Kept out of the bass, where the music lives.
    let y = hp(lp(bp(x, (t) => f(t / sec), q), 7000), 170);
    if (swirl) {
      // A short moving delay mixed back in: the phasey turn of something swinging past.
      const d = new Float32Array(len);
      for (let i = 0; i < len; i++) {
        const k = i - Math.round((0.0012 + 0.0022 * (0.5 + 0.5 * Math.sin((TAU * 1.3 * i) / SR))) * SR);
        d[i] = y[i] + (k >= 0 ? 0.7 * y[k] : 0);
      }
      y = d;
    }
    return mul(y, (t) => bell(t / sec, peakAt));
  };
  let L = shape(a), R = shape(b);
  if (sub) {
    const low = mul(lp(lp(noise(len, seed + 31), 140), 140), (t) => bell(t / sec, peakAt) * sub * 6);
    L = mix(len, [L], [low]);
    R = mix(len, [R], [low]);
  }
  if (pan) {
    // pan(u) from -1 (left) to 1 (right), equal power.
    L = mul(L, (t) => Math.cos(((pan(t / sec) + 1) * Math.PI) / 4) * Math.SQRT2);
    R = mul(R, (t) => Math.sin(((pan(t / sec) + 1) * Math.PI) / 4) * Math.SQRT2);
  }
  return [L, R];
};
add("whooshIn", whoosh(141, 0.95, (u) => expo(260, 2100, u), 0.6), { lead: 0.95 * 0.6, peak: 0.4 });
add("whooshOut", whoosh(142, 0.95, (u) => expo(2100, 280, u), 0.4), { lead: 0.95 * 0.4, peak: 0.4 });
add("whooshPan", whoosh(143, 0.85, (u) => 500 + 1300 * Math.sin(Math.PI * u), 0.5), { lead: 0.85 * 0.5, peak: 0.36 });
add("whooshLeft", whoosh(144, 1.0, (u) => 450 + 1400 * Math.sin(Math.PI * u), 0.5, { pan: (u) => 0.8 - 1.6 * u }), { lead: 0.5, peak: 0.4 });
add("whooshTurn", whoosh(145, 1.05, (u) => 380 + 1500 * Math.sin(Math.PI * u) ** 2, 0.5, { swirl: true, q: 1.1 }), { lead: 1.05 * 0.5, peak: 0.4 });
add("whooshBig", whoosh(146, 1.35, (u) => expo(170, 2600, Math.min(1, u / 0.55)) * (u > 0.55 ? expo(1, 0.1, (u - 0.55) / 0.45) : 1), 0.55, { sub: 0.5, swirl: true, pan: (u) => -0.5 + u }), { lead: 1.35 * 0.55, peak: 0.5 });

// Riser: air building into the flip. It stops on the hit.
{
  const sec = 1.5;
  const [a, b] = wide(n(sec), 151, 0.7);
  const shape = (x) => mul(bp(x, (t) => expo(280, 4800, (t / sec) ** 1.4), 1.6), (t) => (t / sec < 0.965 ? (t / sec / 0.965) ** 2.4 : Math.cos((Math.PI / 2) * ((t / sec - 0.965) / 0.035)) ** 2));
  add("riser", [shape(a), shape(b)], { lead: 1.5 * 0.965, peak: 0.36 });
}

// Impact: a low, soft hit under the title and the end card. Mostly felt.
add(
  "impact",
  mix(
    n(1.1),
    [mul(sweep(1.1, (t) => 43 + 52 * decay(t, 0.05)), (t) => Math.min(1, t / 0.004) * decay(t, 0.26)), 1],
    [mul(lp(lp(noise(n(1.1), 161), 320), 320), (t) => decay(t, 0.11)), 1.6],
    [mul(lp(noise(n(1.1), 162), 2200), (t) => decay(t, 0.028)), 0.22],
  ),
  { peak: 0.6 },
);

// Shine: the band of light crossing the logo. High, airy, a few glassy partials, never a chord.
{
  const sec = 0.75;
  const [a, b] = wide(n(sec), 171, 0.9);
  const air = (x) => mul(hp(x, 5600), (t) => bell(t / sec, 0.35) * (0.62 + 0.38 * Math.sin(TAU * 27 * t)));
  const glass = gen(sec, (t) => [4310, 5870, 7450].reduce((s, f, i) => s + Math.sin(TAU * f * t) * decay(t - i * 0.07, 0.2) * (t >= i * 0.07 ? Math.min(1, (t - i * 0.07) / 0.004) : 0) * (0.5 - i * 0.12), 0));
  add("shine", [mix(n(sec), [air(a), 1], [glass, 0.32]), mix(n(sec), [air(b), 1], [glass, 0.32])], { lead: 0.2, peak: 0.3 });
  const s2 = 0.4;
  const [c, d] = wide(n(s2), 173, 0.9);
  const air2 = (x) => mul(hp(x, 6200), (t) => bell(t / s2, 0.3));
  add("shineSmall", [air2(c), air2(d)], { lead: 0.1, peak: 0.2 });
}

// ---------------------------------------------------------------- write

function wav([L, R]) {
  const len = L.length;
  const buf = Buffer.alloc(44 + len * 4);
  buf.write("RIFF", 0);
  buf.writeUInt32LE(36 + len * 4, 4);
  buf.write("WAVEfmt ", 8);
  buf.writeUInt32LE(16, 16);
  buf.writeUInt16LE(1, 20);
  buf.writeUInt16LE(2, 22);
  buf.writeUInt32LE(SR, 24);
  buf.writeUInt32LE(SR * 4, 28);
  buf.writeUInt16LE(4, 32);
  buf.writeUInt16LE(16, 34);
  buf.write("data", 36);
  buf.writeUInt32LE(len * 4, 40);
  for (let i = 0; i < len; i++) {
    buf.writeInt16LE(Math.round(Math.max(-1, Math.min(1, L[i])) * 32767), 44 + i * 4);
    buf.writeInt16LE(Math.round(Math.max(-1, Math.min(1, R[i])) * 32767), 46 + i * 4);
  }
  return buf;
}

mkdirSync(OUT, { recursive: true });
const names = Object.keys(sounds).sort();
for (const name of names) writeFileSync(new URL(`${name}.wav`, OUT), wav(sounds[name].data));
const rows = names.map((name) => `  ${name}: { lead: ${sounds[name].lead.toFixed(4)}, dur: ${sounds[name].dur.toFixed(4)} },`);
writeFileSync(
  MANIFEST,
  `// Generated by scripts/make-sfx.mjs. Do not edit: change the script and run it again.\n// lead: seconds from the start of the file to its hit; dur: its length in seconds.\nexport const SFX = {\n${rows.join("\n")}\n} as const;\nexport type SfxName = keyof typeof SFX;\n`,
);
console.log(`${names.length} effects written to public/sfx, manifest to src/launch/sfx.gen.ts`);
for (const name of names) {
  const [L] = sounds[name].data;
  let p = 0, e = 0;
  for (const v of L) {
    p = Math.max(p, Math.abs(v));
    e += v * v;
  }
  console.log(`  ${name.padEnd(12)} ${sounds[name].dur.toFixed(3)} s  lead ${sounds[name].lead.toFixed(3)}  peak ${(20 * Math.log10(p)).toFixed(1)} dBFS  rms ${(10 * Math.log10(e / L.length)).toFixed(1)} dBFS`);
}
