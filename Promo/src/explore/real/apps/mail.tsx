import React from "react";
import type { AppProps } from "../RealWindow";
import { Avatar, Glass, glass, GlassButton, Glyph, SideHeading, SideRow, Sidebar, Toolbar, TOOLBAR, usePal } from "../mac";

// A three-pane mail window: the floating mailbox sidebar, the message list and the open message,
// "Notes from the review" from Priya. The film's "now" is Thursday 17 December 2026, 10:24, so
// every message arrived before it. Below 760 px the sidebar goes, below 520 px the reading pane.
//
// The toolbar is plain and ends in a line, the list and the message start under it (mac.tsx, "the system's shape").

type Mail = { from: string; time: string; subject: string; preview: string; unread?: boolean; flagged?: boolean; attachment?: boolean };

const MAILS: Mail[] = [
  {
    from: "Priya Kamath",
    time: "09:12",
    subject: "Notes from the review",
    preview: "Hi Sam, hi Marco, thanks for walking us through the outline yesterday, here are a few notes from the review, with page numbers in the PDF",
    attachment: true,
  },
  {
    from: "Build bot",
    time: "08:40",
    subject: "Nightly finished",
    preview: "Build 1482 passed in 6 min 12 s: 214 tests, no failures, and the release notes and the archive are ready on the build server",
    unread: true,
  },
  {
    from: "Marco Bellini",
    time: "08:05",
    subject: "Re: outline for chapter 3",
    preview: "I moved the second example into a sidebar and it reads much better now, could you check page 41 against the reference?",
    unread: true,
    flagged: true,
  },
  {
    from: "City Library",
    time: "Yesterday",
    subject: "Your hold is ready",
    preview: "Working with Windows is ready to collect at the Central branch, and we will keep it for you until Monday 21 December",
    unread: true,
  },
  {
    from: "Ana Costa",
    time: "Monday",
    subject: "Lunch on Thursday?",
    preview: "There is a new place near the station that does very good soup, and 12:30 works for me, if it does for you: I can book a table",
  },
  {
    from: "Weekly Links",
    time: "Sunday",
    subject: "Five links for the week",
    preview: "On keeping a reference in view, a short history of the desktop, and why every window wants a place to go back to",
  },
  {
    from: "Priya Kamath",
    time: "12/12/2026",
    subject: "Agenda for Wednesday",
    preview: "Outline first, then the figures for chapter 2, and if we have time left over we can look at the cover drafts together",
    flagged: true,
  },
  {
    from: "June Okafor",
    time: "11/12/2026",
    subject: "Photos from the offsite",
    preview: "Finally sorted them! The shared album has about sixty photos, mostly of the whiteboard, and a few of the lake",
  },
  {
    from: "Marco Bellini",
    time: "10/12/2026",
    subject: "Figures for chapter 2",
    preview: "Here are the three figures as we discussed, though the second one still needs a caption and the axis labels are a bit small",
  },
];

