import React from "react";
import type { AppProps } from "../RealWindow";
import { Glass, glass, GlassButton, Glyph, SearchField, Sidebar, SideHeading, SideRow, Toolbar, TOOLBAR, usePal, type GlyphName } from "../mac";

// A music player on its Now Playing page: the floating library sidebar, a header in the record sleeve's
// colours that runs up under the toolbar and the sidebar's glass, on it the sleeve, the playing song and a
// glass bar with the transport and the progress, and the album's track list below. The band,
// the album and the songs are invented; the sleeve is a flat typographic design drawn here.

const SERIF = 'Charter, "Iowan Old Style", Georgia, serif';

const ARTIST = "Pale Orchard";
const ALBUM = "Low Tide Hours";

const TRACKS: [string, number][] = [
  ["Harbour Lights", 222],
  ["Paper Boats", 245],
  ["Second Floor Window", 271],
  ["Salt on the Glass", 236],
  ["Low Tide Hours", 198],
  ["Northbound", 302],
  ["Everything Stays", 207],
  ["The Long Way Round", 368],
  ["Undertow", 229],
  ["Small Hours", 254],
];
const PLAYING = 3;
/** Where the song is when the film starts, in seconds. */
const START = 83;

const PLAYLISTS = ["Morning focus", "Long drives", "Kitchen radio", "Rainy Sundays"];

const mmss = (s: number) => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;

