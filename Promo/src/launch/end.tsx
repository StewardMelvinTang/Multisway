import React from "react";
import { AbsoluteFill } from "remotion";
import { C, FONT } from "../theme";
import { clamp, ease, glide2, lerp, S, spr, tween } from "../lib/motion";
import { Pointer } from "../stage/Overlays";
import { Words } from "../stage/Text";
import { Mark, markWidth } from "../stage/Mark";
import { H, W } from "./space";
import { Glint } from "./kit";
import { T } from "./timeline";

// 0:48–0:57 — End card (bars 25–29). The laptop and the monitor have stepped to the left
// (camera.ts); on the right the mark builds, the wordmark slides out from behind it, then the
// tagline and the waitlist button rise, with the site's address under the button and the credit a
// moment later. A band of light crosses the logo. The cursor clicks the button on the track's
// biggest lift (bar 27): its label rolls away, the address rises into the button in its place, and
// the light crosses the logo once more.

const e = T.end;
export const E = { mark: e - 2, word: e + 19, tag: e + 35, cta: e + 46, url: e + 54, glint: e + 64, credit: e + 78, cursorIn: T.click - 30, click: T.click, swap: T.click + 5, glint2: T.click + 46 };

/** The product's address, given by the product owner. */
const URL = "multisway.com";

const CX = 1392;
const CY = 392;
const SIZE = 150;
const BTN = { w: 500, h: 86, x: CX - 250, y: 628 };
const FONT_SIZE = (0.56 * SIZE) / 0.727;
const WORD_W = FONT_SIZE * 4.62;
const GAP = ((2 / 3) * 76 * SIZE) / 184;
const LOCK_W = markWidth(SIZE) + GAP + WORD_W;
const wordmark: React.CSSProperties = { fontWeight: 600, fontVariationSettings: '"opsz" 32', fontSize: FONT_SIZE, lineHeight: 1.1, letterSpacing: "-0.01em", color: C.mist50, whiteSpace: "pre" };

const Heart: React.FC<{ size: number }> = ({ size }) => (
  <svg width={size} height={size} viewBox="0 0 24 24" style={{ display: "block" }}>
    <path d="M12 20.6 C5.4 15.9 2.6 12.4 2.6 8.7 C2.6 5.9 4.8 3.8 7.4 3.8 C9.3 3.8 11 4.9 12 6.6 C13 4.9 14.7 3.8 16.6 3.8 C19.2 3.8 21.4 5.9 21.4 8.7 C21.4 12.4 18.6 15.9 12 20.6 Z" fill="#F0718F" />
  </svg>
);

