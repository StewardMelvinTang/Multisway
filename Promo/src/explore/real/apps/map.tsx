import React from "react";
import type { AppProps } from "../RealWindow";
import { CAPSULE, Glass, glass, GlassDivider, Glyph, SearchField, Sidebar, TrafficLights, TOOLBAR, ToolbarGround, UnderToolbar, usePal, GlassButton } from "../mac";
import { useSnap } from "../look";

// A maps app showing walking directions from the office to a café by the harbour: a vector city
// drawn in SVG at a fixed scale (a bigger window shows more of the city, as a real map does), the
// route with its two pins, and the directions in a floating glass panel. The map fills the window and runs
// under everything: panel, search, buttons. The city is laid out once from
// fixed numbers, so it is the same in every frame. Streets, districts and places are invented.

// ---------------------------------------------------------------- styles

type MapStyle = {
  land: string;
  building: string;
  /** Lines between buildings. */
  lot: string;
  park: string;
  water: string;
  minor: string;
  minorCase: string;
  major: string;
  majorCase: string;
  arterial: string;
  arterialCase: string;
  label: string;
  halo: string;
  district: string;
  waterLabel: string;
  parkLabel: string;
  route: string;
  routeCase: string;
};

const LIGHT: MapStyle = {
  land: "#F2EFE9",
  building: "#E8E4DC",
  lot: "#F2EFE9",
  park: "#CFE5C2",
  water: "#A9D3EF",
  minor: "#FFFFFF",
  minorCase: "#E2DDD3",
  major: "#FFFFFF",
  majorCase: "#D2CBBE",
  arterial: "#FBD88C",
  arterialCase: "#E3B862",
  label: "#57534C",
  halo: "#F2EFE9",
  district: "#8E877C",
  waterLabel: "#3F7FB3",
  parkLabel: "#4C8743",
  route: "#1E7CF2",
  routeCase: "#0B5BC4",
};

const DARK: MapStyle = {
  land: "#25272A",
  building: "#303337",
  lot: "#25272A",
  park: "#22352A",
  water: "#172A3E",
  minor: "#3A3D42",
  minorCase: "#2A2C30",
  major: "#4A4E55",
  majorCase: "#1C1D20",
  arterial: "#6A5A36",
  arterialCase: "#3A3121",
  label: "#ADB1B7",
  halo: "#25272A",
  district: "#80858C",
  waterLabel: "#6F9CC6",
  parkLabel: "#7EAA86",
  route: "#2F8CFF",
  routeCase: "#0E4F9E",
};

// ---------------------------------------------------------------- the city (world units = pixels)

const WORLD_W = 1800;
const WORLD_H = 1600;

const hash = (a: number, b: number) => {
  const s = Math.sin(a * 127.1 + b * 311.7) * 43758.5453;
  return s - Math.floor(s);
};

/** Street lines, outward from Kingsway (x 900) and Albion Street (y 700) with uneven spacing. */
function lines(origin: number, min: number, max: number, up: number[], down: number[]) {
  const out = [origin];
  for (let v = origin, i = 0; v < max; i++) out.push((v += up[i % up.length]));
  for (let v = origin, i = 0; v > min; i++) out.unshift((v -= down[i % down.length]));
  return out;
}
const XS = lines(900, 120, 1780, [62, 48, 74, 58, 80, 66, 54, 76, 70, 60, 84, 64], [70, 58, 76, 64, 82, 60, 72, 66, 78, 62, 74, 68]);
const YS = lines(700, 110, 1560, [58, 62, 66, 54, 72, 60, 64, 58, 70, 62, 56, 68], [62, 70, 56, 68, 60, 74, 58, 66, 64, 72]);
const snap = (arr: number[], v: number) => arr.reduce((a, b) => (Math.abs(b - v) < Math.abs(a - v) ? b : a));

/** The sea, to the south-east. */
const SEA: [number, number][] = [
  [1800, 620],
  [1560, 660],
  [1400, 720],
  [1280, 790],
  [1190, 880],
  [1140, 980],
  [1100, 1100],
  [1040, 1240],
  [900, 1400],
  [760, 1600],
  [1800, 1600],
];
const HARBOUR_ROAD: [number, number][] = [
  [1800, 588],
  [1552, 630],
  [1388, 693],
  [1262, 764],
  [1166, 858],
  [1112, 966],
  [1072, 1090],
  [1012, 1228],
  [868, 1386],
  [736, 1600],
];
const CANAL: [number, number][] = [
  [200, 1094],
  [520, 1068],
  [760, 1112],
  [980, 1082],
  [1130, 1060],
];
const PIERS: [number, number, number, number][] = [
  [1300, 784, 1384, 852],
  [1222, 870, 1302, 930],
];

