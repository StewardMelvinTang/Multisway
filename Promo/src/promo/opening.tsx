import React from "react";
import { AbsoluteFill } from "remotion";
import { C, FONT } from "../theme";
import { clamp, drift, ease, envelope, glide1, glide2, lerp, mixRect, S, spr, tween, type K2, type Rect } from "../lib/motion";
import { beat, bar, beatPulse, useT } from "../lib/time";
import { Screen } from "../stage/Screen";
import { Window } from "../stage/Window";
import { Pointer } from "../stage/Overlays";
import { Words } from "../stage/Text";
import { Mark, markPart, markWidth } from "../stage/Mark";
import { Flash } from "../stage/Fx";
import type { Kind } from "../stage/apps";
import { DESK, H, W } from "./kit";

// 0:00–0:12 — Cold open (bars 1–4) and the logo build (bars 5–6).
// Techniques: a fixed label over beats with one word in an inverse box (Alkera), words filling a box
// (Alkera), the box morphing into the mark's fixed pane (shared element), a stroke-drawn logo build
// and a fly-through into the product (ElevenLabs Studio 3.0), letters emerging from behind the mark
// (Luca IQ), a light sweep over the wordmark.

export const PILE: { kind: Kind; rect: Rect; at: number }[] = [
  { kind: "pdf", rect: { x: 150, y: 96, w: 600, h: 660 }, at: 2 },
  { kind: "browser", rect: { x: 420, y: 150, w: 780, h: 560 }, at: beat(4) - 6 },
  { kind: "notes", rect: { x: 820, y: 230, w: 480, h: 500 }, at: beat(5) - 6 },
  { kind: "terminal", rect: { x: 260, y: 430, w: 640, h: 380 }, at: beat(6) - 6 },
];
// Bar 3: windows keep being raised (the search for the reference); the PDF never comes back up.
const RAISES: [number, number][] = [
  [beat(8), 1],
  [beat(9), 2],
  [beat(10), 3],
  [beat(11), 1],
];

/** Stacking order of the pile at time t: the most recently raised (or arrived) window is on top. */
export function pileOrder(t: number): number[] {
  const order = [0];
  for (let i = 1; i < PILE.length; i++) if (t >= PILE[i].at) order.push(i);
  for (const [at, idx] of RAISES) {
    if (t >= at && order.includes(idx)) {
      order.splice(order.indexOf(idx), 1);
      order.push(idx);
    }
  }
  return order;
}

/** The pile as it stands at time t (also the first frame of the product section). */
export const PileWindows: React.FC<{ t: number; dimOthers?: number }> = ({ t }) => {
  const order = pileOrder(t);
  // While a raise dissolves, every window keeps the stacking order from just before it, and the
  // raised window's new copy fades in above them all.
  const dissolve = RAISES.find(([at]) => t >= at && t < at + 4);
  const zOrder = dissolve ? pileOrder(dissolve[0] - 0.01) : order;
  return (
    <>
      {PILE.map((w, i) => {
        if (t < w.at - 1) return null;
        const p = spr(t, w.at, S.ui);
        const raise = RAISES.filter(([at, idx]) => idx === i && t >= at).pop();
        const pulse = raise ? Math.min(1, (t - raise[0]) / 3) * Math.exp(-(t - raise[0]) / 6) : 0;
        const props = {
          kind: w.kind,
          rect: { ...w.rect, y: w.rect.y + (1 - clamp(p)) * 26 },
          opacity: clamp(p * 1.8),
          scale: (0.94 + 0.06 * clamp(p, 0, 1.05)) * (1 + 0.012 * pulse),
          focused: order[order.length - 1] === i,
          lift: 0.6 * pulse,
        };
        // A raise dissolves onto the top over a few frames instead of popping: the window keeps its
        // old place in the stacking order underneath until the top copy is opaque.
        const dissolving = !!dissolve && dissolve[1] === i;
        return (
          <React.Fragment key={w.kind}>
            <Window {...props} z={10 + zOrder.indexOf(i)} />
            {dissolving && <Window {...props} z={30} opacity={props.opacity * tween(t, dissolve[0], dissolve[0] + 4, ease.outCubic)} />}
          </React.Fragment>
        );
      })}
    </>
  );
};

const PTR: K2[] = [
  [96, 1240, 980],
  [112, 980, 640],
  [124, 760, 172, true],
  [138, 1040, 252, true],
  [153, 560, 452, true],
  [168, 800, 176, true],
  [184, 900, 420],
  [200, 1000, 560, true],
];

// The card's box (composition px) and where it ends: the mark's fixed pane at the drop.
const BOX: Rect = { x: W / 2 - 330, y: 505, w: 660, h: 128 };
const LOGO_SIZE = 300;
const PANE = markPart("fixed", W / 2, H / 2, LOGO_SIZE);

export const OPEN = {
  label: bar(3) + 3,
  labelOut: bar(4) - 6,
  card: bar(4) + 2,
  box: bar(4) + 18,
  morph: bar(5) - 18,
  drop: bar(5),
  swing: beat(18),
  word: beat(19),
  shine: beat(20) + 8,
  push: beat(21) + 8,
  fly: beat(22),
  flyEnd: bar(7) - 6,
  end: bar(7) + 6,
};

