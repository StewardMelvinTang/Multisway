import React, { useLayoutEffect, useRef, useState } from "react";

// The bottom captions' glass, a little transparent. What lies behind is blurred and shines through; along the rim it is bent as a thick,
// rounded edge bends it; and the edge catches the light at its upper left and lower right.
//
// The bend is a displacement map made for the plate's own size: neutral inside, and over the last `BEVEL` px towards the
// rim it looks further and further inwards along the edge's normal, as steeply as a round edge does. The words stay
// readable over anything: what shines through is lifted (`LIFT`: black comes out as a mid grey) before the plate's own tint.
//
// It fades plate and rim each for itself, never round the whole: inside a faded parent the browser gives a backdrop filter nothing to
// look at, and the glass would be a plain sheet until the fade was over.

const BEVEL = 20;
/** How far inwards the rim looks (px). */
const REACH = 34;
const LIFT = 0.52;
const cache = new Map<string, string>();

/** The displacement map of a plate w x h with fully round ends (R: to the right, G: down, 128: straight through). */
function bend(w: number, h: number): string {
  const key = `${w}x${h}`;
  const known = cache.get(key);
  if (known) return known;
  const c = document.createElement("canvas");
  c.width = w;
  c.height = h;
  const g = c.getContext("2d")!;
  const im = g.createImageData(w, h);
  const r = h / 2;
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      // The nearest point of the plate's middle line, and the way out from it.
      const mx = Math.min(w - r, Math.max(r, x + 0.5)), dx = x + 0.5 - mx, dy = y + 0.5 - r;
      const d = Math.hypot(dx, dy) || 1e-6;
      const u = Math.min(1, Math.max(0, (r - d) / BEVEL)); // 0 at the rim, 1 where the plate is flat
      const steep = 1 - Math.sqrt(1 - (1 - u) ** 2); // the slope's effect on a round edge
      const k = (y * w + x) * 4;
      im.data[k] = Math.round(128 - (dx / d) * steep * 127);
      im.data[k + 1] = Math.round(128 - (dy / d) * steep * 127);
      im.data[k + 2] = 128;
      im.data[k + 3] = 255;
    }
  }
  g.putImageData(im, 0, 0);
  const url = c.toDataURL();
  cache.set(key, url);
  return url;
}

/** A plate of glass with fully round ends round its children. `show`: 0 to 1. The words come a moment after the glass and go a moment before it, so neither do they stand alone on a dark picture nor is there an empty plate. */
export const Glass: React.FC<{ id: string; height: number; padding: string; gap: number; show: number; children: React.ReactNode }> = ({ id, height, padding, gap, show, children }) => {
  const box = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(0);
  useLayoutEffect(() => {
    if (box.current) setWidth(Math.round(box.current.offsetWidth));
  }, [children]);
  const r = height / 2;
  return (
    <div ref={box} style={{ position: "relative", display: "flex", alignItems: "center", gap, height, padding, borderRadius: r }}>
      {width > 0 && (
        <svg width={0} height={0} style={{ position: "absolute" }}>
          <filter id={id} x={0} y={0} width={width} height={height} filterUnits="userSpaceOnUse" primitiveUnits="userSpaceOnUse" colorInterpolationFilters="sRGB">
            <feImage href={bend(width, height)} x={0} y={0} width={width} height={height} preserveAspectRatio="none" result="map" />
            <feGaussianBlur in="SourceGraphic" stdDeviation={6.5} result="soft" />
            <feDisplacementMap in="soft" in2="map" scale={REACH * 2} xChannelSelector="R" yChannelSelector="G" result="bent" />
            <feColorMatrix in="bent" type="saturate" values="2.1" result="rich" />
            <feComponentTransfer in="rich">
              <feFuncR type="linear" slope={1 - LIFT} intercept={LIFT} />
              <feFuncG type="linear" slope={1 - LIFT} intercept={LIFT} />
              <feFuncB type="linear" slope={1 - LIFT} intercept={LIFT} />
            </feComponentTransfer>
          </filter>
        </svg>
      )}
      <div
        style={{
          position: "absolute",
          inset: 0,
          borderRadius: r,
          opacity: show,
          backdropFilter: width > 0 ? `url(#${id})` : undefined,
          // (A dense sheet, with little light in its edge.)
          background: "linear-gradient(180deg, rgba(255,255,255,0.62), rgba(246,249,255,0.53))",
          // Outside, a hair of shade that sets it off from a white window; inside, the light in the thickness of the edge.
          boxShadow: "0 0 0 0.75px rgba(24,36,60,0.13), inset 0 0 9px rgba(255,255,255,0.55), inset 0 -2px 3px rgba(70,92,128,0.09)",
        }}
      />
      {/* The edge itself: bright where the light comes from (upper left), and where it leaves (lower right). */}
      <div
        style={{
          position: "absolute",
          inset: 0,
          borderRadius: r,
          opacity: show,
          padding: 1.75,
          background: "linear-gradient(115deg, rgba(255,255,255,0.9) 4%, rgba(255,255,255,0.42) 30%, rgba(255,255,255,0.3) 62%, rgba(255,255,255,0.8) 97%)",
          maskImage: "linear-gradient(#000, #000), linear-gradient(#000, #000)",
          maskClip: "content-box, border-box",
          maskComposite: "exclude",
        }}
      />
      <div style={{ position: "relative", display: "flex", alignItems: "center", gap, opacity: Math.min(1, Math.max(0, (show - 0.1) / 0.6)) }}>{children}</div>
    </div>
  );
};
