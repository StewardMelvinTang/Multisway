import React from "react";
import { AbsoluteFill, Img, staticFile } from "remotion";
import { clamp, lerp } from "../lib/motion";
import { apply, matrix3d, mixMat, multiply, quadToQuad, rectToQuad, type Mat3, type Pt, type Quad } from "./homography";
import { PlateBloom } from "./bloom";
import { project } from "./blur";
import { H, W, type View } from "./Stage3D";
import { MACBOOK_DESK } from "./worlds";

// The two rendered camera moves of the film (public/studio/open8: the opening's push-in; public/studio/room9:
// from the MacBook's screen out to both displays and on to the end card), drawn with live interfaces.
//
// A move is a list of photographs ("steps") taken along one camera path with a normal lens, each opaque
// (devices, desk, background) with the lit screens cut out, the screens' corners measured on its pixel
// grid. The path is uniform in the step number, so the film does all the easing: a chapter turns its
// time into a fractional step `f` and draws <PlateMove f>. Between two steps:
// - each interface is drawn ONCE, under the photographs, exactly on the corners interpolated between the
//   steps (not stretched to reach under the bezel: that put it 1 px off the stage's at a hand-over; what
//   shows through a cut-out's soft edge is black, as on the stage);
// - each photograph is moved onto the picture at `f` plane by plane: the part round each screen by the map
//   of that screen's corners, the part below the MacBook's hinge line by the map of its deck's corners
//   (`regionsOf`). One map for the whole photograph, fitted on the screens, left the keyboard up to 7 px
//   apart in the two photographs, so its letters doubled and pulsed while the camera moved;
// - the two photographs are mixed over the interfaces by exact weights (added, so their soft edges, and the
//   soft cuts between the regions, never double up).
// A move may go past its last step: the last photograph then follows the path's own last direction.
//
// Coordinates: "grid" is the steps' pixel grid (move.json `px`), `over` times the film frame about the same
// centre; "film" is the 1920 x 1080 frame. A `placement` is a homography grid -> film.

type GlareFile = { screen: string; file: string; rect_px: Rect };
type MoveStep = {
  file: string;
  quads: Record<string, number[][]>;
  glare: GlareFile[];
  /** The MacBook's deck: back-left, back-right, front-right, front-left. */
  deck?: number[][];
  /** Two points (left, right) of the line where the lid's plane meets the deck's: there both planes' maps agree. */
  hinge?: number[][];
};
export type MoveJson = { px: { w: number; h: number }; over: number; steps: MoveStep[] };
export type Move = {
  dir: string;
  px: { w: number; h: number };
  steps: MoveStep[];
  last: number;
  /** Where the grid lies in the film's frame: film px per grid px, and the placement itself. */
  k: number;
  rest: Mat3;
};

export function moveOf(dir: string, json: unknown): Move {
  const m = json as MoveJson;
  const k = (W * m.over) / m.px.w;
  return { dir, px: m.px, steps: m.steps, last: m.steps.length - 1, k, rest: [k, 0, (-(m.over - 1) / 2) * W, 0, k, (-(m.over - 1) / 2) * H, 0, 0, 1] };
}

/** The two steps either side of f and how far f is between them (above 1 past the last step). */
function between(move: Move, f: number) {
  const lo = Math.min(move.last - 1, Math.max(0, Math.floor(f)));
  return { lo, hi: lo + 1, w: f - lo };
}

/** Points of a step (grid px) at fractional step f, on the line between the two steps'. */
function cornersAt(move: Move, f: number, of: (s: MoveStep) => number[][]): Pt[] {
  const { lo, hi, w } = between(move, f);
  const a = of(move.steps[lo]);
  const b = of(move.steps[hi]);
  return a.map((p, k) => [lerp(p[0], b[k][0], w), lerp(p[1], b[k][1], w)]);
}

/** A screen's corners (grid px) at fractional step f. */
export const quadAt = (move: Move, id: string, f: number): Quad => cornersAt(move, f, (s) => s.quads[id]) as Quad;

const through = (m: Mat3, q: Quad): Quad => q.map(([x, y]) => apply(m, x, y)) as Quad;
/** A screen's corners in the film's frame. */
export const filmQuad = (move: Move, id: string, f: number, placement: Mat3 = move.rest): Quad => through(placement, quadAt(move, id, f));

