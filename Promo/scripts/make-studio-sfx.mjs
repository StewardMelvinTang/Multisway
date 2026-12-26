#!/usr/bin/env node
// Generates the studio cut's sound effects (kit v2). Every file in public/studio/sfx is synthesised here from
// seeded noise and sine waves, so the effects are original, reproducible and need no download.
//   node scripts/make-studio-sfx.mjs
// It also writes src/studio/sfx.gen.ts with each effect's length, its "lead" (seconds from the start of the file
// to the moment that should land on the cue: a transient's onset, or the peak of a swell) and its kind.
// The launch cut's kit (scripts/make-sfx.mjs, public/sfx, src/launch/sfx.gen.ts) is separate and untouched.
//
// Design rules (from measurements of the music):
// - Felt on the hits, heard in the gaps: nothing harsh, interface sounds centred low (1.5-3 kHz, not 3-5 kHz).
// - Low end only where the music leaves room: sub layers are high-passed at 40 Hz and live in the landing and
//   brand sounds; camera moves carry only a little low-mid body on the long moves.
// - Camera moves follow the move: the swell's envelope is the camera's speed (a symmetric ease, peak at the middle);
//   "lead" is the moment of peak speed, so a cue placed at the move's midpoint lines the loudest air up with the
//   fastest motion. Push-in opens the filter (rising centre), pull-out closes it, a lateral pass pans and peaks.
// - Tonal colour only in the brand hits, tuned to the music's tonal centre: D# minor, about -5 cents
//   (root D# and fifth A# only, which are safe whether the centre is D# or A#).
// - Each family has variants (seed, pitch, length) so repeats do not sound stamped.
// - Peaks are normalised per family to the levels in PEAK below (dBFS), so cue gains start from a sane place.
import { mkdirSync, writeFileSync } from "node:fs";

const SR = 48000;
const OUT = new URL("../public/studio/sfx/", import.meta.url);
const MANIFEST = new URL("../src/studio/sfx.gen.ts", import.meta.url);
const TAU = 2 * Math.PI;
const CENTS = -5; // the music's tuning offset
const tune = (hz) => hz * 2 ** (CENTS / 1200);
const NOTE = { Ds1: tune(38.891), Ds2: tune(77.782), As2: tune(116.541), Ds3: tune(155.563), As3: tune(233.082), Ds4: tune(311.127), As4: tune(466.164), Ds5: tune(622.254), As5: tune(932.328) };
// Kit v3: the chords under the hits, measured: the drop (3:1), the chapter downbeats of
// bars 11 and 23, the band's return (27:1) and the outro (31:1) sit on a B bass (B1, with F#3 above it), bar 17 on
// G#. D# and F# belong to both B major and the track's D# minor, B and D# to G# minor as well; A# clashes with the B
// bass a semitone above it, so the hits that land on those bars use B, D# and F# only.
Object.assign(NOTE, { B2: tune(123.471), Gs2: tune(103.826), Fs3: tune(184.997), Gs3: tune(207.652), B3: tune(246.942), Fs4: tune(369.994), B4: tune(493.883) });

// Peak levels per family, dBFS. Cue gains in the mix scale from here.
const PEAK = { camera: -12, transition: -10, sub: -8, ui: -15, snap: -12, soft: -18, caption: -24, chip: -17, brand: -6, touch: -16 };
const dbl = (d) => 10 ** (d / 20);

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
/** Two-pole (RBJ) filters with time-varying centre and Q. type: "bp" (0 dB peak), "lp", "hp". */
function biquad(x, type, fc, q = 0.707) {
  const y = new Float32Array(x.length);
  let x1 = 0, x2 = 0, y1 = 0, y2 = 0, b0 = 0, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
  for (let i = 0; i < x.length; i++) {
    if (i % 16 === 0) {
      const f = Math.min(SR * 0.45, Math.max(20, val(fc, i / SR)));
      const w = (TAU * f) / SR, c = Math.cos(w), al = Math.sin(w) / (2 * val(q, i / SR)), a0 = 1 + al;
      if (type === "bp") { b0 = al / a0; b1 = 0; b2 = -al / a0; }
      else if (type === "lp") { b0 = (1 - c) / 2 / a0; b1 = (1 - c) / a0; b2 = b0; }
      else { b0 = (1 + c) / 2 / a0; b1 = -(1 + c) / a0; b2 = b0; }
      a1 = (-2 * c) / a0;
      a2 = (1 - al) / a0;
    }
    const v = b0 * x[i] + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
    x2 = x1; x1 = x[i]; y2 = y1; y1 = v; y[i] = v;
  }
  return y;
}
const bp = (x, fc, q) => biquad(x, "bp", fc, q);
const lp2 = (x, fc, q) => biquad(x, "lp", fc, q);
const hp2 = (x, fc, q) => biquad(x, "hp", fc, q);
const gen = (sec, fn) => {
  const a = new Float32Array(n(sec));
  for (let i = 0; i < a.length; i++) a[i] = fn(i / SR, i);
  return a;
};
/** Raised-cosine bell: 0 at u=0 and u=1, 1 at `peak`. */
const bell = (u, peak) => (u <= 0 || u >= 1 ? 0 : u < peak ? Math.sin((Math.PI / 2) * (u / peak)) ** 2 : Math.cos((Math.PI / 2) * ((u - peak) / (1 - peak))) ** 2);
const decay = (t, tau) => (t < 0 ? 0 : Math.exp(-t / tau));
const attack = (t, a) => (t <= 0 ? 0 : t >= a ? 1 : Math.sin((Math.PI / 2) * (t / a)) ** 2);
const sweep = (sec, f, ph0 = 0) => {
  const a = new Float32Array(n(sec));
  let ph = ph0;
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
    const o = Math.round(at * SR);
    for (let i = 0; i < x.length && i + o < len; i++) if (i + o >= 0) y[i + o] += x[i] * g;
  }
  return y;
};
const expo = (a, b, u) => a * (b / a) ** Math.min(1, Math.max(0, u));
/** Two partly independent noise channels. */
const wide = (len, seed, width = 0.5) => {
  const a = noise(len, seed), b = noise(len, seed + 7919);
  return [a.map((v, i) => v * (1 - width / 2) + b[i] * (width / 2)), b.map((v, i) => v * (1 - width / 2) + a[i] * (width / 2))];
};
/** Equal-power pan of a mono or stereo pair by p(u) in [-1, 1]. */
const pan = ([L, R], p, sec) => [
  mul(L, (t) => Math.cos(((val(p, t / sec) + 1) * Math.PI) / 4) * Math.SQRT2),
  mul(R, (t) => Math.sin(((val(p, t / sec) + 1) * Math.PI) / 4) * Math.SQRT2),
];
/** A small synthetic room (4 combs + 2 all-passes per channel, different lengths per side). */
function room(x, { size = 1, damp = 0.35, seed = 0 } = {}) {
  const side = (offs) => {
    const combs = [1116, 1188, 1277, 1356].map((d) => Math.round((d + offs) * size));
    const y = new Float32Array(x.length);
    for (const d of combs) {
      const buf = new Float32Array(d);
      let idx = 0, f = 0;
      for (let i = 0; i < x.length; i++) {
        const out = buf[idx];
        f = out * (1 - damp) + f * damp;
        buf[idx] = x[i] + f * 0.84;
        idx = (idx + 1) % d;
        y[i] += out * 0.25;
      }
    }
    let z = y;
    for (const d of [556 + offs, 441 + offs]) {
      const buf = new Float32Array(d);
      const o = new Float32Array(z.length);
      let idx = 0;
      for (let i = 0; i < z.length; i++) {
        const b = buf[idx];
        o[i] = -z[i] + b;
        buf[idx] = z[i] + b * 0.5;
        idx = (idx + 1) % d;
      }
      z = o;
    }
    return z;
  };
  return [side(0 + seed), side(23 + seed)];
}
const stereo = (x) => (Array.isArray(x) ? x : [x, x]);
const addS = (len, ...parts) => {
  // parts: [stereoPair | mono, gain, at]
  const L = mix(len, ...parts.map(([x, g, at]) => [stereo(x)[0], g, at]));
  const R = mix(len, ...parts.map(([x, g, at]) => [stereo(x)[1], g, at]));
  return [L, R];
};

const sounds = {};
/** RMS envelope of a mono sum, centred window of `w` seconds. */
function rmsEnv(L, R, w) {
  const h = Math.max(1, Math.round((w * SR) / 2));
  const c = new Float64Array(L.length + 1);
  for (let i = 0; i < L.length; i++) c[i + 1] = c[i] + ((L[i] + R[i]) / 2) ** 2;
  const e = new Float32Array(L.length);
  for (let i = 0; i < L.length; i++) {
    const a = Math.max(0, i - h), b = Math.min(L.length, i + h + 1);
    e[i] = Math.sqrt((c[b] - c[a]) / (b - a));
  }
  return e;
}
/**
 * The lead, measured on the finished data (the same definitions the checker uses):
 * onset: first point where the 0.5 ms envelope reaches 20 % of its maximum (as the music grid's onsets);
 * peak: maximum of the RMS envelope over a window of max(20 ms, 8 % of the length);
 * end: the last point where the 2 ms envelope is within 3 dB of its maximum (a swell that stops on the cue).
 */
function measureLead([L, R], kind) {
  if (kind === "onset") {
    const e = rmsEnv(L, R, 0.0005);
    const m = e.reduce((a, b) => Math.max(a, b), 0);
    return e.findIndex((v) => v >= 0.2 * m) / SR;
  }
  if (kind === "peak") {
    // v3: the centre of the swell as heard: the 250 Hz high-passed RMS envelope
    // (window 80 ms, or 8 % of a short file, at least 20 ms), the midpoint of the span within 3 dB of its maximum.
    // v2 used the envelope's argmax and, for the camera moves and flips, a designed value; both sat 20-60 ms off this
    // centre (flips +33/+32/-35 ms, pull-outs +62 ms).
    const hL = hp2(L, 250, 0.7), hR = hp2(R, 250, 0.7);
    const e = rmsEnv(hL, hR, Math.max(0.02, Math.min(0.08, 0.08 * (L.length / SR))));
    let k = 0;
    for (let i = 0; i < e.length; i++) if (e[i] > e[k]) k = i;
    let l = k, r = k;
    while (l > 0 && e[l - 1] >= e[k] / Math.SQRT2) l--;
    while (r < e.length - 1 && e[r + 1] >= e[k] / Math.SQRT2) r++;
    return (l + r) / 2 / SR;
  }
  const e = rmsEnv(L, R, 0.002);
  const m = e.reduce((a, b) => Math.max(a, b), 0);
  let k = 0;
  for (let i = 0; i < e.length; i++) if (e[i] >= m / Math.SQRT2) k = i;
  return k / SR;
}
const leadCheck = [];
const tailCheck = [];
/**
 * A natural release for a sound whose own decay is still audible where the file must end: from `from` seconds the
 * envelope's decay steepens smoothly (its time constant shrinks to `tau` at the end), so the tail dies away by itself
 * instead of being cut. Applied to the summed signal, rooms included.
 */
const release = (x, from, tau = 0.06) => {
  const sec = x.length / SR;
  return x.map((v, i) => {
    const t = i / SR;
    if (t <= from) return v;
    const u = (t - from) / Math.max(1e-6, sec - from);
    // integral of a decay rate rising from 0 to 1/tau: -(u^2 / 2) * (sec - from) / tau nepers
    return v * Math.exp(-0.5 * u * u * ((sec - from) / tau));
  });
};
const releaseS = ([L, R], from, tau) => [release(L, from, tau), release(R, from, tau)];
/**
 * Registers a sound, peak-normalised to `peakDb`. kind: "onset" (lead = transient onset), "peak" (lead = envelope
 * peak) or "end" (lead = where a swell stops). `lead` is the designed value (for camera moves: the moment of peak
 * speed); when it is omitted the measured value is used. Both are kept and compared in the generator's report.
 */
