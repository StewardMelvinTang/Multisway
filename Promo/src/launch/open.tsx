import React from "react";
import { AbsoluteFill } from "remotion";
import { C, FONT } from "../theme";
import { clamp, ease, glide1, invLerp, lerp, S, spr, tween, type Rect } from "../lib/motion";
import { beat } from "../lib/time";
import { Window } from "../stage/Window";
import { TabBar, tabBarTabCenter } from "../stage/StackBars";
import { Mark } from "../stage/Mark";
import type { Kind } from "../stage/apps";
import { DESK, depth, Layer } from "./space";
import { LEFT, RIGHT, WL, WR, ZL, ZR } from "./desk";
import { Glint } from "./kit";
import { T } from "./timeline";
import { realStage, useLook } from "../explore/real/look";

// 0:00–0:08 — the pile, and the flip.
// One window sits alone; eight more land on it on the beats while the camera pulls back and swings
// round, and the layers come apart in depth, with the first window marked at the bottom. On the
// track's first lift the display turns edge-on and comes round with the same windows in two stacks,
// behind the title. The turn is an edit, a before and after: nothing in the app arranges windows by
// itself.

export const PILE: { kind: Kind; rect: Rect; at: number }[] = [
  { kind: "pdf", rect: { x: 440, y: 108, w: 560, h: 700 }, at: -100 },
  // Several hang off the display's edges, as real windows do; each layer is clipped to the display.
  { kind: "terminal", rect: { x: -80, y: 140, w: 640, h: 420 }, at: beat(0.75) },
  { kind: "browser", rect: { x: 650, y: 50, w: 860, h: 540 }, at: beat(1.5) },
  { kind: "chat", rect: { x: 1020, y: 390, w: 420, h: 560 }, at: beat(2.25) },
  { kind: "sheet", rect: { x: 220, y: 480, w: 640, h: 480 }, at: beat(2.75) },
  { kind: "gallery", rect: { x: -60, y: 510, w: 520, h: 430 }, at: beat(3.25) },
  { kind: "notes", rect: { x: 700, y: 176, w: 480, h: 500 }, at: beat(3.75) },
  { kind: "code", rect: { x: 290, y: 66, w: 560, h: 440 }, at: beat(4.25) },
  { kind: "mail", rect: { x: 460, y: 286, w: 720, h: 480 }, at: beat(4.75) },
];

/** How far the layers are pulled apart: 0 flat, 1 fully exploded. */
export function explodeAt(t: number): number {
  if (t < T.flip) return glide1(t, [[beat(3), 0], [beat(7) - 4, 1]]);
  return 0.5 * (1 - ease.outCubic(invLerp(T.flip, T.flip + 26, t)));
}

export const PileLayers: React.FC<{ t: number }> = ({ t }) => {
  const e = explodeAt(t);
  // The realistic desktop leaves marking the first window to each style's own overlay.
  const mac = realStage(useLook());
  const n = PILE.length;
  // The window the line asks about is the first one. It is outlined from the start, so the outline
  // can be followed while the others bury it, and it glows at the bottom of the pile.
  const marked = tween(t, 3, 14, ease.outCubic);
  const found = tween(t, beat(5.5), beat(6.5), ease.outCubic);
  return (
    <>
      {PILE.map((w, i) => {
        if (t < w.at - 1) return null;
        const p = spr(t, w.at, S.ui);
        const top = PILE.filter((x) => t >= x.at).length - 1;
        // Depth of field: the camera holds focus near the top of the pile.
        const far = Math.abs(i - (n - 2.6));
        return (
          <Layer key={w.kind} z={depth(i + 1, e, 84)}>
            <div style={{ position: "absolute", left: 0, top: 0, width: DESK.w, height: DESK.h, clipPath: "inset(0 round 14px)" }}>
              <Window
                kind={w.kind}
                rect={{ ...w.rect, y: w.rect.y + (1 - clamp(p)) * 34 }}
                z={10 + i}
                opacity={clamp(p * 2)}
                scale={0.92 + 0.08 * clamp(p, 0, 1.06)}
                focused={i === top}
                blur={far * 0.6 * e * (i === 0 ? 1 - found : 1)}
                shade={clamp((n - 1 - i) * 0.05 * e, 0, 0.4) * (i === 0 ? 1 - found : 1)}
              />
              {i === 0 && marked > 0 && !mac && (
                <div style={{ position: "absolute", left: w.rect.x - 5, top: w.rect.y - 5, width: w.rect.w + 10, height: w.rect.h + 10, borderRadius: 21, zIndex: 40, opacity: marked, boxShadow: `inset 0 0 0 ${3 + found}px rgba(141,182,250,0.95), 0 0 ${26 + 24 * found}px ${2 + 5 * found}px rgba(106,155,242,${0.38 + 0.2 * found})` }} />
              )}
            </div>
          </Layer>
        );
      })}
    </>
  );
};

