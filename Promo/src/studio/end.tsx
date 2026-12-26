import React from "react";
import { AbsoluteFill } from "remotion";
import { FONT } from "../theme";
import { clamp, glide2, lerp } from "../lib/motion";
import { Pointer } from "../stage/Overlays";
import { markWidth } from "../stage/Mark";
import { LightMark } from "./mark";
import { ACCENT_INK, INK, MUTED_INK, pressOf } from "./kit";
import { camAt, easeInOut, easeOut, END_MOVE, FRAMING } from "./camera";
import { FH, FW, fromFrame, toFrame } from "./world";
import { bb, FRAME, T } from "./timeline";

// 0:53–0:59 — End card (bars 31–34). From the outro's downbeat (31:1) the camera pulls out and pans
// left onto the clean studio beside the MacBook (camera.ts, END_MOVE), and the card is composed on
// that backdrop, centred. The mark is set on the studio: it is anchored to the point of the world
// where it will rest, so it comes into the frame from the left edge with the scene's own motion
// while the devices are still leaving on the right (the frame is never bare), and lands with the
// camera. On its way its two panes slide together into the stacked position, as two windows do in
// this film, the front one last; their slide follows the camera's own progress, so the mark's speed
// rises and falls once (no wobble) and stops with the camera. The waiting tab swings out from behind
// as it lands. Then, on the half-beat grid, the wordmark slides out from behind the mark, the
// tagline, the button with the site's address under it, and the credit, each with the captions'
// entrance (fade and a short rise on the one curve, nothing overshoots). The pointer clicks the
// button on bar 33: the button presses (a slight darkening and 0.97 scale), and the address under it
// answers: it turns from grey to the accent and is underlined from its middle out. The button's words
// and the address stay where they are. The pointer then rests on the button. The film ends 26 T after
// bar 34 (timeline.ts); the music has faded by then.

/** Key times of the end card (T). */
export const E = {
  /** The mark's beat: 31:2.5 (it is coming in from the left with the studio by then). */
  mark: bb(31, 2.5),
  /** When the mark's first edge comes into the frame (computed below from the camera). */
  markEnter: 0,
  /** The mark lands, complete, with the camera. */
  markLand: END_MOVE.to,
  word: bb(32, 1),
  tag: bb(32, 2),
  cta: bb(32, 2.5),
  url: bb(32, 3),
  credit: bb(32, 3.5),
  cursorIn: bb(32, 3),
  click: T.click,
  /** The answer to the click: the address under the button is emphasised (14 T). */
  swap: T.click + 5,
};

/** The product's address. */
const URL = "multisway.com";

// ---------------------------------------------------------------- layout (frame px)

const CX = FW / 2;
/** The whole lock-up's scale against the first layout (the card read small in the frame). */
const K = 1.25;
/** The mark's height; the wordmark's cap height is 0.56 of it. */
const SIZE = 132 * K;
const FONT_SIZE = (0.56 * SIZE) / 0.727;
const WORD_W = FONT_SIZE * 4.62;
/** Mark to wordmark: tighter than before (0.28 of the mark's height, now 0.2). */
const GAP = 0.2 * SIZE;
const LOCK_W = markWidth(SIZE) + GAP + WORD_W;
/**
 * The block (mark top to the address under the button, 230 to 770 px) is centred at y 500, a little
 * above the frame's middle, the optical centre; the credit sits apart near the foot of the frame,
 * small and muted, inside the safe area.
 */
const Y = { lock: 312, tag: 474, btn: 626, url: 750, credit: 1000 };
const BTN = { w: 520 * K, h: 92 * K };
const TAG_SIZE = 46 * K;

const wordmark: React.CSSProperties = { fontWeight: 600, fontVariationSettings: '"opsz" 32', fontSize: FONT_SIZE, lineHeight: 1.1, letterSpacing: "-0.01em", color: INK, whiteSpace: "pre" };
/** The button: Multisway's blue, flat. */
const BUTTON = "#3D70D6";
const BUTTON_PRESSED = "#2F5FC0";