function add(name, data, { lead = null, peakDb, kind = "onset", fadeIn = 0.0005, fadeOut = 0.008, meta = null } = {}) {
  let [L, R] = stereo(data);
  // v3: a file still sounding in its last 10 ms (filter ringing, a noise decay that has not finished) gets a natural
  // release over its last 30 %: the decay steepens smoothly to 40 dB more by the end. Files that stop on purpose
  // (risers, reverse swells: they stop on the hit) are left as they are.
  if (!/^(riser|reverse|inhale)/.test(name)) {
    const k = n(0.01);
    let e = 0, pk = 0;
    for (let i = 0; i < L.length; i++) pk = Math.max(pk, Math.abs(L[i]), Math.abs(R[i]));
    for (let i = L.length - k; i < L.length; i++) e += ((L[i] + R[i]) / 2) ** 2;
    if (10 * Math.log10(e / k + 1e-30) - 20 * Math.log10(pk || 1) > -60) {
      const sec = L.length / SR;
      [L, R] = releaseS([L, R], sec * 0.7, (sec * 0.3) / 9.2);
    }
  }
  let m = 0;
  for (let i = 0; i < L.length; i++) m = Math.max(m, Math.abs(L[i]), Math.abs(R[i]));
  const g = dbl(peakDb) / (m || 1);
  const fo = n(fadeOut), fi = Math.max(1, n(fadeIn));
  const out = [new Float32Array(L.length), new Float32Array(L.length)];
  for (let i = 0; i < L.length; i++) {
    const f = Math.min(1, (L.length - 1 - i) / fo, (i + 1) / fi);
    out[0][i] = L[i] * g * f;
    out[1][i] = R[i] * g * f;
  }
  if (sounds[name]) throw new Error(`duplicate ${name}`);
  // Kit v3: every file must die away by itself. The last 10 ms must sit at least 60 dB under the file's peak, so the
  // 8 ms fade above never cuts a tail that is still sounding (in kit v2 four files stopped 8-20 dB under).
  {
    const k = n(0.01);
    let e = 0;
    for (let i = L.length - k; i < L.length; i++) e += ((L[i] + R[i]) / 2) ** 2;
    const tailDb = 10 * Math.log10(e / k + 1e-30) - 20 * Math.log10(m || 1);
    tailCheck.push([name, tailDb]);
  }
  const measured = measureLead(out, kind);
  leadCheck.push([name, kind, lead, measured]);
  sounds[name] = { data: out, lead: lead ?? measured, dur: L.length / SR, kind, peakDb, meta };
}

// ---------------------------------------------------------------- camera moves
// Durations the picture uses. Each move: 0.12 s of pre-roll (the air starts before the frame moves), the move,
// then a 0.3 s tail. Envelope = (camera speed)^1.6 for a symmetric ease (speed ~ sin(pi u)), so the loudest point
// is the fastest frame. lead = PRE + d/2.
const PRE = 0.12, TAIL = 0.3;
const MOVES = [0.45, 0.7, 1.0, 1.4];
const tag = (d) => String(Math.round(d * 100)).padStart(3, "0");
const speedEnv = (d) => (t) => {
  const u = (t - PRE) / d;
  if (u <= -0.25 || u >= 1.6) return 0;
  // speed of the move, with soft shoulders before and after so the air leads in and rings out
  const core = u > 0 && u < 1 ? Math.sin(Math.PI * u) : 0;
  const pre = u <= 0 ? Math.cos((Math.PI / 2) * (-u / 0.25)) ** 2 * 0.08 : 0;
  const post = u >= 1 ? Math.exp(-(u - 1) * d / 0.09) * 0.08 : 0;
  return Math.max(core ** 1.6, pre, post);
};
function cameraAir(d, seed, centre, { q = 1.0, body = 0, widthPan = null, rumble = 0, width = 0.7 } = {}) {
  const sec = PRE + d + TAIL;
  const len = n(sec);
  // `width` is wide()'s mixing amount: 0 = independent noise per side (widest), 1 = mono
  const [a, b] = wide(len, seed, width);
  const E = speedEnv(d);
  // constant-Q band-passed noise carries energy in proportion to its centre: divide by sqrt(centre) so the loudest
  // point is the fastest frame, not the brightest one
  const shape = (x) => mul(hp2(lp2(bp(x, (t) => centre((t - PRE) / d), q), 6500, 0.7), 120, 0.7), (t) => E(t) / Math.sqrt(centre((t - PRE) / d) / 1000));
  let pair = [shape(a), shape(b)];
  if (body > 0) {
    // low-mid body for the long moves: filtered noise 90-250 Hz, never below 60 Hz
    const lo = mul(hp2(lp2(noise(len, seed + 31), 240, 0.7), 70, 0.7), (t) => E(t) * body);
    pair = [mix(len, [pair[0]], [lo]), mix(len, [pair[1]], [lo])];
  }
  if (rumble > 0) {
    // a very slow, wide flutter: the "texture" of a camera move rather than a fan
    const fl = (t) => 1 + rumble * Math.sin(TAU * (3 + 2 * d) * t + seed);
    pair = [mul(pair[0], fl), mul(pair[1], (t) => 1 + rumble * Math.sin(TAU * (3 + 2 * d) * t + seed + 1.7))];
  }
  if (widthPan) pair = pan(pair, (u) => widthPan(Math.min(1, Math.max(0, (u * sec - PRE) / d))), sec);
  return pair;
}
MOVES.forEach((d, k) => {
  const lead = PRE + d / 2;
  const body = d >= 1 ? 0.6 : 0.25;
  for (const [v, s] of [["a", 0], ["b", 1]]) {
    const seed = 1000 + k * 10 + s;
    const lo = s ? 320 : 280, hi = s ? 2400 : 2900;
    // push-in: the filter opens as the camera closes in, peaking a little after the middle and holding bright
    add(`pushIn${tag(d)}${v}`, cameraAir(d, seed, (u) => expo(lo, hi, Math.min(1, Math.max(0, u * 1.1))), { body, rumble: 0.12 }), { peakDb: PEAK.camera, kind: "peak" });
    // pull-out: the reverse
    add(`pullOut${tag(d)}${v}`, cameraAir(d, seed + 3, (u) => expo(hi * 0.9, lo, Math.min(1, Math.max(0, u * 1.1))), { body, rumble: 0.12 }), { peakDb: PEAK.camera, kind: "peak" });
    // lateral pass: centre rises toward the middle and falls (a soft Doppler), panning across. a: L->R, b: R->L
    const dir = s ? -1 : 1;
    add(`pass${tag(d)}${v}`, cameraAir(d, seed + 5, (u) => 420 + 1500 * Math.sin(Math.PI * Math.min(1, Math.max(0, u))) ** 1.5, { body: body * 0.7, q: 1.2, widthPan: (u) => dir * (-0.7 + 1.4 * u) }), { peakDb: PEAK.camera, kind: "peak" });
  }
});

/**
 * Out-and-in (kit v3): a chapter change is one breath of the camera, out to the apex and straight back in, with zero
 * speed only at the apex. One continuous sound for it: the same noise all the way (so it reads as one gesture), whose
 * level follows the camera's speed in each half (speed^1.6, a sine-shaped ease per half), whose band closes as the
 * camera pulls back (2.6 kHz -> 380 Hz) and opens again as it pushes in (380 Hz -> 2.6 kHz), with a little low-mid
 * body in the out half. It dips to near silence at the apex, where the chapter's accent sounds. lead = the apex
 * (kind "mark": a designed time, not measured). The halves' lengths are the picture's (camera.ts BREATH: out and in in
 * half-beats at 136 BPM); cues.ts checks them against the camera's moves.
 */
const OUTIN = [[4, 3]];
const HB_S = 60 / 136 / 2;
function outIn(dOut, dIn, seed, variant) {
  const sec = PRE + dOut + dIn + TAIL;
  const len = n(sec);
  const [a, b] = wide(len, seed, 0.7);
  const uOf = (t) => (t - PRE) / dOut; // 0..1 in the out half
  const vOf = (t) => (t - PRE - dOut) / dIn; // 0..1 in the in half
  const lo = variant ? 360 : 400, hi = variant ? 2400 : 2800;
  const centre = (t) => (t < PRE + dOut ? expo(hi * 0.9, lo, Math.min(1, Math.max(0, uOf(t)))) : expo(lo, hi, Math.min(1, Math.max(0, vOf(t) * 1.1))));
  // The camera's speed peaks a little before the middle of each half (measured with camera.ts camSpeed: 24 ms early
// in the 0.88 s pull-out, about 10 ms in the 0.66 s push), and the band's colour
  // moves the heard centre later still; the lobes are warped so their heard centres sit on the speed peaks.
  const warp = (u, p) => (u <= 0 ? 0 : u >= 1 ? 1 : u ** (Math.log(0.5) / Math.log(p)));
  const E = (t) => {
    if (t < PRE + dOut) {
      const u = uOf(t);
      if (u <= -0.25) return 0;
      return u <= 0 ? Math.cos((Math.PI / 2) * (-u / 0.25)) ** 2 * 0.08 : Math.max(0.03, Math.sin(Math.PI * warp(u, 0.45)) ** 1.6);
    }
    const v = vOf(t);
    if (v < 1) return Math.max(0.03, Math.sin(Math.PI * warp(v, 0.47)) ** 1.6);
    return Math.exp(-(v - 1) * dIn / 0.09) * 0.08;
  };
  const shape = (x) => mul(hp2(lp2(bp(x, centre, 1.0), 6500, 0.7), 120, 0.7), (t) => E(t) / Math.sqrt(centre(t) / 1000));
  const body = mul(hp2(lp2(noise(len, seed + 31), 240, 0.7), 70, 0.7), (t) => (t < PRE + dOut ? E(t) * 0.35 : E(t) * 0.15));
  const fl = (ph) => (t) => 1 + 0.12 * Math.sin(TAU * 5 * t + seed + ph);
  return [mix(len, [mul(shape(a), fl(0))], [body]), mix(len, [mul(shape(b), fl(1.7))], [body])];
}
for (const [o, i] of OUTIN) {
  for (const [v, s] of [["a", 0], ["b", 1]]) {
    add(`outIn${o}${i}${v}`, outIn(o * HB_S, i * HB_S, 1500 + o * 10 + i + s * 100, s), { lead: PRE + o * HB_S, peakDb: PEAK.camera, kind: "mark" });
  }
}

// ---------------------------------------------------------------- transition accents

// Riser into a cut: air and a rising band that stop on the hit (lead = end of the rise).
function riser(sec, seed, f0, f1) {
  const len = n(sec + 0.04);
  const [a, b] = wide(len, seed, 0.8);
  const env = (t) => {
    const u = t / sec;
    if (u >= 1) return Math.max(0, 1 - (t - sec) / 0.02);
    return u ** 2.2;
  };
  const shape = (x) => mul(hp2(bp(x, (t) => expo(f0, f1, (t / sec) ** 1.3), 1.4), 150, 0.7), env);
  // a few slow, rising "shepard-free" partial-less tremolos give it motion without pitch
  const trem = (t) => 0.8 + 0.2 * Math.sin(TAU * (4 + 14 * (t / sec) ** 2) * t);
  return [mul(shape(a), trem), mul(shape(b), trem)];
}
add("riser050", riser(0.5, 2001, 700, 5200), { lead: 0.5, peakDb: PEAK.transition, kind: "end" });
add("riser100a", riser(1.0, 2002, 450, 5600), { lead: 1.0, peakDb: PEAK.transition, kind: "end" });
add("riser100b", riser(1.0, 2003, 380, 4600), { lead: 1.0, peakDb: PEAK.transition, kind: "end" });
add("riser180", riser(1.8, 2004, 260, 6000), { lead: 1.8, peakDb: PEAK.transition, kind: "end" });

