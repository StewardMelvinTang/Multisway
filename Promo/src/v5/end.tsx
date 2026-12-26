import React from "react";
import { AbsoluteFill } from "remotion";
import { FONT } from "../theme";
import { clamp, ease, lerp, S, spr, tween, type SpringCfg } from "../lib/motion";
import { Pointer } from "../stage/Overlays";
import type { ViewKey } from "./camera";
import { DockIcon, NAVY } from "./lockup";
import { DK, ROOM } from "./displays";
import { ADDED, BEAT, bar, MORE, T } from "./timeline";

// The end (film bars 40:3.5 to 46): the devices move aside and the end card builds, ported from the landing-page cut's
// src/launch/end.tsx, with its layout and its motion: the
// devices at the left; icon, name, lines, button, address and credit at the right, each with its own entrance; the button's press
// with its ripple; the cursor's path; the credit with its heart. In the light studio: the name in navy, a flat accent button with a lip.
//
// The words: "Multisway / Stack and switch windows on your Mac / Free and open source / [ Download for free ] /
// multisway.com", without full stops and without an arrow on the button.
//
// Nothing here moves for its own sake: each thing arrives on a place in
// the song, is heard as it arrives (cues.ts), and sets off the next one:
//   41:2     (hit) the icon lands; its front window is drawn in the beat after it
//   41:3.5   (hit) the window behind swings out into its place, and sends the name out beside it, letter by letter; the last letter stands on 41:4.5
//   41:4.75  the line, a word on every sixteenth; a sixteenth of rest; the second line in the same step, its last word on
//   42:3.5   (stop hit) "source"
//   42:4     (stop hit, the last) the button lands; on the clap after it (42:4.5) the address stands under it
//   43:1     the credit, and its heart beats: two short beats, in the ring-out
//   44:3     the click. The button goes down; as it comes up the address rises into it and pushes the label out at the top, and
//            the credit closes up under it. That is the last picture: the name, what it is, and where to get it.
//
// The icon comes as soon as the monitor has slid clear of its place, while the camera is still settling. No light runs over anything.

/** When an underdamped spring first reaches its target (T after its start): the moment a thing that rides on it seats. */
const seat = ({ w, z }: SpringCfg) => (30 * (Math.PI - Math.acos(z))) / (w * Math.sqrt(1 - z * z));
/** The button springs up, a tenth past its place and back, and the address after it. The line's words and the credit come on the interface's crisper spring, which does not make small type hop. */
const RISE: SpringCfg = S.pop;
const TEXT: SpringCfg = S.ui;
const HEART = S.bouncy;
/**
 * A spring that comes to rest for good `after` T from its start, when less than a tenth of a pixel is left of it: its last fractions
 * would draw a level text or a small shape one pixel up and back, half a second after everything stands.
 */
const settled = (t: number, at: number, cfg: SpringCfg, after: number) => (t > at + after ? 1 : spr(t, at, cfg));
/**
 * `px` down from its place, in fractions of a pixel: a position in the layout, and level text, move in whole pixels, which showed in the
 * slow end of the rise. The tilt of a few thousandths of a degree lets the text stand between them (as in kit.tsx, `Header`). At rest there
 * is none, and the places below are chosen so that the type's foot falls on a whole pixel there: tilted half way between two, one part
 * of a line stood a pixel lower than the rest.
 */