/**
 * Where step i's photograph goes at fractional step f: the affine map (least squares over the screens'
 * corners) from step i's corners to the corners at f, so the devices travel continuously between steps.
 */
function stepFit(move: Move, i: number, f: number): Mat3 {
  const src: number[][] = [];
  const dst: number[][] = [];
  for (const [id, quad] of Object.entries(move.steps[i].quads)) {
    const to = quadAt(move, id, f);
    quad.forEach((p, k) => {
      src.push(p);
      dst.push(to[k]);
    });
  }
  // Normal equations for x' = a x + b y + c (and y' likewise), centred for conditioning.
  const n = src.length;
  const mean = (l: number[][], c: number) => l.reduce((s, p) => s + p[c], 0) / n;
  const mx = mean(src, 0), my = mean(src, 1), tx = mean(dst, 0), ty = mean(dst, 1);
  let sxx = 0, sxy = 0, syy = 0, xu = 0, yu = 0, xv = 0, yv = 0;
  src.forEach(([x0, y0], k) => {
    const x = x0 - mx, y = y0 - my, u = dst[k][0] - tx, v = dst[k][1] - ty;
    sxx += x * x; sxy += x * y; syy += y * y;
    xu += x * u; yu += y * u; xv += x * v; yv += y * v;
  });
  const det = sxx * syy - sxy * sxy;
  const a = (xu * syy - yu * sxy) / det, b = (yu * sxx - xu * sxy) / det;
  const d = (xv * syy - yv * sxy) / det, e = (yv * sxx - xv * sxy) / det;
  return [a, b, tx - a * mx - b * my, d, e, ty - d * mx - e * my, 0, 0, 1];
}

// ---------------------------------------------------------------- registration with the stage

/** The stage's MacBook screen in the film's frame under a camera view (Stage3D's camera, blur.tsx `project`). */
export const stageQuad = (view: View): Quad =>
  ([[0, 0], [MACBOOK_DESK.w, 0], [MACBOOK_DESK.w, MACBOOK_DESK.h], [0, MACBOOK_DESK.h]] as const).map(([x, y]) => {
    const p = project(view, x, y);
    return [p.x, p.y];
  }) as Quad;

/**
 * The placement that brings the MacBook's screen, as it is at step f, `weight` of the way from its own
 * place onto the stage's screen under `view` (1: exactly onto it, 0: the move as it was shot).
 */
export function onStage(move: Move, f: number, view: View, weight: number): Mat3 {
  if (weight <= 0) return move.rest;
  const map = quadToQuad(filmQuad(move, "macbook", f), stageQuad(view));
  return multiply(mixMat([1, 0, 0, 0, 1, 0, 0, 0, 1], map, weight), move.rest);
}

/** The fastest point of the screens inside the frame at time t (px per T), for the motion blur's sample count. */
export function moveSpeed(move: Move, at: (t: number) => { f: number; placement: Mat3 }, t: number): number {
  const h = 0.25;
  const a = at(t - h), b = at(t + h);
  let worst = 0;
  for (const id of Object.keys(move.steps[0].quads)) {
    const p = rectToQuad(2, 2, filmQuad(move, id, a.f, a.placement));
    const q = rectToQuad(2, 2, filmQuad(move, id, b.f, b.placement));
    for (const u of [0, 1, 2]) for (const v of [0, 1, 2]) {
      const [x0, y0] = apply(p, u, v), [x1, y1] = apply(q, u, v);
      if (Math.max(x0, x1) < 0 || Math.min(x0, x1) > W || Math.max(y0, y1) < 0 || Math.min(y0, y1) > H) continue;
      worst = Math.max(worst, Math.hypot(x1 - x0, y1 - y0) / (2 * h));
    }
  }
  return worst;
}

// ---------------------------------------------------------------- drawing

type Rect = { x: number; y: number; w: number; h: number };
const boxOf = (r: Rect, k: number) => ({ w: Math.max(1, Math.round(r.w * k)), h: Math.max(1, Math.round(r.h * k)) });
/**
 * An image that covers the grid rect `r` under the placement `m`: laid out at about its size in the film,
 * in whole pixels (the browser snaps an image's box to them), the rest of the way by the transform.
 */