type Rect = { x0: number; y0: number; x1: number; y1: number };
const PARKS: (Rect & { name: string })[] = [
  { name: "Kings Park", x0: snap(XS, 560), x1: snap(XS, 800), y0: 820, y1: snap(YS, 1000) },
  { name: "Linden Green", x0: snap(XS, 1000), x1: snap(XS, 1080), y0: snap(YS, 560), y1: snap(YS, 640) },
  { name: "", x0: snap(XS, 380), x1: snap(XS, 450), y0: snap(YS, 380), y1: snap(YS, 500) },
];
const inside = (r: Rect, x: number, y: number) => x > r.x0 + 1 && x < r.x1 - 1 && y > r.y0 + 1 && y < r.y1 - 1;
const inPark = (x: number, y: number) => PARKS.some((p) => inside(p, x, y));

function inSea(x: number, y: number) {
  let c = false;
  for (let i = 0, j = SEA.length - 1; i < SEA.length; j = i++) {
    const [xi, yi] = SEA[i];
    const [xj, yj] = SEA[j];
    if (yi > y !== yj > y && x < ((xj - xi) * (y - yi)) / (yj - yi) + xi) c = !c;
  }
  return c;
}

const pts = (p: [number, number][]) => p.map(([x, y], i) => `${i ? "L" : "M"}${x} ${y}`).join("");

/** Minor streets segment by segment, leaving out those inside parks and a few others. */
const MINOR = (() => {
  let d = "";
  const keep = (x: number, y: number, a: number, b: number) => !inPark(x, y) && !inSea(x, y) && (hash(a, b) > 0.07 || y === 700 || x === 900);
  for (let i = 0; i < XS.length; i++)
    for (let j = 0; j + 1 < YS.length; j++) {
      const x = XS[i];
      if (keep(x, (YS[j] + YS[j + 1]) / 2, i, j + 50)) d += `M${x} ${YS[j]}V${YS[j + 1]}`;
    }
  for (let j = 0; j < YS.length; j++)
    for (let i = 0; i + 1 < XS.length; i++) {
      const y = YS[j];
      if (keep((XS[i] + XS[i + 1]) / 2, y, i + 90, j)) d += `M${XS[i]} ${y}H${XS[i + 1]}`;
    }
  return d;
})();

/**
 * Building footprints. Most blocks are a ring of terraced buildings round a courtyard, split into
 * lots by thin lines; a few are one large building, a few are open squares.
 */
const BUILDINGS = (() => {
  let ring = "";
  let lots = "";
  const f = (v: number) => v.toFixed(1);
  const rect = (x: number, y: number, w: number, h: number) => `M${f(x)} ${f(y)}h${f(w)}v${f(h)}h${f(-w)}z`;
  for (let i = 0; i + 1 < XS.length; i++)
    for (let j = 0; j + 1 < YS.length; j++) {
      const x0 = XS[i] + 6.5;
      const x1 = XS[i + 1] - 6.5;
      const y0 = YS[j] + 6.5;
      const y1 = YS[j + 1] - 6.5;
      const cx = (x0 + x1) / 2;
      const cy = (y0 + y1) / 2;
      if (inPark(cx, cy) || inSea(cx, cy) || inSea(x1, y1) || inSea(x0, y1) || inSea(x1, y0)) continue;
      const hv = hash(i + 3, j + 7);
      if (hv < 0.05) continue; // an open square or a car park
      if (hv > 0.86) {
        // One large building, set back from the street.
        ring += rect(x0 + 3, y0 + 3, x1 - x0 - 6, y1 - y0 - 6);
        continue;
      }
      const d = 10 + hash(i, j + 31) * 8; // depth of the terrace
      ring += rect(x0, y0, x1 - x0, y1 - y0) + rect(x0 + d, y0 + d, x1 - x0 - 2 * d, y1 - y0 - 2 * d);
      // Some courtyards hold a back building.
      const hb = hash(i + 41, j + 19);
      if (hb > 0.55) {
        const iw = (x1 - x0 - 2 * d) * (0.3 + 0.3 * hb);
        const ih = (y1 - y0 - 2 * d) * (0.35 + 0.25 * hash(i, j + 77));
        ring += rect(hb > 0.78 ? x1 - d - iw - 3 : x0 + d + 3, y0 + d + 3, iw, ih);
      }
      // Lot lines across the terrace, on each side.
      let seed = 0;
      for (let x = x0 + d; x < x1 - d - 6; ) {
        x += 9 + hash(i * 7 + seed++, j) * 12;
        if (x < x1 - d - 4) lots += `M${f(x)} ${f(y0)}v${f(d)}`;
      }
      for (let x = x0 + d; x < x1 - d - 6; ) {
        x += 9 + hash(i * 5 + seed++, j + 3) * 12;
        if (x < x1 - d - 4) lots += `M${f(x)} ${f(y1 - d)}v${f(d)}`;
      }
      for (let y = y0 + d; y < y1 - d - 6; ) {
        y += 9 + hash(i + 13, j * 3 + seed++) * 12;
        if (y < y1 - d - 4) lots += `M${f(x0)} ${f(y)}h${f(d)}`;
      }
      for (let y = y0 + d; y < y1 - d - 6; ) {
        y += 9 + hash(i + 17, j * 7 + seed++) * 12;
        if (y < y1 - d - 4) lots += `M${f(x1 - d)} ${f(y)}h${f(d)}`;
      }
      // Corner lots.
      lots += `M${f(x0 + d)} ${f(y0)}v${f(d)}M${f(x1 - d)} ${f(y0)}v${f(d)}M${f(x0 + d)} ${f(y1 - d)}v${f(d)}M${f(x1 - d)} ${f(y1 - d)}v${f(d)}`;
    }
  return { ring, lots };
})();

