import React from "react";
import type { AppProps } from "../RealWindow";
import { Avatar, Glass, glass, GlassButton, Glyph, SideHeading, SideRow, SIDE_ROW, Sidebar, Toolbar, usePal, type Pal } from "../mac";
import { useLook } from "../look";

// A team chat window: the channel list in the sidebar, #chapter-3 open with this
// morning's talk about the review and the outline, a shared PDF, the message field and Marco typing.
// Messages sit on the field and run up to the toolbar's line; the title stands on plain white at every size of the window. The film's "now" is Thursday 17 December 2026, 10:24. Below 600 px the sidebar goes.

const PEOPLE = {
  priya: { name: "Priya Kamath", color: "#C2603E" },
  marco: { name: "Marco Bellini", color: "#3D7DB8" },
  sam: { name: "Sam Keller", color: "#5E8C4A" },
  ana: { name: "Ana Costa", color: "#9A5BB5" },
  june: { name: "June Okafor", color: "#B8862F" },
};
type Who = keyof typeof PEOPLE;

type Message = { who: Who; time: string; text: string; file?: boolean; replies?: string };

const YESTERDAY: Message[] = [
  { who: "june", time: "15:48", text: "Thanks for the review, everyone! I've updated figure 3.2 so the bars start at zero" },
  { who: "ana", time: "16:02", text: "Much clearer! Can we use the same colours in chapter 2?" },
  { who: "june", time: "16:05", text: "Yes, I'll do those tomorrow morning" },
  { who: "marco", time: "18:22", text: "New outline for chapter 3 is in your inboxes: reading list moved, long section split in two" },
];

const MESSAGES: Message[] = [
  { who: "priya", time: "09:14", text: "Sent my notes from yesterday's review to you both, short version: the outline works, and chapter 3 is the strongest so far" },
  { who: "priya", time: "09:15", text: "The middle section makes the point about fixed places twice, so I'd keep the figure and cut the second example", replies: "2 replies" },
  { who: "marco", time: "09:26", text: "Agreed! Did the new outline land? I moved the reading list to the end" },
  { who: "sam", time: "09:31", text: "Yes, it reads much better! Chapter 3 is still the long one, but the opening is tighter now" },
  { who: "marco", time: "09:38", text: "Send me the reference when you can? I want to check page 41 against the figure" },
  { who: "sam", time: "09:41", text: "It's the PDF on my left, here you go", file: true },
  { who: "priya", time: "09:44", text: "Perfect, thanks! Let's go through the rest at the 11:00 sync" },
];

/** The app's own colour: its icon's violet. */
const VIOLET = "#7A4FD0";
/** The channel list's width, and the window's from which it shows. */
export const CHANNELS_W = 216;
const CHANNELS_FROM = 600;