/** The world point (mm) where the mark rests once the camera has landed on the end card's floor. */
const MARK_HOME = fromFrame(FRAMING.end, CX, Y.lock);
/** The mark's centre in the frame at time t: it rides with the studio until the camera lands. */
const markRide = (t: number) => toFrame(camAt(Math.min(t, END_MOVE.to)), MARK_HOME.x, MARK_HOME.y);
/** The camera's progress through the end move, 0..1: a world point's frame position is linear in it. */
const RIDE0 = markRide(END_MOVE.from);
const RIDE1 = markRide(END_MOVE.to);
const rideP = (t: number) => clamp((markRide(t).x - RIDE0.x) / (RIDE1.x - RIDE0.x));
// When its first edge comes into the frame (to a hundredth of a T).
{
  let t = END_MOVE.from;
  const inFrame = (p: { x: number; y: number }) => p.x + markWidth(SIZE) / 2 > 0 && p.x - markWidth(SIZE) / 2 < FW && p.y + SIZE / 2 > 0 && p.y - SIZE / 2 < FH;
  while (t < END_MOVE.to && !inFrame(markRide(t))) t += 0.01;
  E.markEnter = t;
}
/**
 * The panes sliding together, in the mark's units (its view is 184 tall): both trail the mark's
 * travel (it comes in from the left), the dark fixed pane by `fixed`, the blue front pane by `front`,
 * further, closing later (it lands last). Each offset is a function of the camera's progress q that
 * is 0 at q = 1 and only shrinks (fixed: 1 - q; front: (1 - q)(1 + 0.6 q)), so each pane's speed is
 * the camera's own eased speed times a factor: it rises and falls once and stops with the camera.
 */
const PANES = { fixed: { x: -60, y: 18 }, front: { x: -130, y: 40 } };

// ---------------------------------------------------------------- motion

/** An entrance: 24 frames, a 22 px rise on the second half of the one curve, the fade on the whole. */
const ENTER = { dur: 24 * FRAME, rise: 22 };
const enter = (t: number, at: number) => {
  const p = clamp((t - at) / ENTER.dur);
  return { opacity: easeInOut(p), dy: ENTER.rise * (1 - easeOut(p)) };
};
const ramp = (t: number, a: number, d: number) => easeInOut((t - a) / d);

const Heart: React.FC<{ size: number }> = ({ size }) => (
  <svg width={size} height={size} viewBox="0 0 24 24" style={{ display: "block" }}>
    <path d="M12 20.6 C5.4 15.9 2.6 12.4 2.6 8.7 C2.6 5.9 4.8 3.8 7.4 3.8 C9.3 3.8 11 4.9 12 6.6 C13 4.9 14.7 3.8 16.6 3.8 C19.2 3.8 21.4 5.9 21.4 8.7 C21.4 12.4 18.6 15.9 12 20.6 Z" fill={MUTED_INK} />
  </svg>
);

/** The address's type, under the button; and its underline's full width (measured on a still). */
const URL_SIZE = 28 * K;
const URL_W = 0.5 * URL_SIZE * 13;
const urlType = (dy: number): React.CSSProperties => ({
  position: "absolute",
  width: 760,
  translate: `0 calc(-50% + ${dy}px)`,
  textAlign: "center",
  whiteSpace: "nowrap",
  fontSize: URL_SIZE,
  fontWeight: 620,
  letterSpacing: "-0.005em",
});

const mix = (a: string, b: string, p: number) => {
  const ca = [1, 3, 5].map((i) => parseInt(a.slice(i, i + 2), 16));
  const cb = [1, 3, 5].map((i) => parseInt(b.slice(i, i + 2), 16));
  return `rgb(${ca.map((v, i) => Math.round(lerp(v, cb[i], p))).join(",")})`;
};

