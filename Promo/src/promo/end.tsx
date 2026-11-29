import React from "react";
import { AbsoluteFill } from "remotion";
import { C, FONT } from "../theme";
import { clamp, ease, glide2, lerp, mixRect, S, spr, tween, type Rect } from "../lib/motion";
import { bar, beat, beatPulse, useT } from "../lib/time";
import { stackFrame } from "../lib/layout";
import { Window } from "../stage/Window";
import { Pointer } from "../stage/Overlays";
import { Words } from "../stage/Text";
import { MARK, Mark, markPart, markWidth } from "../stage/Mark";
import type { Kind } from "../stage/apps";
import { DESK, H, W } from "./kit";
import { L, R } from "./product";
import { D1, DisplaysView, F } from "./features";

// 1:12–1:20 — End card (bars 37–40). The reference, the browser and the notes window fly off the
// display and become the mark's three shapes (shared-element morph). The wordmark emerges from
// behind the mark, then the tagline and the waitlist button rise; the cursor clicks it on the beat
// (Luca IQ); a light sweeps the button. The music fades out.

export const E = {
  start: F.end,
  morph: F.end + 2,
  settle: F.end + 40,
  word: bar(38),
  tag: bar(38) + 22,
  cta: bar(38) + 32,
  cursorIn: bar(38) + 44,
  click: beat(154),
  shine: beat(154) + 6,
  cursorOut: beat(154) + 18,
  end: bar(41) + 2,
};

const SIZE = 210;
const CY = 470;

const toComp = (r: Rect): Rect => ({ x: D1.x + (r.x * D1.w) / DESK.w, y: D1.y + (r.y * D1.h) / DESK.h, w: (r.w * D1.w) / DESK.w, h: (r.h * D1.h) / DESK.h });
const SOURCES: { kind: Kind; rect: Rect; part: "fixed" | "front" | "wait"; color: string }[] = [
  { kind: "notes", rect: toComp({ x: R.x, y: R.y + R.h / 2, w: R.w, h: R.h / 2 }), part: "wait", color: C.slate500 },
  { kind: "browser", rect: toComp({ x: R.x, y: R.y, w: R.w, h: R.h / 2 }), part: "front", color: C.blue400 },
  { kind: "pdf", rect: toComp(stackFrame(L, true)), part: "fixed", color: C.mist50 },
];

