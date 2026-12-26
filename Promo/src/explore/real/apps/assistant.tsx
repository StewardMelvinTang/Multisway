import React from "react";
import { clamp, lerp, type Rect } from "../../../lib/motion";
import { Photo, PHOTOS, RATIO } from "../../../v5/photo";
import type { AppProps } from "../RealWindow";
import { glass, GlassButton, Glyph, QUIET, Sidebar, SideHeading, SideRow, SIDE_ROW, TOOLBAR, ToolbarGround, usePal, type GlyphName } from "../mac";

// "Assistant", an AI assistant app that does not exist: a sidebar with what one can do and what one has asked, and a wide, calm page
// with one large message field. Its name, words, colour (Multisway's plum) and glyphs are made up for the film; it is set in the
// system's type.
//
// A file can be dropped on it: the field lights up, the photograph falls into its place in the field, which grows round it, then a
// line is typed and the send button comes on. The scene (v5/files.tsx) says how far each of these is, with `AssistantState`.

/** Its colour, and lighter mixtures of it. */
const PLUM = "#74285A";
const plum = (a: number) => `rgba(116,40,90,${a})`;

export type AssistantState = {
  /** 0 to 1: a file is over the field, which shows that it will take it. */
  target: number;
  /** 0 to 1, and past it: the field grows round the photograph (a spring), everything else makes room. */
  arrival: number;
  /** The photograph is drawn by this window. Off while the scene still draws it in the pointer's hand or on its fall. */
  own: boolean;
  /** 0 to 1: how much higher than its place the photograph still is (its shadow and size settle). */
  seat: number;
  /** The line in the field, as far as it is typed. */
  text: string;
  /** Draw the caret. */
  caret: boolean;
  /** 0 to 1: the send button is on. */
  send: number;
  /** 0 to 1: it is held down. */
  pressed?: number;
  /**
   * The message has been sent: 0 to 1, and a little past it, how far the photograph and the line have flown from the field to their place in the
   * conversation, while the field goes down to the foot of the page and is empty again. At 1 the page is laid out as `Conversation` below.
   */
  sent?: number;
  /** Then it thinks: how much its three dots are there, 0 to 1, and their clock (T). */
  think?: number;
  clock?: number;
  /** Then it answers: how far each piece of the answer is there, 0 to 1 (its first line word by word, the day, its stops). */
  told?: number[];
  /** It has answered: the photograph and the line are sent, and the page is the conversation (the second display, v5/displays.tsx). */
  answered?: boolean;
};
export const ASSISTANT_REST: AssistantState = { target: 0, arrival: 0, own: true, seat: 0, text: "", caret: false, send: 0 };
export const AssistantContext = React.createContext<AssistantState>(ASSISTANT_REST);

// ---------------------------------------------------------------- where things are

const CHOICE = 32, LINE = 26, BUTTON = 34;
const share = (v: number, a: number, b: number) => clamp((v - a) / (b - a));

/** Everything that follows from the window's size and from how far the field has grown. All in points, continuous in all three. */
function plan(w: number, h: number, arrival: number) {
  const side = lerp(164, 236, share(w, 480, 860));
  const room = w - side;
  const roomy = share(h, 420, 780);
  const field = Math.min(room - 2 * clamp(room * 0.07, 16, 60), 640);
  const x = side + (room - field) / 2;
  const type = clamp(room * 0.056, 22, 35);
  const pic = lerp(96, 168, Math.min(roomy, share(field, 260, 520)));
  const pad = lerp(13, 15, roomy);
  const grown = arrival * (pic + 10);
  const tall = 14 + LINE + lerp(10, 22, roomy) + BUTTON + 12 + grown;
  const greeting = type * 1.2, under = lerp(16, 30, roomy), choices = lerp(11, 16, roomy);
  const block = greeting + under + tall + choices + CHOICE;
  // The whole group stands a little above the middle of the page and stays there while the field grows.
  const top = TOOLBAR + Math.max(4, (h - TOOLBAR - block) * lerp(0.33, 0.44, roomy));
  const y = top + greeting + under;
  return { side, room, type, greeting: { y: top }, field: { x, y, w: field, h: tall }, pic: { x: x + pad, y: y + pad, w: pic * RATIO, h: pic }, line: y + 13 + grown, choices: y + tall + choices, radius: lerp(22, 26, roomy) };
}
/** The message field in a window of this size (points from the window's upper left corner), empty or grown (`arrival` 1). */
export const fieldRect = (w: number, h: number, arrival = 0): Rect & { r: number } => {
  const p = plan(w, h, arrival);
  return { ...p.field, r: p.radius };
};
/** Where the photograph lies in the field, by default once the field has grown: what falls into the window lands here. */
export const slotRect = (w: number, h: number, arrival = 1): Rect => plan(w, h, arrival).pic;