export const EndCard: React.FC<{ t: number }> = ({ t }) => {
  if (t < E.mark - 8) return null;
  const wordP = spr(t, E.word, S.ui);
  const cx = lerp(CX, CX - LOCK_W / 2 + markWidth(SIZE) / 2, wordP);
  const markIn = spr(t, E.mark, S.ui);
  const creditP = spr(t, E.credit, S.ui);
  const ctaP = spr(t, E.cta, S.pop);
  const cursorOut = E.click + 18;
  // The pointer presses the button towards its right end and low, clear of the address that
  // replaces the label.
  const hot = { x: CX + 158, y: BTN.y + 58 };
  const cursor =
    t < cursorOut
      ? glide2(t, [
          [E.cursorIn, W + 60, H + 80],
          [E.click - 8, hot.x + 12, hot.y + 8],
          [E.click - 2, hot.x, hot.y, true],
        ])
      : glide2(t, [
          [cursorOut, hot.x, hot.y, true],
          [cursorOut + 28, 1180, H + 90],
        ]);
  const pressed = Math.min(spr(t, E.click, { w: 40, z: 0.7 }), 1 - spr(t, E.click + 4, S.ui));
  // After the click the button's label gives way to the address, which rises into it from below.
  const swap = spr(t, E.swap, { w: 13, z: 0.85 });
  const swapC = clamp(swap);
  const urlP = spr(t, E.url, S.ui);
  const btnW = lerp(BTN.w, 404, clamp(swap, 0, 1.04));
  const urlY = BTN.y + BTN.h + 42;
  const urlRest = BTN.y + BTN.h / 2;
  const ripple = tween(t, E.click, E.click + 14, ease.outCubic);
  // One steady light behind the lockup: it fades in once and lifts a little at the click. Nothing
  // pulses, and it never moves.
  const glow = 0.2 * tween(t, E.mark - 6, E.mark + 34) + (t >= E.click ? 0.1 * tween(t, E.click, E.click + 5) * Math.exp(-(t - E.click) / 14) : 0);
  const glintAt = t < E.glint2 - 2 ? E.glint : E.glint2;
  return (
    <AbsoluteFill style={{ fontFamily: FONT }}>
      <AbsoluteFill style={{ background: `radial-gradient(ellipse 36% 40% at ${CX}px ${CY + 70}px, rgba(106,155,242,${glow}), rgba(106,155,242,0) 72%)` }} />
      <div style={{ position: "absolute", left: cx - markWidth(SIZE) / 2, top: CY - SIZE / 2, opacity: clamp(markIn * 2), scale: String(0.88 + 0.12 * clamp(markIn, 0, 1.05)) }}>
        <Mark
          size={SIZE}
          fixedDraw={tween(t, E.mark, E.mark + 10)}
          fixed={tween(t, E.mark + 4, E.mark + 12, ease.outCubic)}
          frontDraw={tween(t, E.mark + 4, E.mark + 20, ease.outCubic)}
          front={tween(t, E.mark + 14, E.mark + 26, ease.inOutCubic)}
          swing={spr(t, E.mark + 18, S.pop)}
          id="lend"
        />
      </div>
      {t >= E.word - 1 && (
        <div style={{ position: "absolute", left: cx + markWidth(SIZE) / 2 + GAP * 0.2, top: CY - FONT_SIZE * 0.56, width: WORD_W + GAP, overflow: "hidden", paddingLeft: GAP * 0.8 }}>
          <div style={{ display: "flex", ...wordmark }}>
            {"Multisway".split("").map((ch, i) => {
              const p = spr(t, E.word + 1 + i * 1.3, S.ui);
              return (
                <span key={i} style={{ display: "inline-block", translate: `${(1 - p) * -FONT_SIZE * 0.9}px 0px`, opacity: clamp(p * 1.6) }}>
                  {ch}
                </span>
              );
            })}
          </div>
        </div>
      )}
      {/* The light crossing the settled lockup: a copy of it, outside the wordmark's clipping box. */}
      <div style={{ position: "absolute", left: CX - LOCK_W / 2, top: CY - SIZE / 2, width: LOCK_W, height: SIZE }}>
        <Glint t={t} at={glintAt} dur={30} pad={70}>
          <div style={{ position: "relative", width: LOCK_W, height: SIZE }}>
            <div style={{ position: "absolute", left: 0, top: 0 }}>
              <Mark size={SIZE} id="lend-glint" />
            </div>
            <div style={{ position: "absolute", left: markWidth(SIZE) + GAP, top: SIZE / 2 - FONT_SIZE * 0.56, ...wordmark }}>Multisway</div>
          </div>
        </Glint>
      </div>
      {t >= E.tag - 2 && (
        <div style={{ position: "absolute", left: CX - 520, width: 1040, top: 520, translate: "0 -50%", display: "flex", justifyContent: "center" }}>
          <Words t={t} parts={[{ text: "Stack and switch windows" }, { text: "on your Mac.", accent: true }]} at={E.tag} size={40} weight={520} stagger={2.4} color="rgba(244,247,251,0.84)" />
        </div>
      )}
      {t >= E.cta - 1 && (
        <div
          style={{
            position: "absolute",
            left: CX - btnW / 2,
            top: BTN.y + (1 - clamp(ctaP, 0, 1.1)) * 60,
            width: btnW,
            height: BTN.h,
            borderRadius: 999,
            opacity: clamp(ctaP * 2),
            scale: String((0.94 + 0.06 * clamp(ctaP, 0, 1.06)) * (1 - 0.035 * pressed)),
            background: `linear-gradient(180deg, #7FAAF6 0%, ${C.blue400} 38%, ${C.blue600} 100%)`,
            boxShadow: `0 18px 44px rgba(61,112,214,${0.34 + 0.2 * pressed}), 0 ${3 * (1 - pressed)}px 0 #2B56B0, inset 0 1.5px 0 rgba(255,255,255,0.42), inset 0 -10px 18px rgba(30,70,170,0.35)`,
            color: "#fff",
            fontSize: 30,
            fontWeight: 620,
            letterSpacing: "-0.01em",
            overflow: "hidden",
          }}
        >
          <div style={{ position: "absolute", left: "50%", top: "50%", translate: `-50% ${-50 - swapC * 90}%`, whiteSpace: "nowrap", opacity: 1 - clamp(swap * 1.7) }}>Join the private beta waitlist</div>
          {ripple > 0 && ripple < 1 && <div style={{ position: "absolute", left: btnW / 2 + 158 - 160 * ripple, top: 58 - 160 * ripple, width: 320 * ripple, height: 320 * ripple, borderRadius: "50%", background: "rgba(255,255,255,0.32)", opacity: 1 - ripple }} />}
          <Shine t={t} at={E.click + 6} />
        </div>
      )}
      {/* The address: small under the button, then, at the click, the button's label. One element,
          so it reads as the same words moving up into the button. */}
      {t >= E.url - 1 && (
        <div
          style={{
            position: "absolute",
            left: CX - 300,
            width: 600,
            top: lerp(urlY, urlRest, swap) + (1 - clamp(urlP, 0, 1.05)) * 18,
            translate: "0 -50%",
            textAlign: "center",
            whiteSpace: "nowrap",
            opacity: clamp(urlP * 1.8),
            fontSize: lerp(27, 33, swapC),
            fontWeight: lerp(540, 640, swapC),
            letterSpacing: "-0.005em",
            color: `rgba(${lerp(141, 255, swapC)},${lerp(182, 255, swapC)},${lerp(250, 255, swapC)},1)`,
          }}
        >
          {URL}
        </div>
      )}
      {t >= E.credit - 1 && (
        <div style={{ position: "absolute", left: CX - 520, width: 1040, top: 574 + (1 - clamp(creditP, 0, 1.05)) * 16, translate: "0 -50%", display: "flex", justifyContent: "center", alignItems: "center", gap: 9, opacity: clamp(creditP * 1.8), fontSize: 24, fontWeight: 480, letterSpacing: "-0.005em", color: "rgba(244,247,251,0.56)", whiteSpace: "pre" }}>
          <span>Developed by Melvin Tang</span>
          <span style={{ display: "inline-block", translate: "0 1px", scale: String(0.5 + 0.5 * clamp(spr(t, E.credit + 6, S.bouncy), 0, 1.3)) }}>
            <Heart size={22} />
          </span>
        </div>
      )}
      {t >= E.cursorIn && t < cursorOut + 30 && (
        <div style={{ position: "absolute", left: 0, top: 0, scale: "1.45", transformOrigin: `${cursor.x}px ${cursor.y}px` }}>
          <Pointer x={cursor.x} y={cursor.y} pressed={pressed} />
        </div>
      )}
    </AbsoluteFill>
  );
};

const Shine: React.FC<{ t: number; at: number }> = ({ t, at }) => {
  const p = tween(t, at, at + 24, ease.inOutCubic);
  if (p <= 0 || p >= 1) return null;
  const x = lerp(-40, 140, p);
  return <div style={{ position: "absolute", inset: 0, background: `linear-gradient(105deg, rgba(255,255,255,0) ${x - 16}%, rgba(255,255,255,0.45) ${x}%, rgba(255,255,255,0) ${x + 16}%)` }} />;
};