const ORANGE = "#FF9500";
const YELLOW = "#F5B800";
const ellipsis: React.CSSProperties = { whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" };

export const MailApp: React.FC<AppProps> = ({ w, focused }) => {
  const pal = usePal();
  const side = w >= 760 ? 216 : 0;
  const reading = w >= 520;
  const listW = reading ? Math.round(Math.min(330, Math.max(250, (w - side) * 0.42))) : w - side;
  const room = w - side;
  const icon = (name: React.ComponentProps<typeof Glyph>["name"]) => <Glyph name={name} size={17} color={pal.text} />;
  return (
    <>
      <MessageList left={side} width={listW} focused={focused} />
      {reading && <Reader left={side + listW} />}
      {reading && <div style={{ position: "absolute", left: side + listW, top: TOOLBAR, bottom: 0, width: 1, background: pal.sep }} />}
      {side > 0 && (
        <Sidebar w={side} focused={focused} buttons={<GlassButton glyph="sidebar" />}>
          <SideHeading>Favourites</SideHeading>
          <SideRow glyph="tray" label="Inbox" count={3} on />
          <SideRow glyph="star" label="VIP" color={YELLOW} />
          <SideRow glyph="flag" label="Flagged" color={ORANGE} count={2} />
          <SideRow glyph="doc" label="Drafts" count={1} />
          <SideRow glyph="paperplane" label="Sent" />
          <SideRow glyph="archive" label="Archive" />
          <SideHeading>Work</SideHeading>
          <SideRow glyph="trash" label="Bin" />
          <SideRow glyph="folder" label="Book" />
          <SideRow glyph="folder" label="Invoices" />
          <SideRow glyph="folder" label="Newsletters" />
        </Sidebar>
      )}
      <Toolbar
        focused={focused}
        controls={side === 0}
        from={side ? side + 12 : 92}
        solid
        title="Inbox"
        // (One line in a zone: a closed pill covers the row's middle, and under an open one the lower half of a second line stuck out.)
        subtitle={room >= 1000 ? "1,284 messages, 3 unread" : undefined}
        right={
          <>
            <GlassButton glyph="compose" />
            {room >= 600 ? (
              <Glass>
                {icon("reply")}
                {icon("archive")}
                {icon("trash")}
                {icon("flag")}
              </Glass>
            ) : (
              room >= 520 && (
                <Glass>
                  {icon("archive")}
                  {icon("trash")}
                </Glass>
              )
            )}
            <GlassButton glyph="search" />
          </>
        }
      />
    </>
  );
};

/** The messages. */
const MessageList: React.FC<{ left: number; width: number; focused: boolean }> = ({ left, width, focused }) => (
  <div style={{ position: "absolute", left, width, top: TOOLBAR + 8, bottom: 0, overflow: "hidden" }}>
    {MAILS.map((m, i) => (
      <Message key={i} m={m} focused={focused} selected={i === 0} line={i > 1} />
    ))}
  </div>
);

const Message: React.FC<{ m: Mail; focused: boolean; selected?: boolean; line?: boolean }> = ({ m, focused, selected = false, line = false }) => {
  const pal = usePal();
  const on = selected && focused;
  const fg = on ? "#FFFFFF" : pal.text;
  const fg2 = on ? "rgba(255,255,255,0.84)" : pal.text2;
  return (
    <div style={{ position: "relative", margin: "0 10px", padding: "8px 11px 10px 22px", borderRadius: 8.5, background: selected ? (focused ? pal.accent : pal.selSoft) : undefined }}>
      {m.unread && <div style={{ position: "absolute", left: 7, top: 14, width: 9, height: 9, borderRadius: 5, background: on ? "#FFFFFF" : pal.accent }} />}
      <div style={{ display: "flex", alignItems: "center", gap: 6 }}>
        <span style={{ flex: 1, minWidth: 0, fontSize: 13, fontWeight: m.unread ? 700 : 600, color: fg, ...ellipsis }}>{m.from}</span>
        {m.attachment && <Glyph name="attachment" size={12} color={fg2} />}
        {m.flagged && <Glyph name="flag" size={12} color={on ? "#FFFFFF" : ORANGE} />}
        <span style={{ fontSize: 12, color: fg2, fontVariantNumeric: "tabular-nums", flexShrink: 0 }}>{m.time}</span>
      </div>
      <div style={{ fontSize: 12.5, color: fg, marginTop: 1, ...ellipsis }}>{m.subject}</div>
      <div style={{ fontSize: 12, lineHeight: "16px", color: fg2, marginTop: 1, display: "-webkit-box", WebkitLineClamp: 2, WebkitBoxOrient: "vertical", overflow: "hidden" }}>{m.preview}</div>
      {line && <div style={{ position: "absolute", left: 22, right: 0, top: 0, height: 1, background: pal.sep }} />}
    </div>
  );
};

const P: React.FC<{ children: React.ReactNode; style?: React.CSSProperties }> = ({ children, style }) => <p style={{ margin: "0 0 11px", ...style }}>{children}</p>;

const Reader: React.FC<{ left: number }> = ({ left }) => {
  const pal = usePal();
  const item = (n: number, text: string) => (
    <div style={{ display: "flex", gap: 6, marginBottom: 5 }}>
      <span style={{ width: 14, flexShrink: 0, textAlign: "right", fontVariantNumeric: "tabular-nums" }}>{n}</span>
      <span>{text}</span>
    </div>
  );
  return (
    <div style={{ position: "absolute", left, right: 0, top: 0, bottom: 0, overflow: "hidden", padding: `${TOOLBAR + 12}px 22px 0 21px`, boxSizing: "border-box" }}>
      <div style={{ display: "flex", gap: 11, alignItems: "flex-start" }}>
        <Avatar name="Priya Kamath" color={pal.dark ? "#6E6E73" : "#A2A2A7"} size={38} />
        <div style={{ flex: 1, minWidth: 0 }}>
          <div style={{ display: "flex", alignItems: "baseline", gap: 8 }}>
            <span style={{ flex: 1, minWidth: 0, fontSize: 14, fontWeight: 650, ...ellipsis }}>Priya Kamath</span>
            <span style={{ fontSize: 12, color: pal.text2, flexShrink: 0, fontVariantNumeric: "tabular-nums" }}>Today at 09:12</span>
          </div>
          <div style={{ fontSize: 13, fontWeight: 550, marginTop: 2, ...ellipsis }}>Notes from the review</div>
          <div style={{ fontSize: 12, color: pal.text2, marginTop: 2, ...ellipsis }}>
            To: <span style={{ color: pal.text }}>Sam Keller</span>, <span style={{ color: pal.text }}>Marco Bellini</span>
          </div>
        </div>
      </div>
      <div style={{ height: 1, background: pal.sep, margin: "12px 0 14px" }} />
      <div style={{ fontSize: 13, lineHeight: 1.5, color: pal.text, maxWidth: 560 }}>
        <P>Hi Sam, hi Marco,</P>
        <P>Thanks for walking us through the outline yesterday, here are a few notes from the review:</P>
        <div style={{ margin: "0 0 11px" }}>
          {item(1, "Chapter 3 is the strongest so far: keep the opening example, it does the work of a whole page")}
          {item(2, "The middle section makes the point about fixed places twice, so I would keep the figure and cut the second version")}
          {item(3, "Could the reading list move to the end of the chapter?")}
        </div>
        <P>The full notes are in the PDF, with page numbers, and I am happy to go through them at the 11:00 sync</P>
        <P style={{ marginBottom: 14 }}>Priya</P>
        <AttachmentChip />
        <div style={{ marginTop: 18, paddingLeft: 11, borderLeft: `2px solid ${pal.dark ? "rgba(255,255,255,0.18)" : "rgba(0,0,0,0.14)"}`, color: pal.text2 }}>
          <div style={{ marginBottom: 6 }}>On 16 Dec 2026, at 18:20, Marco Bellini wrote:</div>
          <div>Here is the new outline for chapter 3: I moved the reading list and split the long section in two, so let me know what you think before Thursday</div>
        </div>
      </div>
    </div>
  );
};

/** review-notes.pdf as Mail shows an attachment: a document icon with the file's name and size. */
const AttachmentChip: React.FC = () => {
  const pal = usePal();
  return (
    <div style={{ display: "inline-flex", alignItems: "center", gap: 10, padding: "7px 15px 7px 10px", borderRadius: 11, ...glass(pal) }}>
      <svg width="24" height="30" viewBox="0 0 24 30" style={{ display: "block", flexShrink: 0 }}>
        <path d="M2.5 1.5h12.5l6.5 6.5v19.5a1 1 0 0 1-1 1h-18a1 1 0 0 1-1-1V2.5a1 1 0 0 1 1-1z" fill="#FFFFFF" stroke="rgba(0,0,0,0.22)" strokeWidth="0.75" />
        <path d="M15 1.5V7a1 1 0 0 0 1 1h5.5" fill="#E9E9EC" stroke="rgba(0,0,0,0.22)" strokeWidth="0.75" />
        <rect x="3.5" y="17" width="17" height="7.5" rx="1.2" fill="#E5483B" />
        <text x="12" y="22.9" textAnchor="middle" fontSize="5.6" fontWeight="700" fill="#FFFFFF" fontFamily="system-ui, sans-serif" letterSpacing="0.2">
          PDF
        </text>
      </svg>
      <div style={{ whiteSpace: "nowrap" }}>
        <div style={{ fontSize: 12.5, fontWeight: 550, color: pal.text }}>review-notes.pdf</div>
        <div style={{ fontSize: 11, color: pal.text2, marginTop: 1 }}>84 KB</div>
      </div>
    </div>
  );
};