const rise = (px: number): React.CSSProperties => ({ translate: `0 ${px.toFixed(3)}px`, rotate: Math.abs(px - Math.round(px)) < 0.004 ? undefined : "0.004deg" });
/** The two lines: a word on every sixteenth of the song, with one sixteenth of rest between them. */
const LINE = { first: "Stack and switch windows", second: "on your Mac" };
const FREE = "Free and open source";
const SIXTEENTH = BEAT / 4;
/** When each word stands (T): seven, a rest, four, the last of them on the first stop hit. */
const lineDone = bar(42, 3.5);
const stands = (n: number) => lineDone - (11 - n) * SIXTEENTH;
/** The song's last hit as it sounds: 26 ms ahead of the counted 42:4. */
const LAST = 2212.5 + ADDED + MORE;
const click = T.click;
/** The icon lands, and the window behind the front one swings into its place (T). */
const ICON_LANDS = bar(41, 2), ICON_SET = bar(41, 3.5);
/** The name's letters: the first sets out just before the swing is over, the last stands an eighth and a half later. */
const NAME_FROM = ICON_SET - 2, NAME_SET = bar(41, 4.5);
/** The address rises into the button: quick, and hardly past its place. */
const ROLL: SpringCfg = { w: 13, z: 0.85 };
/** Key times (film T). */
export const E = {
  away: DK.away,
  mark: ICON_LANDS - seat(RISE),
  iconLands: ICON_LANDS,
  iconSet: ICON_SET,
  word: NAME_FROM,
  nameSet: NAME_SET,
  /** When each word of the two lines stands. */
  line: [0, 1, 2, 3, 4, 5, 6].map(stands),
  free: [8, 9, 10, 11].map(stands),
  tag: stands(0) - seat(TEXT),
  /** The button seats on the last hit, the address on the clap after it, the credit on the next bar. */
  cta: LAST - seat(RISE),
  url: bar(42, 4.5) - seat(RISE),
  credit: bar(43) - seat(TEXT),
  /** The heart opens on 43:1.5, and beats once more. */
  heart: bar(43, 1.5) - seat(HEART),
  beats: [bar(43, 1.5), bar(43, 1.5) + 5.6],
  lineDone,
  seated: LAST,
  /** The pointer slows down all the way to the button, and presses it as it arrives. */
  cursorIn: click - 24.7,
  cursorAt: click - 1,
  click,
  /** The address rises into the button as that starts to come back up, and stands in it at `swapped`. */
  swap: click + 2,
  swapped: click + 2 + seat(ROLL),
};
/** How far the address has risen into the button, 0 to 1. */
export const swapAt = (t: number) => settled(t, E.swap, ROLL, 26);
/** The press: down to 97 % in four frames, back in nine. */
const PRESS = { down: 2, up: 4.5, to: 0.03 };
const pressAt = (t: number) => ease.outCubic(clamp((t - click) / PRESS.down)) * (1 - ease.inOutCubic(clamp((t - click - PRESS.down) / PRESS.up)));

/** When the last camera move runs (its end is read by the sound list). The stage is out of the picture by then. */
export const END_VIEW: ViewKey[] = [
  [ROOM.away, {}],
  [ROOM.awayEnd, {}],
];

// ---------------------------------------------------------------- the card (the old end.tsx)

/** The product's address. */
const ADDRESS = "multisway.com";