// Reverse swell: a decaying bloom played backwards, so it grows and stops dead on the cut (lead = end).
function reverseSwell(sec, seed, bright) {
  const len = n(sec);
  const [a, b] = wide(len, seed, 0.9);
  const fwd = (x) => mul(hp2(lp2(x, bright, 0.7), 200, 0.7), (t) => decay(t, sec / 4) * attack(t, 0.004));
  const [ra, rb] = room(fwd(a), { size: 1.1, damp: 0.4, seed });
  const L = mix(len, [fwd(a), 0.5], [ra, 0.9]), R = mix(len, [fwd(b), 0.5], [rb, 0.9]);
  return [L.reverse(), R.reverse()];
}
add("reverse060", reverseSwell(0.6, 2101, 5200), { peakDb: PEAK.transition, kind: "end", fadeIn: 0.05, fadeOut: 0.003 });
add("reverse100", reverseSwell(1.0, 2102, 4200), { peakDb: PEAK.transition, kind: "end", fadeIn: 0.08, fadeOut: 0.003 });

// Sub drop on landing: a soft sine glide from D#2 down to D#1 under a low thump. High-passed at 35 Hz.
function subDrop(sec, seed, glide) {
  const len = n(sec);
  const s = mul(sweep(sec, (t) => NOTE.Ds1 + (NOTE.Ds2 - NOTE.Ds1) * Math.exp(-t / glide)), (t) => attack(t, 0.012) * decay(t, sec / 3.2));
  const thump = mul(lp2(noise(len, seed), 180, 0.7), (t) => attack(t, 0.002) * decay(t, 0.05));
  return hp2(mix(len, [s, 1], [thump, 0.9]), 35, 0.7);
}
add("subDrop060", subDrop(0.6, 2201, 0.06), { peakDb: PEAK.sub });
add("subDrop110", subDrop(1.1, 2202, 0.1), { peakDb: PEAK.sub });

// Bloom: an airy reveal. Wide, soft-attacked air with a slow shimmer; no pitch. lead = the swell's peak.
function bloom(sec, seed, peakAt) {
  // v3: the air's own swell lasts `sec`; the file runs 0.7 s longer so the room rings out by itself (v2 cut it 17 dB
  // under the peak and needed a fade in the cue list).
  const len = n(sec + 0.7);
  const [a, b] = wide(len, seed, 1);
  const shape = (x) => mul(hp2(bp(x, (t) => expo(1800, 5200, Math.min(1, t / sec)), 0.8), 600, 0.7), (t) => bell(t / sec, peakAt) * (0.85 + 0.15 * Math.sin(TAU * 7 * t)));
  const [ra, rb] = room(shape(a), { size: 1.3, damp: 0.3, seed });
  return releaseS([mix(len, [shape(a), 0.7], [ra, 0.7]), mix(len, [shape(b), 0.7], [rb, 0.7])], sec, 0.05);
}
add("bloomA", bloom(1.4, 2301, 0.25), { peakDb: PEAK.transition - 2, kind: "peak" });
add("bloomB", bloom(1.0, 2302, 0.3), { peakDb: PEAK.transition - 2, kind: "peak" });

// ---------------------------------------------------------------- interface

// Mouse: a small, rounded switch. Down has a little more body than up. Centred near 2 kHz, not 4.
const mouse = (seed, f, body, tick) =>
  mix(
    n(0.06),
    [mul(bp(noise(n(0.06), seed), 2200 * f, 1.2), (t) => decay(t, 0.0018)), 6 * tick],
    [gen(0.06, (t) => Math.sin(TAU * 1250 * f * t) * decay(t, 0.004)), 0.4],
    [gen(0.06, (t) => Math.sin(TAU * 240 * f * t) * decay(t, 0.012)), 0.2 * body],
  );
[[1, 0.5], [0.94, 0.55], [1.06, 0.45]].forEach(([f, b], i) => add(`mouseDown${i + 1}`, mouse(3001 + i, f, b, 1), { peakDb: PEAK.ui }));
[[1.15, 0.2], [1.1, 0.22], [1.2, 0.18]].forEach(([f, b], i) => add(`mouseUp${i + 1}`, mouse(3011 + i, f, b, 0.8), { peakDb: PEAK.ui - 3 }));

// Keys: a short top tick, then the bottom-out knock 6 ms later (1.1 kHz band, 2.6 kHz edge, a quiet low body).
// lead = measured (the knock).
const key = (seed, f0, tail, thockAt = 0.006, bright = 1) => {
  const len = n(0.14);
  const thock = mix(
    len,
    [gen(0.14, (t) => Math.sin(TAU * (f0 + 25 * decay(t, 0.01)) * t) * decay(t, tail)), 0.22],
    [mul(bp(noise(len, seed), 1100 * bright, 1.6), (t) => decay(t, 0.006)), 6],
    [mul(bp(noise(len, seed + 1), 2600 * bright, 1.5), (t) => decay(t, 0.0015)), 2.2],
  );
  const tick = mul(bp(noise(n(0.02), seed + 2), 3000 * bright, 1.3), (t) => decay(t, 0.0012));
  return mix(len + n(thockAt), [tick, 2.2], [thock, 1, thockAt]);
};
[[150, 1], [168, 0.95], [140, 1.05], [176, 0.9]].forEach(([f, br], i) => add(`key${i + 1}`, key(3101 + i * 3, f, 0.02, 0.006, br), { peakDb: PEAK.ui }));
add("keyLarge1", key(3131, 112, 0.034, 0.008, 0.85), { peakDb: PEAK.ui + 1 });
add("keyLarge2", key(3134, 104, 0.04, 0.009, 0.8), { peakDb: PEAK.ui + 1 });

// Tab switch: a soft, glassy-but-dark tick. Six, rising a little (not a scale).
for (let i = 0; i < 6; i++) {
  const f = 1300 * 2 ** (i / 14);
  add(
    `tab${i + 1}`,
    mix(n(0.07), [gen(0.07, (t) => Math.sin(TAU * f * t) * decay(t, 0.008)), 0.5], [mul(bp(noise(n(0.02), 3200 + i), 2400, 1.5), (t) => decay(t, 0.0012)), 0.5], [gen(0.07, (t) => Math.sin(TAU * 420 * t) * decay(t, 0.006)), 0.2]),
    { peakDb: PEAK.ui - 4 },
  );
}

// Snap into a zone: a short knock (window settling, 1.1 kHz band and a quiet 165-205 Hz body) under a fine click.
// lead = the click.
const snap = (seed, f, tone) =>
  mix(
    n(0.2),
    [mul(bp(noise(n(0.02), seed), 3000 * tone, 1.6), (t) => decay(t, 0.0009)), 5],
    [gen(0.2, (t) => Math.sin(TAU * f * (0.8 + 0.2 * decay(t, 0.01)) * t) * attack(t, 0.0015) * decay(t, 0.03)), 0.3],
    [mul(bp(noise(n(0.2), seed + 1), 1100, 1.2), (t) => attack(t, 0.001) * decay(t, 0.02)), 3.5],
  );
[[180, 1], [196, 0.9], [168, 1.05], [205, 0.95]].forEach(([f, tone], i) => add(`snap${i + 1}`, snap(3301 + i * 2, f, tone), { peakDb: PEAK.snap }));

// Lift: a window picked up. A small upward air (0.2 s) with a faint unstick tick at the start. lead = 0.
const lift = (seed, sec, f1) => {
  const len = n(sec);
  const [a, b] = wide(len, seed, 0.5);
  const air = (x) => mul(hp2(bp(x, (t) => expo(500, f1, t / sec), 1.3), 200, 0.7), (t) => bell(t / sec, 0.35));
  const tick = mul(bp(noise(n(0.02), seed + 5), 1800, 1.5), (t) => decay(t, 0.0015));
  return addS(len, [[air(a), air(b)], 1], [tick, 0.5]);
};
add("lift1", lift(3401, 0.2, 2200), { peakDb: PEAK.soft });
add("lift2", lift(3402, 0.24, 1900), { peakDb: PEAK.soft });
add("lift3", lift(3403, 0.18, 2500), { peakDb: PEAK.soft });

// Card flip: switching to the next window in a stack. A quick flick of air that peaks on the swap, with a soft
// paper tick there. lead = the tick (the swap moment).
const flip = (seed, sec, at, up) => {
  const len = n(sec);
  const [a, b] = wide(len, seed, 0.5);
  const air = (x) => mul(hp2(bp(x, (t) => (up ? expo(900, 3200, t / sec) : expo(3200, 900, t / sec)), 1.4), 250, 0.7), (t) => bell(t / sec, at / sec));
  const tick = mul(bp(noise(n(0.02), seed + 3), 2100, 1.3), (t) => decay(t, 0.0014));
  return addS(len, [[air(a), air(b)], 1], [tick, 0.6, at]);
};
add("flip1", flip(3501, 0.18, 0.1, true), { peakDb: PEAK.soft + 2, kind: "peak" });
add("flip2", flip(3502, 0.2, 0.11, true), { peakDb: PEAK.soft + 2, kind: "peak" });
add("flip3", flip(3503, 0.16, 0.09, false), { peakDb: PEAK.soft + 2, kind: "peak" });
add("flip4", flip(3504, 0.19, 0.1, false), { peakDb: PEAK.soft + 2, kind: "peak" });

// Tidy: many windows arranging at once. A soft swell under a run of quiet, slightly randomised settles that
// gathers to the end; lead = the last settle (when everything has arrived).
function tidy(seed, sec, count) {
  const len = n(sec + 0.15);
  const r = mulberry32(seed);
  const [a, b] = wide(len, seed + 1, 0.8);
  const swell = (x) => mul(hp2(bp(x, (t) => expo(600, 1600, t / sec), 1), 200, 0.7), (t) => bell(t / (sec + 0.1), 0.8) * 0.6);
  const parts = [[[swell(a), swell(b)], 1]];
  for (let i = 0; i < count; i++) {
    const at = sec * (1 - (1 - (i + 1) / count) ** 1.6) - 0.004 * r();
    const f = 170 + 60 * r();
    const s = mix(n(0.06), [gen(0.06, (t) => Math.sin(TAU * f * t) * attack(t, 0.001) * decay(t, 0.012)), 0.25], [mul(bp(noise(n(0.06), seed + 10 + i), 1300, 1.4), (t) => attack(t, 0.0008) * decay(t, 0.006)), 3]);
    const p = (r() * 2 - 1) * 0.6;
    parts.push([[s.map((v) => v * Math.cos(((p + 1) * Math.PI) / 4) * Math.SQRT2), s.map((v) => v * Math.sin(((p + 1) * Math.PI) / 4) * Math.SQRT2)], 0.5 + 0.5 * (i / count), at]);
  }
  return addS(len, ...parts);
}
add("tidy1", tidy(3601, 0.6, 6), { lead: 0.6, peakDb: PEAK.soft + 2, kind: "end" });
add("tidy2", tidy(3602, 0.8, 8), { lead: 0.8, peakDb: PEAK.soft + 2, kind: "end" });

// ---------------------------------------------------------------- type

// Caption arriving: the faintest breath of air (lead = its peak, when the text settles).
const caption = (seed, sec, peakAt) => {
  const len = n(sec);
  const [a, b] = wide(len, seed, 0.8);
  const shape = (x) => mul(hp2(bp(x, (t) => expo(1200, 2600, t / sec), 0.9), 400, 0.7), (t) => bell(t / sec, peakAt));
  return [shape(a), shape(b)];
};
add("caption1", caption(4001, 0.3, 0.55), { peakDb: PEAK.caption, kind: "peak" });
add("caption2", caption(4002, 0.34, 0.5), { peakDb: PEAK.caption, kind: "peak" });
add("caption3", caption(4003, 0.26, 0.6), { peakDb: PEAK.caption, kind: "peak" });