// ---------------------------------------------------------------- the window

const DO: [GlyphName, string][] = [["compose", "New chat"], ["search", "Search"], ["folder", "Projects"], ["doc", "Files"], ["clock", "Scheduled"]];
const PINNED = ["Garden plan", "Reading list"];
const RECENT = ["Chapter 3, shorter", "Soup for six", "Night train times", "Moving checklist", "Names for the boat", "Bike service", "Budget questions", "Birthday for June"];

/** The field's glass: clear white, with a quiet rim. */
const FIELD = "linear-gradient(180deg, #FFFFFF, #FCFCFE 60%, #FFFFFF) padding-box, linear-gradient(128deg, #FFFFFF 12%, rgba(232,236,243,0.92) 42%, rgba(222,227,236,0.92) 64%, #FFFFFF 90%) border-box";
/** The page is not quite white: a breath of the app's colour from below. */
const Wash: React.FC = () => <div style={{ position: "absolute", inset: 0, background: "radial-gradient(75% 46% at 30% 104%, rgba(168,66,124,0.105), transparent), radial-gradient(70% 52% at 96% 106%, rgba(74,122,222,0.115), transparent)" }} />;

const Ask: React.FC<{ label: string }> = ({ label }) => {
  const pal = usePal();
  return <div style={{ height: SIDE_ROW - 2, margin: "0 10px", padding: "0 6px", display: "flex", alignItems: "center", fontSize: 13, fontWeight: 430, color: pal.text, whiteSpace: "nowrap", overflow: "hidden" }}>{label}</div>;
};

/** A small choice under the field: a glyph, a word, a chevron. */
const Choice: React.FC<{ glyph: GlyphName; label: string }> = ({ glyph, label }) => {
  const pal = usePal();
  return (
    <div style={{ height: CHOICE, display: "flex", alignItems: "center", gap: 7, fontSize: 13.5, fontWeight: 500, color: pal.text2, whiteSpace: "nowrap" }}>
      <Glyph name={glyph} size={15} color={pal.text2} />
      {label}
      <Glyph name="chevronDown" size={10} color={pal.text3} weight={2} />
    </div>
  );
};

const Mic: React.FC<{ color: string }> = ({ color }) => (
  <svg width="18" height="18" viewBox="0 0 18 18" style={{ display: "block" }}>
    <g fill="none" stroke={color} strokeWidth="1.5" strokeLinecap="round">
      <rect x="6.4" y="1.8" width="5.2" height="8.6" rx="2.6" />
      <path d="M3.7 8.4a5.3 5.3 0 0 0 10.6 0M9 13.7v2.6" />
    </g>
  </svg>
);

// ---------------------------------------------------------------- the conversation

/** What was asked in Files, and a plan for it. Its places are the photographs' of the same folder. */
const ASKED = "Plan a weekend here";
const PLAN: { day: string; stops: [string, string, string][] }[] = [
  { day: "Saturday", stops: [["10:00", "Coast walk", "from the cove to the cliffs"], ["13:00", "Lunch at the harbour", "a table outside"], ["16:30", "Lighthouse", "for the low sun"]] },
  { day: "Sunday", stops: [["09:30", "Dunes", "before the wind picks up"], ["12:00", "Boardwalk", "market until two"], ["15:00", "Home", "two hours by car"]] },
];
const PICTURES = ["Cove", "Cliffs"].map((n) => PHOTOS.findIndex((q) => q.name === n));

