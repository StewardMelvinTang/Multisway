import React from "react";
import { AbsoluteFill, continueRender, delayRender } from "remotion";
import { FONT } from "../theme";
import { fontsLoaded } from "../fonts";
import { Pointer } from "../stage/Overlays";
import { project } from "./blur";
import { BIG, G, resizeShot, stackShot, switchShot, type Box, type Cell, type Metrics, type Shot, type Word } from "./grid";
import { ACCENT_INK, CAPTION, INK } from "./kit";
import type { View } from "./Stage3D";
import { MACBOOK_DESK } from "./worlds";

// The three grid headlines, drawn (grid.ts holds the times and the geometry, and says what happens). One look for all
// three: the caption's own type, its accent for the first word and for the selection, pale rectangles, thin blue guides
// that run on past the corners, a small dark point on each corner, and the fine grid behind.
//
// Everything lies in frame space over the stage. The words are never scaled or faded in: a rectangle uncovers them,
// and inside the selection the same letters are white (two copies, each cut to its own side of the edge).

/** The sentences, as in the chapters' captions. */
export const STACK_LINE = { word: "Stack", rest: "windows from any app" };
export const SWITCH_LINE = { word: "Switch", rest: "in place" };
export const MOVE_LINE = { word: "Move", rest: "and resize from anywhere" };
type Line = { word: string; rest: string };
const LINES = [STACK_LINE, SWITCH_LINE, MOVE_LINE];

const PALE = "#D6E3FA";
const GUIDE = "rgba(98,130,186,0.66)";
const POINT = "#1E3865";
const FINE = "rgba(97,134,187,0.17)";

// ---------------------------------------------------------------- measuring the words

const MetricsContext = React.createContext<Record<string, Metrics>>({});
const keyOf = (l: Line) => `${l.word} ${l.rest}`;
const wordsOf = (l: Line) => [l.word, ...l.rest.split(" ").filter(Boolean)];
const weightOf = (i: number) => (i === 0 ? 700 : 560);
/** The caption's type (kit.tsx, `Header`). */
const typeStyle = (weight: number): React.CSSProperties => ({
  fontFamily: FONT,
  fontVariationSettings: '"opsz" 32',
  fontWeight: weight,
  letterSpacing: "-0.035em",
  lineHeight: 1.1,
  whiteSpace: "pre",
});

/**
 * Measures the words of the headlines once, in the browser, after the fonts have loaded (Remotion holds the frame until
 * then). Mount it once at the top of the film, outside the motion blur's samples.
 */
export const WordMetrics: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [handle] = React.useState(() => delayRender("measuring the headlines' words"));
  const [metrics, setMetrics] = React.useState<Record<string, Metrics>>({});
  const ref = React.useRef<HTMLDivElement>(null);
  React.useLayoutEffect(() => {
    let live = true;
    fontsLoaded.then(() => {
      if (!live || !ref.current) return;
      const out: Record<string, Metrics> = {};
      ref.current.querySelectorAll<HTMLElement>("[data-line]").forEach((el) => {
        // The words' places in the caption as it is set: a range round each word of the real line.
        const set = el.querySelector<HTMLElement>("[data-set]")!;
        const box = set.getBoundingClientRect();
        const at: number[] = [];
        const texts = document.createTreeWalker(set, NodeFilter.SHOW_TEXT);
        while (texts.nextNode()) {
          const node = texts.currentNode as Text;
          for (const w of node.data.matchAll(/\S+/g)) {
            const r = document.createRange();
            r.setStart(node, w.index!);
            r.setEnd(node, w.index! + w[0].length);
            at.push(r.getBoundingClientRect().left - box.left);
          }
        }
        out[el.dataset.line!] = {
          line: { width: box.width, at },
          words: Array.from(el.querySelectorAll<HTMLElement>("[data-w]")).map((w) => w.getBoundingClientRect().width),
          space: el.querySelector<HTMLElement>("[data-space]")!.getBoundingClientRect().width,
        };
      });
      setMetrics(out);
      continueRender(handle);
    });
    return () => {
      live = false;
    };
  }, [handle]);
  return (
    <MetricsContext.Provider value={metrics}>
      <div ref={ref} style={{ position: "absolute", left: 0, top: -2000, visibility: "hidden", fontSize: 100 }}>
        {LINES.map((l) => (
          <div key={keyOf(l)} data-line={keyOf(l)}>
            {wordsOf(l).map((w, i) => (
              <span key={i} data-w style={{ ...typeStyle(weightOf(i)), display: "inline-block" }}>
                {w}
              </span>
            ))}
            <span data-space style={{ ...typeStyle(560), display: "inline-block" }}>
              {" "}
            </span>
            {/* Set exactly as kit.tsx `Header` sets it. */}
            <div data-set style={{ ...typeStyle(400), position: "absolute", fontSize: CAPTION.size, whiteSpace: "nowrap" }}>
              <span style={{ fontWeight: 700 }}>{l.word}</span>
              <span style={{ fontWeight: 560 }}> {l.rest}</span>
            </div>
          </div>
        ))}
      </div>
      {children}
    </MetricsContext.Provider>
  );
};