/** When the tabs start lighting up, one per sixteenth note. */
export const COUNT_AT = T.flip + 62;
const TABS = [...LEFT.map((_, i) => tabBarTabCenter(ZL, LEFT.length, i)), ...RIGHT.map((_, i) => tabBarTabCenter(ZR, RIGHT.length, i))];

/** The tidy desk as it comes round: both stacks, their tab bars landing just after the windows. */
export const TidyLanding: React.FC<{ t: number }> = ({ t }) => {
  const e = explodeAt(t);
  const mac = realStage(useLook());
  return (
    <>
      <Layer z={depth(1, e, 70)}>
        <Window kind={LEFT[0]} rect={WL} z={10} squareTop />
      </Layer>
      <Layer z={depth(2, e, 70)}>
        <Window kind={RIGHT[0]} rect={WR} z={11} squareTop focused />
      </Layer>
      <Layer z={depth(3, e, 70)}>
        <TabBar zone={ZL} tabs={LEFT} selected={0} z={12} />
        <TabBar zone={ZR} tabs={RIGHT} selected={0} z={12} />
        {/* Every window of the pile is now a tab: each one lights up in turn. The light stays inside
            the tab, so nothing spills onto the menu bar. */}
        {TABS.map((tab, i) => {
          const at = COUNT_AT + i * 3.75;
          const glow = Math.min(tween(t, at, at + 3, ease.outCubic), 1 - tween(t, at + 5, at + 16, ease.inOutCubic));
          if (glow <= 0 || mac) return null;
          return <div key={i} style={{ position: "absolute", left: tab.x - tab.w / 2 + 2, top: tab.y - 12, width: tab.w - 4, height: 24, zIndex: 20, borderRadius: 7, opacity: glow, background: "rgba(141,182,250,0.3)", boxShadow: "inset 0 0 0 1.5px rgba(190,214,255,0.95), inset 0 0 12px rgba(106,155,242,0.7)" }} />;
        })}
      </Layer>
    </>
  );
};

// ---------------------------------------------------------------- the two lines

const QUESTION = "Where did that window go?";
export const Q_AT = beat(3.5);
export const TITLE = { in: T.flip + 1, down: T.flip + 38, out: T.stack - 26 };

/** 1 while the title fills the frame (the scene steps back behind it), 0 before and after. */
export const titleCard = (t: number) => tween(t, T.flip - 5, T.flip + 3, ease.outCubic) * (1 - spr(t, TITLE.down, { w: 9, z: 1 }));

const type: React.CSSProperties = { fontFamily: FONT, fontVariationSettings: '"opsz" 32', letterSpacing: "-0.03em", lineHeight: 1.12, color: C.mist50, whiteSpace: "pre" };

/**
 * The question under the pile, then the answer on the lift: "This is Multisway." fills the frame
 * while the display comes round, and moves down to let the two stacks be seen.
 */