export const OPENING_END = OPEN.end;

export const Opening: React.FC = () => {
  const t = useT();
  if (t > OPEN.end) return null;
  const p = glide2(t, PTR);
  // Desk: a slow push in, then it blurs back behind the card.
  const zoom = glide1(t, [[0, 1.16], [130, 1.04], [190, 1.016]]);
  const camX = glide1(t, [[0, 625], [70, 665], [130, 720]]) + drift(t, 2) * 9;
  const camY = glide1(t, [[0, 420], [130, 450]]) + drift(t, 5) * 8;
  const back = tween(t, OPEN.labelOut, OPEN.card + 14, ease.inOutCubic);
  const deskOn = t < OPEN.drop + 4;

  // Captions under the desk for bars 1–2.
  const lower = (parts: { text: string; accent?: boolean }[], at: number, out: number) => (
    <div style={{ position: "absolute", left: 0, right: 0, top: 930, display: "flex", justifyContent: "center", translate: "0 -50%" }}>
      <Words t={t} parts={parts} at={at} out={out} size={56} stagger={2.8} />
    </div>
  );

  // The label chip of bar 3.
  const chipP = spr(t, OPEN.label, S.ui);
  const chipOut = tween(t, OPEN.labelOut, OPEN.labelOut + 9, ease.inOutCubic);

  // The card's box, then its morph into the fixed pane.
  const boxIn = spr(t, OPEN.box, { w: 16, z: 0.8 });
  const morph = spr(t, OPEN.morph, { w: 13, z: 0.86 });
  const boxRect = mixRect(BOX, PANE, morph);
  const boxRadius = lerp(26, PANE.w * (16 / 76), morph);
  const markOn = t >= OPEN.drop - 0.5;

  // Logo build.
  const frontDraw = tween(t, OPEN.drop, OPEN.drop + 16, ease.outCubic);
  const frontFill = tween(t, OPEN.drop + 10, OPEN.drop + 26, ease.inOutCubic);
  const swing = spr(t, OPEN.swing - 4, S.pop);
  const wordP = spr(t, OPEN.word, S.ui);
  const size = lerp(LOGO_SIZE, 190, wordP);
  const fontSize = (0.56 * size) / 0.727;
  const wordW = fontSize * 4.62;
  const gap = ((2 / 3) * 76 * size) / 184;
  const lockW = markWidth(size) + gap + wordW;
  const cx = lerp(W / 2, W / 2 - lockW / 2 + markWidth(size) / 2, wordP);
  const front = markPart("front", cx, H / 2, size);
  const fcx = front.x + front.w / 2, fcy = front.y + front.h / 2;
  const fly = lerp(1, 1.08, tween(t, OPEN.push, OPEN.fly, ease.inOutCubic)) * lerp(1, 18, tween(t, OPEN.fly, OPEN.flyEnd, ease.inExpo));
  const blueOver = t < OPEN.flyEnd ? 0 : 1 - tween(t, OPEN.flyEnd + 2, OPEN.end, ease.inOutCubic);
  const flash = 0.32 * Math.min(1, Math.max(0, t - OPEN.drop + 2) / 2) * Math.exp(-Math.max(0, t - OPEN.drop) / 6) + 0.14 * beatPulse(t) * tween(t, OPEN.drop, OPEN.drop + 6) * (1 - tween(t, OPEN.push - 10, OPEN.push));

  return (
    <AbsoluteFill style={{ fontFamily: FONT }}>
      {deskOn && (
        <AbsoluteFill style={{ filter: back > 0.01 ? `blur(${18 * back}px)` : undefined, scale: String(1 - 0.04 * back), opacity: 1 - 0.55 * back - tween(t, OPEN.morph, OPEN.drop, ease.inCubic) * 0.45 }}>
          <div style={{ position: "absolute", left: 0, top: -60, width: W, height: H + 120 }}>
            <Screen w={DESK.w} h={DESK.h} scale={W / DESK.w} app="Viewer" camera={{ zoom, x: camX, y: camY }}>
              <PileWindows t={t} />
              {t > 96 && t < OPEN.card + 10 && <Pointer x={p.x} y={p.y} clicks={RAISES.map((r) => r[0])} opacity={envelope(t, 96, OPEN.card, 8, 10)} />}
            </Screen>
          </div>
          <AbsoluteFill style={{ background: "linear-gradient(180deg, transparent 62%, rgba(6,10,18,0.72) 100%)", opacity: 1 - back }} />
        </AbsoluteFill>
      )}
      {t < bar(3) && lower([{ text: "You keep a reference open." }], 14, bar(2) - 8)}
      {t > bar(2) - 8 && t < bar(3) + 12 && lower([{ text: "Then the work" }, { text: "piles up.", accent: true }], bar(2) + 4, bar(3) - 6)}

      {t > OPEN.label - 2 && t < OPEN.labelOut + 12 && (
        <div
          style={{
            position: "absolute",
            left: "50%",
            top: "50%",
            translate: "-50% -50%",
            scale: String((0.92 + 0.08 * clamp(chipP, 0, 1.04)) * (1 - 0.04 * chipOut)),
            opacity: clamp(chipP * 2) * (1 - chipOut),
            filter: chipOut > 0 ? `blur(${chipOut * 8}px)` : undefined,
            padding: "22px 34px",
            borderRadius: 20,
            background: C.mist50,
            boxShadow: "0 30px 80px rgba(0,0,0,0.5)",
          }}
        >
          <Words t={t} parts={[{ text: "Your reference keeps getting" }, { text: "buried.", box: true }]} at={OPEN.label + 2} size={58} stagger={2.6} color={C.ink900} boxColor={C.ink950} boxInk={C.mist50} weight={560} />
        </div>
      )}

      {t > OPEN.card - 2 && t < OPEN.drop + 2 && (
        <>
          <div style={{ position: "absolute", left: 0, right: 0, top: 440, translate: "0 -50%", display: "flex", justifyContent: "center" }}>
            <Words t={t} parts={[{ text: "Give every window" }]} at={OPEN.card} out={OPEN.morph - 4} size={92} stagger={3} weight={600} />
          </div>
          {!markOn && (
            <div
              style={{
                position: "absolute",
                left: boxRect.x,
                top: boxRect.y,
                width: boxRect.w,
                height: boxRect.h,
                borderRadius: boxRadius,
                background: C.mist50,
                transformOrigin: "left center",
                scale: `${clamp(boxIn, 0, 1.04)} 1`,
                opacity: clamp(boxIn * 3),
                boxShadow: `0 0 ${60 * morph}px rgba(244,247,251,${0.25 * morph})`,
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
                overflow: "hidden",
              }}
            >
              <Words t={t} parts={[{ text: "its own place." }]} at={OPEN.box + 3} out={OPEN.morph - 6} size={88} stagger={3} weight={600} color={C.ink950} />
            </div>
          )}
        </>
      )}

      {markOn && t < OPEN.flyEnd + 1 && (
        <AbsoluteFill style={{ scale: String(fly), transformOrigin: `${fcx}px ${fcy}px` }}>
          <AbsoluteFill style={{ background: `radial-gradient(ellipse 30% 34% at ${cx}px ${H / 2}px, rgba(106,155,242,${0.16 + 0.1 * beatPulse(t)}), transparent 70%)` }} />
          <div style={{ position: "absolute", left: cx - markWidth(size) / 2, top: H / 2 - size / 2 }}>
            <Mark size={size} fixed={1} frontDraw={frontDraw} front={frontFill} swing={swing} id="open" />
          </div>
          {t >= OPEN.word - 1 && (
            <div style={{ position: "absolute", left: cx + markWidth(size) / 2 + gap * 0.2, top: H / 2 - fontSize * 0.56, width: wordW + gap, overflow: "hidden", paddingLeft: gap * 0.8 }}>
              <div style={{ position: "relative" }}>
                <WordmarkLetters t={t} at={OPEN.word + 1} size={fontSize} />
                <ShineText t={t} at={OPEN.shine} size={fontSize} />
              </div>
            </div>
          )}
        </AbsoluteFill>
      )}
      {blueOver > 0 && <AbsoluteFill style={{ background: C.blue400, opacity: blueOver }} />}
      <Flash amount={flash} />
      {t < 14 && <AbsoluteFill style={{ background: C.ink950, opacity: 1 - tween(t, 0, 14, ease.outCubic) }} />}
    </AbsoluteFill>
  );
};