// Chip popping in: a soft, round pop (a fast-gliding resonance, so it reads as a shape more than a pitch).
const chip = (seed, f) =>
  mix(
    n(0.12),
    [mul(bp(noise(n(0.12), seed), (t) => f * (0.7 + 0.6 * (1 - Math.exp(-t / 0.012))), 6), (t) => attack(t, 0.002) * decay(t, 0.03)), 2.2],
    [gen(0.12, (t) => Math.sin(TAU * f * 0.5 * t) * attack(t, 0.002) * decay(t, 0.014)), 0.3],
  );
[900, 1000, 820, 1100].forEach((f, i) => add(`chip${i + 1}`, chip(4101 + i, f), { peakDb: PEAK.chip }));

// ---------------------------------------------------------------- brand

// Title hit: sub (D#1 under a D#2 glide), a dark body, and a soft bell of root and fifth (D#3, A#3, D#4) in a
// small room. lead = 0. Tonal content is root and fifth only.
function brandHit(seed, sec, partials, sub, bright) {
  const len = n(sec);
  const subL = hp2(mul(sweep(sec, (t) => NOTE.Ds1 * (1 + 0.9 * Math.exp(-t / 0.05))), (t) => attack(t, 0.004) * decay(t, 0.55)), 32, 0.7);
  const body = mul(lp2(noise(len, seed), 260, 0.8), (t) => attack(t, 0.002) * decay(t, 0.09));
  const snapTop = mul(bp(noise(len, seed + 1), 2600 * bright, 0.9), (t) => decay(t, 0.006));
  const bellTone = gen(sec, (t) =>
    partials.reduce((s, [f, g, tau], k) => s + g * Math.sin(TAU * f * t + k) * attack(t, 0.006) * decay(t, tau) * (1 + 0.003 * Math.sin(TAU * 4.5 * t + k)), 0),
  );
  const dry = mix(len, [subL, sub], [body, 0.8], [snapTop, 0.25], [bellTone, 0.45]);
  const [ra, rb] = room(mix(len, [bellTone, 0.6], [snapTop, 0.3], [body, 0.2]), { size: 1.2, damp: 0.45, seed });
  return [mix(len, [dry, 1], [ra, 0.45]), mix(len, [dry, 1], [rb, 0.45])];
}
void brandHit; // v2's recipe, kept for reference: its sub sat 16 dB under the drop's 808 and its tails were cut.

/**
 * Brand hit, v3: carved for the 808. The 808 owns everything under about 90 Hz on the drop and the outro, so the hit
 * has no sub at all (the whole sound is high-passed at `hpHz`); its weight is a low-mid thump (110-320 Hz, the "body"
 * of a heavy object set down), a mid crack (1-1.6 kHz) and a bright top (2.4-3.2 kHz edge, 6-9 kHz air), and a bell of
 * chord tones in a small room. Every layer decays by itself and the whole hit is given a natural release, so the file
 * ends at least 60 dB under its peak. lead = the onset.
 */
function carvedHit(seed, sec, partials, { hpHz = 100, body = 1, crack = 0.5, top = 0.35, air = 0.12, bellGain = 0.5, roomGain = 0.5, releaseFrom = sec * 0.6 } = {}) {
  const len = n(sec);
  const thump = mul(hp2(lp2(noise(len, seed), 320, 0.9), 110, 0.7), (t) => attack(t, 0.0015) * decay(t, 0.075));
  // a pitched knock under the thump: the bell's lowest partial an octave down, very short, so the body has a centre
  const knock = gen(sec, (t) => Math.sin(TAU * (partials[0][0] / 2) * (1 + 0.12 * Math.exp(-t / 0.01)) * t) * attack(t, 0.002) * decay(t, 0.06));
  const crackL = mul(bp(noise(len, seed + 1), 1300, 1.1), (t) => attack(t, 0.0006) * decay(t, 0.012));
  const topL = mul(bp(noise(len, seed + 2), 2800, 0.9), (t) => decay(t, 0.007));
  const airL = mul(hp2(noise(len, seed + 3), 6000, 0.7), (t) => attack(t, 0.001) * decay(t, 0.035));
  const bellTone = gen(sec, (t) =>
    partials.reduce((s, [f, g, tau], k) => s + g * Math.sin(TAU * f * t + k) * attack(t, 0.004) * decay(t, tau) * (1 + 0.003 * Math.sin(TAU * 4.5 * t + k)), 0),
  );
  const dry = mix(len, [thump, body], [knock, 0.35 * body], [crackL, crack], [topL, top], [airL, air], [bellTone, bellGain]);
  // Only the bell and the body go into the room: transients fed into its combs came back as a 25 ms flutter.
  const [ra, rb] = room(mix(len, [bellTone, 0.6], [lp2(crackL, 900, 0.7), 0.2], [thump, 0.15]), { size: 1.15, damp: 0.45, seed });
  const out = [hp2(hp2(mix(len, [dry, 1], [ra, roomGain]), hpHz, 0.7), hpHz, 0.7), hp2(hp2(mix(len, [dry, 1], [rb, roomGain]), hpHz, 0.7), hpHz, 0.7)];
  return releaseS(out, releaseFrom, 0.08);
}
// The drop (3:1, B bass): bell on D#4, F#4, B4. Its job is the mid and high weight of the landing.
add("titleHit", carvedHit(5001, 2.2, [[NOTE.Ds4, 1, 0.55], [NOTE.Fs4, 0.7, 0.45], [NOTE.B4, 0.45, 0.35], [NOTE.Ds4 * 2.756, 0.05, 0.1]], { hpHz: 105, body: 1, crack: 0.55, top: 0.4, air: 0.14 }), { peakDb: PEAK.brand });
// The outro's downbeat (31:1, B bass): a softer, longer bell of B3, D#4, F#4, B4 over the same carved body.
add("endHit", carvedHit(5002, 2.8, [[NOTE.B3, 0.8, 0.8], [NOTE.Ds4, 1, 0.75], [NOTE.Fs4, 0.5, 0.6], [NOTE.B4, 0.25, 0.45]], { hpHz: 90, body: 0.8, crack: 0.3, top: 0.22, air: 0.08, bellGain: 0.6, roomGain: 0.6, releaseFrom: 1.7 }), { peakDb: PEAK.brand - 1 });

// The film's last bell (with the outro's last hit, 1.2 s before the film ends): the end hit's chord, short enough to
// die away by itself before the end (released from 0.45 s, gone by 1.1 s), so the master fade never cuts it.
add("endBell", carvedHit(5003, 1.1, [[NOTE.B3, 0.8, 0.35], [NOTE.Ds4, 1, 0.32], [NOTE.Fs4, 0.5, 0.26], [NOTE.B4, 0.25, 0.2]], { hpHz: 120, body: 0.3, crack: 0.15, top: 0.12, air: 0.05, bellGain: 0.7, roomGain: 0.5, releaseFrom: 0.45 }), { peakDb: PEAK.brand - 3 });

// ---------------------------------------------------------------- kit v3: the drop's gesture, openings, slides, accents

// Launch: the windows leave on the 808 push. The push owns the low end and the impact, so the launch is a release
// in the highs: a tight double tick (2.5-4 kHz) and a short upward flick of air (700 Hz -> 5 kHz over `sec`) that
// thins out as the windows fly, handing the ear to the 808 instead of stacking on its attack. High-passed at 400 Hz.
function launch(sec, seed, f1) {
  const len = n(sec + 0.15);
  const [a, b] = wide(len, seed, 0.9);
  const air = (x) => mul(hp2(bp(x, (t) => expo(700, f1, Math.min(1, t / sec)), 1.3), 400, 0.7), (t) => attack(t, 0.004) * (t < sec * 0.35 ? 1 : decay(t - sec * 0.35, sec * 0.35)));
  const tick = mul(bp(noise(n(0.03), seed + 4), 3300, 1.4), (t) => decay(t, 0.0012));
  const tick2 = mul(bp(noise(n(0.03), seed + 5), 2600, 1.4), (t) => decay(t, 0.0015));
  return addS(len, [[air(a), air(b)], 0.8], [tick, 1.4], [tick2, 0.8, 0.018]);
}
add("launchA", launch(0.22, 7001, 5200), { peakDb: PEAK.snap - 2 });
add("launchB", launch(0.26, 7002, 4600), { peakDb: PEAK.snap - 2 });

// Flight: air carried by many windows at once, a swell that rises from the launch and stops as they land (lead =
// the stop, kind "end"), centred 900 Hz - 2.4 kHz, wide. No ticks: each landing has its own cue.
function flight(sec, seed) {
  const len = n(sec + 0.06);
  const [a, b] = wide(len, seed, 1);
  const shape = (x) => mul(hp2(bp(x, (t) => expo(900, 2400, Math.min(1, t / sec)), 1.0), 300, 0.7), (t) => (t < sec ? Math.sin((Math.PI / 2) * (t / sec)) ** 1.5 : Math.max(0, 1 - (t - sec) / 0.05) ** 2));
  return [shape(a), shape(b)];
}
add("flight020", flight(0.2, 7011), { lead: 0.2, peakDb: PEAK.camera - 4, kind: "end", fadeIn: 0.003 });
add("flight030", flight(0.3, 7012), { lead: 0.3, peakDb: PEAK.camera - 4, kind: "end", fadeIn: 0.003 });

// Stack landing: a window set down hard on the stack. Heavier than a snap: a wooden-glass knock (a 150-260 Hz body,
// tuned to B2/D#3), a crisp click on top and a short room. High-passed at 100 Hz: the 808 keeps the sub.
const stackLand = (seed, f, tone) => {
  const sec = 0.45;
  const len = n(sec);
  const body = gen(sec, (t) => Math.sin(TAU * f * (1 + 0.15 * Math.exp(-t / 0.008)) * t) * attack(t, 0.001) * decay(t, 0.045));
  const knock = mul(bp(noise(len, seed), 900 * tone, 1.2), (t) => attack(t, 0.0008) * decay(t, 0.018));
  const click = mul(bp(noise(n(0.02), seed + 1), 3200 * tone, 1.5), (t) => decay(t, 0.0009));
  const dry = mix(len, [body, 0.7], [knock, 2.6], [click, 3.4]);
  const [ra, rb] = room(mix(len, [lp2(knock, 700, 0.7), 1], [body, 0.3]), { size: 0.55, damp: 0.5, seed });
  return releaseS([hp2(mix(len, [dry, 1], [ra, 0.35]), 100, 0.7), hp2(mix(len, [dry, 1], [rb, 0.35]), 100, 0.7)], 0.22, 0.05);
};
add("stackLand1", stackLand(7021, NOTE.Ds3, 1), { peakDb: PEAK.snap + 1 });
add("stackLand2", stackLand(7023, NOTE.B2 * 1.25, 0.92), { peakDb: PEAK.snap + 1 });

// Window opens from an origin: it grows out of a point to full size. A soft swell that rises with the growth (band
// opening 450 Hz -> 2.2 kHz) and settles with a faint glassy seat at full size (lead = full size, kind "end").
function opens(sec, seed, f1) {
  const len = n(sec + 0.12);
  const [a, b] = wide(len, seed, 0.6);
  const swell = (x) => mul(hp2(bp(x, (t) => expo(450, f1, Math.min(1, t / sec)), 1.2), 250, 0.7), (t) => (t < sec ? Math.sin((Math.PI / 2) * (t / sec)) ** 2 : decay(t - sec, 0.025)));
  const seat = mix(n(0.08), [mul(bp(noise(n(0.08), seed + 3), 1700, 1.6), (t) => attack(t, 0.0008) * decay(t, 0.006)), 1], [gen(0.08, (t) => Math.sin(TAU * 620 * t) * attack(t, 0.001) * decay(t, 0.012)), 0.12]);
  return addS(len, [[swell(a), swell(b)], 1], [seat, 0.55, sec]);
}
add("open020", opens(0.2, 7031, 2200), { lead: 0.2, peakDb: PEAK.soft, kind: "end" });
add("open030", opens(0.3, 7032, 2000), { lead: 0.3, peakDb: PEAK.soft, kind: "end" });
add("open040", opens(0.4, 7033, 2400), { lead: 0.4, peakDb: PEAK.soft, kind: "end" });