function placed(m: Mat3, r: Rect, k: number): React.CSSProperties {
  const { w, h } = boxOf(r, k);
  return { position: "absolute", left: 0, top: 0, width: w, height: h, maxWidth: "none", transformOrigin: "0 0", transform: matrix3d(multiply(m, [r.w / w, 0, r.x, 0, r.h / h, r.y, 0, 0, 1])) };
}

/**
 * A mask over the film's frame that keeps one side of the line through a and b, over a ramp `soft` px wide, the line
 * moved `out` px towards "above" first. "Below" is on the right hand going from a to b (a left of b: below; a above b:
 * the left). Its two sides add up to 1.
 */
function side(a: number[], b: number[], soft: number, keep: "above" | "below", out = 0): string {
  const len = Math.hypot(b[0] - a[0], b[1] - a[1]);
  const n = [-(b[1] - a[1]) / len, (b[0] - a[0]) / len]; // towards "below"
  const span = Math.abs(W * n[0]) + Math.abs(H * n[1]);
  const at = (a[0] - W / 2) * n[0] + (a[1] - H / 2) * n[1] + span / 2 - out;
  const [from, to] = keep === "below" ? ["transparent", "#000"] : ["#000", "transparent"];
  return `linear-gradient(${Math.atan2(n[0], -n[1])}rad, ${from} ${(at - soft / 2).toFixed(3)}px, ${to} ${(at + soft / 2).toFixed(3)}px)`;
}

/** How far p lies "above" the line through a and b (see `side`). */
const beyond = (a: number[], b: number[], p: number[]) => ((p[0] - a[0]) * (b[1] - a[1]) - (p[1] - a[1]) * (b[0] - a[0])) / Math.hypot(b[0] - a[0], b[1] - a[1]);

/** A band "above" the line through a and b: what `side(.., outer, "below", to)` keeps and `side(.., inner, "below", from)` does not. */
function band(a: number[], b: number[], inner: number, from: number, outer: number, to: number): string {
  const len = Math.hypot(b[0] - a[0], b[1] - a[1]);
  const n = [-(b[1] - a[1]) / len, (b[0] - a[0]) / len];
  const at = (a[0] - W / 2) * n[0] + (a[1] - H / 2) * n[1] + (Math.abs(W * n[0]) + Math.abs(H * n[1])) / 2;
  const px = (x: number) => `${x.toFixed(3)}px`;
  return `linear-gradient(${Math.atan2(n[0], -n[1])}rad, transparent ${px(at - to - outer / 2)}, #000 ${px(at - to + outer / 2)}, #000 ${px(at - from - inner / 2)}, transparent ${px(at - from + inner / 2)})`;
}

/** What lies outside the circle of radius r round c, in the part of the frame to the right of c and above it (and nothing elsewhere). */
const nook = (c: number[], r: number, soft: number): Mask => ({
  image: `radial-gradient(circle at 0 ${c[1].toFixed(3)}px, transparent ${(r - soft / 2).toFixed(3)}px, #000 ${(r + soft / 2).toFixed(3)}px)`,
  at: `${c[0].toFixed(3)}px 0`,
  size: `${W}px ${c[1].toFixed(3)}px`,
});

/**
 * The cuts (film px): the softness of the one along the hinge; of the one round the MacBook's lid, and how far outside
 * its upper and its right edge that one runs; and the softness of the collar's outer edge (see `regionsOf`).
 */
const CUT = { hinge: 4, lid: 2, top: 0.25, right: 1.25, collar: 4 };
/** The MacBook's lit screen, the lid's outline round it and that one's corners (mm), as measured in the photographs (its right side comes in by up to 0.6 as the camera moves to the left). */
const LID = { w: 302.4, h: 198.6, side: 3.95, top: 4.85, corner: 10 };
/** The lid down to its foot, for the light that lies on it (bloom.tsx): its outline under the map `m` from the lit screen's mm to the film's frame, laid out at 4 px a mm. */
const LID_BOX = (m: Mat3) => {
  const k = 4, w = LID.w + 2 * LID.side, h = LID.h + LID.top + 6;
  const quad = [[-LID.side, -LID.top], [LID.w + LID.side, -LID.top], [LID.w + LID.side, LID.h + 6], [-LID.side, LID.h + 6]].map(([x, y]) => apply(m, x, y)) as Quad;
  return { quad, w: w * k, h: h * k, corner: LID.corner * k, x: LID.side * k, y: LID.top * k, scale: (LID.w * k) / MACBOOK_DESK.w };
};
/** A mask over the film's frame, or over a part of it (`at` and `size`; nothing outside that part). */
type Mask = string | { image: string; at: string; size: string };
/**
 * A part of the picture that is moved as one plane: that plane's corners in a step, and its share of the frame: the
 * masks' product, or put together with `how` (the CSS mask composites). `only`: it is drawn from this step's
 * photograph alone.
 */