export const EndCard: React.FC<{ t: number }> = ({ t }) => {
  if (t < E.markEnter - 1) return null;
  // The lockup: the mark rides in and lands centred, then steps left while the wordmark slides out
  // from behind it.
  const ride = markRide(t);
  const step = ramp(t, E.word, 15);
  const markX = lerp(ride.x, CX - LOCK_W / 2 + markWidth(SIZE) / 2, step);
  const q = rideP(t);
  const fixedK = 1 - q;
  const frontK = (1 - q) * (1 + 0.6 * q);
  const tag = enter(t, E.tag);
  const cta = enter(t, E.cta);
  const url = enter(t, E.url);
  const credit = enter(t, E.credit);
  // The press (the film's motion table): 1 T down, held, 1.5 T up; a slight darkening and 0.97.
  const pressed = pressOf(t, E.click, E.click + 2);
  // The answer: the address under the button is emphasised (grey to the accent, underlined).
  const swap = ramp(t, E.swap, 14);
  const btnW = BTN.w;
  const btnTop = Y.btn - BTN.h / 2;
  // The pointer presses the button towards its right end and low, clear of its words, and rests there.
  const hot = { x: CX + 232 * K, y: btnTop + 62 * K };
  const cursor = glide2(t, [
    [E.cursorIn, FW + 60, FH + 80],
    [E.click - 8, hot.x + 12, hot.y + 8],
    [E.click - 2, hot.x, hot.y, true],
  ]);
  return (
    <AbsoluteFill style={{ fontFamily: FONT }}>
      {/* The mark: opaque from its first frame, rising in from the frame's bottom edge with the floor. */}
      <div style={{ position: "absolute", left: markX - markWidth(SIZE) / 2, top: ride.y - SIZE / 2 }}>
        <LightMark
          size={SIZE}
          fixedAt={{ x: PANES.fixed.x * fixedK, y: PANES.fixed.y * fixedK }}
          frontAt={{ x: PANES.front.x * frontK, y: PANES.front.y * frontK }}
          swing={ramp(t, E.markLand - 2, 12)}
          id="lend"
        />
      </div>
      {t >= E.word - 1 && (
        <div style={{ position: "absolute", left: markX + markWidth(SIZE) / 2 + GAP * 0.2, top: Y.lock - FONT_SIZE * 0.56, width: WORD_W + GAP, overflow: "hidden", paddingLeft: GAP * 0.8 }}>
          <div style={{ display: "flex", ...wordmark }}>
            {"Multisway".split("").map((ch, i) => {
              const p = clamp((t - (E.word + 1 + i * 1.3)) / 13);
              return (
                <span key={i} style={{ display: "inline-block", translate: `${(1 - easeOut(p)) * -FONT_SIZE * 0.9}px 0px`, opacity: easeInOut(p) }}>
                  {ch}
                </span>
              );
            })}
          </div>
        </div>
      )}
      {t >= E.tag && (
        <div style={{ position: "absolute", left: 0, width: FW, top: Y.tag + tag.dy, translate: "0 -50%", textAlign: "center", opacity: tag.opacity, fontSize: TAG_SIZE, fontWeight: 560, letterSpacing: "-0.02em", color: INK, whiteSpace: "pre" }}>
          Stack and switch windows <span style={{ color: ACCENT_INK }}>on your Mac.</span>
        </div>
      )}
      {t >= E.cta && (
        <div
          style={{
            position: "absolute",
            left: CX - btnW / 2,
            top: btnTop + cta.dy,
            width: btnW,
            height: BTN.h,
            borderRadius: 999,
            opacity: cta.opacity,
            scale: String(1 - 0.03 * pressed),
            background: mix(BUTTON, BUTTON_PRESSED, clamp(pressed)),
            boxShadow: "0 3px 10px rgba(30,50,100,0.10), 0 1px 2px rgba(30,50,100,0.08)",
            color: "#fff",
            fontSize: 31 * K,
            fontWeight: 620,
            letterSpacing: "-0.01em",
            overflow: "hidden",
          }}
        >
          <div style={{ position: "absolute", left: "50%", top: "50%", translate: "-50% -50%", whiteSpace: "nowrap" }}>Join the private beta waitlist</div>
        </div>
      )}
      {/* The address under the button: grey until the click answers, then the accent, underlined
          from its middle out. It never moves or changes size. */}
      {t >= E.url && (
        <div style={{ ...urlType(url.dy), left: CX - 380, top: Y.url, opacity: url.opacity, color: mix(MUTED_INK, ACCENT_INK, swap) }}>
          {URL}
          <div style={{ position: "absolute", left: "50%", bottom: -6, width: URL_W * swap, height: 2.5, borderRadius: 2, translate: "-50% 0", background: ACCENT_INK, opacity: swap > 0 ? 1 : 0 }} />
        </div>
      )}
      {t >= E.credit && (
        <div style={{ position: "absolute", left: 0, width: FW, top: Y.credit + credit.dy, translate: "0 -50%", display: "flex", justifyContent: "center", alignItems: "center", gap: 9, opacity: credit.opacity, fontSize: 24, fontWeight: 500, letterSpacing: "-0.005em", color: MUTED_INK, whiteSpace: "pre" }}>
          <span>Developed by Melvin Tang</span>
          <span style={{ display: "inline-block", translate: "0 1px" }}>
            <Heart size={22} />
          </span>
        </div>
      )}
      {t >= E.cursorIn && (
        <div style={{ position: "absolute", left: 0, top: 0, scale: "1.45", transformOrigin: `${cursor.x}px ${cursor.y}px` }}>
          <Pointer x={cursor.x} y={cursor.y} pressed={pressed} />
        </div>
      )}
    </AbsoluteFill>
  );
};