/** Major roads: Kingsway, High Street, Market Street, Harbour Road. */
const KINGSWAY = `M900 ${YS[0]}V1386`;
const HIGH_STREET = `M${XS[0]} 568H1720`;
const MARKET_STREET = `M${XS[0]} 820H1205`;
const MAJOR = `${KINGSWAY}${HIGH_STREET}${MARKET_STREET}${pts(HARBOUR_ROAD)}`;
const RING_ROAD = "M200 1300C400 1160 420 940 470 720S610 380 900 330S1420 290 1800 380";

/** The walk: Albion Street, Kingsway, Market Street, Harbour Road. */
const OFFICE: [number, number] = [820, 700];
const CAFE: [number, number] = [1140, 910];
const ROUTE: [number, number][] = [OFFICE, [900, 700], [900, 820], [1205, 820], [1166, 858], CAFE];
const ROUTE_BOX = { x0: 820, y0: 676, x1: 1205, y1: 912 };

type Label = { text: string; x: number; y: number; rotate?: number; kind: "street" | "district" | "water" | "park" };
const LABELS: Label[] = [
  { text: "Albion Street", x: 640, y: 700, kind: "street" },
  { text: "Albion Street", x: 1110, y: 700, kind: "street" },
  { text: "Kingsway", x: 900, y: 470, rotate: -90, kind: "street" },
  { text: "Market Street", x: 690, y: 820, kind: "street" },
  { text: "Cooper Street", x: XS[XS.indexOf(900) + 1], y: 762, rotate: -90, kind: "street" },
  { text: "Weaver Street", x: 1120, y: YS[YS.indexOf(700) + 1], kind: "street" },
  { text: "Bell Yard", x: XS[XS.indexOf(900) - 1], y: 778, rotate: -90, kind: "street" },
  { text: "High Street", x: 1120, y: 568, kind: "street" },
  { text: "Harbour Road", x: 1468, y: 661, rotate: -20.5, kind: "street" },
  { text: "Harbour Road", x: 1092, y: 1030, rotate: -71, kind: "street" },
  { text: "Rope Walk", x: XS[XS.indexOf(900) + 2], y: 690, rotate: -90, kind: "street" },
  { text: "Tanner Row", x: 760, y: YS[YS.indexOf(700) - 3], kind: "street" },
  { text: "Chapel Lane", x: XS[XS.indexOf(900) - 3], y: 960, rotate: -90, kind: "street" },
  { text: "Mill Street", x: 1240, y: YS[YS.indexOf(700) - 1], kind: "street" },
  { text: "Granary Street", x: 560, y: YS[YS.indexOf(700) + 5], kind: "street" },
  { text: "Ring Road", x: 1180, y: 312, rotate: -2, kind: "street" },
  { text: "OLD TOWN", x: 690, y: 610, kind: "district" },
  { text: "NORTH QUAY", x: 1380, y: 560, kind: "district" },
  { text: "ST JUDE'S", x: 520, y: 1000, kind: "district" },
  { text: "HARBOURSIDE", x: 1010, y: 960, kind: "district" },
  { text: "Inner Harbour", x: 1192, y: 1000, kind: "water" },
  { text: "Inner Harbour", x: 1420, y: 900, kind: "water" },
  { text: "Old Canal", x: 640, y: 1092, rotate: 4, kind: "water" },
  { text: "Old Canal", x: 836, y: 1102, rotate: -7.8, kind: "water" },
  { text: "Kings Park", x: 680, y: 905, kind: "park" },
  { text: "Linden Green", x: (PARKS[1].x0 + PARKS[1].x1) / 2, y: (PARKS[1].y0 + PARKS[1].y1) / 2 + 3, kind: "park" },
];