// Slide: something shifting sideways in the interface (a label sliding out of a button, a tab bar becoming a pill).
// Smooth, close air (1-2.5 kHz) with a light felt texture, panned a little along the motion; lead = the peak.
function slide(sec, seed, dir) {
  const len = n(sec);
  const [a, b] = wide(len, seed, 0.4);
  const tex = (t) => 0.85 + 0.15 * Math.sin(TAU * 31 * t + seed);
  const shape = (x) => mul(hp2(bp(x, (t) => 1000 + 1500 * Math.sin(Math.PI * Math.min(1, t / sec)), 1.1), 350, 0.7), (t) => bell(t / sec, 0.45) * tex(t));
  return pan([shape(a), shape(b)], (u) => dir * (-0.35 + 0.7 * u), sec);
}
add("slide025a", slide(0.25, 7041, 1), { peakDb: PEAK.soft, kind: "peak" });
add("slide025b", slide(0.25, 7042, -1), { peakDb: PEAK.soft, kind: "peak" });
add("slide040a", slide(0.4, 7043, 1), { peakDb: PEAK.soft, kind: "peak" });
add("slide040b", slide(0.4, 7044, -1), { peakDb: PEAK.soft, kind: "peak" });

// Picker: a panel of windows opening (larger than a chip): a rounded pop gliding up, a little low-mid body and a
// short airy bloom with a small room. lead = the onset.
function picker(seed, f) {
  const sec = 0.4;
  const len = n(sec);
  const pop = mul(bp(noise(len, seed), (t) => f * (0.65 + 0.7 * (1 - Math.exp(-t / 0.02))), 7), (t) => attack(t, 0.002) * decay(t, 0.045));
  const body = gen(sec, (t) => Math.sin(TAU * f * 0.25 * t) * attack(t, 0.002) * decay(t, 0.03));
  const [a, b] = wide(len, seed + 7, 0.8);
  const air = (x) => mul(hp2(bp(x, (t) => expo(1200, 3200, Math.min(1, t / 0.14)), 1.0), 500, 0.7), (t) => bell(t / 0.2, 0.3));
  const [ra, rb] = room(pop, { size: 0.7, damp: 0.5, seed });
  return releaseS(addS(len, [[pop, pop], 2.2], [[body, body], 0.35], [[air(a), air(b)], 0.6], [[ra, rb], 0.5]), 0.22, 0.05);
}
add("picker1", picker(7051, 760), { peakDb: PEAK.chip + 1 });
add("picker2", picker(7052, 840), { peakDb: PEAK.chip + 1 });

/**
 * Chapter accents, one per chapter downbeat (bars 11, 17, 23), tuned to the bass under each (B, G#, B). One family:
 * a felt mallet on a low tuned body above the 808 (fundamental at or above 100 Hz, the whole high-passed at 95 Hz),
 * a soft attack transient and a small room; each chapter has its own gesture:
 * - Switch: a flick of two notes, F#3 then B3 a 32nd apart, as one thing swapped for another;
 * - Shape: a three-note chord of G#3, B3, D#4 struck at once, glassier (more upper partials): a layout, a shape;
 * - Move: one B3 whose body glides down from F#3 to B2 as it sounds: something carried and set down.
 * lead = the onset of the first note.
 */
function mallet(f, t, { tau = 0.35, bright = 0.3, glide = 0 } = {}) {
  if (t < 0) return 0;
  const ff = glide ? f * (1 + glide * Math.exp(-t / 0.06)) : f;
  const a = attack(t, 0.003);
  return a * (Math.sin(TAU * ff * t) * decay(t, tau) + bright * Math.sin(TAU * 2 * ff * t) * decay(t, tau * 0.4) + 0.4 * bright * Math.sin(TAU * 3.01 * ff * t) * decay(t, tau * 0.2));
}
function accent(seed, notes, { body = NOTE.B2, bodyGlide = 0, bright = 0.3, sec = 1.1 } = {}) {
  const len = n(sec);
  const tone = gen(sec, (t) => notes.reduce((s, [f, at, g]) => s + g * mallet(f, t - at, { bright }), 0));
  const low = gen(sec, (t) => Math.sin(TAU * body * (1 + bodyGlide * Math.exp(-t / 0.08)) * t) * attack(t, 0.004) * decay(t, 0.16));
  const felt = mul(bp(noise(len, seed), 1600, 1.0), (t) => attack(t, 0.0008) * decay(t, 0.008));
  const [ra, rb] = room(tone, { size: 1.0, damp: 0.5, seed });
  const dry = mix(len, [tone, 1], [low, 0.8], [felt, 0.7]);
  return releaseS([hp2(mix(len, [dry, 1], [ra, 0.4]), 95, 0.7), hp2(mix(len, [dry, 1], [rb, 0.4]), 95, 0.7)], sec * 0.55, 0.08);
}
add("accentSwitch", accent(7061, [[NOTE.Fs3, 0, 0.8], [NOTE.B3, 0.055, 1]], { body: NOTE.B2 }), { peakDb: PEAK.transition });
add("accentShape", accent(7062, [[NOTE.Gs3, 0, 0.8], [NOTE.B3, 0, 0.6], [NOTE.Ds4, 0, 0.55]], { body: NOTE.Gs2, bright: 0.5 }), { peakDb: PEAK.transition });
add("accentMove", accent(7063, [[NOTE.B3, 0, 1]], { body: NOTE.B2, bodyGlide: 0.5 }), { peakDb: PEAK.transition });

// Inhale: a short reverse swell into the drop's push, quiet, high-passed, that leaves the music's own gap audible
// and stops on the push (lead = the stop).
add("inhale035", releaseS(reverseSwell(0.35, 7071, 6000), 0.0, 1e6), { peakDb: PEAK.transition, kind: "end", fadeIn: 0.04, fadeOut: 0.003 });
// The break's long reverse swell: it rises through the silence and stops on the pickups.
add("reverse180", reverseSwell(1.8, 7072, 3800), { peakDb: PEAK.transition, kind: "end", fadeIn: 0.2, fadeOut: 0.003 });

// ---------------------------------------------------------------- touch

// Fingertip tap on glass: a soft, damped "tock" (body 350-700 Hz) with a tiny dull contact transient. lead = 0.
const tap = (seed, f) =>
  mix(
    n(0.09),
    [mul(bp(noise(n(0.09), seed), f, 2.5), (t) => attack(t, 0.0008) * decay(t, 0.012)), 2],
    [gen(0.09, (t) => Math.sin(TAU * f * 0.5 * t) * attack(t, 0.001) * decay(t, 0.01)), 0.4],
    [mul(bp(noise(n(0.01), seed + 1), 1800, 1.2), (t) => decay(t, 0.0007)), 0.3],
  );
[520, 470, 580].forEach((f, i) => add(`tap${i + 1}`, tap(6001 + i, f), { peakDb: PEAK.touch }));

// Drag: skin sliding on glass. Band-limited friction with a slow, irregular grain; soft in, soft out. lead = 0.
function drag(seed, sec) {
  const len = n(sec);
  const r = mulberry32(seed + 9);
  const [a, b] = wide(len, seed, 0.4);
  const grain = new Float32Array(len);
  let g = 0.6;
  for (let i = 0; i < len; i++) {
    if (i % 480 === 0) g = 0.55 + 0.45 * r();
    grain[i] = g;
  }
  const gs = lp(grain, 18);
  const shape = (x) => mul(hp2(bp(x, 1500, 0.9), 500, 0.7), (t, i) => gs[i] * attack(t, 0.04) * Math.min(1, (sec - t) / 0.08));
  return [shape(a), shape(b)];
}
add("drag060", drag(6101, 0.6), { peakDb: PEAK.touch - 4, fadeIn: 0.03 });
add("drag120", drag(6102, 1.2), { peakDb: PEAK.touch - 4, fadeIn: 0.03 });

// ================================================================ kit v4: pitch, bodies, edges
//
// A film whose sound works well, measured: its weight is pitched (sub booms whose pitch falls from about
// 175 Hz to 45-50 Hz in the first 80-100 ms, then rings; tonal blips of 2-5 inharmonic partials in 300 Hz-1.5 kHz that
// decay 20 dB in 15-80 ms, often an octave pair; gated triplet stutters; metallic 3.2-3.5 kHz pings with 9-12 kHz
// partials) and its top is wide (L/R correlation 0.35-0.47 above 600 Hz, against 0.78-0.95 in the mix with kit v3 above
// 2 kHz) rather than panned. Kit v4 brings pitch into the moving sounds and gives the landings and interface sounds a
// tuned body and a defined edge. Every pitch is a tone of the track (D# minor, tuned -5 cents): mostly D# and F#, which
// sit in every chord of the film's bars (D# minor, B major, G# minor); B and G# where the bass under the cue is known.

const PC = { C: 0, Cs: 1, D: 2, Ds: 3, E: 4, F: 5, Fs: 6, G: 7, Gs: 8, A: 9, As: 10, B: 11 };
/** A note name such as "Ds4" (D#4) or "B2" as Hz, tuned to the track (-5 cents). */
const hz = (name) => {
  const m = /^([A-G]s?)(-?\d)$/.exec(name);
  if (!m) throw new Error(`bad note ${name}`);
  const midi = 12 * (Number(m[2]) + 1) + PC[m[1]];
  return tune(440 * 2 ** ((midi - 69) / 12));
};
const HB4 = 60 / 136 / 2; // one half-beat, s
const smooth = (u) => (u <= 0 ? 0 : u >= 1 ? 1 : 0.5 - 0.5 * Math.cos(Math.PI * u));
const clamp01 = (u) => Math.min(1, Math.max(0, u));

/** A soft saw: harmonics k = 1..6 at 1/k^tilt, band-limited under 9 kHz, its frequency following f(t). */
function softSaw(sec, f, { tilt = 1.7, harm = 6, ph0 = 0 } = {}) {
  const a = new Float32Array(n(sec));
  let ph = ph0;
  for (let i = 0; i < a.length; i++) {
    const fr = val(f, i / SR);
    ph += (TAU * fr) / SR;
    let s = 0;
    for (let k = 1; k <= harm && k * fr < 9000; k++) s += Math.sin(k * ph) / k ** tilt;
    a[i] = s;
  }
  return a;
}
/** Two detuned voices, one per side (+-cents), so the tone is wide without panning; `spread(u)` in 0..1 widens it. */
function pairVoice(sec, f, { cents = 5, tilt = 1.7, spread = () => 0.6, harm = 6 } = {}) {
  const up = 2 ** (cents / 1200), dn = 2 ** (-cents / 1200);
  const A = softSaw(sec, (t) => val(f, t) * up, { tilt, harm, ph0: 0.3 });
  const B = softSaw(sec, (t) => val(f, t) * dn, { tilt, harm, ph0: 1.9 });
  const L = new Float32Array(A.length), R = new Float32Array(A.length);
  for (let i = 0; i < A.length; i++) {
    const w = clamp01(spread(i / SR));
    L[i] = A[i] * (0.5 + w / 2) + B[i] * (0.5 - w / 2);
    R[i] = B[i] * (0.5 + w / 2) + A[i] * (0.5 - w / 2);
  }
  return [L, R];
}
const peakOf = (x) => {
  let m = 0;
  for (const ch of stereo(x)) for (let i = 0; i < ch.length; i++) m = Math.max(m, Math.abs(ch[i]));
  return m || 1;
};
const norm = (x, g = 1) => {
  const k = g / peakOf(x);
  return stereo(x).map((ch) => ch.map((v) => v * k));
};