const ellipsis: React.CSSProperties = { whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" };

/** The toolbar's title and buttons, also for the scene that draws the toolbar itself (v5/win.tsx, ChatInside). `room`: the width beside the channel list. */
export const chatBar = (room: number, soft: string, ink: string, shown = 1) => ({
  title: (
    <span style={{ display: "inline-flex", alignItems: "center", gap: 3, opacity: shown }}>
      <Glyph name="hash" size={14} color={soft} weight={1.6} />
      chapter-3
    </span>
  ),
  // (Short, so that it ends before a pill in the middle of the zone, which would cut the rest of the line.)
  subtitle: <span style={{ opacity: shown }}>5 members</span>,
  right: (
    <Glass>
      {(room >= 460 ? (["person", "bell", "search"] as const) : (["search", "info"] as const)).map((g) => (
        <Glyph key={g} name={g} size={17} color={ink} />
      ))}
    </Glass>
  ),
});

/** The message field and the line under it: how far they reach up from the window's bottom edge. */
const FIELD = 78;
const TYPING = 26;

export const ChatApp: React.FC<AppProps> = ({ w, h, focused, t }) => {
  const pal = usePal();
  const side = w >= CHANNELS_FROM ? CHANNELS_W : 0;
  return (
    <>
      <Talk left={side} height={h - FIELD - TYPING} />
      {side > 0 && (
        <Sidebar w={side} focused={focused}>
          <ChannelList />
        </Sidebar>
      )}
      <Toolbar focused={focused} solid controls={side === 0} from={side ? side + 12 : 92} {...chatBar(w - side, pal.text2, pal.text)} />
      <Composer left={side + 12} height={FIELD} bottom={TYPING} />
      <Typing left={side + 18} t={t} />
    </>
  );
};

/** All messages, their last one just above the field; what does not fit runs out at the window's top edge. */
const Talk: React.FC<{ left: number; height: number }> = ({ left, height }) => {
  // With the cut's short lines the last words of a message stood alone right under the title: a little more room at the foot takes
  // them away, in the full height and in half of it (and evenly between, while the window changes from one to the other).
  const foot = useLook()?.chatMeasure ? 30 + 11 * Math.min(1, Math.max(0, (height - 320) / 440)) : 10;
  return (
  <div style={{ position: "absolute", left, right: 0, top: 0, height, overflow: "hidden", display: "flex", flexDirection: "column", justifyContent: "flex-end", padding: `0 18px ${foot}px`, boxSizing: "border-box" }}>
    {(
      [
        ["Yesterday", YESTERDAY],
        ["Today", MESSAGES],
      ] as const
    ).map(([day, list]) => (
      <React.Fragment key={day}>
        <DayDivider label={day} />
        {list.map((m, i) => (
          <Post key={i} m={m} first={i === 0 || list[i - 1].who !== m.who} />
        ))}
      </React.Fragment>
    ))}
  </div>
  );
};

const DayDivider: React.FC<{ label: string }> = ({ label }) => {
  const pal = usePal();
  return (
    <div style={{ position: "relative", height: 24, margin: "6px 0 2px", flexShrink: 0 }}>
      <div style={{ position: "absolute", left: 0, right: 0, top: 12, height: 1, background: pal.sep }} />
      <div
        style={{
          position: "absolute",
          left: "50%",
          top: 1,
          translate: "-50% 0",
          height: 22,
          padding: "0 11px",
          borderRadius: 11,
          ...glass(pal, "panel"),
          boxShadow: `0 0 0 0.75px rgba(14,24,48,${pal.dark ? 0.5 : 0.13}), 0 1px 3px rgba(14,24,48,0.09)`,
          fontSize: 11.5,
          fontWeight: 600,
          color: pal.text2,
          display: "flex",
          alignItems: "center",
        }}
      >
        {label}
      </div>
    </div>
  );
};

const Post: React.FC<{ m: Message; first: boolean }> = ({ m, first }) => {
  const pal = usePal();
  // The studio cut's cap on the line length (look.tsx, `chatMeasure`); undefined everywhere else.
  const measure = useLook()?.chatMeasure;
  const p = PEOPLE[m.who];
  return (
    <div style={{ display: "flex", gap: 10, marginTop: first ? 11 : 3, flexShrink: 0 }}>
      <div style={{ width: 34, flexShrink: 0 }}>{first && <Avatar name={p.name} color={p.color} size={34} />}</div>
      <div style={{ flex: 1, minWidth: 0 }}>
        {first && (
          <div style={{ display: "flex", alignItems: "baseline", gap: 7, marginBottom: 1 }}>
            <span style={{ fontSize: 13, fontWeight: 700, color: pal.text, ...ellipsis }}>{p.name}</span>
            <span style={{ fontSize: 11.5, color: pal.text2, fontVariantNumeric: "tabular-nums", flexShrink: 0 }}>{m.time}</span>
          </div>
        )}
        <div style={{ fontSize: 13, lineHeight: 1.42, color: pal.text, maxWidth: measure }}>{m.text}</div>
        {m.file && <FileCard />}
        {m.replies && (
          <div style={{ display: "flex", alignItems: "center", gap: 6, marginTop: 5, fontSize: 12 }}>
            <Avatar name="Marco" color={PEOPLE.marco.color} size={18} />
            <Avatar name="Sam" color={PEOPLE.sam.color} size={18} />
            <span style={{ color: pal.link, fontWeight: 600 }}>{m.replies}</span>
            <span style={{ color: pal.text2, ...ellipsis }}>Last reply at 09:29</span>
          </div>
        )}
      </div>
    </div>
  );
};

/** A larger sheet of glass lying on the talk: the thicker glass (the thin one is uneven over so much white), with a control's short shadow. */
const FLAT = (pal: Pal): React.CSSProperties => ({ ...glass(pal, "panel"), boxShadow: `0 0 0 0.75px rgba(14,24,48,${pal.dark ? 0.5 : 0.13}), 0 1px 2px rgba(14,24,48,0.06), 0 4px 14px rgba(14,24,48,0.07)` });

/** The PDF Sam shared: a card with a document icon, the name and the size. */
const FileCard: React.FC = () => {
  const pal = usePal();
  return (
    <div
      style={{
        display: "flex",
        alignItems: "center",
        gap: 10,
        marginTop: 6,
        maxWidth: 300,
        padding: "7px 13px 7px 9px",
        borderRadius: 15,
        ...FLAT(pal),
      }}
    >
      <div style={{ width: 34, height: 40, borderRadius: 7, background: "#E5483B", display: "flex", alignItems: "center", justifyContent: "center", flexShrink: 0 }}>
        <span style={{ fontSize: 9.5, fontWeight: 700, color: "#FFFFFF", letterSpacing: "0.03em" }}>PDF</span>
      </div>
      <div style={{ minWidth: 0 }}>
        <div style={{ fontSize: 13, fontWeight: 600, color: pal.text, ...ellipsis }}>Reference.pdf</div>
        <div style={{ fontSize: 11.5, color: pal.text2, marginTop: 1, ...ellipsis }}>212 pages · 2.4 MB</div>
      </div>
    </div>
  );
};

/** The message field: a sheet of glass floating over the foot of the talk, with the tinted send button. */
const Composer: React.FC<{ left: number; height: number; bottom: number }> = ({ left, height, bottom }) => {
  const pal = usePal();
  return (
    <div style={{ position: "absolute", left, right: 12, bottom, height, borderRadius: 24, padding: "12px 9px 9px", display: "flex", flexDirection: "column", justifyContent: "space-between", ...FLAT(pal) }}>
      <div style={{ fontSize: 13, color: pal.dark ? pal.text3 : "rgba(0,0,0,0.40)", padding: "0 8px", ...ellipsis }}>Message #chapter-3</div>
      <div style={{ display: "flex", alignItems: "center", gap: 14 }}>
        <GlassButton glyph="plus" size={28} />
        <Glyph name="textformat" size={17} color={pal.text} />
        <Glyph name="attachment" size={16} color={pal.text} />
        <div style={{ flex: 1 }} />
        <GlassButton glyph="paperplane" size={30} tint={VIOLET} />
      </div>
    </div>
  );
};

/** "Marco is typing…" under the composer: three dots that brighten in turn, slowly. */
const Typing: React.FC<{ left: number; t: number }> = ({ left, t }) => {
  const pal = usePal();
  return (
    <div style={{ position: "absolute", left, right: 14, bottom: 5, height: 16, display: "flex", alignItems: "center", gap: 7, fontSize: 11.5, color: pal.text2, whiteSpace: "nowrap" }}>
      <div style={{ display: "flex", gap: 2.5 }}>
        {[0, 1, 2].map((k) => {
          const phase = (t / 40 - k / 6) * Math.PI * 2;
          return <div key={k} style={{ width: 4.5, height: 4.5, borderRadius: 3, background: pal.text2, opacity: 0.35 + 0.5 * (0.5 - 0.5 * Math.cos(phase)) }} />;
        })}
      </div>
      <span>
        <b style={{ fontWeight: 650, color: pal.text }}>Marco</b> is typing…
      </span>
    </div>
  );
};

// ---------------------------------------------------------------- sidebar

const ChanRow: React.FC<{ label: string; on?: boolean; unread?: boolean; badge?: number }> = ({ label, on, unread, badge }) => {
  const pal = usePal();
  return (
    <SideRow label={label} on={on || undefined} icon={<Glyph name="hash" size={15} color={VIOLET} weight={1.5} style={{ margin: "0 1px" }} />} end={<>{badge !== undefined && <Badge n={badge} />}{unread && badge === undefined && <div style={{ width: 7, height: 7, borderRadius: 4, background: pal.dark ? pal.text2 : VIOLET }} />}</>} />
  );
};

const Badge: React.FC<{ n: number }> = ({ n }) => {
  return (
    <span style={{ minWidth: 18, height: 18, padding: "0 5px", boxSizing: "border-box", borderRadius: 9, background: VIOLET, color: "#FFFFFF", fontSize: 11, fontWeight: 650, display: "flex", alignItems: "center", justifyContent: "center", fontVariantNumeric: "tabular-nums" }}>
      {n}
    </span>
  );
};

const DmRow: React.FC<{ who: Who; online?: boolean; unread?: number }> = ({ who, online, unread }) => {
  const pal = usePal();
  const p = PEOPLE[who];
  return (
    <div style={{ height: SIDE_ROW, margin: "0 10px", padding: "0 9px 0 6px", display: "flex", alignItems: "center", gap: 7, fontSize: 13, whiteSpace: "nowrap" }}>
      <div style={{ position: "relative", flexShrink: 0 }}>
        <Avatar name={p.name.split(" ")[0]} color={p.color} size={18} />
        <div
          style={{
            position: "absolute",
            right: -2,
            bottom: -2,
            width: 8,
            height: 8,
            borderRadius: 4,
            background: online ? "#30B158" : (pal.dark ? pal.sidebar : "#ECEDF0"),
            boxShadow: `0 0 0 1.5px ${(pal.dark ? pal.sidebar : "#ECEDF0")}${online ? "" : `, inset 0 0 0 1.2px ${pal.text3}`}`,
          }}
        />
      </div>
      <span style={{ flex: 1, overflow: "hidden", textOverflow: "ellipsis", fontWeight: unread ? 650 : 450, color: pal.text }}>{p.name}</span>
      {unread !== undefined && <Badge n={unread} />}
    </div>
  );
};

/** What the sidebar holds. */
export const ChannelList: React.FC = () => {
  const pal = usePal();
  return (
    <>
      <div style={{ display: "flex", alignItems: "center", gap: 4, padding: "0 16px 8px", whiteSpace: "nowrap" }}>
        <span style={{ fontSize: 14, fontWeight: 700, color: pal.text }}>Fieldwork</span>
        <Glyph name="chevronDown" size={11} color={pal.text2} weight={1.7} />
        <div style={{ flex: 1 }} />
        <Glyph name="compose" size={16} color={pal.text} />
      </div>
      <SideRow glyph="bubble" label="Threads" color={VIOLET} />
      <SideRow glyph="bell" label="Activity" color={VIOLET} />
      <SideHeading>Channels</SideHeading>
      <ChanRow label="chapter-3" on />
      <ChanRow label="design" unread />
      <ChanRow label="general" />
      <ChanRow label="launch" unread badge={2} />
      <ChanRow label="reading-list" />
      <SideHeading>Direct messages</SideHeading>
      <DmRow who="marco" online unread={1} />
      <DmRow who="priya" online />
      <DmRow who="ana" />
      <DmRow who="june" online />
    </>
  );
};