const POIS: { name: string; x: number; y: number; color: string; icon: "train" | "fish" | "note" }[] = [
  { name: "Central Station", x: 985, y: 515, color: "#6C7A8C", icon: "train" },
  { name: "Harbour Hall", x: 1236, y: 692, color: "#D0558E", icon: "note" },
  { name: "Fish Market", x: 1350, y: 830, color: "#E28A2B", icon: "fish" },
];

// ---------------------------------------------------------------- the app

const STEPS: { turn: "straight" | "right" | "left" | "arrive"; text: string; dist: string }[] = [
  { turn: "straight", text: "Head east on Albion Street", dist: "150 m" },
  { turn: "right", text: "Turn right onto Kingsway", dist: "220 m" },
  { turn: "left", text: "Turn left onto Market Street", dist: "560 m" },
  { turn: "right", text: "Turn right onto Harbour Road", dist: "200 m" },
  { turn: "arrive", text: "Arrive at Harbour Café", dist: "On your right" },
];

export const MapApp: React.FC<AppProps> = ({ w, h, focused }) => {
  const snapPt = useSnap();
  const pal = usePal();
  const ms = pal.dark ? DARK : LIGHT;
  const ink = focused ? pal.text : pal.text2;
  const side = w >= 560;
  const sideW = side ? (w >= 820 ? 300 : 260) : 0;
  const cardH = side ? 0 : 92;
  // Fit the route into the part of the window the panel leaves free, as a maps app zooms to a
  // route; labels and pins keep their size at every zoom.
  const vx0 = sideW;
  const vy0 = TOOLBAR;
  const vy1 = side ? h : h - cardH - 10;
  const rw = ROUTE_BOX.x1 - ROUTE_BOX.x0;
  const rh = ROUTE_BOX.y1 - ROUTE_BOX.y0;
  const k = Math.max(0.7, Math.min(1.15, (w - vx0 - 60) / rw, (vy1 - vy0 - 90) / rh));
  const cx = (vx0 + w) / 2;
  const cy = (vy0 + vy1) / 2 + 8;
  const ox = snapPt(cx - ((ROUTE_BOX.x0 + ROUTE_BOX.x1) / 2) * k);
  const oy = snapPt(cy - ((ROUTE_BOX.y0 + ROUTE_BOX.y1) / 2) * k);

  // The map where the window's corner is `at`; `quiet`: without its lettering, for the copies seen through glass.
  const map = (at = 0, quiet = false) => (
    <svg width={WORLD_W * k} height={WORLD_H * k} viewBox={`0 0 ${WORLD_W} ${WORLD_H}`} style={{ position: "absolute", left: ox - at, top: oy - at, display: "block" }}>
      <City ms={ms} k={k} quiet={quiet} />
    </svg>
  );
  return (
    <>
      <div style={{ position: "absolute", inset: 0, background: ms.land, overflow: "hidden" }}>
        <UnderToolbar bg={ms.land} blur={9} strip={map(0, true)}>
          {map()}
        </UnderToolbar>
        <ToolbarGround left={sideW} />
        <MapControls ink={ink} bottom={side ? 14 : cardH + 22} />
        {side && <ScaleBar k={k} left={sideW + 16} top={TOOLBAR + 8} />}
      </div>
      {side && (
        <Sidebar w={sideW} focused={focused} buttons={<GlassButton glyph="sidebar" />}>
          <Directions focused={focused} />
        </Sidebar>
      )}
      {!side && (
        <div style={{ position: "absolute", left: 10, right: 10, bottom: 10, height: cardH, borderRadius: 18, ...glass(pal, "panel"), overflow: "hidden", zIndex: 4 }}>
          <Summary compact focused={focused} />
        </div>
      )}
      {/* The toolbar floats over the map; an inactive window greys its glyphs, its buttons stay as they are. */}
      {!side && <TrafficLights focused={focused} cy={TOOLBAR / 2} />}
      <div style={{ position: "absolute", left: side ? sideW + 14 : 92, right: 10, top: 0, height: TOOLBAR, display: "flex", alignItems: "center", gap: 8, zIndex: 3 }}>
        {!side && round(<Glyph name="sidebar" size={17} color={ink} />)}
        <div style={{ flex: 1 }} />
        <SearchField w={w - sideW > 520 ? 230 : 176} h={CAPSULE} placeholder="Search Maps" />
        {round(<Glyph name="location" size={16} color={ink} />)}
        {w - sideW > 420 && round(<Glyph name="share" size={17} color={ink} />)}
      </div>
    </>
  );
};