// ---------------------------------------------------------------- the MacBook's outline

/** The lid's edge round the lit screen (desk points): sides 4.2 mm, top 4.9 mm and the rim, on a screen 302.4 mm wide. */
const RIM = { side: 20.4, top: 27.4 };
/** The lid's upper corners in the frame under a view. */
export const lidOf = (view: View) => {
  const a = project(view, -RIM.side, -RIM.top), b = project(view, MACBOOK_DESK.w + RIM.side, -RIM.top);
  return { l: a.x, r: b.x, t: (a.y + b.y) / 2 };
};

// ---------------------------------------------------------------- drawing

const px = (v: number) => `${v.toFixed(3)}px`;
const box = (c: Box) => `${px(c.l)} ${px(c.t)}, ${px(c.r)} ${px(c.t)}, ${px(c.r)} ${px(c.b)}, ${px(c.l)} ${px(c.b)}, ${px(c.l)} ${px(c.t)}`;
const meet = (a: Box, b: Box): Box | null => {
  const c = { l: Math.max(a.l, b.l), r: Math.min(a.r, b.r), t: Math.max(a.t, b.t), b: Math.min(a.b, b.b) };
  return c.r > c.l && c.b > c.t ? c : null;
};
const FRAME: Box = { l: 0, r: 1920, t: 0, b: 1080 };

/** The fine grid: it spreads from the headline's middle, and never lies on the MacBook (it fades out just above the lid's top edge). */
const Field: React.FC<{ at: Shot["field"]; lid: number }> = ({ at, lid }) =>
  at.show <= 0.001 ? null : (
    <AbsoluteFill
      style={{
        backgroundImage: `linear-gradient(to right, ${FINE} 1px, transparent 1px), linear-gradient(to bottom, ${FINE} 1px, transparent 1px)`,
        backgroundSize: `${G}px ${G}px`,
        backgroundPosition: `${960 % G}px 0`,
        maskImage: `radial-gradient(ellipse ${px(60 + 1500 * at.show)} ${px(40 + 900 * at.show)} at ${px(at.x)} ${px(at.y)}, #000 38%, transparent 100%), linear-gradient(to bottom, #000 ${px(lid - 130)}, transparent ${px(lid - 14)})`,
        maskComposite: "intersect",
      }}
    />
  );

/** The rectangles' fills, under the words. */
const Fill: React.FC<{ c: Cell }> = ({ c }) => {
  const b = c.blue && { l: Math.max(c.l, c.blue[0]), r: Math.min(c.r, c.blue[1]) };
  return (
    <>
      {c.fill > 0 && c.r > c.l && <rect x={c.l} y={c.t} width={c.r - c.l} height={Math.max(0, c.b - c.t)} fill={PALE} opacity={c.fill} />}
      {b && b.r > b.l && <rect x={b.l} y={c.t} width={b.r - b.l} height={Math.max(0, c.b - c.t)} fill={ACCENT_INK} />}
    </>
  );
};

/** Their edges, running on past the corners as guides, and the corner points. */
const Edges: React.FC<{ c: Cell }> = ({ c }) => {
  if (c.line <= 0.001) return null;
  const mid = c.mid !== undefined && c.mid > c.l + 1 && c.mid < c.r - 1 ? c.mid : undefined;
  const w = (c.r - c.l) / 2, cx = (c.l + c.r) / 2, gap = c.gap ?? 0;
  const line = (x1: number, y1: number, x2: number, y2: number, k: string) => <line key={k} x1={x1} y1={y1} x2={x2} y2={y2} />;
  const xs = mid === undefined ? [c.l, c.r] : [c.l, mid, c.r];
  return (
    <g opacity={c.line}>
      <g stroke={GUIDE} strokeWidth={1.6}>
        {gap > 0 ? [line(c.l - c.side, c.t, cx - w * gap, c.t, "ta"), line(cx + w * gap, c.t, c.r + c.side, c.t, "tb")] : line(c.l - c.side, c.t, c.r + c.side, c.t, "t")}
        {line(c.l - c.side, c.b, c.r + c.side, c.b, "b")}
        {xs.map((x, i) => line(x, c.t - c.end, x, c.b + c.end, `v${i}`))}
      </g>
      {xs.flatMap((x, i) => [c.t, c.b].map((y, j) => <circle key={`${i}${j}`} cx={x} cy={y} r={4.2 * c.points} fill={POINT} />))}
    </g>
  );
};