const CX = 1392;
const CY = 384;
const SIZE = 150;
const BTN = { w: 430, h: 86, x: CX - 215, y: 628 };
/** The middle of the address under the button, and how far it rises to stand in the button's middle. */
const URL_Y = BTN.y + BTN.h + 41.5;
const CLIMB = URL_Y - (BTN.y + BTN.h / 2);
/** The credit closes up by this much after it. */
const CLOSE = 30;
const FONT_SIZE = (0.56 * SIZE) / 0.727;
const WORD_W = FONT_SIZE * 4.62;
/** The app's icon (its side), as in the title at the start, and the space between it and the name. */
const ICON = 160;
const GAP = 38;
const LOCK_W = ICON + GAP + WORD_W;
const wordmark: React.CSSProperties = { fontWeight: 600, fontVariationSettings: '"opsz" 32', fontSize: FONT_SIZE, lineHeight: 1.1, letterSpacing: "-0.01em", color: NAVY, whiteSpace: "pre" };
const NAME = "Multisway".split("");
/** The text on the card: the name's navy, a little lighter. */
const CARD_INK = "rgba(15,29,64,0.88)";
/** The button's accent: the light studio's, a touch brighter than the caption's ink accent. */
const BUTTON = "#2F68D8";
const BUTTON_LIP = "#1F4FB0";
/** The accent as ink on the room's grey, a step darker than the caption's (over 4.5:1 there; the caption's is 4.4). `ink` below is the same colour. */
const CARD_ACCENT = "#1F479C";
/** How the line under the name is set, and its words with the time each sets out. Its upper edge and height put the type's foot on a whole pixel (533). */
const LINE_TYPE = { fontSize: 40, fontWeight: 540, fontVariationSettings: '"opsz" 32', letterSpacing: "-0.022em", top: 495, lineHeight: "47px" };
const LINE_WORDS = `${LINE.first} ${LINE.second}`.split(" ").map((word, i) => ({ word, at: E.line[i] - seat(TEXT), color: i < LINE.first.split(" ").length ? CARD_INK : CARD_ACCENT }));
/** The second line (its foot on 579). */
const FREE_TYPE = { fontSize: 30, fontWeight: 520, fontVariationSettings: '"opsz" 32', letterSpacing: "-0.012em", top: 549, lineHeight: "38px" };
const FREE_WORDS = FREE.split(" ").map((word, i) => ({ word, at: E.free[i] - seat(TEXT), color: "rgba(15,29,64,0.74)" }));

/**
 * A line of the card, word by word: each rises into its place out of a blur, a hair past it, and stands (`settled`): drawn in whole pixels,
 * the last of that swing made every word hop up and down by one, at its own moment.
 */
const Line: React.FC<{ t: number; words: { word: string; at: number; color: string }[]; type: typeof LINE_TYPE }> = ({ t, words, type }) => (
  <div style={{ position: "absolute", left: CX - 520, width: 1040, textAlign: "center", whiteSpace: "pre", ...type }}>
    {words.map(({ word, at, color }, i) => {
      const p = settled(t, at, TEXT, 18);
      return (
        <React.Fragment key={word}>
          {i > 0 && " "}
          <span style={{ display: "inline-block", ...rise((1 - p) * 0.42 * type.fontSize), opacity: clamp(p * 1.6), filter: p === 1 ? undefined : `blur(${(1 - clamp(p)) * 10}px)`, color }}>{word}</span>
        </React.Fragment>
      );
    })}
  </div>
);

/**
 * The address: small and in the accent under the button, larger and white in it. It is drawn twice at one place, once in the button and once
 * below its edge, each cut there, so it changes its colour exactly where it passes the edge.
 */
const Address: React.FC<{ up: number; dy: number; color: string }> = ({ up, dy, color }) => (
  <div style={{ position: "absolute", left: "50%", top: 0, width: 600, marginLeft: -300, height: 41, lineHeight: "41px", marginTop: -20.5, ...rise(dy), textAlign: "center", whiteSpace: "nowrap", fontSize: lerp(27, 32, up), fontWeight: lerp(540, 630, up), letterSpacing: "-0.005em", color }}>{ADDRESS}</div>
);

/** A short pulse at `at`: out in 2 T, back in 6. */
const pulse = (t: number, at: number) => (t <= at ? 0 : t < at + 2 ? ease.outCubic((t - at) / 2) : 1 - tween(t, at + 2, at + 8, ease.inOutCubic));

const Heart: React.FC<{ size: number }> = ({ size }) => (
  <svg width={size} height={size} viewBox="0 0 24 24" style={{ display: "block" }}>
    <path d="M12 20.6 C5.4 15.9 2.6 12.4 2.6 8.7 C2.6 5.9 4.8 3.8 7.4 3.8 C9.3 3.8 11 4.9 12 6.6 C13 4.9 14.7 3.8 16.6 3.8 C19.2 3.8 21.4 5.9 21.4 8.7 C21.4 12.4 18.6 15.9 12 20.6 Z" fill="#E8526F" />
  </svg>
);