/** A round glass button over the map. */
const round = (glyph: React.ReactNode) => (
  <Glass pad={1} style={{ width: CAPSULE }}>
    {glyph}
  </Glass>
);

/** The city at zoom `k`: geometry scales with the zoom, text, pins and the route do not. */
const City: React.FC<{ ms: MapStyle; k: number; quiet?: boolean }> = ({ ms, k, quiet = false }) => {
  const u = 1 / k;
  const road = Math.sqrt(u); // roads thin out more slowly than the zoom
  const round = { fill: "none", strokeLinecap: "round" as const, strokeLinejoin: "round" as const };
  const halo = { stroke: ms.halo, strokeWidth: 3 * u, paintOrder: "stroke" as const, strokeLinejoin: "round" as const };
  return (
    <>
      <path d={BUILDINGS.ring} fill={ms.building} fillRule="evenodd" />
      {!quiet && <path d={BUILDINGS.lots} stroke={ms.lot} strokeWidth={1.1 * u} fill="none" />}
      {PARKS.map((p, i) => (
        <rect key={i} x={p.x0 + 6} y={p.y0 + 6} width={p.x1 - p.x0 - 12} height={p.y1 - p.y0 - 12} rx={3} fill={ms.park} />
      ))}
      {/* Casings, then fills. */}
      <path d={MINOR} stroke={ms.minorCase} strokeWidth={7 * road} {...round} />
      <path d={MINOR} stroke={ms.minor} strokeWidth={5 * road} {...round} />
      <path d={pts(CANAL)} stroke={ms.water} strokeWidth={30} {...round} />
      <path d={pts(SEA)} fill={ms.water} />
      {PIERS.map(([x0, y0, x1, y1], i) => (
        <path key={i} d={`M${x0} ${y0}L${x1} ${y1}`} stroke={ms.land} strokeWidth={24} strokeLinecap="square" />
      ))}
      <path d={MAJOR} stroke={ms.majorCase} strokeWidth={12 * road} {...round} />
      <path d={RING_ROAD} stroke={ms.arterialCase} strokeWidth={14 * road} {...round} />
      <path d={MAJOR} stroke={ms.major} strokeWidth={9.5 * road} {...round} />
      <path d={RING_ROAD} stroke={ms.arterial} strokeWidth={11.5 * road} {...round} />
      {/* Labels. */}
      {!quiet && LABELS.map((l, i) => {
        const base = { x: l.x, y: l.y, textAnchor: "middle" as const, dominantBaseline: "central" as const, transform: l.rotate ? `rotate(${l.rotate} ${l.x} ${l.y})` : undefined };
        if (l.kind === "street")
          return (
            <text key={i} {...base} fontSize={10.5 * u} fontWeight={500} fill={ms.label} {...halo}>
              {l.text}
            </text>
          );
        if (l.kind === "district")
          return (
            <text key={i} {...base} fontSize={10.5 * u} fontWeight={650} letterSpacing={1.6 * u} fill={ms.district} {...halo}>
              {l.text}
            </text>
          );
        if (l.kind === "water")
          return (
            <text key={i} {...base} fontSize={12 * u} fontStyle="italic" fontWeight={500} fill={ms.waterLabel}>
              {l.text}
            </text>
          );
        return (
          <text key={i} {...base} fontSize={11 * u} fontWeight={600} fill={ms.parkLabel}>
            {l.text}
          </text>
        );
      })}
      {!quiet && POIS.map((p) => (
        <g key={p.name}>
          <g transform={`translate(${p.x} ${p.y}) scale(${u})`}>
            <circle r={9} fill={p.color} stroke={ms.halo} strokeWidth={1.5} />
            <PoiIcon kind={p.icon} />
          </g>
          <text x={p.x + 14 * u} y={p.y} dominantBaseline="central" fontSize={11 * u} fontWeight={600} fill={p.color} {...halo}>
            {p.name}
          </text>
        </g>
      ))}
      {/* The route and its pins. */}
      <path d={pts(ROUTE)} stroke={ms.routeCase} strokeWidth={10 * u} {...round} />
      <path d={pts(ROUTE)} stroke={ms.route} strokeWidth={7 * u} {...round} />
      <circle cx={OFFICE[0]} cy={OFFICE[1]} r={7.5 * u} fill="#FFFFFF" stroke={ms.routeCase} strokeWidth={3 * u} />
      <text x={OFFICE[0] - 8 * u} y={OFFICE[1] - 15 * u} textAnchor="start" fontSize={12 * u} fontWeight={650} fill={ms.label} {...halo}>
        Office
      </text>
      <g transform={`translate(${CAFE[0]} ${CAFE[1]}) scale(${u}) translate(-10 -1)`}>
        <path d="M0 -30a12 12 0 0 1 12 12c0 8-8 12-12 18-4-6-12-10-12-18a12 12 0 0 1 12-12z" fill="#F0443A" stroke="#FFFFFF" strokeWidth={1.5} />
        <circle cx={0} cy={-18} r={4.2} fill="#FFFFFF" />
      </g>
      <text x={CAFE[0] - 28 * u} y={CAFE[1] - 17 * u} textAnchor="end" fontSize={12.5 * u} fontWeight={700} fill={ms.label} {...halo}>
        Harbour Café
      </text>
    </>
  );
};