/** The words, in two copies: in the accent and ink outside the selection, white inside it. */
const Letters: React.FC<{ line: Line; words: Word[]; blue: Box | null; size: number }> = ({ line, words, blue, size }) => {
  const text = wordsOf(line);
  const set = (q: Word, white: boolean) => {
    // Set at `size` and scaled; once it is as good as at the caption's size, set at that size, as the caption is.
    const own = q.size - CAPTION.size < 0.05 ? CAPTION.size : size;
    return (
      <div key={q.i} style={{ position: "absolute", left: 0, top: 0, translate: `${px(q.x)} ${px(q.y - 0.55 * q.size)}`, scale: Math.abs(q.size - own) < 0.05 ? undefined : String(q.size / own), transformOrigin: "0 0", ...typeStyle(weightOf(q.i)), fontSize: own, color: white ? "#FFFFFF" : q.i === 0 ? ACCENT_INK : INK }}>
        {text[q.i]}
      </div>
    );
  };
  return (
    <>
      {words.map((q) => {
        const clip = q.clip ?? null;
        const inside = blue && meet(blue, clip ?? FRAME);
        if (clip && (clip.r <= clip.l || clip.b <= clip.t)) return null;
        // Outside the selection: the word's box (or the whole frame) with the selection cut out of it.
        const outside = inside ? `polygon(evenodd, ${box(clip ?? FRAME)}, ${box(inside)})` : clip ? `polygon(${box(clip)})` : undefined;
        return (
          <React.Fragment key={q.i}>
            <AbsoluteFill style={{ clipPath: outside }}>{set(q, false)}</AbsoluteFill>
            {inside && <AbsoluteFill style={{ clipPath: `polygon(${box(inside)})` }}>{set(q, true)}</AbsoluteFill>}
          </React.Fragment>
        );
      })}
    </>
  );
};

const Drawn: React.FC<{ line: Line; shot: Shot; size: number; lid: number }> = ({ line, shot, size, lid }) => {
  const { cells, words, corner, grip, pointer } = shot;
  const sel = cells.find((c) => c.blue);
  const blue = sel ? meet({ l: sel.blue![0], r: sel.blue![1], t: sel.t, b: sel.b }, sel) : null;
  return (
    <AbsoluteFill style={{ pointerEvents: "none" }}>
      <Field at={shot.field} lid={lid} />
      <svg width={1920} height={1080} style={{ position: "absolute", left: 0, top: 0 }}>
        {cells.map((c, i) => <Fill key={i} c={c} />)}
      </svg>
      <Letters line={line} words={words} blue={blue} size={size} />
      <svg width={1920} height={1080} style={{ position: "absolute", left: 0, top: 0 }}>
        {cells.map((c, i) => <Edges key={i} c={c} />)}
        {corner && corner.show > 0.01 && <rect x={corner.x - 9 * corner.show} y={corner.y - 9 * corner.show} width={18 * corner.show} height={18 * corner.show} rx={3.5} fill="#FFFFFF" stroke={ACCENT_INK} strokeWidth={3.5} />}
        {grip && grip.show > 0.01 && (
          <g transform={`translate(${grip.x} ${grip.y}) scale(${grip.show * (1 + 0.22 * grip.held)})`}>
            <rect x={-9} y={-25} width={18} height={50} rx={9} fill="#FFFFFF" stroke={ACCENT_INK} strokeWidth={3} />
            <rect x={-2.2} y={-10} width={4.4} height={20} rx={2.2} fill={ACCENT_INK} />
          </g>
        )}
      </svg>
      {pointer && pointer.opacity > 0.001 && <Pointer x={pointer.x} y={pointer.y} pressed={pointer.pressed} opacity={pointer.opacity} size={1.7} />}
    </AbsoluteFill>
  );
};

/** The headline on the grid at film time t, if there is one. `home`: the MacBook's outline once it is back (the last one becomes it). */
export const GridTitles: React.FC<{ t: number; view: View; home: { l: number; r: number; t: number } }> = ({ t, view, home }) => {
  const all = React.useContext(MetricsContext);
  const of = (l: Line) => all[keyOf(l)];
  if (!of(STACK_LINE)) return null;
  const lid = lidOf(view).t;
  const stack = stackShot(t, of(STACK_LINE)), swap = switchShot(t, of(SWITCH_LINE)), move = resizeShot(t, of(MOVE_LINE), home);
  return (
    <>
      {stack && <Drawn line={STACK_LINE} shot={stack} size={84} lid={lid} />}
      {swap && <Drawn line={SWITCH_LINE} shot={swap} size={84} lid={lid} />}
      {move && <Drawn line={MOVE_LINE} shot={move} size={BIG} lid={lid} />}
    </>
  );
};