const WordmarkLetters: React.FC<{ t: number; at: number; size: number }> = ({ t, at, size }) => (
  <div style={{ display: "flex", fontWeight: 600, fontVariationSettings: '"opsz" 32', fontSize: size, lineHeight: 1.1, letterSpacing: "-0.01em", color: C.mist50 }}>
    {"Multisway".split("").map((ch, i) => {
      const p = spr(t, at + i * 1.3, S.ui);
      return (
        <span key={i} style={{ display: "inline-block", translate: `${(1 - p) * -size * 0.9}px 0px`, opacity: clamp(p * 1.6), filter: `blur(${(1 - clamp(p)) * 6}px)` }}>
          {ch}
        </span>
      );
    })}
  </div>
);

const ShineText: React.FC<{ t: number; at: number; size: number }> = ({ t, at, size }) => {
  const p = tween(t, at, at + 26, ease.inOutCubic);
  if (p <= 0 || p >= 1) return null;
  const x = lerp(-30, 130, p);
  return (
    <div
      style={{
        position: "absolute",
        left: 0,
        top: 0,
        fontWeight: 600,
        fontVariationSettings: '"opsz" 32',
        fontSize: size,
        lineHeight: 1.1,
        letterSpacing: "-0.01em",
        color: "transparent",
        backgroundImage: `linear-gradient(100deg, transparent ${x - 14}%, rgba(255,255,255,0.95) ${x}%, transparent ${x + 14}%)`,
        WebkitBackgroundClip: "text",
        backgroundClip: "text",
        whiteSpace: "pre",
      }}
    >
      Multisway
    </div>
  );
};