type Region = { corners?: (s: MoveStep) => number[][]; mask: Mask[]; how?: string[]; only?: number };
const ALL = "linear-gradient(#000, #000)";
function maskOf({ mask, how }: Region): React.CSSProperties {
  if (!mask.length) return {};
  const part = mask.some((m) => typeof m !== "string");
  return {
    maskImage: mask.map((m) => (typeof m === "string" ? m : m.image)).join(", "),
    maskComposite: how ? how.join(", ") : mask.length > 1 ? "intersect" : undefined,
    ...(part ? { maskPosition: mask.map((m) => (typeof m === "string" ? "0 0" : m.at)).join(", "), maskSize: mask.map((m) => (typeof m === "string" ? "auto" : m.size)).join(", "), maskRepeat: "no-repeat" } : {}),
  };
}

/**
 * The picture's regions at fractional step f, one a plane, with soft masks that add up to 1 everywhere. Above the
 * hinge line the MacBook's lid, which stands in front of the monitor, cut out just outside its upper and right
 * edges, and the monitor's plane for all the rest; below the line the MacBook's deck. A plane that
 * is out of the frame is left out. The masks lie on the film's frame, not on the photographs: cut in their own
 * coordinates the two sides of a cut landed 0.02 px apart far from the laptop, a faint line across the desk.
 *
 * While the monitor comes in, a photograph lined up on it has its lid up to 18 px out of place: in the later of the two
 * the lid's right edge showed beside the real one. In a collar beside that edge, as wide as that, and outside the lid's
 * round corner only the photograph whose lid lies behind the real one is drawn.
 */
function regionsOf(move: Move, f: number, placement: Mat3): Region[] {
  const first = move.steps[0];
  if (!first.deck || !first.hinge) return [{ mask: [] }];
  const [p, q] = cornersAt(move, f, (s) => s.hinge as number[][]).map(([x, y]) => apply(placement, x, y));
  const slope = (q[1] - p[1]) / (q[0] - p[0]);
  const deckShows = Math.min(p[1] - p[0] * slope, p[1] + (W - p[0]) * slope) < H + CUT.hinge;
  const above: Mask[] = deckShows ? [side(p, q, CUT.hinge, "above")] : [];
  const and = (n: number) => Array<string>(n).fill("intersect");
  const regions: Region[] = [];
  if (first.quads.studio) {
    const outline = (m: Mat3) => [[-LID.side, -LID.top], [LID.w + LID.side, -LID.top], [LID.w + LID.side, LID.h]].map(([x, y]) => apply(m, x, y));
    const [tl, tr, br] = outline(rectToQuad(LID.w, LID.h, filmQuad(move, "macbook", f, placement)));
    const studio = (s: MoveStep) => s.quads.studio, macbook = (s: MoveStep) => s.quads.macbook;
    const { lo, hi } = between(move, f);
    const [a, b] = [lo, hi].map((i) => {
      const on = multiply(placement, quadToQuad(studio(move.steps[i]) as Quad, quadAt(move, "studio", f)));
      const [, u, v] = outline(multiply(on, rectToQuad(LID.w, LID.h, macbook(move.steps[i]) as Quad)));
      return { i, slip: Math.max(beyond(tr, br, u), beyond(tr, br, v)) };
    });
    const slip = Math.max(a.slip, b.slip);
    const collar = slip > 0.4 ? CUT.right + slip + 1 + CUT.collar / 2 : 0;
    const top = side(tl, tr, CUT.lid, "below", CUT.top), right = side(tr, br, CUT.lid, "below", CUT.right);
    if (collar) {
      const only = a.slip <= b.slip ? lo : hi;
      const r = (LID.corner * Math.hypot(br[0] - tr[0], br[1] - tr[1])) / (LID.h + LID.top);
      const corner = nook([tr[0] - r, tr[1] + r], r + CUT.right, CUT.lid);
      regions.push({ corners: macbook, mask: [...above, top, right, ALL, corner], how: [...and(above.length + 2), "exclude", "add"] });
      regions.push({ corners: studio, mask: [...above, top, right, corner], only });
      regions.push({ corners: studio, mask: [...above, top, band(tr, br, CUT.lid, CUT.right, CUT.collar, collar)], only });
    } else regions.push({ corners: macbook, mask: [...above, top, right] });
    // Everything else: 1 - top x right (or the collar's outer edge).
    regions.push({ corners: studio, mask: [...above, ALL, top, collar ? side(tr, br, CUT.collar, "below", collar) : right], how: [...and(above.length), "exclude", "intersect", "add"] });
  } else regions.push({ corners: (s) => s.quads.macbook, mask: above });
  if (deckShows) regions.push({ corners: (s) => s.deck as number[][], mask: [side(p, q, CUT.hinge, "below")] });
  return regions;
}