export const EndCard: React.FC<{ t: number }> = ({ t }) => {
  if (t < E.mark - 8) return null;
  const wordP = spr(t, E.word, S.ui);
  const cx = lerp(CX, CX - LOCK_W / 2 + ICON / 2, wordP);
  const land = settled(t, E.mark, S.pop, 26);
  const creditP = settled(t, E.credit, TEXT, 20);
  const ctaP = settled(t, E.cta, RISE, 30);
  const cursorOut = E.click + 13;
  // The pointer presses the button towards its right end and low, clear of the words. It comes from the lower right corner on one bend,
  // fastest as it enters, slower all the way in.
  const hot = { x: CX + 158, y: BTN.y + 60 };
  const u = 1 - (1 - clamp((t - E.cursorIn) / (E.cursorAt - E.cursorIn))) ** 2.6;
  const from = { x: 1956, y: 1136 }, bend = { x: 1652, y: 948 };
  // Off the button and gone beside it afterwards: running out of the frame it drew the eye to the lower edge.
  const off = tween(t, cursorOut, cursorOut + 24);
  const cursor = {
    x: (1 - u) ** 2 * from.x + 2 * u * (1 - u) * bend.x + u * u * hot.x + 58 * off,
    y: (1 - u) ** 2 * from.y + 2 * u * (1 - u) * bend.y + u * u * hot.y + 86 * off,
  };
  const cursorGone = tween(t, cursorOut + 4, cursorOut + 16);
  const pressed = pressAt(t);
  const urlP = settled(t, E.url, RISE, 30);
  const up = swapAt(t);
  const closed = settled(t, E.swap + 3, ROLL, 26);
  const ripple = tween(t, E.click, E.click + 14, ease.outCubic);
  return (
    <AbsoluteFill style={{ fontFamily: FONT }}>
      {/* The app's icon on its own ground, as in the title at the start: it springs up, and its windows build in it. */}
      <div style={{ position: "absolute", zIndex: 1, left: cx - ICON / 2, top: CY - ICON / 2, filter: "drop-shadow(0 6px 9px rgba(11,19,34,0.24))", opacity: clamp(land * 2), transform: land === 1 ? undefined : `translateY(${(1 - land) * 26}%) scale(${0.8 + 0.2 * land})` }}>
        <DockIcon
          size={ICON}
          id="v5end"
          fixed={tween(t, E.mark + 1, E.iconLands + 2, ease.outCubic)}
          frontDraw={tween(t, E.iconLands - 1, E.iconLands + BEAT, ease.inOutCubic)}
          front={tween(t, E.iconLands + 0.62 * BEAT, E.iconLands + 1.15 * BEAT, ease.inOutCubic)}
          swing={settled(t, E.iconSet - seat(S.pop), S.pop, 26)}
        />
      </div>
      {t >= E.word - 1 && (
        <div style={{ position: "absolute", left: cx + ICON / 2 + GAP * 0.2, top: CY - FONT_SIZE * 0.56, width: WORD_W + GAP, overflow: "hidden", paddingLeft: GAP * 0.8, paddingBottom: FONT_SIZE * 0.2 }}>
          <div style={{ display: "flex", ...wordmark }}>
            {NAME.map((ch, i) => {
              const p = spr(t, E.word + (i * (E.nameSet - E.word - seat(S.ui))) / (NAME.length - 1), S.ui);
              return (
                <span key={i} style={{ display: "inline-block", translate: `${(1 - p) * -FONT_SIZE * 0.9}px 0px`, opacity: clamp(p * 1.6) }}>
                  {ch}
                </span>
              );
            })}
          </div>
        </div>
      )}
      {t >= E.tag - 2 && <Line t={t} words={LINE_WORDS} type={LINE_TYPE} />}
      {t >= E.free[0] - 9 && <Line t={t} words={FREE_WORDS} type={FREE_TYPE} />}
      {t >= E.cta - 1 && (
        <div
          style={{
            position: "absolute",
            left: BTN.x,
            top: BTN.y,
            ...rise((1 - clamp(ctaP, 0, 1.12)) * 60),
            width: BTN.w,
            height: BTN.h,
            borderRadius: 999,
            opacity: clamp(ctaP * 2),
            scale: String((0.94 + 0.06 * clamp(ctaP, 0, 1.06)) * (1 - PRESS.to * pressed)),
            background: BUTTON,
            boxShadow: `0 16px 36px rgba(47,104,216,${0.26 + 0.14 * pressed}), 0 ${3 * (1 - pressed)}px 0 ${BUTTON_LIP}, inset 0 1.5px 0 rgba(255,255,255,0.32)`,
            color: "#fff",
            fontSize: 30,
            fontWeight: 620,
            letterSpacing: "-0.01em",
            overflow: "hidden",
          }}
        >
          {/* The label, and the address that pushes it out at the top. */}
          <div style={{ position: "absolute", left: 0, right: 0, top: 0, height: BTN.h, lineHeight: `${BTN.h}px`, textAlign: "center", whiteSpace: "nowrap", ...rise(-CLIMB * up) }}>Download for free</div>
          {up > 0 && (
            <div style={{ position: "absolute", left: 0, right: 0, top: BTN.h / 2 }}>
              <Address up={up} dy={CLIMB * (1 - up)} color="#FFFFFF" />
            </div>
          )}
          {ripple > 0 && ripple < 1 && <div style={{ position: "absolute", left: BTN.w / 2 + 158 - 160 * ripple, top: 60 - 160 * ripple, width: 320 * ripple, height: 320 * ripple, borderRadius: "50%", background: "rgba(255,255,255,0.32)", opacity: 1 - ripple }} />}
        </div>
      )}
      {/* The address under the button. (It rises as far as the button does, after it, so the two never cross. Its foot stands on a whole pixel.) */}
      {t >= E.url - 1 && up < 1 && (
        <div style={{ position: "absolute", left: CX - 300, width: 600, top: BTN.y + BTN.h + 3, height: 170, overflow: "hidden", opacity: clamp(urlP * 1.8) }}>
          <div style={{ position: "absolute", left: 0, right: 0, top: URL_Y - (BTN.y + BTN.h + 3) }}>
            <Address up={up} dy={(1 - clamp(urlP, 0, 1.12)) * 60 - CLIMB * up} color={CARD_ACCENT} />
          </div>
        </div>
      )}
      {t >= E.credit - 1 && (
        <div style={{ position: "absolute", left: CX - 520, width: 1040, top: 800, height: 31, lineHeight: "31px", ...rise((1 - clamp(creditP, 0, 1.05)) * 16 - CLOSE * closed), display: "flex", justifyContent: "center", alignItems: "center", gap: 9, opacity: clamp(creditP * 1.8), fontSize: 22, fontWeight: 480, letterSpacing: "-0.005em", color: "rgba(15,29,64,0.66)", whiteSpace: "pre" }}>
          <span>Developed by Melvin Tang</span>
          <span style={{ display: "inline-block", translate: "0 1px", scale: String(0.5 + 0.5 * clamp(settled(t, E.heart, HEART, 23), 0, 1.3) + 0.16 * pulse(t, E.beats[1])) }}>
            <Heart size={20} />
          </span>
        </div>
      )}
      {t >= E.cursorIn && cursorGone < 1 && (
        <div style={{ position: "absolute", left: 0, top: 0, scale: "1.45", transformOrigin: `${cursor.x}px ${cursor.y}px`, opacity: 1 - cursorGone }}>
          <Pointer x={cursor.x} y={cursor.y} pressed={pressed} />
        </div>
      )}
    </AbsoluteFill>
  );
};