// ---------------------------------------------------------------- camera moves, v4
//
// A camera move = a tuned glide under air. The glide follows the move's progress (the film's ease): rising into a push
// (the frame narrows), falling on a pull-out, an arch on a lateral pan; its level is the camera's speed (as v3's air:
// speed^1.6 with soft shoulders), a little broader so the pitch is heard around the fastest frame; its low-pass opens
// with the speed. Under it the v3 air at about half its old share. The tone is two detuned soft saws, one per side, an
// octave sine above at -15 dB; on a push the voices spread from narrow to wide, on a pull-out they close. A pan
// sweeps both layers across the stereo field in the camera's direction. Durations are the picture's: 2 to 6
// half-beats (0.44 to 1.32 s). Three variants per kind, related (same recipe, endpoints a chord tone) but not identical.
const CAM_NOTES = {
  push: [["Fs3", "Ds4"], ["Ds3", "B3"], ["B2", "Fs3"]],
  pull: [["Ds4", "Fs3"], ["B3", "Ds3"], ["Fs3", "B2"]],
  pan: [["B3", "Ds4"], ["Fs3", "B3"], ["Ds3", "Fs3"]],
};
function camMove(kind, hb, v, seed) {
  const d = hb * HB4;
  const sec = PRE + d + TAIL;
  const len = n(sec);
  const E = speedEnv(d);
  const u = (t) => clamp01((t - PRE) / d);
  const [n0, n1] = CAM_NOTES[kind][v];
  const f0 = hz(n0), f1 = hz(n1);
  const f = kind === "pan" ? (t) => expo(f0, f1, Math.sin(Math.PI * u(t))) : (t) => expo(f0, f1, smooth(u(t)));
  const spread = kind === "push" ? (t) => 0.15 + 0.75 * smooth(u(t)) : kind === "pull" ? (t) => 0.9 - 0.75 * smooth(u(t)) : () => 0.5;
  let tone = pairVoice(sec, f, { cents: 6, tilt: 1.8, spread });
  const oct = mul(sweep(sec, (t) => 2 * val(f, t)), () => 0.18); // phase-accumulated, so a glide stays an octave above
  const toneEnv = (t) => Math.min(1, E(t) ** 0.75 * 1.1);
  tone = tone.map((ch) => mul(lp2(mix(len, [ch], [oct]), (t) => 500 + 3200 * E(t), 0.7), toneEnv));
  tone = tone.map((ch) => hp2(ch, 90, 0.7));
  const centre = kind === "push" ? (x) => expo(300, 2600, clamp01(x * 1.1)) : kind === "pull" ? (x) => expo(2400, 300, clamp01(x * 1.1)) : (x) => 420 + 1500 * Math.sin(Math.PI * clamp01(x)) ** 1.5;
  // v4: the air is wider than v3's (L/R correlation about 0.35 instead of 0.8: wide, not panned)
  let air = cameraAir(d, seed, centre, { body: d >= 0.85 ? 0.4 : 0.15, rumble: 0.1, q: kind === "pan" ? 1.2 : 1.0, width: 0.3 });
  const mixLR = [0, 1].map((c) => mix(len, [norm(tone)[c], 0.75], [norm(air)[c], 0.42]));
  if (kind === "pan") {
    const dir = v === 1 ? -1 : 1; // variant b sweeps right to left; a and c left to right
    return pan(mixLR, (x) => dir * (-0.75 + 1.5 * clamp01((x * sec - PRE) / d)), sec);
  }
  return mixLR;
}
const CAM_HB = [2, 3, 4, 5, 6];
for (const hb of CAM_HB) {
  ["a", "b", "c"].forEach((vn, v) => {
    const meta = (kind) => ({ fam: "camera", desc: `camera ${kind}, ${hb} half-beats`, notes: CAM_NOTES[kind][v] });
    add(`camPush${hb}${vn}`, camMove("push", hb, v, 8000 + hb * 10 + v), { peakDb: PEAK.camera, kind: "peak", meta: meta("push") });
    add(`camPull${hb}${vn}`, camMove("pull", hb, v, 8100 + hb * 10 + v), { peakDb: PEAK.camera, kind: "peak", meta: meta("pull") });
    add(`camPan${hb}${vn}`, camMove("pan", hb, v, 8200 + hb * 10 + v), { peakDb: PEAK.camera, kind: "peak", meta: meta("pan") });
  });
}

/**
 * Out-and-in, v4: the chapter breath with a tone. The out half falls (F#4 to D#3 or B3 to D#3), the in half rises
 * back (D#3 to F#4 / D#4), both following the camera's progress; the tone fades to nothing at the apex, where the
 * chapter accent sounds, and the v3 air carries on under it at a lower share. lead = the apex (mark).
 */
function outInTone(dOut, dIn, seed, variant) {
  const base = outIn(dOut, dIn, seed, variant);
  const sec = PRE + dOut + dIn + TAIL;
  const len = n(sec);
  const [hi, lo, hi2] = variant ? ["B3", "Ds3", "Ds4"] : ["Fs4", "Ds3", "Fs4"];
  const uO = (t) => clamp01((t - PRE) / dOut), uI = (t) => clamp01((t - PRE - dOut) / dIn);
  const f = (t) => (t < PRE + dOut ? expo(hz(hi), hz(lo), smooth(uO(t))) : expo(hz(lo), hz(hi2), smooth(uI(t))));
  const E = (t) => {
    if (t < PRE + dOut) {
      const x = uO(t);
      return t < PRE ? 0 : Math.sin(Math.PI * x) ** 1.3;
    }
    const y = (t - PRE - dOut) / dIn;
    return y < 1 ? Math.sin(Math.PI * y) ** 1.3 : Math.exp(-(y - 1) * dIn / 0.08) * Math.sin(Math.PI * 0.999) ** 1.3;
  };
  const spread = (t) => (t < PRE + dOut ? 0.9 - 0.6 * smooth(uO(t)) : 0.3 + 0.6 * smooth(uI(t)));
  let tone = pairVoice(sec, f, { cents: 6, tilt: 1.8, spread });
  tone = tone.map((ch) => hp2(mul(lp2(ch, (t) => 500 + 2800 * E(t), 0.7), E), 90, 0.7));
  return [0, 1].map((c) => mix(len, [norm(tone)[c], 0.7], [norm(base)[c], 0.5]));
}
for (const [o, i] of [[4, 3], [3, 3], [4, 4], [3, 2]]) {
  for (const [v, s] of [["a", 0], ["b", 1]]) {
    add(`outInT${o}${i}${v}`, outInTone(o * HB_S, i * HB_S, 1600 + o * 10 + i + s * 100, s), { lead: PRE + o * HB_S, peakDb: PEAK.camera, kind: "mark", meta: { fam: "camera", desc: `chapter breath with tone, out ${o} half-beats, in ${i}`, notes: s ? ["B3", "Ds3", "Ds4"] : ["Fs4", "Ds3", "Fs4"] } });
  }
}

// ---------------------------------------------------------------- landings: the tuned tock
//
// A landing is a short pitched "tock": a damped resonance with a body (fundamental tau 70-90 ms, an octave partial and
// a twelfth that die faster, a quick pitch drop of 4 % in the first 5 ms as a struck object), a low thump (noise
// 90-350 Hz, 15 ms) and the fine click on top (3.8 kHz edge, 0.8 ms). Notes across the chord tones, so a run of
// landings plays a figure instead of a rattle. A "settle" is the same body, softer, shorter and without the click: a
// second window coming to rest a few frames after the first.
function tockVoice(f, { tau = 0.08, bright = 1 } = {}) {
  return (t) => {
    const ff = f * (1 + 0.04 * Math.exp(-t / 0.005));
    const a = attack(t, 0.0012);
    return a * (Math.sin(TAU * ff * t) * decay(t, tau) + 0.32 * bright * Math.sin(TAU * 2 * ff * t + 0.5) * decay(t, tau * 0.45) + 0.14 * bright * Math.sin(TAU * 3.01 * ff * t + 1.1) * decay(t, tau * 0.22) + 0.05 * bright * Math.sin(TAU * 4.23 * ff * t) * decay(t, tau * 0.12));
  };
}
function tock(note, seed, { click = 1, thump = 1, tau = 0.08, sec = 0.4 } = {}) {
  const len = n(sec);
  const tone = gen(sec, tockVoice(hz(note), { tau }));
  const th = mul(hp2(lp2(noise(len, seed), 350, 0.8), 90, 0.7), (t) => attack(t, 0.0008) * decay(t, 0.015));
  const cl = lp2(mul(bp(noise(n(0.02), seed + 1), 3800, 1.5), (t) => attack(t, 0.0002) * decay(t, 0.0008)), 6200, 0.7);
  const dry = mix(len, [tone, 1], [th, 0.9 * thump], [cl, 3.5 * click]);
  const [ra, rb] = room(mul(tone, () => 0.5), { size: 0.55, damp: 0.5, seed });
  return releaseS([hp2(mix(len, [dry], [ra, 0.18]), 85, 0.7), hp2(mix(len, [dry], [rb, 0.18]), 85, 0.7)], sec * 0.6, 0.04);
}
const TOCKS = ["Ds4", "Fs4", "Gs4", "B4", "Ds5", "Fs5"];
TOCKS.forEach((nt, i) => add(`tock${nt}`, tock(nt, 9001 + i * 3), { peakDb: PEAK.snap, meta: { fam: "landing", desc: "tuned tock: damped body, thump and fine click", notes: [nt] } }));
["Ds5", "Fs5", "B4", "Fs4"].forEach((nt, i) => add(`settle${nt}`, tock(nt, 9101 + i * 3, { click: 0.25, thump: 0.6, tau: 0.05, sec: 0.3 }), { peakDb: PEAK.snap - 6, meta: { fam: "landing", desc: "soft settle: a second window at rest (no click)", notes: [nt] } }));
// The drop's landing (3:1, B bass): a chord of tocks (B3, D#4, F#4) with a heavier thump, high-passed at 90 Hz.
add("landChord", (() => {
  const sec = 0.6, len = n(sec);
  const tone = gen(sec, (t) => tockVoice(hz("B3"), { tau: 0.11 })(t) + 0.8 * tockVoice(hz("Ds4"), { tau: 0.1 })(t - 0.004) + 0.6 * tockVoice(hz("Fs4"), { tau: 0.09 })(t - 0.008));
  const th = mul(hp2(lp2(noise(len, 9201), 380, 0.8), 95, 0.7), (t) => attack(t, 0.001) * decay(t, 0.03));
  const cl = lp2(mul(bp(noise(n(0.02), 9202), 3600, 1.4), (t) => attack(t, 0.0002) * decay(t, 0.001)), 6200, 0.7);
  const [ra, rb] = room(tone, { size: 0.8, damp: 0.45, seed: 9203 });
  const dry = mix(len, [tone, 0.8], [th, 1.4], [cl, 2.6]);
  return releaseS([hp2(mix(len, [dry], [ra, 0.25]), 90, 0.7), hp2(mix(len, [dry], [rb, 0.25]), 90, 0.7)], 0.35, 0.05);
})(), { peakDb: PEAK.snap + 2, meta: { fam: "landing", desc: "the drop's landing: B3 + D#4 + F#4 tocks, heavy thump, click", notes: ["B3", "Ds4", "Fs4"] } });