const OPENING = "Two easy days, planned around the tide";
/** The conversation's measures in a window (points): in a low one the photograph is smaller, so that the beginning of the answer can be seen under it. */
function talk(side: number, room: number, h: number) {
  const pad = clamp(room * 0.06, 18, 40), wide = room - 2 * pad, roomy = share(h, 420, 780);
  const w = Math.min(200, wide * 0.46, h * 0.335), y = TOOLBAR + lerp(11, 18, roomy);
  const bubble = y + w / RATIO + lerp(8, 9, roomy);
  return { left: side + pad, right: side + pad + wide, wide, pic: { x: side + pad + wide - w, y, w, h: w / RATIO }, bubble, answer: bubble + 38 + lerp(15, 24, roomy), gap: lerp(9, 18, roomy), foot: { x: side + pad - 6, y: h - 18 - 50, w: wide + 12, h: 50 } };
}
/** How many pieces the answer has while it comes: the words of its first line, the first day and its stops. */
const WORDS = OPENING.split(" ");
export const ANSWER_PIECES = { words: WORDS.length, day: WORDS.length, stops: PLAN[0].stops.length };

/** The answer as it comes, piece by piece, under what was sent; what has no room fades out over the field at the foot. */
const Reply: React.FC<{ at: ReturnType<typeof talk>; h: number; think: number; clock: number; told: number[] }> = ({ at, h, think, clock, told }) => {
  const pal = usePal();
  const piece = (n: number): React.CSSProperties => { const k = clamp(told[n] ?? 0); return { opacity: k, transform: `translateY(${((1 - k) * 6).toFixed(3)}px)` }; };
  const room = at.foot.y - 6 - at.answer;
  const mask = `linear-gradient(to top, transparent 0, #000 24px)`;
  return (
    <div style={{ position: "absolute", left: at.left, top: at.answer, width: at.wide, height: Math.min(room, h), overflow: "hidden", maskImage: mask, WebkitMaskImage: mask, fontSize: 15, lineHeight: "22px", letterSpacing: "-0.01em", color: pal.text, whiteSpace: "nowrap" }}>
      {think > 0.002 && (
        <svg width={48} height={22} viewBox="0 0 48 22" style={{ position: "absolute", left: 0, top: 0, opacity: think }}>
          {[0, 1, 2].map((i) => { const u = 0.5 + 0.5 * Math.sin((clock / 15) * 2 * Math.PI - i * 1.15); return <circle key={i} cx={5 + i * 13} cy={11.5 - 2.6 * u} r={3.9} fill={PLUM} opacity={0.35 + 0.5 * u} />; })}
        </svg>
      )}
      <div>{WORDS.map((word, i) => <span key={i} style={{ display: "inline-block", whiteSpace: "pre", ...piece(i) }}>{word}{i < WORDS.length - 1 ? " " : ""}</span>)}</div>
      <div style={{ marginTop: at.gap, fontSize: 18, lineHeight: "24px", fontWeight: 700, letterSpacing: "-0.015em", ...piece(ANSWER_PIECES.day) }}>{PLAN[0].day}</div>
      {PLAN[0].stops.map(([time, place, note], i) => (
        <div key={time} style={{ display: "flex", alignItems: "baseline", height: 32, marginTop: 1, ...piece(ANSWER_PIECES.day + 1 + i) }}>
          <span style={{ width: 58, flexShrink: 0, color: PLUM, fontWeight: 600, fontVariantNumeric: "tabular-nums" }}>{time}</span>
          <span style={{ fontWeight: 600 }}>{place}</span>
          <span style={{ marginLeft: 8, color: pal.text2 }}>{note}</span>
        </div>
      ))}
    </div>
  );
};