/** 1 world unit is 1.83 m (the walk is 1.1 km); the bar shows 100 m. */
const ScaleBar: React.FC<{ k: number; left: number; top: number }> = ({ k, left, top }) => {
  const pal = usePal();
  const px = (100 / 1.83) * k;
  return (
    <div style={{ position: "absolute", left, top, zIndex: 2, display: "flex", alignItems: "flex-end", gap: 5, fontSize: 10.5, fontWeight: 500, color: pal.dark ? "rgba(255,255,255,0.72)" : "rgba(0,0,0,0.62)" }}>
      <div style={{ width: px, height: 4, borderLeft: "1.5px solid currentColor", borderRight: "1.5px solid currentColor", borderBottom: "1.5px solid currentColor" }} />
      <span style={{ lineHeight: 1 }}>100 m</span>
    </div>
  );
};

const PoiIcon: React.FC<{ kind: "train" | "fish" | "note" }> = ({ kind }) => (
  <g transform="translate(-5 -5)" fill="#FFFFFF">
    {kind === "train" && (
      <>
        <rect x={1.6} y={0.5} width={6.8} height={7.2} rx={1.6} />
        <path d="M2.4 9.6l1.2-1.6M7.6 9.6L6.4 8" stroke="#FFFFFF" strokeWidth={1} strokeLinecap="round" />
      </>
    )}
    {kind === "fish" && <path d="M0.6 5c1.6-2.4 4.2-3 6.2-1.4L9.6 1.8v6.4L6.8 6.4C4.8 8 2.2 7.4 0.6 5z" />}
    {kind === "note" && (
      <>
        <path d="M3.6 8V1.6l5-1.2v6.2" stroke="#FFFFFF" strokeWidth={1.1} fill="none" />
        <ellipse cx={2.4} cy={8.2} rx={1.6} ry={1.25} />
        <ellipse cx={7.4} cy={6.8} rx={1.6} ry={1.25} />
      </>
    )}
  </g>
);

/** Compass and zoom, floating at the bottom right of the map. */
const MapControls: React.FC<{ ink: string; bottom: number }> = ({ ink, bottom }) => {
  const pal = usePal();
  return (
    <div style={{ position: "absolute", right: 12, bottom, display: "flex", flexDirection: "column", alignItems: "center", gap: 8, zIndex: 2 }}>
      <Glass pad={1} style={{ width: 40, height: 40, borderRadius: 20 }}>
        <svg width={24} height={24} viewBox="0 0 20 20">
          <path d="M10 2.5l2.6 7.5h-5.2z" fill="#F0443A" />
          <path d="M10 17.5l-2.6-7.5h5.2z" fill={pal.dark ? "#B9BBC0" : "#7C828C"} />
        </svg>
      </Glass>
      <Glass pad={1} style={{ width: 40, height: 78, borderRadius: 20, flexDirection: "column", justifyContent: "space-around", gap: 0 }}>
        <Glyph name="plus" size={16} color={ink} weight={1.6} />
        <div style={{ rotate: "90deg", height: 1, display: "flex", alignItems: "center" }}>
          <GlassDivider />
        </div>
        <svg width={16} height={16} viewBox="0 0 16 16">
          <path d="M2.5 8h11" stroke={ink} strokeWidth={1.6} strokeLinecap="round" />
        </svg>
      </Glass>
    </div>
  );
};

/** A card on the sidebar: a paler sheet. */
const useCard = (): React.CSSProperties => {
  const pal = usePal();
  return { borderRadius: 11, background: pal.dark ? "rgba(255,255,255,0.07)" : "rgba(255,255,255,0.74)", boxShadow: `0 0 0 0.75px ${pal.dark ? "rgba(255,255,255,0.10)" : "rgba(14,24,48,0.07)"}` };
};

// ---------------------------------------------------------------- directions