export const OpeningLines: React.FC<{ t: number }> = ({ t }) => {
  if (t < Q_AT - 1 || t > T.stack) return null;
  const qOut = tween(t, T.flip - 12, T.flip - 2, ease.inOutCubic);
  const g = spr(t, TITLE.down, { w: 9, z: 1 });
  const out = tween(t, TITLE.out, TITLE.out + 14, ease.inOutCubic);
  const size = lerp(172, 94, g);
  const y = lerp(548, 952, g);
  const scrimQ = Math.min(tween(t, Q_AT, Q_AT + 14), 1 - tween(t, T.flip - 6, T.flip + 2));
  const scrimT = clamp(g) * (1 - out);
  const fixed = tween(t, TITLE.in + 2, TITLE.in + 9, ease.outCubic);
  const frontDraw = tween(t, TITLE.in + 4, TITLE.in + 18, ease.outCubic);
  const front = tween(t, TITLE.in + 12, TITLE.in + 24, ease.inOutCubic);
  const swing = spr(t, TITLE.in + 16, S.pop);
  const rise = (at: number) => {
    const p = spr(t, at, S.ui);
    return { display: "inline-block", opacity: clamp(p * 1.7), translate: `0 ${(1 - clamp(p, 0, 1.05)) * 0.36}em` } as const;
  };
  return (
    <AbsoluteFill>
      {/* Scrims instead of text shadows: nothing to clip, and no shadow for the encoder to break up. */}
      <AbsoluteFill style={{ background: "linear-gradient(180deg, rgba(4,7,13,0) 68%, rgba(4,7,13,0.86) 96%)", opacity: Math.max(scrimQ, scrimT) }} />
      {t < T.flip + 2 && (
        <div style={{ position: "absolute", left: 0, right: 0, top: 956 - qOut * 22, translate: "0 -50%", textAlign: "center", opacity: 1 - qOut, ...type, fontSize: 84, fontWeight: 640 }}>
          {QUESTION.split(" ").map((w, i) => (
            <span key={i} style={rise(Q_AT + i * 2.6)}>
              {w}
              {i < 4 ? " " : ""}
            </span>
          ))}
        </div>
      )}
      {t >= TITLE.in - 1 && out < 1 && (
        <>
          <AbsoluteFill style={{ background: "radial-gradient(ellipse 50% 34% at 50% 51%, rgba(106,155,242,0.24), rgba(106,155,242,0) 72%)", opacity: tween(t, TITLE.in, TITLE.in + 16) * (1 - clamp(g * 1.4)) }} />
          <div style={{ position: "absolute", left: 0, right: 0, top: y + out * 26, translate: "0 -50%", display: "flex", justifyContent: "center", alignItems: "center", gap: size * 0.25, opacity: 1 - out, ...type, fontSize: size, fontWeight: 660 }}>
            <span style={rise(TITLE.in)}>This</span>
            <span style={rise(TITLE.in + 2.5)}>is</span>
            <span style={{ ...rise(TITLE.in + 4), display: "inline-flex", alignItems: "center", gap: size * 0.2, position: "relative" }}>
              <span style={{ display: "inline-block", translate: `0 ${size * 0.02}px` }}>
                <Mark size={size * 0.76} fixed={fixed} fixedDraw={tween(t, TITLE.in, TITLE.in + 8)} frontDraw={frontDraw} front={front} swing={swing} id="title" />
              </span>
              <span style={{ display: "inline-block" }}>Multisway.</span>
              <Glint t={t} at={TITLE.in + 22} dur={26} pad={size * 0.45} gap={size * 0.2}>
                <span style={{ display: "inline-block", translate: `0 ${size * 0.02}px` }}>
                  <Mark size={size * 0.76} id="title-glint" />
                </span>
                <span style={{ display: "inline-block" }}>Multisway.</span>
              </Glint>
            </span>
          </div>
        </>
      )}
    </AbsoluteFill>
  );
};