/** The page once the assistant has answered: what was sent at the right, the plan under it, the field for the next question at the foot. */
const Conversation: React.FC<{ x: number; room: number; h: number }> = ({ x, room, h }) => {
  const pal = usePal();
  const pad = clamp(room * 0.06, 18, 40), wide = room - 2 * pad, sent = Math.min(200, wide * 0.46), pic = (wide - 12) / 2;
  const button = (label: string, main: boolean) => (
    <div style={{ height: 32, padding: "0 15px", borderRadius: 16, display: "flex", alignItems: "center", fontSize: 13.5, fontWeight: 600, whiteSpace: "nowrap", background: main ? PLUM : pal.fill, color: main ? "#FFFFFF" : pal.text }}>{label}</div>
  );
  const picture = (i: number, w: number) => (
    <div key={i} style={{ position: "relative", width: w, height: w / RATIO, flexShrink: 0 }}>
      <Photo x={w / 2} y={w / RATIO / 2} w={w} i={i} />
    </div>
  );
  return (
    <>
      <div style={{ position: "absolute", left: x + pad, top: TOOLBAR + 18, width: wide, fontSize: 15, lineHeight: "22px", letterSpacing: "-0.01em", color: pal.text }}>
        <div style={{ display: "flex", flexDirection: "column", alignItems: "flex-end", gap: 9 }}>
          {picture(1, sent)}
          <div style={{ padding: "8px 15px", borderRadius: 19, background: plum(0.1), color: PLUM, fontWeight: 550 }}>{ASKED}</div>
        </div>
        <div style={{ marginTop: 24 }}>{OPENING}</div>
        {PLAN.map(({ day, stops }, d) => (
          <React.Fragment key={day}>
            <div style={{ marginTop: d ? 20 : 18, fontSize: 18, lineHeight: "24px", fontWeight: 700, letterSpacing: "-0.015em" }}>{day}</div>
            {stops.map(([time, place, note]) => (
              <div key={time} style={{ display: "flex", alignItems: "baseline", height: 32, marginTop: 1, whiteSpace: "nowrap" }}>
                <span style={{ width: 58, flexShrink: 0, color: PLUM, fontWeight: 600, fontVariantNumeric: "tabular-nums" }}>{time}</span>
                <span style={{ fontWeight: 600 }}>{place}</span>
                <span style={{ marginLeft: 8, color: pal.text2, overflow: "hidden", textOverflow: "ellipsis" }}>{note}</span>
              </div>
            ))}
            {d === 0 && <div style={{ display: "flex", gap: 12, marginTop: 14 }}>{PICTURES.map((i) => picture(i, pic))}</div>}
          </React.Fragment>
        ))}
        <div style={{ display: "flex", gap: 9, marginTop: 20 }}>
          {button("Save the plan", true)}
          {button("Show the route", false)}
        </div>
      </div>
      <div style={{ position: "absolute", left: x + pad - 6, top: h - 18 - 50, width: wide + 12, height: 50, borderRadius: 25, ...glass(pal, "panel"), background: FIELD, boxShadow: "0 0 0 0.75px rgba(14,24,48,0.13), 0 1px 3px rgba(14,24,48,0.06), 0 10px 30px rgba(14,24,48,0.09)", display: "flex", alignItems: "center", padding: "0 8px 0 18px", boxSizing: "border-box", fontSize: 15.5, color: "rgba(0,0,0,0.42)", whiteSpace: "nowrap" }}>
        <span style={{ flex: 1 }}>Ask, or drop a file here</span>
        <Mic color={pal.text2} />
        <div style={{ width: BUTTON, height: BUTTON, marginLeft: 12, borderRadius: BUTTON / 2, background: pal.fill, display: "flex", alignItems: "center", justifyContent: "center" }}>
          <svg width="16" height="16" viewBox="0 0 16 16" style={{ display: "block" }}>
            <path d="M8 13.2V3M3.6 7.2L8 2.8l4.4 4.4" fill="none" stroke="rgba(0,0,0,0.34)" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        </div>
      </div>
    </>
  );
};