const Directions: React.FC<{ focused: boolean }> = ({ focused }) => {
  const pal = usePal();
  const card = useCard();
  return (
    <div style={{ padding: "2px 12px 0", display: "flex", flexDirection: "column", gap: 10 }}>
      <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", padding: "0 4px" }}>
        <span style={{ fontSize: 17, fontWeight: 700, color: pal.text, letterSpacing: "-0.01em" }}>Directions</span>
        <div style={{ width: 22, height: 22, borderRadius: 11, background: pal.fill, display: "flex", alignItems: "center", justifyContent: "center" }}>
          <svg width={9} height={9} viewBox="0 0 10 10">
            <path d="M1.5 1.5l7 7M8.5 1.5l-7 7" stroke={pal.text2} strokeWidth={1.6} strokeLinecap="round" />
          </svg>
        </div>
      </div>
      <div style={{ ...card, position: "relative" }}>
        <Endpoint icon={<StartDot />} text="Office" detail="Albion Street" />
        <div style={{ height: 1, background: pal.sep, marginLeft: 36 }} />
        <Endpoint icon={<EndPin />} text="Harbour Café" detail="Harbour Road" />
        <svg width={16} height={16} viewBox="0 0 16 16" style={{ position: "absolute", right: 10, top: "50%", marginTop: -8 }}>
          <path d="M5 13V3M2.5 5.5L5 3l2.5 2.5M11 3v10M8.5 10.5L11 13l2.5-2.5" fill="none" stroke={pal.text2} strokeWidth={1.4} strokeLinecap="round" strokeLinejoin="round" />
        </svg>
      </div>
      <Modes focused={focused} />
      <div style={{ fontSize: 12, color: pal.text2, padding: "0 4px", display: "flex", alignItems: "center", gap: 4 }}>
        Leave now · Avoid hills
        <Glyph name="chevronDown" size={10} color={pal.text2} />
      </div>
      <Summary focused={focused} />
      <RouteOption time="17 min" detail="1.3 km · Through Kings Park" />
      <div style={{ fontSize: 13, fontWeight: 650, color: pal.text, padding: "6px 4px 0" }}>Steps</div>
      <div style={card}>
        {STEPS.map((s, i) => (
          <div key={i} style={{ display: "flex", alignItems: "center", gap: 10, padding: "8px 10px", borderTop: i ? `1px solid ${pal.sep}` : undefined }}>
            <TurnIcon turn={s.turn} />
            <div style={{ minWidth: 0 }}>
              <div style={{ fontSize: 13, color: pal.text, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{s.text}</div>
              <div style={{ fontSize: 11.5, color: pal.text2, marginTop: 1 }}>{s.dist}</div>
            </div>
          </div>
        ))}
      </div>
    </div>
  );
};

/** The chosen route: time, distance and the Go button. */
/** The panel's accent: an inactive window shows its selection and default button in grey. */
const useTint = (focused: boolean) => {
  const pal = usePal();
  return focused ? pal.accent : pal.dark ? "#5C5C60" : "#A9A9AE";
};

const Summary: React.FC<{ compact?: boolean; focused: boolean }> = ({ compact, focused }) => {
  const pal = usePal();
  const tint = useTint(focused);
  const card = useCard();
  return (
    <div style={{ display: "flex", alignItems: "center", gap: 10, padding: compact ? "0 16px" : "10px 12px", height: compact ? "100%" : undefined, ...(compact ? {} : { ...card, boxShadow: `0 0 0 1.75px ${tint}` }) }}>
      {compact && (
        <div style={{ width: 38, height: 38, borderRadius: 19, background: pal.fill, display: "flex", alignItems: "center", justifyContent: "center", flexShrink: 0 }}>
          <Glyph name="walk" size={20} color={pal.text} />
        </div>
      )}
      <div style={{ flex: 1, minWidth: 0 }}>
        <div style={{ fontSize: 20, fontWeight: 700, color: pal.text, letterSpacing: "-0.01em" }}>14 min</div>
        <div style={{ fontSize: 12, color: pal.text2, marginTop: 1, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{compact ? "1.1 km · to Harbour Café" : "1.1 km · Fastest route"}</div>
      </div>
      <div style={{ height: 34, padding: "0 19px", borderRadius: 17, color: "#FFFFFF", fontSize: 14.5, fontWeight: 650, display: "flex", alignItems: "center", flexShrink: 0, ...glass(pal, "control", tint) }}>Go</div>
    </div>
  );
};

const RouteOption: React.FC<{ time: string; detail: string }> = ({ time, detail }) => {
  const pal = usePal();
  const card = useCard();
  return (
    <div style={{ display: "flex", alignItems: "center", gap: 10, padding: "8px 12px", ...card }}>
      <div style={{ flex: 1, minWidth: 0 }}>
        <div style={{ fontSize: 15, fontWeight: 650, color: pal.text }}>{time}</div>
        <div style={{ fontSize: 12, color: pal.text2, marginTop: 1, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{detail}</div>
      </div>
      <Glyph name="chevronRight" size={11} color={pal.text3} />
    </div>
  );
};

const Endpoint: React.FC<{ icon: React.ReactNode; text: string; detail: string }> = ({ icon, text, detail }) => {
  const pal = usePal();
  return (
    <div style={{ display: "flex", alignItems: "center", gap: 10, padding: "7px 36px 7px 10px" }}>
      <div style={{ width: 16, display: "flex", justifyContent: "center" }}>{icon}</div>
      <div style={{ minWidth: 0 }}>
        <div style={{ fontSize: 13, fontWeight: 550, color: pal.text, whiteSpace: "nowrap" }}>{text}</div>
        <div style={{ fontSize: 11.5, color: pal.text2, whiteSpace: "nowrap" }}>{detail}</div>
      </div>
    </div>
  );
};

const StartDot: React.FC = () => (
  <svg width={14} height={14} viewBox="0 0 14 14">
    <circle cx={7} cy={7} r={5} fill="#FFFFFF" stroke="#0B5BC4" strokeWidth={2.4} />
  </svg>
);

const EndPin: React.FC = () => (
  <svg width={14} height={16} viewBox="-8 -22 16 23">
    <path d="M0 -21a8 8 0 0 1 8 8c0 5.5-5.5 8.5-8 12.5-2.5-4-8-7-8-12.5a8 8 0 0 1 8-8z" fill="#F0443A" />
    <circle cx={0} cy={-13} r={2.8} fill="#FFFFFF" />
  </svg>
);

/** Car, walk (chosen), transit and cycle. */
const Modes: React.FC<{ focused: boolean }> = ({ focused }) => {
  const pal = usePal();
  const tint = useTint(focused);
  const s = { fill: "none", stroke: pal.text2, strokeWidth: 1.4, strokeLinecap: "round" as const, strokeLinejoin: "round" as const };
  const items: React.ReactNode[] = [
    <Glyph key="car" name="car" size={16} color={pal.text2} />,
    <Glyph key="walk" name="walk" size={16} color="#FFFFFF" />,
    <svg key="bus" width={16} height={16} viewBox="0 0 16 16">
      <rect x={3} y={1.8} width={10} height={10.4} rx={2.2} {...s} />
      <path d="M3 7.6h10M5.5 12.2l-1 2M10.5 12.2l1 2" {...s} />
    </svg>,
    <svg key="bike" width={16} height={16} viewBox="0 0 16 16">
      <circle cx={3.8} cy={10.6} r={2.6} {...s} />
      <circle cx={12.2} cy={10.6} r={2.6} {...s} />
      <path d="M3.8 10.6l2.8-5.2h4.2l1.4 5.2M6.6 5.4L8.4 10.6h3.8M5.8 3.6h1.8" {...s} />
    </svg>,
  ];
  return (
    <div style={{ display: "flex", gap: 4, padding: 3, height: 34, borderRadius: 17, ...glass(pal) }}>
      {items.map((it, i) => (
        <div key={i} style={{ flex: 1, height: 26, borderRadius: 13, display: "flex", alignItems: "center", justifyContent: "center", ...(i === 1 ? glass(pal, "control", tint) : {}) }}>
          {it}
        </div>
      ))}
    </div>
  );
};

const TurnIcon: React.FC<{ turn: "straight" | "right" | "left" | "arrive" }> = ({ turn }) => {
  const pal = usePal();
  const s = { fill: "none", stroke: pal.text, strokeWidth: 1.6, strokeLinecap: "round" as const, strokeLinejoin: "round" as const };
  return (
    <div style={{ width: 28, height: 28, borderRadius: 14, background: pal.fill, display: "flex", alignItems: "center", justifyContent: "center", flexShrink: 0 }}>
      <svg width={16} height={16} viewBox="0 0 16 16">
        {turn === "straight" && <path d="M8 14V2.5M4.5 6L8 2.5 11.5 6" {...s} />}
        {turn === "right" && <path d="M4.5 14V9a3 3 0 0 1 3-3h6M10.5 3l3 3-3 3" {...s} />}
        {turn === "left" && <path d="M11.5 14V9a3 3 0 0 0-3-3h-6M5.5 3l-3 3 3 3" {...s} />}
        {turn === "arrive" && (
          <>
            <path d="M8 1.6a4.6 4.6 0 0 1 4.6 4.6c0 3.2-3.2 5-4.6 8.2-1.4-3.2-4.6-5-4.6-8.2A4.6 4.6 0 0 1 8 1.6z" fill="#F0443A" />
            <circle cx={8} cy={6.2} r={1.7} fill="#FFFFFF" />
          </>
        )}
      </svg>
    </div>
  );
};