// ---------------------------------------------------------------- interface: clicks with an edge
//
// v3's mouse-downs measured 15-22 dB under the music: they lived at 1.1-2.2 kHz, where the music is.
// v4: a defined 3.4-4.6 kHz edge (band-passed noise, 0.25 ms rise, 1.2-1.6 ms decay, low-passed at 6.2 kHz so nothing
// narrow sits above 6 kHz), a small 1.7 kHz ping and a quiet 260 Hz thock for body. Up is lighter and higher.
function click4(seed, fEdge, { body = 1, ping = 1, decayMs = 1.4 } = {}) {
  const sec = 0.06, len = n(sec);
  const edge = lp2(lp2(mul(bp(noise(len, seed), fEdge, 1.5), (t) => attack(t, 0.00025) * decay(t, decayMs / 1000)), 5600, 0.7), 7000, 0.7);
  const pg = gen(sec, (t) => Math.sin(TAU * 1700 * (fEdge / 4000) * t) * attack(t, 0.0003) * decay(t, 0.003));
  const th = gen(sec, (t) => Math.sin(TAU * 260 * t) * attack(t, 0.0008) * decay(t, 0.004));
  // the switch's plastic ringing at the edge's own frequency (tau 7 ms): it carries the edge through the 10-40 ms
  // after the press, where a 1.4 ms transient alone is lost under a hat
  const ring = gen(sec, (t) => Math.sin(TAU * fEdge * 1.02 * t) * attack(t, 0.0004) * decay(t, 0.01));
  return mix(len, [edge, 5], [ring, 0.38], [pg, 0.22 * ping], [th, 0.1 * body]);
}
[[3800, 1], [4200, 0.9], [3500, 1.1]].forEach(([f, b], i) => add(`clickDown${i + 1}`, click4(9301 + i, f, { body: b }), { peakDb: PEAK.ui, meta: { fam: "pointer", desc: `mouse down: ${f} Hz edge, 1.7 kHz ping, 260 Hz thock` } }));
[[4400, 0.4], [4100, 0.45], [4600, 0.35]].forEach(([f, b], i) => add(`clickUp${i + 1}`, click4(9311 + i, f, { body: b, ping: 0.6, decayMs: 1.1 }), { peakDb: PEAK.ui - 3, meta: { fam: "pointer", desc: `mouse up: ${f} Hz edge, lighter` } }));
// Keys v4: v3's tick-then-knock with the tick moved up to a 3.6 kHz edge.
const key4 = (seed, f0, tail, thockAt, bright) => {
  const len = n(0.14);
  // v4: the low body is quieter than v3's (0.22 -> 0.08): the music's 808 owns 100-200 Hz, where, measured,
  // the keys' dominant band was buried; the knock's 1.1 kHz and a 3.6 kHz ring (6 ms) carry them instead.
  const thock = mix(len, [gen(0.14, (t) => Math.sin(TAU * (f0 + 25 * decay(t, 0.01)) * t) * decay(t, tail)), 0.08], [mul(bp(noise(len, seed), 1100 * bright, 1.6), (t) => decay(t, 0.008)), 5], [mul(bp(noise(len, seed + 1), 2600 * bright, 1.5), (t) => decay(t, 0.0015)), 2.2]);
  const tick = lp2(mul(bp(noise(n(0.02), seed + 2), 3600 * bright, 1.3), (t) => attack(t, 0.00025) * decay(t, 0.0013)), 6200, 0.7);
  const ring = gen(0.05, (t) => Math.sin(TAU * 3600 * bright * t) * attack(t, 0.0004) * decay(t, 0.006));
  return mix(len + n(thockAt), [tick, 3.2], [ring, 0.25], [thock, 1, thockAt]);
};
[[150, 1], [168, 0.95], [140, 1.05], [176, 0.92]].forEach(([f, br], i) => add(`keyE${i + 1}`, key4(9401 + i * 3, f, 0.02, 0.006, br), { peakDb: PEAK.ui, meta: { fam: "keys", desc: "key: 3.6 kHz edge tick, then the knock 6 ms later" } }));
add("keyELarge1", key4(9431, 112, 0.034, 0.008, 0.9), { peakDb: PEAK.ui + 1, meta: { fam: "keys", desc: "large key (return): deeper knock" } });
add("keyELarge2", key4(9434, 104, 0.04, 0.009, 0.85), { peakDb: PEAK.ui + 1, meta: { fam: "keys", desc: "large key (return): deeper knock" } });

// ---------------------------------------------------------------- small tuned blips: tabs, chips, picker, flips
//
// A blip: a sine at the note with a short FM shimmer at the attack (modulator at 2x, index 1.2 decaying in 8 ms: a
// glassy start), decaying with tau 30 ms, an octave partial at -14 dB, and a faint 3 kHz contact. On the D# minor
// pentatonic from D#5 up (D# F# G# A# C#), so the tabs lighting one per sixteenth climb a scale in the track's key.
function blip(note, seed, { tau = 0.03, sec = 0.16, fm = 1.2, contact = 1 } = {}) {
  const f = hz(note);
  let ph = 0;
  const tone = gen(sec, (t) => {
    const idx = fm * Math.exp(-t / 0.008);
    return attack(t, 0.0012) * (Math.sin(TAU * f * t + idx * Math.sin(TAU * 2 * f * t)) * decay(t, tau) + 0.2 * Math.sin(TAU * 2 * f * t) * decay(t, tau * 0.5));
  });
  void ph;
  const ct = lp2(mul(bp(noise(n(0.015), seed), 3000, 1.4), (t) => attack(t, 0.0002) * decay(t, 0.0008)), 6000, 0.7);
  const len = n(sec);
  const [ra, rb] = room(mul(tone, () => 0.4), { size: 0.45, damp: 0.55, seed });
  return releaseS([mix(len, [tone], [ct, 0.6 * contact], [ra, 0.15]), mix(len, [tone], [ct, 0.6 * contact], [rb, 0.15])], sec * 0.6, 0.03);
}
const BLIPS = ["Ds5", "Fs5", "Gs5", "As5", "Cs6", "Ds6", "Fs6", "Gs6", "As6"];
BLIPS.forEach((nt, i) => add(`blip${nt}`, blip(nt, 9501 + i), { peakDb: PEAK.ui - 4, meta: { fam: "tabs", desc: "tuned blip (FM attack, 30 ms decay)", notes: [nt] } }));
// Chips: a round pop tuned to a note (v3's gliding resonance, landing on the note) over a short sine of it.
function chip4(note, seed) {
  const f = hz(note);
  const sec = 0.14, len = n(sec);
  const pop = mul(bp(noise(len, seed), (t) => f * (0.7 + 0.3 * (1 - Math.exp(-t / 0.01))), 7), (t) => attack(t, 0.002) * decay(t, 0.03));
  const tone = gen(sec, (t) => Math.sin(TAU * f * t) * attack(t, 0.002) * decay(t, 0.035));
  return releaseS([mix(len, [pop, 2.0], [tone, 0.5]), mix(len, [pop, 2.0], [tone, 0.5])], sec * 0.6, 0.03);
}
["Ds5", "Fs5", "As5", "Fs4"].forEach((nt, i) => add(`chipT${nt}`, chip4(nt, 9601 + i), { peakDb: PEAK.chip, meta: { fam: "chips", desc: "hint chip: round pop landing on the note", notes: [nt] } }));
// Picker: a rolled chord of blips (D#5, F#5, A#5, 18 ms apart) over v3's pop and air.
function picker4(seed, notes) {
  const sec = 0.45, len = n(sec);
  const base = picker(seed, 760);
  const roll = notes.map((nt, k) => [blip(nt, seed + 10 + k, { tau: 0.05, sec: 0.3, contact: 0.3 }), 0.8 - 0.15 * k, 0.018 * k]);
  return addS(len, [base, 0.7], ...roll);
}
add("pickerT1", picker4(9701, ["Ds5", "Fs5", "As5"]), { peakDb: PEAK.chip + 1, meta: { fam: "chips", desc: "picker opens: rolled D#5 F#5 A#5 over a pop", notes: ["Ds5", "Fs5", "As5"] } });
add("pickerT2", picker4(9711, ["As5", "Fs5", "Ds5"]), { peakDb: PEAK.chip + 1, meta: { fam: "chips", desc: "picker choice: rolled A#5 F#5 D#5 (down)", notes: ["As5", "Fs5", "Ds5"] } });
// Flicks (card flips, tab swaps): a short sine glide (a fourth or a third) under v3's air flick, peaking on the swap.
function flick(n0, n1, seed, sec, at) {
  const len = n(sec);
  const f0 = hz(n0), f1 = hz(n1);
  const tone = mul(sweep(sec, (t) => expo(f0, f1, smooth(t / sec))), (t) => bell(t / sec, at / sec));
  const air = flip(seed, sec, at, f1 > f0);
  return addS(len, [air, 0.55], [[tone, tone], 0.75]);
}
add("flickUp1", flick("Fs5", "B5", 9801, 0.18, 0.1), { peakDb: PEAK.soft + 2, kind: "peak", meta: { fam: "flips", desc: "flick up: F#5 to B5 under air", notes: ["Fs5", "B5"] } });
add("flickUp2", flick("Ds5", "Gs5", 9802, 0.2, 0.11), { peakDb: PEAK.soft + 2, kind: "peak", meta: { fam: "flips", desc: "flick up: D#5 to G#5 under air", notes: ["Ds5", "Gs5"] } });
add("flickDown1", flick("B5", "Fs5", 9803, 0.16, 0.09), { peakDb: PEAK.soft + 2, kind: "peak", meta: { fam: "flips", desc: "flick down: B5 to F#5", notes: ["B5", "Fs5"] } });
add("flickDown2", flick("Gs5", "Ds5", 9804, 0.19, 0.1), { peakDb: PEAK.soft + 2, kind: "peak", meta: { fam: "flips", desc: "flick down: G#5 to D#5", notes: ["Gs5", "Ds5"] } });
// Swap: an instant tab switch on a click: a blip pair a 32nd apart (the old tab, the new one).
function swap4(n0, n1, seed) {
  const sec = 0.22, len = n(sec);
  return addS(len, [blip(n0, seed, { tau: 0.025, sec: 0.15, contact: 0.2 }), 0.6], [blip(n1, seed + 1, { tau: 0.035, sec: 0.16, contact: 0.2 }), 1, 0.028]);
}
add("swapA", swap4("Ds5", "Fs5", 9821), { peakDb: PEAK.ui - 4, meta: { fam: "tabs", desc: "instant tab swap: D#5 then F#5, 28 ms apart", notes: ["Ds5", "Fs5"] } });
add("swapB", swap4("Fs5", "As5", 9823), { peakDb: PEAK.ui - 4, meta: { fam: "tabs", desc: "instant tab swap: F#5 then A#5", notes: ["Fs5", "As5"] } });
add("swapC", swap4("As5", "Ds6", 9825), { peakDb: PEAK.ui - 4, meta: { fam: "tabs", desc: "instant tab swap: A#5 then D#6", notes: ["As5", "Ds6"] } });

// Window opens, v4: v3's opening swell (band opening as the window grows) with a tuned seat instead of the 1.7 kHz noise
// tick: a short blip on the note when the window reaches full size (kind end: lead = the seat). The pile's windows
// open one after another, so their seats climb the intro's chord (D# F# A# C#, with G#: the intro keys, measured).
function openT(note, sec, seed) {
  const len = n(sec + 0.2);
  const [a, b] = wide(len, seed, 0.4);
  const swell = (x) => mul(hp2(bp(x, (t) => expo(450, 2200, Math.min(1, t / sec)), 1.2), 250, 0.7), (t) => (t < sec ? Math.sin((Math.PI / 2) * (t / sec)) ** 2 : decay(t - sec, 0.025)));
  const seat = blip(note, seed + 5, { tau: 0.035, sec: 0.18, contact: 0.5 });
  return addS(len, [[swell(a), swell(b)], 0.8], [seat, 0.7, sec]);
}
["Ds5", "Fs5", "Gs5", "As5", "Cs6"].forEach((nt, i) => add(`openT${nt}`, openT(nt, 0.3, 9961 + i * 7), { lead: 0.3, peakDb: PEAK.soft, kind: "end", meta: { fam: "opens", desc: "window opens: swell (450 Hz to 2.2 kHz) and a tuned seat at full size", notes: [nt] } }));