/**
 * One screen's live interface, laid out at its size in its own points (`desk`). The screens are drawn in the order they
 * are given: the one that stands in front comes last.
 *
 * `soften`: a low-pass (a blur, in those points) for a screen shown much smaller than its layout. The
 * browser rasterises a layer under a perspective transform at its full layout size and shrinks it without
 * filtering: a 1440 pt interface shown 400 px wide came out with dashed hairlines and broken letters.
 * About 0.4 x sqrt(1 / scale^2 - 1) matches a 4x supersampled frame. The renderer rounds a small blur to a
 * whole box width (none below 0.8, then steps at 1.33, 1.86, 2.39), so it must not follow the camera: a
 * shot gives each rest one value from the middle of a step, and changes it only while the picture moves
 * fast. The text itself is rasterised once, at one size, for the whole shot.
 */
export type PlateScreen = { desk: { w: number; h: number }; soften?: number; node: React.ReactNode };

/**
 * The interface's transform, never without a trace of perspective (1e-8 a point: 0.01 px across a screen).
 * Square to the screen, as in the whole opening, the homography is a plain scale, and the browser then
 * rasterises the interface afresh at every frame's size, its lines of text snapped to whole pixels: they
 * trembled by up to 0.2 px a frame while the camera crept. With perspective it keeps one raster.
 */
const steady = (m: Mat3): Mat3 => (Math.abs(m[6] / m[8]) > 1e-8 ? m : [m[0], m[1], m[2], m[3], m[4], m[5], 1e-8 * m[8], m[7], m[8]]);

/** Pixels a point: the interfaces are rasterised at this many, so in 4K the low-pass, which is there for the shrinking of those pixels, is half as wide. */
const DENSITY = typeof window === "undefined" ? 1 : Math.max(1, window.devicePixelRatio);
/** The black margin round an interface (its points). */
const MARGIN = 6;

/** Below this many steps an output frame the two neighbouring steps are mixed; above it each sample draws the nearest. */
const MIX_BELOW = 2;
/** The parts a photograph that is enough by itself is drawn in (see `layersOf`). */
const PARTS = [0.58, 0.42];
/**
 * The two layers of the picture and their weights, always two: added in 8 bits, two part layers come out about a
 * level darker than one whole one, so where a shot went from one way to the other the whole backdrop stepped in
 * a single frame (a five-frame blink in the opening, a step on the quiet end card). A photograph that is
 * enough by itself is drawn as two parts (split where the rounding comes out as it does on average in a mix),
 * and a mix never leaves one layer out.
 */
function layersOf(move: Move, f: number, speed: number): { i: number; a: number }[] {
  const { lo, hi, w } = between(move, f);
  if (w >= 1 || speed >= MIX_BELOW) return PARTS.map((a) => ({ i: w < 0.5 ? lo : hi, a }));
  const u = clamp(w, 0.02, 0.98);
  return [{ i: lo, a: 1 - u }, { i: hi, a: u }];
}

