// A plane's rectangle drawn onto four points of a photograph: the projective transform (homography)
// that takes the rectangle's corners (0,0) (w,0) (w,h) (0,h) to the quad's four points (TL, TR, BR,
// BL), as a CSS matrix3d for an element of size w x h with `transform-origin: 0 0`. Pure module.
//
// The homography H maps (x, y, 1) to (X, Y, W), the point (X/W, Y/W). It is solved for the unit square
// (Heckbert's closed form: square to quad), then pre-scaled by (1/w, 1/h). CSS's matrix3d is
// column-major 4x4 acting on (x, y, z, 1): the 3x3 H goes into its x, y and w rows and columns, and z
// passes through.

export type Pt = [number, number];
export type Quad = [Pt, Pt, Pt, Pt];
/** Row-major 3x3. */
export type Mat3 = [number, number, number, number, number, number, number, number, number];

/** The homography taking the unit square (0,0) (1,0) (1,1) (0,1) to the quad. */
export function squareToQuad(q: Quad): Mat3 {
  const [[x0, y0], [x1, y1], [x2, y2], [x3, y3]] = q;
  const sx = x0 - x1 + x2 - x3;
  const sy = y0 - y1 + y2 - y3;
  if (Math.abs(sx) < 1e-12 && Math.abs(sy) < 1e-12) {
    // An affine quad (a parallelogram).
    return [x1 - x0, x3 - x0, x0, y1 - y0, y3 - y0, y0, 0, 0, 1];
  }
  const dx1 = x1 - x2, dx2 = x3 - x2, dy1 = y1 - y2, dy2 = y3 - y2;
  const den = dx1 * dy2 - dx2 * dy1;
  const g = (sx * dy2 - dx2 * sy) / den;
  const h = (dx1 * sy - sx * dy1) / den;
  return [x1 - x0 + g * x1, x3 - x0 + h * x3, x0, y1 - y0 + g * y1, y3 - y0 + h * y3, y0, g, h, 1];
}

/** The homography taking the rectangle 0..w x 0..h to the quad. */
export function rectToQuad(w: number, h: number, q: Quad): Mat3 {
  const m = squareToQuad(q);
  return [m[0] / w, m[1] / h, m[2], m[3] / w, m[4] / h, m[5], m[6] / w, m[7] / h, m[8]];
}

/** Applies a homography to a point. */
export function apply(m: Mat3, x: number, y: number): Pt {
  const W = m[6] * x + m[7] * y + m[8];
  return [(m[0] * x + m[1] * y + m[2]) / W, (m[3] * x + m[4] * y + m[5]) / W];
}

/** CSS `matrix3d(...)` for the homography (element at the origin, `transform-origin: 0 0`). */
export function matrix3d(m: Mat3): string {
  // Normalise so the last entry is 1 (it is, from rectToQuad); column-major.
  const k = 1 / m[8];
  const [a, b, c, d, e, f, g, h] = m.map((v) => v * k);
  const cols = [a, d, 0, g, b, e, 0, h, 0, 0, 1, 0, c, f, 0, 1];
  return `matrix3d(${cols.map((v) => (Math.abs(v) < 1e-15 ? "0" : v.toPrecision(12))).join(",")})`;
}

/** Applies a CSS matrix3d (column-major) to (x, y, 0, 1), as the browser does, for checking. */
export function applyCss(css: string, x: number, y: number): Pt {
  const v = css.slice(9, -1).split(",").map(Number);
  const X = v[0] * x + v[4] * y + v[12];
  const Y = v[1] * x + v[5] * y + v[13];
  const W = v[3] * x + v[7] * y + v[15];
  return [X / W, Y / W];
}

/** The inverse of a 3x3 (row-major). */
export function invert(m: Mat3): Mat3 {
  const [a, b, c, d, e, f, g, h, i] = m;
  const A = e * i - f * h, B = -(d * i - f * g), C = d * h - e * g;
  const det = a * A + b * B + c * C;
  return [A / det, -(b * i - c * h) / det, (b * f - c * e) / det, B / det, (a * i - c * g) / det, -(a * f - c * d) / det, C / det, -(a * h - b * g) / det, (a * e - b * d) / det];
}

/** The product a * b (apply b first). */
export function multiply(a: Mat3, b: Mat3): Mat3 {
  const out = new Array(9).fill(0) as Mat3;
  for (let r = 0; r < 3; r++) for (let c = 0; c < 3; c++) for (let k = 0; k < 3; k++) out[r * 3 + c] += a[r * 3 + k] * b[k * 3 + c];
  return out;
}

/** The homography taking quad `from` to quad `to` (corners in the same order). */
export const quadToQuad = (from: Quad, to: Quad): Mat3 => multiply(squareToQuad(to), invert(squareToQuad(from)));

/** Element-wise blend of two homographies, each normalised so its last entry is 1. */
export function mixMat(a: Mat3, b: Mat3, p: number): Mat3 {
  return a.map((v, i) => (v / a[8]) * (1 - p) + (b[i] / b[8]) * p) as Mat3;
}