export const AssistantApp: React.FC<AppProps> = ({ w, h, focused }) => {
  const pal = usePal();
  const s = React.useContext(AssistantContext);
  const p = plan(w, h, s.arrival);
  const go = s.sent ?? 0, gone = go > 0, at = talk(p.side, p.room, h);
  // The field on its way to the foot of the page, and what is in it with it.
  const mix = (a: Rect, b: Rect): Rect => ({ x: lerp(a.x, b.x, go), y: lerp(a.y, b.y, go), w: lerp(a.w, b.w, go), h: lerp(a.h, b.h, go) });
  const f = mix(p.field, at.foot), round = lerp(p.radius, 25, go), inset = lerp(12, 8, go);
  const lit = clamp(s.target), on = clamp(s.send) * (1 - clamp(go * 3)), away = 1 - clamp(go * 3.2);
  const named = !!s.answered || go > 0.45;
  const pic = mix(p.pic, at.pic);
  return (
    <>
      <div style={{ position: "absolute", inset: 0, background: pal.bg }}>
        <Wash />
      </div>
      <Sidebar w={p.side} focused={focused}>
        <div style={{ position: "absolute", left: 0, right: 0, top: 0, bottom: 52, overflow: "hidden", maskImage: "linear-gradient(to top, transparent 0, #000 26px)", WebkitMaskImage: "linear-gradient(to top, transparent 0, #000 26px)" }}>
          {DO.map(([glyph, label], i) => (
            <SideRow key={label} glyph={glyph} label={label} on={i === 0 && !named} color={i === 0 && !named ? PLUM : pal.text2} />
          ))}
          <SideHeading>Pinned</SideHeading>
          {PINNED.map((l) => (
            <Ask key={l} label={l} />
          ))}
          <SideHeading>Recent</SideHeading>
          {gone && <div style={{ position: "relative", height: (SIDE_ROW - 2) * clamp(go), overflow: "hidden", opacity: clamp(go * 1.6 - 0.5) }}><div style={{ position: "absolute", inset: "1px 10px", borderRadius: 8, background: "rgba(0,0,0,0.075)" }} /><Ask label="Weekend by the sea" /></div>}
          {s.answered && <div style={{ position: "relative" }}><div style={{ position: "absolute", inset: "1px 10px", borderRadius: 8, background: "rgba(0,0,0,0.075)" }} /><Ask label="Weekend by the sea" /></div>}
          {RECENT.map((l) => (
            <Ask key={l} label={l} />
          ))}
        </div>
        <div style={{ position: "absolute", left: 14, right: 12, bottom: 0, height: 52, display: "flex", alignItems: "center", gap: 9, fontSize: 13, fontWeight: 550, whiteSpace: "nowrap", borderTop: `1px solid ${pal.sep}` }}>
          <div style={{ width: 26, height: 26, borderRadius: 13, background: PLUM, color: "#FFFFFF", fontSize: 10.5, fontWeight: 650, letterSpacing: "0.02em", display: "flex", alignItems: "center", justifyContent: "center", flexShrink: 0 }}>SK</div>
          <span style={{ flex: 1 }}>Sam Keller</span>
          <Glyph name="chevronDown" size={11} color={pal.text3} weight={2} />
        </div>
      </Sidebar>

      <ToolbarGround bg="transparent" left={p.side} />
      {/* (Sent in the small window it has no title: Touch's pill lies over that place and would cut a long one. The sidebar names it.) */}
      <div style={{ position: "absolute", left: p.side + 20, right: 10, top: 0, height: TOOLBAR, display: "flex", alignItems: "center", opacity: focused ? 1 : QUIET }}>
        <span style={{ flex: 1, fontSize: 14.5, fontWeight: 700, color: pal.text, letterSpacing: "-0.01em", whiteSpace: "nowrap", opacity: gone ? clamp(1 - go * 4) : 1 }}>{s.answered ? "Weekend by the sea" : "New chat"}</span>
        <GlassButton glyph="ellipsis" />
      </div>

      {s.answered ? <Conversation x={p.side} room={p.room} h={h} /> : (
        <>
      <div style={{ position: "absolute", left: p.side, top: 0, width: p.room, transform: `translateY(${p.greeting.y - 14 * (1 - away)}px)`, opacity: away, textAlign: "center", fontSize: p.type, lineHeight: 1.2, fontWeight: 600, letterSpacing: "-0.022em", color: pal.text, whiteSpace: "nowrap" }}>Good morning, Sam</div>

      {/* The message field. Under a file it takes the app's colour: a firm edge, a tint, a soft light round it. */}
      <div style={{ position: "absolute", left: 0, top: 0, width: f.w, height: f.h, transform: `translate(${f.x}px, ${f.y}px) scale(${1 + 0.012 * lit})` }}>
        <div style={{ position: "absolute", inset: 0, borderRadius: round, ...glass(pal, "panel"), background: FIELD, boxShadow: "0 0 0 0.75px rgba(14,24,48,0.13), 0 1px 3px rgba(14,24,48,0.06), 0 10px 30px rgba(14,24,48,0.09)" }} />
        {lit > 0.001 && <div style={{ position: "absolute", inset: 0, borderRadius: p.radius, opacity: lit, background: plum(0.055), boxShadow: `inset 0 0 0 2.2px ${PLUM}, 0 0 0 5px ${plum(0.14)}, 0 10px 34px ${plum(0.18)}` }} />}
      </div>
      {!gone && <div style={{ position: "absolute", left: 0, top: 0, transform: `translate(${f.x + 17}px, ${p.line}px)`, height: LINE, display: "flex", alignItems: "center", fontSize: 16.5, letterSpacing: "-0.01em", whiteSpace: "nowrap" }}>
        <span style={{ color: s.text ? pal.text : pal.text3 }}>{s.text}</span>
        <div style={{ width: 2, height: 21, borderRadius: 1, marginLeft: 1, marginRight: 1, background: PLUM, opacity: s.caret && focused ? 1 : 0 }} />
        {!s.text && <span style={{ color: "rgba(0,0,0,0.42)" }}>Ask, or drop a file here</span>}
      </div>}
      {gone && <div style={{ position: "absolute", left: 0, top: 0, transform: `translate(${f.x + 18}px, ${f.y + f.h - 38}px)`, height: LINE, display: "flex", alignItems: "center", fontSize: 15.5, whiteSpace: "nowrap", color: "rgba(0,0,0,0.42)", opacity: clamp(go * 2.5 - 1.4) }}>Ask, or drop a file here</div>}
      <div style={{ position: "absolute", left: 0, top: 0, width: f.w - 2 * inset, height: BUTTON, transform: `translate(${f.x + inset}px, ${f.y + f.h - inset - BUTTON}px)`, display: "flex", alignItems: "center" }}>
        <div style={{ width: BUTTON, height: BUTTON, borderRadius: BUTTON / 2, background: pal.fill, display: "flex", alignItems: "center", justifyContent: "center", opacity: away }}>
          <Glyph name="plus" size={16} color={pal.text} weight={1.5} />
        </div>
        <div style={{ flex: 1 }} />
        <Mic color={pal.text2} />
        <div style={{ position: "relative", scale: s.pressed ? String(1 - 0.12 * s.pressed) : undefined, width: BUTTON, height: BUTTON, marginLeft: 12, borderRadius: BUTTON / 2, background: pal.fill, display: "flex", alignItems: "center", justifyContent: "center" }}>
          <div style={{ position: "absolute", inset: 0, borderRadius: "inherit", background: PLUM, opacity: on, scale: String(lerp(0.7, 1, clamp(s.send, 0, 1.15))), boxShadow: `0 2px 7px ${plum(0.35)}` }} />
          <svg width="16" height="16" viewBox="0 0 16 16" style={{ display: "block", position: "relative" }}>
            <path d="M8 13.2V3M3.6 7.2L8 2.8l4.4 4.4" fill="none" stroke={on > 0.5 ? "#FFFFFF" : "rgba(0,0,0,0.34)"} strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        </div>
      </div>

      {gone && <Reply at={at} h={h} think={s.think ?? 0} clock={s.clock ?? 0} told={s.told ?? []} />}
      {s.own && s.arrival > 0.001 && <Photo x={pic.x + pic.w / 2} y={pic.y + pic.h / 2} w={pic.w * (1 + 0.04 * s.seat)} lift={Math.max(0.7 * s.seat, gone ? 0.6 * Math.sin(Math.PI * clamp(go)) : 0)} />}
      {/* The line that was typed leaves the field as it stood there, and becomes the message under the photograph. */}
      {gone && (
        <div style={{ position: "absolute", left: 0, top: 0, transformOrigin: "0 50%", transform: `translate(${lerp(p.field.x + 17 - 15, at.right, go).toFixed(3)}px, ${lerp(p.line + LINE / 2 - 19, at.bubble, go).toFixed(3)}px) translateX(${(-100 * go).toFixed(3)}%) scale(${lerp(1.1, 1, go).toFixed(4)})`, padding: "8px 15px", borderRadius: 19, background: plum(0.1 * clamp(go * 1.6)), color: `color-mix(in srgb, ${PLUM} ${(100 * clamp(go)).toFixed(1)}%, ${pal.text})`, fontSize: 15, lineHeight: "22px", letterSpacing: "-0.01em", fontWeight: 400 + 150 * clamp(go), whiteSpace: "nowrap" }}>{s.text}</div>
      )}
      <div style={{ position: "absolute", left: 0, top: 0, width: p.field.w - 24, opacity: away, transform: `translate(${p.field.x + 12}px, ${p.choices + 14 * (1 - away)}px)`, display: "flex", justifyContent: "space-between" }}>
        <Choice glyph="folder" label="Weekend trips" />
        <Choice glyph="star" label="Thorough" />
      </div>
        </>
      )}
    </>
  );
};