export const PlateMove: React.FC<{
  move: Move;
  f: number;
  /** Steps per output frame at this time. */
  speed: number;
  placement?: Mat3;
  screens: Record<string, PlateScreen>;
  /** The whole picture's opacity (a hand-over to or from the stage). */
  opacity?: number;
}> = ({ move, f, speed, placement = move.rest, screens, opacity = 1 }) => {
  const { k } = move;
  // Keyed by file, so a photograph keeps its element as it goes from the later layer to the earlier.
  const drawn = (layers: { i: number; a: number }[]) => layers.map(({ i, a }, n, all) => ({ i, a, step: move.steps[i], key: n > 0 && all[0].i === i ? "again-" : "" }));
  const plates = drawn(layersOf(move, f, speed));
  const regions = regionsOf(move, f, placement);
  /** Where step i's photograph goes for a region: by that plane's own corners. */
  const mapOf = (i: number, corners: Region["corners"]) =>
    multiply(placement, corners ? quadToQuad(corners(move.steps[i]) as Quad, cornersAt(move, f, corners) as Quad) : stepFit(move, i, f));
  return (
    <AbsoluteFill style={{ background: "#000", overflow: "hidden", isolation: "isolate", opacity: opacity < 1 ? opacity : undefined }}>
      {Object.entries(screens).map(([id, s]) => {
        // A black margin round it, under the bezel, so its edge is drawn inside the layer (smooth) and
        // the layer's own edge (stepped) is never seen.
        const at = multiply(rectToQuad(s.desk.w, s.desk.h, filmQuad(move, id, f, placement)), [1, 0, -MARGIN, 0, 1, -MARGIN, 0, 0, 1]);
        return (
          <div key={id} style={{ position: "absolute", left: 0, top: 0, width: s.desk.w + 2 * MARGIN, height: s.desk.h + 2 * MARGIN, background: "#000", transformOrigin: "0 0", transform: matrix3d(steady(at)), filter: s.soften ? `blur(${s.soften / DENSITY}px)` : undefined }}>
            <div style={{ position: "absolute", left: MARGIN, top: MARGIN, width: s.desk.w, height: s.desk.h, overflow: "hidden" }}>{s.node}</div>
          </div>
        );
      })}
      {/* The photographs, region by region, mixed by weight: added, premultiplied, so the cut-outs' and the regions' soft edges mix exactly too. */}
      <AbsoluteFill style={{ isolation: "isolate" }}>
        {regions.map((region, r) => (
          <AbsoluteFill
            key={r}
            style={{
              isolation: "isolate",
              mixBlendMode: r > 0 ? "plus-lighter" : undefined,
              ...maskOf(region),
            }}
          >
            {(region.only === undefined ? plates : drawn(PARTS.map((a) => ({ i: region.only as number, a })))).map(({ i, step, a, key }, n) => (
              <Img
                key={key + step.file}
                src={staticFile(`${move.dir}/${step.file}`)}
                style={{ ...placed(mapOf(i, region.corners), { x: 0, y: 0, ...move.px }, k), opacity: a, mixBlendMode: n > 0 ? "plus-lighter" : undefined }}
              />
            ))}
          </AbsoluteFill>
        ))}
      </AbsoluteFill>
      {/* The glass's reflections, over the screens only. */}
      {plates.flatMap(({ i, step, a, key }) =>
        step.glare.map((g) => {
          const r = g.rect_px;
          const at = multiply(placement, quadToQuad(step.quads[g.screen] as Quad, quadAt(move, g.screen, f)));
          const poly = step.quads[g.screen].map(([x, y]) => `${(((x - r.x) / r.w) * 100).toFixed(4)}% ${(((y - r.y) / r.h) * 100).toFixed(4)}%`).join(", ");
          return (
            <Img
              key={key + g.file}
              src={staticFile(`${move.dir}/${g.file}`)}
              style={{ ...placed(at, r, k), opacity: a, mixBlendMode: "screen", clipPath: `polygon(${poly})` }}
            />
          );
        }),
      )}
      {/* The screens' light on their borders and the room, as the lens spreads it (bloom.tsx). */}
      <PlateBloom macbook={filmQuad(move, "macbook", f, placement)} studio={move.steps[0].quads.studio && filmQuad(move, "studio", f, placement)} lid={LID_BOX(rectToQuad(LID.w, LID.h, filmQuad(move, "macbook", f, placement)))} />
    </AbsoluteFill>
  );
};
