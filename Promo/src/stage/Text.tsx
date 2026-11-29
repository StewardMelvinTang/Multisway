import React from "react";
import { C, FONT } from "../theme";
import { clamp, ease, lerp, S, spr, tween, type SpringCfg } from "../lib/motion";

// Kinetic type. Words arrive with a spring (rise, fade, blur clearing), leave with a softer staggered
// lift, and an inverse box can grow behind part of a line before its words fill it.

export type Part = { text: string; accent?: boolean; box?: boolean };

type WordsProps = {
  t: number;
  parts: Part[];
  at: number;
  /** T between words. */
  stagger?: number;
  /** When the words start to leave (T); omit to stay. */
  out?: number;
  size: number;
  weight?: number;
  color?: string;
  accentColor?: string;
  boxColor?: string;
  boxInk?: string;
  cfg?: SpringCfg;
  align?: "center" | "left";
  /** Line-up from the bottom of a mask (each word clipped by its own line box). */
  masked?: boolean;
};

export const Words: React.FC<WordsProps> = ({
  t,
  parts,
  at,
  stagger = 3,
  out,
  size,
  weight = 620,
  color = C.mist50,
  accentColor = C.blue300,
  boxColor = C.mist50,
  boxInk = C.ink950,
  cfg = S.pop,
  align = "center",
  masked = false,
}) => {
  // Flatten into words, remembering which part each word belongs to.
  const words: { w: string; part: Part; pi: number }[] = [];
  parts.forEach((part, pi) => part.text.split(" ").filter(Boolean).forEach((w) => words.push({ w, part, pi })));
  const boxed = words.map((x, i) => (x.part.box ? i : -1)).filter((i) => i >= 0);
  const boxStart = boxed.length ? at + boxed[0] * stagger - 3 : 0;
  const boxP = boxed.length ? spr(t, boxStart, S.ui) : 0;
  const n = words.length;

  const renderWord = (i: number) => {
    const { w, part } = words[i];
    const p = spr(t, at + i * stagger, cfg);
    const q = out === undefined ? 0 : tween(t, out + (n - 1 - i) * 1.2, out + (n - 1 - i) * 1.2 + 10, ease.inOutCubic);
    const inO = clamp(p * 1.6);
    const style: React.CSSProperties = {
      display: "inline-block",
      opacity: inO * (1 - q),
      translate: `0px ${(masked ? (1 - p) * 1.05 : (1 - p) * 0.42) * size - q * 0.32 * size}px`,
      filter: masked ? undefined : `blur(${(1 - clamp(p)) * 10 + q * 8}px)`,
      color: part.box ? boxInk : part.accent ? accentColor : color,
      whiteSpace: "pre",
    };
    const el = (
      <span key={i} style={style}>
        {w}
      </span>
    );
    return masked ? (
      <span key={i} style={{ display: "inline-block", overflow: "hidden", paddingBottom: size * 0.12, marginBottom: -size * 0.12 }}>
        {el}
      </span>
    ) : (
      el
    );
  };

  // Group consecutive boxed words so one box sits behind them.
  const groups: React.ReactNode[] = [];
  let i = 0;
  while (i < n) {
    if (words[i].part.box) {
      const start = i;
      while (i < n && words[i].part.box) i++;
      const inner: React.ReactNode[] = [];
      for (let k = start; k < i; k++) {
        inner.push(renderWord(k));
        if (k < i - 1) inner.push(<span key={`s${k}`}> </span>);
      }
      const qBox = out === undefined ? 0 : tween(t, out, out + 12, ease.inOutCubic);
      groups.push(
        <span key={`box${start}`} style={{ position: "relative", display: "inline-block", padding: `${size * 0.02}px ${size * 0.22}px ${size * 0.1}px`, margin: `0 ${size * 0.05}px` }}>
          <span
            style={{
              position: "absolute",
              inset: 0,
              borderRadius: size * 0.16,
              background: boxColor,
              transformOrigin: "left center",
              scale: `${clamp(boxP, 0, 1.06) * (1 - qBox)} 1`,
              opacity: clamp(boxP * 3) * (1 - qBox),
            }}
          />
          <span style={{ position: "relative" }}>{inner}</span>
        </span>,
      );
    } else {
      groups.push(renderWord(i));
      i++;
    }
    if (i < n) groups.push(<span key={`g${i}`}> </span>);
  }

  return (
    <div
      style={{
        fontFamily: FONT,
        fontSize: size,
        fontWeight: weight,
        fontVariationSettings: '"opsz" 32',
        letterSpacing: "-0.022em",
        lineHeight: 1.15,
        whiteSpace: "nowrap",
        textAlign: align,
      }}
    >
      {groups}
    </div>
  );
};

/** Letters sliding up one by one out of a mask (for the wordmark and titles). */
export const Letters: React.FC<{ t: number; text: string; at: number; stagger?: number; size: number; weight?: number; color?: string; cfg?: SpringCfg; fromX?: number }> = ({
  t,
  text,
  at,
  stagger = 1.6,
  size,
  weight = 600,
  color = C.mist50,
  cfg = S.ui,
  fromX = 0,
}) => (
  <div style={{ display: "flex", fontFamily: FONT, fontSize: size, fontWeight: weight, fontVariationSettings: '"opsz" 32', letterSpacing: "-0.01em", lineHeight: 1.05, color, whiteSpace: "pre" }}>
    {text.split("").map((ch, i) => {
      const p = spr(t, at + i * stagger, cfg);
      return (
        <span key={i} style={{ display: "inline-block", overflow: "hidden", paddingBottom: size * 0.08 }}>
          <span style={{ display: "inline-block", translate: `${(1 - p) * fromX}px ${(1 - clamp(p, 0, 2)) * 1.1 * size}px`, opacity: clamp(p * 2) }}>{ch}</span>
        </span>
      );
    })}
  </div>
);

/** A soft light band sweeping across its parent (put inside a positioned, clipped box). */
export const Shine: React.FC<{ t: number; at: number; dur?: number; angle?: number; strength?: number }> = ({ t, at, dur = 22, angle = 20, strength = 0.55 }) => {
  const p = tween(t, at, at + dur, ease.inOutCubic);
  if (p <= 0 || p >= 1) return null;
  return (
    <div
      style={{
        position: "absolute",
        inset: 0,
        pointerEvents: "none",
        mixBlendMode: "screen",
        background: `linear-gradient(${90 + angle}deg, transparent ${lerp(-40, 120, p) - 18}%, rgba(255,255,255,${strength}) ${lerp(-40, 120, p)}%, transparent ${lerp(-40, 120, p) + 18}%)`,
      }}
    />
  );
};