export const PlayerApp: React.FC<AppProps> = ({ w, h, focused, t }) => {
  const pal = usePal();
  const side = w >= 620;
  const sideW = side ? (w >= 760 ? 216 : 196) : 0;
  const cw = w - sideW;
  const pad = cw > 520 ? 28 : 20;
  const art = Math.round(Math.max(104, Math.min(200, cw * 0.3, (h - TOOLBAR) * 0.3)));
  const [song, length] = TRACKS[PLAYING];
  const elapsed = Math.min(length, START + t / 30);
  const total = TRACKS.reduce((a, [, s]) => a + s, 0);

  // The header: the sleeve, then the player's bar, then a margin of the sleeve's colour.
  const bar = 52;
  const headH = TOOLBAR + 14 + art + 18 + bar + 18;
  const cream = "#FBF3E4";
  return (
    <>
      <div style={{ position: "absolute", inset: 0, background: pal.bg }} />
      <div style={{ position: "absolute", left: sideW, right: 0, top: 0, height: headH, overflow: "hidden" }}>
        <Ground width={cw} height={headH} />
      </div>
      <div style={{ position: "absolute", left: sideW, right: 0, top: 0, bottom: 0, overflow: "hidden" }}>
        <div style={{ position: "relative", height: headH, padding: `${TOOLBAR + 14}px ${pad}px 0`, boxSizing: "border-box" }}>
          <div style={{ display: "flex", gap: cw > 520 ? 24 : 20, alignItems: "center" }}>
            <div style={{ width: art, height: art, flexShrink: 0, borderRadius: 9, overflow: "hidden", boxShadow: "0 0 0 0.5px rgba(0,0,0,0.25), 0 3px 8px rgba(40,6,0,0.24), 0 12px 30px rgba(40,6,0,0.34)" }}>
              <Sleeve size={art} />
            </div>
            <div style={{ flex: 1, minWidth: 0 }}>
              <div style={{ fontSize: cw > 520 ? 27 : 24, fontWeight: 700, letterSpacing: "-0.018em", color: cream, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{song}</div>
              <div style={{ fontSize: 16, fontWeight: 550, color: "rgba(251,243,228,0.92)", marginTop: 4, whiteSpace: "nowrap" }}>{ARTIST}</div>
              <div style={{ fontSize: 12.5, color: "rgba(251,243,228,0.74)", marginTop: 5, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>
                {ALBUM} · Indie Folk · 2026
              </div>
            </div>
          </div>
          <div style={{ position: "absolute", left: pad - 4, right: pad - 4, bottom: 18, height: bar, borderRadius: bar / 2, padding: "0 20px 0 18px", display: "flex", alignItems: "center", gap: cw > 520 ? 24 : 16, ...glass(pal) }}>
            <Transport wide={cw > 520} />
            <Progress elapsed={elapsed} length={length} />
            {cw > 600 && <Volume />}
          </div>
        </div>
        {/* Track list. */}
        <div style={{ padding: `8px ${pad - 8}px 0` }}>
          <div style={{ display: "flex", alignItems: "center", height: 26, padding: "0 8px", fontSize: 11, fontWeight: 600, color: pal.text2, borderBottom: `1px solid ${pal.sep}` }}>
            <span style={{ width: 30 }}>#</span>
            <span style={{ flex: 1 }}>Title</span>
            <Glyph name="clock" size={12} color={pal.text2} style={{ marginRight: 30 }} />
          </div>
          {TRACKS.map(([name, s], i) => (
            <TrackRow key={name} n={i + 1} name={name} time={mmss(s)} playing={i === PLAYING} odd={i % 2 === 1} t={t} liked={i === 0 || i === 3 || i === 7} focused={focused} />
          ))}
          <div style={{ padding: "14px 8px 0", fontSize: 12, color: pal.text2, lineHeight: 1.55 }}>
            <div>6 November 2026</div>
            <div>
              {TRACKS.length} songs, {Math.round(total / 60)} minutes
            </div>
            <div>℗ 2026 Small Hours Records</div>
          </div>
          <MoreBy width={cw - 2 * pad} />
        </div>
      </div>
      {side && (
        <Sidebar w={sideW} focused={focused} buttons={sideW >= 210 && <GlassButton glyph="sidebar" />}>
          <div style={{ padding: "2px 12px 6px" }}>
            <SearchField w="100%" />
          </div>
          <Row icon={<PlayCircleIcon color={pal.accent} />} label="Listen Now" />
          <Row icon="grid" label="Browse" />
          <Row icon={<RadioIcon color={pal.accent} />} label="Radio" />
          <SideHeading>Library</SideHeading>
          <Row icon="clock" label="Recently Added" />
          <Row icon={<MicIcon color={pal.accent} />} label="Artists" />
          <Row icon={<AlbumIcon color={pal.accent} />} label="Albums" on />
          <Row icon={<NoteIcon color={pal.accent} />} label="Songs" />
          <SideHeading>Playlists</SideHeading>
          {PLAYLISTS.map((p) => (
            <Row key={p} icon="list" label={p} />
          ))}
        </Sidebar>
      )}
      <Toolbar
        focused={focused}
        controls={!side}
        from={side ? sideW + 12 : 92}
        bg="none"
        title={<span style={{ color: cream }}>Now playing</span>}
        left={
          <Glass pad={11}>
            <Glyph name="chevronLeft" size={16} color={pal.text} />
            <Glyph name="chevronRight" size={16} color={pal.text3} />
          </Glass>
        }
        right={
          <Glass>
            <Glyph name="bubble" size={17} color={pal.text} />
            <Glyph name="list" size={17} color={pal.text} />
            {cw > 420 && <Glyph name="ellipsis" size={17} color={pal.text} />}
          </Glass>
        }
      />
    </>
  );
};

/** The header's ground: the sleeve's colours, large and out of focus, its pale band across them. */
const Ground: React.FC<{ width: number; height: number }> = ({ width, height }) => (
  <div style={{ position: "absolute", left: 0, top: 0, width, height, overflow: "hidden", background: "linear-gradient(112deg, #E2754F 0%, #B93A22 30%, #8E2A1B 58%, #B4412A 82%, #E08A5C 100%)" }}>
    <div style={{ position: "absolute", left: -40, right: -40, top: "8%", height: 34, rotate: "-7deg", background: "#F0D9B4", opacity: 0.42, filter: "blur(18px)" }} />
    <div style={{ position: "absolute", left: "36%", top: "46%", width: "56%", height: "70%", borderRadius: "50%", background: "#4A130C", opacity: 0.42, filter: "blur(34px)" }} />
  </div>
);

const rail = (dark: boolean) => (dark ? "rgba(255,255,255,0.18)" : "rgba(14,24,48,0.16)");
const run = (dark: boolean) => (dark ? "rgba(255,255,255,0.72)" : "rgba(14,20,36,0.66)");

/** The song's progress in the player's bar, its times on either side. */
const Progress: React.FC<{ elapsed: number; length: number }> = ({ elapsed, length }) => {
  const pal = usePal();
  const time: React.CSSProperties = { fontSize: 11.5, fontWeight: 500, color: pal.text, fontVariantNumeric: "tabular-nums", flexShrink: 0 };
  return (
    <div style={{ flex: 1, minWidth: 0, display: "flex", alignItems: "center", gap: 9 }}>
      <span style={{ ...time, width: 26, textAlign: "right" }}>{mmss(elapsed)}</span>
      <div style={{ position: "relative", flex: 1, height: 5, borderRadius: 2.5, background: rail(pal.dark) }}>
        <div style={{ position: "absolute", left: 0, top: 0, bottom: 0, width: `${(elapsed / length) * 100}%`, borderRadius: 2.5, background: run(pal.dark) }} />
      </div>
      <span style={{ ...time, width: 32 }}>−{mmss(Math.ceil(length - elapsed))}</span>
    </div>
  );
};

const Transport: React.FC<{ wide: boolean }> = ({ wide }) => {
  const pal = usePal();
  return (
    <div style={{ display: "flex", alignItems: "center", gap: wide ? 18 : 13, flexShrink: 0 }}>
      <Glyph name="shuffle" size={16} color={pal.text} />
      <Glyph name="back" size={20} color={pal.text} />
      {/* The one button that matters, in the sleeve's red. */}
      <div style={{ width: 38, height: 38, borderRadius: 19, display: "flex", alignItems: "center", justifyContent: "center", ...glass(pal, "control", "#D4472C") }}>
        <Glyph name="pause" size={20} color="#FFFFFF" />
      </div>
      <Glyph name="forward" size={20} color={pal.text} />
      <Glyph name="repeat" size={16} color={pal.text} />
    </div>
  );
};

const Volume: React.FC = () => {
  const pal = usePal();
  return (
    <div style={{ display: "flex", alignItems: "center", gap: 9, flexShrink: 0 }}>
      <SpeakerIcon color={pal.text} />
      <div style={{ position: "relative", width: 64, height: 5, borderRadius: 2.5, background: rail(pal.dark) }}>
        <div style={{ position: "absolute", left: 0, top: 0, bottom: 0, width: "64%", borderRadius: 2.5, background: run(pal.dark) }} />
      </div>
    </div>
  );
};

const TrackRow: React.FC<{ n: number; name: string; time: string; playing: boolean; odd: boolean; liked: boolean; t: number; focused: boolean }> = ({ n, name, time, playing, odd, liked, t, focused }) => {
  const pal = usePal();
  const zebra = pal.dark ? "rgba(255,255,255,0.035)" : "rgba(0,0,0,0.028)";
  const tint = focused ? pal.link : pal.text;
  return (
    <div style={{ display: "flex", alignItems: "center", height: 32, padding: "0 8px", borderRadius: 9, background: odd ? zebra : undefined, fontSize: 13, whiteSpace: "nowrap" }}>
      <span style={{ width: 30, color: pal.text2, fontVariantNumeric: "tabular-nums" }}>{playing ? <Bars t={t} color={tint} /> : n}</span>
      <span style={{ flex: 1, minWidth: 0, overflow: "hidden", textOverflow: "ellipsis", color: playing ? tint : pal.text, fontWeight: playing ? 550 : 400 }}>{name}</span>
      <span style={{ width: 22, display: "flex", justifyContent: "center" }}>{liked && <HeartFill color={pal.text2} />}</span>
      <span style={{ width: 40, textAlign: "right", color: pal.text2, fontVariantNumeric: "tabular-nums" }}>{time}</span>
    </div>
  );
};

/** The playing row's level meter: three bars, moving gently with film time. */
const Bars: React.FC<{ t: number; color: string }> = ({ t, color }) => (
  <svg width={13} height={12} viewBox="0 0 13 12" style={{ display: "block" }}>
    {[0, 1, 2].map((k) => {
      const v = 0.35 + 0.65 * Math.abs(Math.sin(t * 0.11 + k * 1.9) * Math.cos(t * 0.047 + k));
      const hh = 2 + 10 * v;
      return <rect key={k} x={k * 4.5} y={12 - hh} width={3} height={hh} rx={1} fill={color} />;
    })}
  </svg>
);

type SleeveSpec = {
  bg: string;
  ink: string;
  /** One flat shape: a band or bar. */
  shape: { x: number; y: number; w: number; h: number; fill: string };
  /** Lines of the title: text, x, baseline, size, colour. */
  lines: [string, number, number, number, string][];
};

const CREAM = "#F0E8D6";
const INK = "#161414";

/**
 * The record sleeves: each title set large in a bold serif on one flat colour, crossed by one flat
 * band or bar, the band's name small in the corner. Drawn on a 100-unit square.
 */
const SLEEVES: Record<string, SleeveSpec> = {
  [ALBUM]: {
    bg: "#D4472C",
    ink: INK,
    shape: { x: 0, y: 61, w: 100, h: 7, fill: CREAM },
    lines: [
      ["low", 6, 30, 29, INK],
      ["tide", 6, 56, 29, INK],
      ["hours", 6, 93, 29, CREAM],
    ],
  },
  "Orchard Songs": {
    bg: "#2E4636",
    ink: CREAM,
    shape: { x: 0, y: 74, w: 100, h: 5, fill: "#D9A43A" },
    lines: [
      ["orchard", 6, 46, 22, CREAM],
      ["songs", 6, 68, 22, CREAM],
    ],
  },
  Northbound: {
    bg: "#E9E1CF",
    ink: INK,
    shape: { x: 84, y: 0, w: 9, h: 100, fill: "#2D4FB8" },
    lines: [
      ["north", 6, 62, 26, INK],
      ["bound", 6, 86, 26, INK],
    ],
  },
  "Live at the Quay": {
    bg: "#171717",
    ink: CREAM,
    shape: { x: 0, y: 41, w: 100, h: 6, fill: "#D4472C" },
    lines: [
      ["live", 6, 35, 30, CREAM],
      ["at the", 6, 66, 15, CREAM],
      ["quay", 6, 93, 30, "#D4472C"],
    ],
  },
};

const Sleeve: React.FC<{ size: number; title?: string }> = ({ size, title = ALBUM }) => {
  const sp = SLEEVES[title];
  const r = sp.shape;
  return (
    <svg width={size} height={size} viewBox="0 0 100 100" style={{ display: "block" }}>
      <rect width={100} height={100} fill={sp.bg} />
      <rect x={r.x} y={r.y} width={r.w} height={r.h} fill={r.fill} />
      <g fontFamily={SERIF} fontWeight={700} letterSpacing={-1.2}>
        {sp.lines.map(([txt, x, y, fs, fill]) => (
          <text key={txt} x={x} y={y} fontSize={fs} fill={fill}>
            {txt}
          </text>
        ))}
      </g>
      <text x={r.x > 50 ? 6 : 94} y={11} fontSize={4.6} fontFamily="system-ui, sans-serif" fontWeight={600} fill={sp.ink} textAnchor={r.x > 50 ? "start" : "end"} letterSpacing={0.5}>
        PALE ORCHARD
      </text>
    </svg>
  );
};

const MORE: [string, string][] = [
  ["Orchard Songs", "2022"],
  ["Northbound", "EP · 2024"],
  ["Live at the Quay", "2025"],
];

/** The artist's other records, under the track list. */
const MoreBy: React.FC<{ width: number }> = ({ width }) => {
  const pal = usePal();
  const n = Math.max(2, Math.min(MORE.length, Math.floor((width + 18) / 150)));
  const size = Math.min(140, Math.floor((width + 18) / n) - 18);
  return (
    <div style={{ padding: "26px 8px 0" }}>
      <div style={{ display: "flex", alignItems: "center", gap: 4, fontSize: 17, fontWeight: 700, color: pal.text, letterSpacing: "-0.01em" }}>
        More by {ARTIST}
        <Glyph name="chevronRight" size={12} color={pal.text3} />
      </div>
      <div style={{ display: "flex", gap: 18, marginTop: 10 }}>
        {MORE.slice(0, n).map(([title, year]) => (
          <div key={title} style={{ width: size }}>
            <div style={{ borderRadius: 8, overflow: "hidden", boxShadow: `0 0 0 0.5px ${pal.sep}, 0 3px 10px rgba(14,24,48,0.12)` }}>
              <Sleeve size={size} title={title} />
            </div>
            <div style={{ fontSize: 12.5, fontWeight: 500, color: pal.text, marginTop: 6, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{title}</div>
            <div style={{ fontSize: 12, color: pal.text2, marginTop: 1 }}>{year}</div>
          </div>
        ))}
      </div>
    </div>
  );
};

/** A sidebar row; takes a mac glyph or an icon drawn here. */
const Row: React.FC<{ icon: GlyphName | React.ReactNode; label: string; on?: boolean }> = ({ icon, label, on = false }) => {
  const pal = usePal();
  return <SideRow label={label} on={on} icon={typeof icon === "string" ? <Glyph name={icon as GlyphName} size={16} color={pal.accent} /> : icon} />;
};

// ---------------------------------------------------------------- icons drawn for this view

const line = (color: string) => ({ fill: "none", stroke: color, strokeWidth: 1.4, strokeLinecap: "round" as const, strokeLinejoin: "round" as const });
const svgStyle: React.CSSProperties = { display: "block", flexShrink: 0, overflow: "visible" };

const PlayCircleIcon: React.FC<{ color: string }> = ({ color }) => (
  <svg width={15} height={15} viewBox="0 0 16 16" style={svgStyle}>
    <circle cx={8} cy={8} r={6.2} {...line(color)} />
    <path d="M6.6 5.4v5.2L10.8 8z" fill={color} />
  </svg>
);

const RadioIcon: React.FC<{ color: string }> = ({ color }) => (
  <svg width={15} height={15} viewBox="0 0 16 16" style={svgStyle}>
    <circle cx={8} cy={8} r={1.4} fill={color} />
    <path d="M5.2 10.8a4 4 0 0 1 0-5.6M10.8 5.2a4 4 0 0 1 0 5.6M3.1 12.9a6.9 6.9 0 0 1 0-9.8M12.9 3.1a6.9 6.9 0 0 1 0 9.8" {...line(color)} />
  </svg>
);

const MicIcon: React.FC<{ color: string }> = ({ color }) => (
  <svg width={15} height={15} viewBox="0 0 16 16" style={svgStyle}>
    <rect x={5.6} y={1.8} width={4.8} height={8} rx={2.4} {...line(color)} />
    <path d="M3.4 7.6a4.6 4.6 0 0 0 9.2 0M8 12.2v2.2" {...line(color)} />
  </svg>
);

const AlbumIcon: React.FC<{ color: string }> = ({ color }) => (
  <svg width={15} height={15} viewBox="0 0 16 16" style={svgStyle}>
    <rect x={1.8} y={1.8} width={12.4} height={12.4} rx={2} {...line(color)} />
    <circle cx={8} cy={8} r={3} {...line(color)} />
    <circle cx={8} cy={8} r={0.6} fill={color} />
  </svg>
);

const NoteIcon: React.FC<{ color: string }> = ({ color }) => (
  <svg width={15} height={15} viewBox="0 0 16 16" style={svgStyle}>
    <path d="M6 12.2V3.4l7-1.6v8.6" {...line(color)} />
    <ellipse cx={4.3} cy={12.3} rx={1.9} ry={1.5} fill={color} />
    <ellipse cx={11.3} cy={10.6} rx={1.9} ry={1.5} fill={color} />
  </svg>
);

const SpeakerIcon: React.FC<{ color: string }> = ({ color }) => (
  <svg width={15} height={15} viewBox="0 0 16 16" style={svgStyle}>
    <path d="M2 6h2.6L8 3v10L4.6 10H2z" fill={color} />
    <path d="M10.4 5.6a3.4 3.4 0 0 1 0 4.8M12.4 3.6a6.2 6.2 0 0 1 0 8.8" {...line(color)} />
  </svg>
);

const HeartFill: React.FC<{ color: string }> = ({ color }) => (
  <svg width={12} height={12} viewBox="0 0 16 16" style={svgStyle}>
    <path d="M8 13.6C3.4 10.4 1.8 8.1 1.8 5.7 1.8 3.8 3.3 2.4 5 2.4c1.3 0 2.3.7 3 1.8.7-1.1 1.7-1.8 3-1.8 1.7 0 3.2 1.4 3.2 3.3 0 2.4-1.6 4.7-6.2 7.9z" fill={color} />
  </svg>
);