export const EndCard: React.FC = () => {
  const t = useT();
  if (t < E.start) return null;
  const wordP = spr(t, E.word, S.ui);
  const fontSize = (0.56 * SIZE) / 0.727;
  const wordW = fontSize * 4.62;
  const gap = ((2 / 3) * 76 * SIZE) / 184;
  const lockW = markWidth(SIZE) + gap + wordW;
  const cx = lerp(W / 2, W / 2 - lockW / 2 + markWidth(SIZE) / 2, wordP);
  const cy = CY;
  const displaysOut = tween(t, E.start, E.start + 16, ease.inOutCubic);
  const markReal = tween(t, E.settle - 6, E.settle + 4, ease.inOutCubic);
  const btn = { w: 540, h: 88, x: W / 2 - 270, y: 672 };
  const ctaP = spr(t, E.cta, S.pop);
  const cursor =
    t < E.cursorOut
      ? glide2(t, [
          [E.cursorIn, W + 60, H + 80],
          [E.click - 8, btn.x + 330, btn.y + 58],
          [E.click - 2, btn.x + 318, btn.y + 50, true],
        ])
      : glide2(t, [
          [E.cursorOut, btn.x + 318, btn.y + 50, true],
          [E.cursorOut + 28, 560, H + 90],
        ]);
  const press = Math.min(spr(t, E.click, { w: 40, z: 0.7 }), 1 - spr(t, E.click + 4, S.ui));
  const ripple = tween(t, E.click, E.click + 14, ease.outCubic);
  const glow = 0.18 + 0.12 * beatPulse(t) + 0.25 * Math.exp(-Math.max(0, t - E.click) / 8) * (t >= E.click ? 1 : 0);
  return (
    <AbsoluteFill style={{ fontFamily: FONT }}>
      {displaysOut < 1 && (
        <AbsoluteFill style={{ scale: String(1 - 0.05 * displaysOut), filter: displaysOut > 0.01 ? `blur(${displaysOut * 10}px)` : undefined }}>
          <DisplaysView t={t} opacity={1 - displaysOut} spread={0} hideMorphing={t >= E.morph} />
        </AbsoluteFill>
      )}
      <AbsoluteFill style={{ background: `radial-gradient(ellipse 34% 36% at ${cx}px ${cy}px, rgba(106,155,242,${glow}), transparent 70%)`, opacity: tween(t, E.start, E.settle, ease.inOutCubic) }} />
      {/* The three windows morph into the mark's parts. */}
      {markReal < 1 &&
        SOURCES.map((s, i) => {
          const p = spr(t, E.morph + i * 2, { w: 9, z: 0.9 });
          const target = markPart(s.part, W / 2, cy, SIZE);
          const r = mixRect(s.rect, target, p);
          const rot = s.part === "wait" ? 15 * clamp(p) : 0;
          const pivot = { x: W / 2 - markWidth(SIZE) / 2 + ((MARK.pivot.x - MARK.view.x) * SIZE) / MARK.view.h, y: cy - SIZE / 2 + ((MARK.pivot.y - MARK.view.y) * SIZE) / MARK.view.h };
          const dw = (s.rect.w * DESK.w) / D1.w;
          const dh = (s.rect.h * DESK.h) / D1.h;
          const fill = tween(t, E.morph + i * 2 + 4, E.morph + i * 2 + 18, ease.inOutCubic);
          return (
            <div
              key={s.kind}
              style={{
                position: "absolute",
                left: r.x,
                top: r.y,
                width: r.w,
                height: r.h,
                borderRadius: lerp(10, (16 * SIZE) / 184, p),
                overflow: "hidden",
                rotate: rot ? `${rot}deg` : undefined,
                transformOrigin: `${pivot.x - r.x}px ${pivot.y - r.y}px`,
                boxShadow: `0 ${30 * (1 - p)}px ${60 * (1 - p)}px rgba(0,0,0,0.45)`,
                opacity: 1 - markReal,
                zIndex: 10 + i,
              }}
            >
              <div style={{ position: "absolute", left: 0, top: 0, width: dw, height: dh, transformOrigin: "0 0", scale: `${r.w / dw} ${r.h / dh}` }}>
                <Window kind={s.kind} rect={{ x: 0, y: 0, w: dw, h: dh }} z={1} />
              </div>
              <div style={{ position: "absolute", inset: 0, background: s.color, opacity: fill }} />
            </div>
          );
        })}
      {markReal > 0 && (
        <div style={{ position: "absolute", left: cx - markWidth(SIZE) / 2, top: cy - SIZE / 2, opacity: markReal }}>
          <Mark size={SIZE} id="end" />
        </div>
      )}
      {t >= E.word - 1 && (
        <div style={{ position: "absolute", left: cx + markWidth(SIZE) / 2 + gap * 0.2, top: cy - fontSize * 0.56, width: wordW + gap, overflow: "hidden", paddingLeft: gap * 0.8 }}>
          <div style={{ display: "flex", fontWeight: 600, fontVariationSettings: '"opsz" 32', fontSize, lineHeight: 1.1, letterSpacing: "-0.01em", color: C.mist50 }}>
            {"Multisway".split("").map((ch, i) => {
              const p = spr(t, E.word + 1 + i * 1.3, S.ui);
              return (
                <span key={i} style={{ display: "inline-block", translate: `${(1 - p) * -fontSize * 0.9}px 0px`, opacity: clamp(p * 1.6), filter: `blur(${(1 - clamp(p)) * 6}px)` }}>
                  {ch}
                </span>
              );
            })}
          </div>
        </div>
      )}
      {t >= E.tag - 2 && (
        <div style={{ position: "absolute", left: 0, right: 0, top: 600, translate: "0 -50%", display: "flex", justifyContent: "center" }}>
          <Words t={t} parts={[{ text: "Stack and switch windows" }, { text: "on your Mac.", accent: true }]} at={E.tag} size={44} weight={520} stagger={2.4} color="rgba(244,247,251,0.82)" />
        </div>
      )}
      {t >= E.cta - 1 && (
        <div
          style={{
            position: "absolute",
            left: btn.x,
            top: btn.y + (1 - clamp(ctaP, 0, 1.1)) * 70,
            width: btn.w,
            height: btn.h,
            borderRadius: 999,
            opacity: clamp(ctaP * 2),
            scale: String((0.94 + 0.06 * clamp(ctaP, 0, 1.06)) * (1 - 0.035 * press)),
            background: `linear-gradient(180deg, ${C.blue400}, ${C.blue600})`,
            boxShadow: `0 20px 60px rgba(61,112,214,${0.35 + 0.25 * press}), inset 0 1px 0 rgba(255,255,255,0.25)`,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            color: "#fff",
            fontSize: 31,
            fontWeight: 620,
            letterSpacing: "-0.01em",
            overflow: "hidden",
          }}
        >
          Join the private beta waitlist
          {ripple > 0 && ripple < 1 && (
            <div style={{ position: "absolute", left: 318 - 160 * ripple, top: 50 - 160 * ripple, width: 320 * ripple, height: 320 * ripple, borderRadius: "50%", background: "rgba(255,255,255,0.32)", opacity: 1 - ripple }} />
          )}
          <ButtonShine t={t} at={E.shine} />
        </div>
      )}
      {t >= E.cursorIn && t < E.cursorOut + 30 && (
        <div style={{ position: "absolute", left: 0, top: 0, scale: "1.45", transformOrigin: `${cursor.x}px ${cursor.y}px` }}>
          <Pointer x={cursor.x} y={cursor.y} pressed={press} />
        </div>
      )}
    </AbsoluteFill>
  );
};

const ButtonShine: React.FC<{ t: number; at: number }> = ({ t, at }) => {
  const p = tween(t, at, at + 24, ease.inOutCubic);
  if (p <= 0 || p >= 1) return null;
  const x = lerp(-40, 140, p);
  return <div style={{ position: "absolute", inset: 0, background: `linear-gradient(105deg, transparent ${x - 16}%, rgba(255,255,255,0.45) ${x}%, transparent ${x + 16}%)` }} />;
};