// ---------------------------------------------------------------- the drop as one phrase, low impacts, the break
//
// Launch (2:4): the pile leaves. A start of motion, so no click: a short upward chirp (D#4 to A#4, 90 ms) and a lift of
// air. Swell: the flight, rising from the launch to the 808's push half a beat later (a two-voice glide from D#3 up two
// octaves to D#5 and an opening band of air), loudest just before the push and gone 50 ms after it, handing the
// impact to the 808 (kind mark: lead = the push).
add("dropLaunch", (() => {
  const sec = 0.35, len = n(sec);
  const ch = mul(sweep(sec, (t) => expo(hz("Ds4"), hz("As4"), smooth(t / 0.09))), (t) => attack(t, 0.003) * decay(t, 0.06));
  const [a, b] = wide(len, 9901, 0.8);
  const air = (x) => mul(hp2(bp(x, (t) => expo(600, 3000, clamp01(t / 0.25)), 1.2), 300, 0.7), (t) => bell(t / sec, 0.3));
  return addS(len, [[air(a), air(b)], 1], [[ch, ch], 0.5]);
})(), { peakDb: PEAK.snap - 3, meta: { fam: "drop", desc: "the launch at 2:4: D#4 to A#4 chirp and a lift of air", notes: ["Ds4", "As4"] } });
add("dropSwell", (() => {
  const rise = HB4, sec = rise + 0.12, len = n(sec);
  const env = (t) => (t < rise ? (t / rise) ** 2.2 : Math.exp(-(t - rise) / 0.018));
  const f = (t) => expo(hz("Ds3"), hz("Ds5"), clamp01(t / rise) ** 1.4);
  let tone = pairVoice(sec, f, { cents: 7, tilt: 1.6, spread: (t) => 0.2 + 0.7 * clamp01(t / rise) });
  tone = tone.map((ch) => hp2(mul(lp2(ch, (t) => 600 + 4000 * clamp01(t / rise), 0.7), env), 150, 0.7));
  const [a, b] = wide(len, 9911, 1);
  const air = (x) => mul(hp2(bp(x, (t) => expo(700, 4000, clamp01(t / rise)), 1.1), 400, 0.7), env);
  return [0, 1].map((c) => mix(len, [norm(tone)[c], 0.7], [norm([air(a), air(b)])[c], 0.55]));
})(), { lead: HB4, peakDb: PEAK.camera - 1, kind: "mark", fadeOut: 0.004, meta: { fam: "drop", desc: "the flight: D#3 to D#5 glide and opening air, swelling to the 808 push, gone 50 ms after it", notes: ["Ds3", "Ds5"] } });

/**
 * Boom: a real low-end impact for where the music has no 808 (the break's 25:3, the end card), modelled on
 * measured film booms: the pitch falls from 170 Hz to the note with a 28 ms time constant (measured: 175 -> 108 -> 67 -> 52
 * -> 47 Hz in 100 ms), then rings; a soft-clipped copy adds 2nd and 3rd harmonics so it reads on small speakers; a short
 * low-passed knock on the attack. High-passed at 28 Hz.
 */
function boom(note, sec, seed) {
  const len = n(sec);
  const fe = hz(note);
  const s = sweep(sec, (t) => fe + (170 - fe) * Math.exp(-t / 0.028));
  const body = mul(s, (t) => attack(t, 0.002) * decay(t, sec / 3.5));
  const sat = body.map((v) => Math.tanh(2.2 * v) / Math.tanh(2.2));
  const knock = mul(lp2(noise(len, seed), 900, 0.8), (t) => attack(t, 0.0008) * decay(t, 0.012));
  const y = hp2(mix(len, [sat, 1], [knock, 0.35]), 28, 0.7);
  return releaseS([y, y.slice()], sec * 0.6, 0.05);
}
add("boomFs1", boom("Fs1", 1.0, 9921), { peakDb: PEAK.sub, meta: { fam: "low", desc: "boom: pitch falls 170 Hz to F#1 (46 Hz) in about 80 ms, rings, soft-clipped", notes: ["Fs1"] } });
add("boomB1", boom("B1", 0.9, 9922), { peakDb: PEAK.sub, meta: { fam: "low", desc: "boom: pitch falls 170 Hz to B1 (62 Hz)", notes: ["B1"] } });
add("boomDs2", boom("Ds2", 0.7, 9923), { peakDb: PEAK.sub, meta: { fam: "low", desc: "boom: pitch falls 170 Hz to D#2 (78 Hz), shorter", notes: ["Ds2"] } });

/**
 * The break's tonal element: the break's own chord (F#, A#, C#: the music rings out on it) as a soft bell, played
 * backwards so it rises out of the silence and stops dead on the pickups (kind end). Sparse: three partials and a
 * little room, no noise wash.
 */
function reverseBell(sec, seed) {
  const len = n(sec);
  const notes = [["Fs3", 1, 0.9], ["As3", 0.7, 0.8], ["Cs4", 0.55, 0.7], ["Fs4", 0.3, 0.5]];
  const fwd = gen(sec, (t) => notes.reduce((s, [nt, g, tau], k) => s + g * Math.sin(TAU * hz(nt) * t + k) * attack(t, 0.004) * decay(t, tau * sec / 1.8) * (1 + 0.004 * Math.sin(TAU * 3.5 * t + k)), 0));
  const [ra, rb] = room(fwd, { size: 1.2, damp: 0.5, seed });
  const L = mix(len, [fwd, 0.7], [ra, 0.5]), R = mix(len, [fwd, 0.7], [rb, 0.5]);
  return [hp2(L.reverse(), 120, 0.7), hp2(R.reverse(), 120, 0.7)];
}
add("reverseBell180", reverseBell(1.8, 9931), { peakDb: PEAK.transition - 2, kind: "end", fadeIn: 0.3, fadeOut: 0.003, meta: { fam: "break", desc: "the break chord (F#3 A#3 C#4 F#4) as a reversed bell, stopping on the pickups", notes: ["Fs3", "As3", "Cs4", "Fs4"] } });
add("reverseBell100", reverseBell(1.0, 9932), { peakDb: PEAK.transition - 2, kind: "end", fadeIn: 0.2, fadeOut: 0.003, meta: { fam: "break", desc: "the break chord as a reversed bell, 1.0 s", notes: ["Fs3", "As3", "Cs4", "Fs4"] } });
// A single soft glint (a high bell, D#6 with an inharmonic partial) for sparse punctuation in the break's silence.
add("glintDs6", (() => {
  const sec = 1.0, len = n(sec), f = hz("Ds6");
  const tone = gen(sec, (t) => attack(t, 0.002) * (Math.sin(TAU * f * t) * decay(t, 0.25) + 0.3 * Math.sin(TAU * f * 2.76 * t) * decay(t, 0.08)));
  const [ra, rb] = room(tone, { size: 1.3, damp: 0.4, seed: 9941 });
  return releaseS([mix(len, [tone, 0.8], [ra, 0.5]), mix(len, [tone, 0.8], [rb, 0.5])], 0.6, 0.05);
})(), { peakDb: PEAK.soft, meta: { fam: "break", desc: "a single high glint (D#6 with a 2.76x partial) in a room", notes: ["Ds6"] } });

// ---------------------------------------------------------------- write (24-bit PCM)

function wav([L, R]) {
  const len = L.length;
  const buf = Buffer.alloc(44 + len * 6);
  buf.write("RIFF", 0);
  buf.writeUInt32LE(36 + len * 6, 4);
  buf.write("WAVEfmt ", 8);
  buf.writeUInt32LE(16, 16);
  buf.writeUInt16LE(1, 20);
  buf.writeUInt16LE(2, 22);
  buf.writeUInt32LE(SR, 24);
  buf.writeUInt32LE(SR * 6, 28);
  buf.writeUInt16LE(6, 32);
  buf.writeUInt16LE(24, 34);
  buf.write("data", 36);
  buf.writeUInt32LE(len * 6, 40);
  const r = mulberry32(99);
  for (let i = 0; i < len; i++) {
    for (const [c, ch] of [[0, L], [1, R]]) {
      const d = (r() - r()) / 8388607; // TPDF dither, 1 LSB
      const v = Math.round(Math.max(-1, Math.min(1, ch[i] + d)) * 8388607);
      buf.writeIntLE(v, 44 + i * 6 + c * 3, 3);
    }
  }
  return buf;
}

mkdirSync(OUT, { recursive: true });
mkdirSync(new URL("./", MANIFEST), { recursive: true });
const names = Object.keys(sounds).sort();
for (const name of names) writeFileSync(new URL(`${name}.wav`, OUT), wav(sounds[name].data));
const rows = names.map((name) => `  ${name}: { lead: ${sounds[name].lead.toFixed(4)}, dur: ${sounds[name].dur.toFixed(4)}, kind: "${sounds[name].kind}" },`);
writeFileSync(
  MANIFEST,
  `// Generated by scripts/make-studio-sfx.mjs. Do not edit: change the script and run it again.\n// lead: seconds from the start of the file to the moment that lands on the cue (a transient's onset, or a swell's\n// peak: see kind); dur: length in seconds. Files: public/studio/sfx/<name>.wav, 48 kHz stereo, 24-bit.\nexport const STUDIO_SFX = {\n${rows.join("\n")}\n} as const;\nexport type StudioSfxName = keyof typeof STUDIO_SFX;\n`,
);
console.log(`${names.length} effects written to public/studio/sfx, manifest to src/studio/sfx.gen.ts`);
// v4: KIT_JSON=<file> also writes each effect's family, description and designed notes (for the kit report).
if (process.env.KIT_JSON) writeFileSync(process.env.KIT_JSON, JSON.stringify(Object.fromEntries(names.map((nm) => [nm, { lead: sounds[nm].lead, dur: sounds[nm].dur, kind: sounds[nm].kind, peakDb: sounds[nm].peakDb, meta: sounds[nm].meta }])), null, 1));
console.log("designed lead vs measured (ms), where a lead was designed:");
for (const [name, kind, lead, m] of leadCheck) if (lead !== null) console.log(`  ${name.padEnd(12)} ${kind.padEnd(5)} designed ${(lead * 1000).toFixed(1).padStart(7)}  measured ${(m * 1000).toFixed(1).padStart(7)}  diff ${((m - lead) * 1000).toFixed(1)}`);
// Tails (v3): a file whose last 10 ms is louder than -60 dB under its peak would be cut by the 8 ms fade. Risers,
// reverse swells and the inhale stop dead on purpose (on the hit they lead into), so they are listed but exempt.
const STOPS_ON_PURPOSE = /^(riser|reverse|inhale)/;
const badTails = tailCheck.filter(([name, db]) => db > -60 && !STOPS_ON_PURPOSE.test(name));
console.log(`tails: ${tailCheck.length - badTails.length} of ${tailCheck.length} files end at least 60 dB under their peak (or stop on purpose)`);
for (const [name, db] of badTails) console.log(`  TAIL ${name.padEnd(14)} last 10 ms at ${db.toFixed(1)} dB re peak`);
if (process.env.TAILS_REPORT) for (const [name, db] of tailCheck) console.log(`  ${name.padEnd(14)} ${db.toFixed(1)}`);
if (badTails.length && !process.env.ALLOW_TAILS) process.exit(2);
