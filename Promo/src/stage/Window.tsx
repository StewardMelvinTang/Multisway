import React from "react";
import { useT } from "../lib/time";
import { FONT, MONO, UI, C, ACCENT } from "../theme";
import { WINDOW_RADIUS, type Rect } from "../lib/layout";
import { APPS, type Kind } from "./apps";

export type WinProps = {
  kind: Kind;
  rect: Rect;
  z: number;
  focused?: boolean;
  opacity?: number;
  /** Square top corners: the window sits directly under a tab bar strip, so the two read as one shape. */
  squareTop?: boolean;
  /** Pop-in scale for windows that open. */
  scale?: number;
  /** 0…1: picked up by the pointer (slightly larger, deeper shadow). */
  lift?: number;
  /** Rotation in degrees, e.g. inertia while dragged. */
  tilt?: number;
  /** Blur in px (depth of field in the launch cut's 3D views). */
  blur?: number;
  /** 0…1: darkened, for windows deep in a pile. */
  shade?: number;
};

const TITLE_BAR = 30;

export const Window: React.FC<WinProps> = ({ kind, rect, z, focused = false, opacity = 1, squareTop = false, scale = 1, lift = 0, tilt = 0, blur = 0, shade = 0 }) => {
  const r = WINDOW_RADIUS;
  return (
    <div
      style={{
        position: "absolute",
        left: rect.x,
        top: rect.y,
        width: rect.w,
        height: rect.h,
        zIndex: z,
        opacity,
        scale: String(scale * (1 + 0.016 * lift)),
        rotate: tilt ? `${tilt}deg` : undefined,
        borderRadius: squareTop ? `0 0 ${r}px ${r}px` : r,
        background: UI.windowChrome,
        boxShadow: lift > 0
          ? `0 ${24 + 26 * lift}px ${60 + 50 * lift}px rgba(0,0,0,${0.55 + 0.1 * lift}), 0 ${6 + 8 * lift}px ${18 + 12 * lift}px rgba(0,0,0,0.35), 0 0 0 0.5px rgba(0,0,0,0.7)`
          : focused
            ? "0 24px 60px rgba(0,0,0,0.55), 0 6px 18px rgba(0,0,0,0.35), 0 0 0 0.5px rgba(0,0,0,0.7)"
            : "0 12px 32px rgba(0,0,0,0.42), 0 0 0 0.5px rgba(0,0,0,0.6)",
        overflow: "hidden",
        fontFamily: FONT,
        filter: blur > 0.05 ? `blur(${blur}px)` : undefined,
      }}
    >
      <TitleBar kind={kind} focused={focused} />
      <div style={{ position: "absolute", left: 0, right: 0, top: TITLE_BAR, bottom: 0, overflow: "hidden" }}>
        {kind === "pdf" && <PdfContent />}
        {kind === "browser" && <BrowserContent />}
        {kind === "notes" && <NotesContent />}
        {kind === "terminal" && <TerminalContent />}
        {kind === "mail" && <MailContent />}
        {kind === "sheet" && <SheetContent />}
        {kind === "chat" && <ChatContent />}
        {kind === "calendar" && <CalendarContent />}
        {kind === "code" && <CodeContent />}
        {kind === "gallery" && <GalleryContent />}
        {kind === "player" && <PlayerContent />}
        {kind === "map" && <MapContent />}
        {kind === "design" && <DesignContent />}
      </div>
      {shade > 0 && <div style={{ position: "absolute", inset: 0, background: `rgba(6,10,18,${shade})`, pointerEvents: "none" }} />}
      <div
        style={{
          position: "absolute",
          inset: 0,
          borderRadius: "inherit",
          boxShadow: `inset 0 0 0 1px ${UI.windowBorder}`,
          pointerEvents: "none",
        }}
      />
    </div>
  );
};

const TitleBar: React.FC<{ kind: Kind; focused: boolean }> = ({ kind, focused }) => {
  // Neutral window controls: three plain dots, no system colours.
  const dot = focused ? "rgba(244,247,251,0.30)" : "rgba(244,247,251,0.16)";
  return (
    <div
      style={{
        position: "absolute",
        left: 0,
        right: 0,
        top: 0,
        height: TITLE_BAR,
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        borderBottom: "1px solid rgba(0,0,0,0.35)",
        background: kind === "terminal" ? "#161E2D" : UI.windowChrome,
      }}
    >
      <div style={{ position: "absolute", left: 12, top: 10, display: "flex", gap: 7 }}>
        {[0, 1, 2].map((i) => (
          <div key={i} style={{ width: 10, height: 10, borderRadius: 5, background: dot }} />
        ))}
      </div>
      <div
        style={{
          fontSize: 12.5,
          fontWeight: 600,
          color: focused ? UI.titleFocused : UI.titleBlurred,
          letterSpacing: "-0.005em",
          whiteSpace: "nowrap",
        }}
      >
        {APPS[kind].title}
      </div>
    </div>
  );
};

const Bar: React.FC<{ w: string; c: string; h?: number; mb?: number }> = ({ w, c, h = 6, mb = 8 }) => (
  <div style={{ width: w, height: h, borderRadius: h / 2, background: c, marginBottom: mb }} />
);

const PdfContent: React.FC = () => (
  <div style={{ position: "absolute", inset: 0, background: "#2A3243" }}>
    <div
      style={{
        position: "absolute",
        left: 18,
        right: 18,
        top: 16,
        bottom: -40,
        background: "#F7F8FA",
        borderRadius: 4,
        padding: "34px 9% 0",
        boxShadow: "0 2px 10px rgba(0,0,0,0.35)",
        overflow: "hidden",
      }}
    >
      <div style={{ fontSize: 9.5, fontWeight: 700, letterSpacing: "0.14em", color: C.slate500, marginBottom: 10 }}>CHAPTER 3</div>
      <div style={{ fontSize: 22, fontWeight: 700, color: C.ink900, letterSpacing: "-0.02em", marginBottom: 18, whiteSpace: "nowrap" }}>
        Reading beside your work
      </div>
      {["100%", "97%", "99%", "92%", "95%", "58%"].map((w, i) => (
        <Bar key={i} w={w} c="#C9D2DE" />
      ))}
      <div
        style={{
          margin: "18px 0 18px",
          height: 120,
          borderRadius: 6,
          background: "#E9EFF8",
          display: "flex",
          alignItems: "flex-end",
          gap: "6%",
          padding: "16px 8% 14px",
        }}
      >
        {[42, 66, 54, 88, 72].map((h, i) => (
          <div key={i} style={{ flex: 1, height: h, borderRadius: 3, background: i === 3 ? C.blue600 : "#9DB6E6" }} />
        ))}
      </div>
      {["98%", "100%", "94%", "96%", "88%", "99%", "70%", "97%", "93%", "100%", "64%"].map((w, i) => (
        <Bar key={i} w={w} c="#C9D2DE" />
      ))}
    </div>
  </div>
);

const BrowserContent: React.FC = () => (
  <div style={{ position: "absolute", inset: 0, background: "#FFFFFF" }}>
    <div
      style={{
        height: 38,
        background: UI.windowChrome,
        display: "flex",
        alignItems: "center",
        padding: "0 12px",
        gap: 12,
        borderBottom: "1px solid rgba(0,0,0,0.4)",
      }}
    >
      <div style={{ color: UI.titleBlurred, fontSize: 17, fontWeight: 500, display: "flex", gap: 14 }}>
        <span>‹</span>
        <span>›</span>
      </div>
      <div
        style={{
          flex: 1,
          maxWidth: 360,
          margin: "0 auto",
          height: 24,
          borderRadius: 7,
          background: "rgba(255,255,255,0.08)",
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          fontSize: 11.5,
          color: UI.titleFocused,
        }}
      >
        example.com/docs
      </div>
      <div style={{ width: 40 }} />
    </div>
    <div style={{ padding: "0 7%" }}>
      <div style={{ display: "flex", alignItems: "center", height: 50, gap: 22, borderBottom: "1px solid #E7ECF3" }}>
        <div style={{ fontSize: 15, fontWeight: 750, color: C.ink900 }}>Docs</div>
        {["Guides", "Reference", "Examples"].map((t) => (
          <div key={t} style={{ fontSize: 12, color: C.slate700 }}>
            {t}
          </div>
        ))}
      </div>
      <div style={{ fontSize: 30, fontWeight: 750, color: C.ink900, letterSpacing: "-0.025em", margin: "30px 0 14px", whiteSpace: "nowrap" }}>
        Getting started
      </div>
      {["86%", "92%", "60%"].map((w, i) => (
        <Bar key={i} w={w} c="#D6DEE9" h={7} mb={10} />
      ))}
      <div style={{ display: "flex", gap: 14, marginTop: 26 }}>
        {[0, 1, 2].map((i) => (
          <div key={i} style={{ flex: 1, height: 120, borderRadius: 10, border: "1px solid #E3E9F1", padding: 14, background: "#FAFBFD" }}>
            <div style={{ width: 26, height: 26, borderRadius: 7, background: i === 0 ? "#DCE8FD" : "#EEF2F7", marginBottom: 14 }} />
            <Bar w="80%" c="#C9D3E1" />
            <Bar w="60%" c="#DDE4EE" />
          </div>
        ))}
      </div>
      <div style={{ marginTop: 26 }}>
        {["94%", "88%", "97%", "72%", "90%", "95%", "60%"].map((w, i) => (
          <Bar key={i} w={w} c="#E0E6EF" h={7} mb={10} />
        ))}
      </div>
    </div>
  </div>
);

const NOTES = [
  { t: "Keep the reference on the left", done: true },
  { t: "Outline the chapter", done: true },
  { t: "Collect three examples", done: false },
  { t: "Try the tab bar style", done: false },
  { t: "Draft the summary", done: false },
];

const NotesContent: React.FC = () => (
  <div style={{ position: "absolute", inset: 0, background: "#1A2130", padding: "26px 28px" }}>
    <div style={{ fontSize: 11, color: C.slate400, marginBottom: 6 }}>Today</div>
    <div style={{ fontSize: 26, fontWeight: 750, color: C.mist50, letterSpacing: "-0.02em", marginBottom: 20 }}>Ideas</div>
    {NOTES.map((n) => (
      <div key={n.t} style={{ display: "flex", alignItems: "center", gap: 11, marginBottom: 14, whiteSpace: "nowrap" }}>
        <div
          style={{
            width: 16,
            height: 16,
            borderRadius: 8,
            flexShrink: 0,
            border: n.done ? "none" : "1.5px solid rgba(244,247,251,0.35)",
            background: n.done ? "#E8B53A" : "transparent",
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
          }}
        >
          {n.done && (
            <svg width="10" height="10" viewBox="0 0 16 16">
              <path d="M3.5 8.5l3 3 6-7" fill="none" stroke="#1A2130" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" />
            </svg>
          )}
        </div>
        <div style={{ fontSize: 14, color: n.done ? "rgba(244,247,251,0.5)" : "rgba(244,247,251,0.9)" }}>{n.t}</div>
      </div>
    ))}
    <div style={{ marginTop: 18 }}>
      {["90%", "84%", "62%"].map((w, i) => (
        <Bar key={i} w={w} c="rgba(244,247,251,0.12)" h={7} mb={11} />
      ))}
    </div>
  </div>
);

const TerminalContent: React.FC = () => {
  const frame = Math.floor(useT());
  const lines: [string, string][] = [
    ["$ ", "ls"],
    ["", "notes.md   outline.txt   references/"],
    ["$ ", "head -3 outline.txt"],
    ["", "1. Keep a reference in view"],
    ["", "2. Stack the working windows"],
    ["", "3. Switch with a tab"],
    ["$ ", "wc -w notes.md"],
    ["", "    1248 notes.md"],
  ];
  return (
    <div style={{ position: "absolute", inset: 0, background: "#0D131F", padding: "16px 18px", fontFamily: MONO, fontSize: 13, lineHeight: "21px" }}>
      {lines.map(([p, t], i) => (
        <div key={i} style={{ whiteSpace: "pre", color: p ? "rgba(244,247,251,0.92)" : "rgba(191,211,245,0.62)" }}>
          <span style={{ color: ACCENT }}>{p}</span>
          {t}
        </div>
      ))}
      <div style={{ whiteSpace: "pre", color: "rgba(244,247,251,0.92)" }}>
        <span style={{ color: ACCENT }}>$ </span>
        <span style={{ display: "inline-block", width: 8, height: 15, verticalAlign: -2, background: Math.floor(frame / 15) % 2 === 0 /* 30-frame period divides every loop length */ ? "rgba(244,247,251,0.8)" : "transparent" }} />
      </div>
    </div>
  );
};

// ---------------------------------------------------------------- stand-ins added for the launch cut

const MAILS: [string, string, boolean][] = [
  ["Priya", "Notes from the review", true],
  ["Build bot", "Nightly finished", false],
  ["Marco", "Re: outline for chapter 3", false],
  ["Library", "Your hold is ready", false],
  ["Ana", "Lunch on Thursday?", false],
  ["Newsletter", "Five links for the week", false],
];

const MailContent: React.FC = () => (
  <div style={{ position: "absolute", inset: 0, background: "#F6F8FC", display: "flex" }}>
    <div style={{ width: "42%", minWidth: 190, borderRight: "1px solid #E1E7F0", background: "#FFFFFF" }}>
      {MAILS.map(([from, subject, on], i) => (
        <div key={i} style={{ padding: "11px 14px", borderBottom: "1px solid #EEF2F7", background: on ? "#E8EDFF" : "transparent", whiteSpace: "nowrap", overflow: "hidden" }}>
          <div style={{ display: "flex", alignItems: "center", gap: 7 }}>
            {i < 2 && <div style={{ width: 7, height: 7, borderRadius: 4, background: "#4B59D6", flexShrink: 0 }} />}
            <div style={{ fontSize: 12.5, fontWeight: 700, color: C.ink900 }}>{from}</div>
          </div>
          <div style={{ fontSize: 11.5, color: C.slate700, marginTop: 3 }}>{subject}</div>
        </div>
      ))}
    </div>
    <div style={{ flex: 1, padding: "20px 22px", overflow: "hidden" }}>
      <div style={{ fontSize: 18, fontWeight: 750, color: C.ink900, letterSpacing: "-0.02em", marginBottom: 6, whiteSpace: "nowrap" }}>Notes from the review</div>
      <div style={{ fontSize: 11, color: C.slate500, marginBottom: 18 }}>Priya · 9:12</div>
      {["96%", "88%", "92%", "54%"].map((w, i) => (
        <Bar key={i} w={w} c="#D3DBE8" h={7} mb={10} />
      ))}
      <div style={{ height: 14 }} />
      {["90%", "97%", "70%"].map((w, i) => (
        <Bar key={i} w={w} c="#D3DBE8" h={7} mb={10} />
      ))}
    </div>
  </div>
);

const SHEET_ROWS = ["Rent", "Tools", "Travel", "Books", "Hosting", "Coffee", "Printing", "Misc"];

const SheetContent: React.FC = () => (
  <div style={{ position: "absolute", inset: 0, background: "#FFFFFF", fontSize: 11.5, color: C.ink900 }}>
    <div style={{ display: "flex", height: 26, background: "#E7F6ED", borderBottom: "1px solid #CFE8DA", fontWeight: 700 }}>
      {["Item", "Plan", "Spent", "Left"].map((h, i) => (
        <div key={h} style={{ flex: i === 0 ? 1.6 : 1, padding: "0 10px", display: "flex", alignItems: "center", borderRight: "1px solid #D6EBDF" }}>{h}</div>
      ))}
    </div>
    {SHEET_ROWS.map((r, i) => (
      <div key={r} style={{ display: "flex", height: 25, borderBottom: "1px solid #EDF1F5", background: i === 2 ? "#F1FAF5" : "transparent" }}>
        <div style={{ flex: 1.6, padding: "0 10px", display: "flex", alignItems: "center", borderRight: "1px solid #EDF1F5" }}>{r}</div>
        {[0, 1, 2].map((k) => (
          <div key={k} style={{ flex: 1, padding: "0 10px", display: "flex", alignItems: "center", borderRight: "1px solid #EDF1F5" }}>
            <div style={{ width: `${38 + ((i * 29 + k * 17) % 46)}%`, height: 6, borderRadius: 3, background: k === 2 ? "#8FD3AD" : "#CBD5E2" }} />
          </div>
        ))}
      </div>
    ))}
    <div style={{ display: "flex", alignItems: "flex-end", gap: "3.5%", height: 96, margin: "18px 12px 0", padding: "12px 5% 10px", borderRadius: 8, background: "#F3F7FA" }}>
      {[52, 70, 44, 82, 60, 36, 74, 58].map((h, i) => (
        <div key={i} style={{ flex: 1, height: `${h}%`, borderRadius: 3, background: i === 3 ? "#2C9A60" : "#9ED9B8" }} />
      ))}
    </div>
  </div>
);

const CHAT: [boolean, string][] = [
  [false, "Did the outline land?"],
  [true, "Yes, chapter 3 is the long one"],
  [false, "Send me the reference when you can"],
  [true, "It's the PDF on my left"],
  [false, "Perfect, thanks"],
];

const ChatContent: React.FC = () => (
  <div style={{ position: "absolute", inset: 0, background: "#F7F5FC", padding: "18px 18px 0", display: "flex", flexDirection: "column", gap: 9 }}>
    {CHAT.map(([mine, text], i) => (
      <div
        key={i}
        style={{
          alignSelf: mine ? "flex-end" : "flex-start",
          maxWidth: "78%",
          padding: "8px 12px",
          borderRadius: 14,
          fontSize: 12.5,
          whiteSpace: "nowrap",
          overflow: "hidden",
          color: mine ? "#FFFFFF" : C.ink900,
          background: mine ? "#7C4FD0" : "#E6E1F2",
        }}
      >
        {text}
      </div>
    ))}
    <div style={{ marginTop: "auto", marginBottom: 14, height: 32, borderRadius: 16, background: "#FFFFFF", boxShadow: "inset 0 0 0 1px #DDD6EC" }} />
  </div>
);

const EVENTS: [number, number, number, string][] = [
  [0, 1, 2, "#F6B9C1"],
  [1, 3, 1.5, "#BFD0FA"],
  [2, 0.5, 1.5, "#F6B9C1"],
  [2, 4, 2, "#C9E9D6"],
  [3, 2, 2.5, "#BFD0FA"],
  [4, 1, 1, "#F3DDA4"],
  [4, 3.5, 2, "#F6B9C1"],
];

const CalendarContent: React.FC = () => (
  <div style={{ position: "absolute", inset: 0, background: "#FFFFFF" }}>
    <div style={{ display: "flex", height: 30, borderBottom: "1px solid #E7ECF3", fontSize: 11.5, fontWeight: 650, color: C.slate700 }}>
      {["Mon", "Tue", "Wed", "Thu", "Fri"].map((d, i) => (
        <div key={d} style={{ flex: 1, display: "flex", alignItems: "center", justifyContent: "center", color: i === 1 ? "#D8475B" : undefined }}>{d}</div>
      ))}
    </div>
    <div style={{ position: "absolute", left: 0, right: 0, top: 30, bottom: 0, backgroundImage: "linear-gradient(#EEF2F7 1px, transparent 1px)", backgroundSize: "100% 44px" }}>
      {EVENTS.map(([day, start, len, color], i) => (
        <div key={i} style={{ position: "absolute", left: `${day * 20 + 1}%`, width: "18%", top: start * 44 + 4, height: len * 44 - 6, borderRadius: 6, background: color, padding: "6px 7px", boxSizing: "border-box" }}>
          <div style={{ width: "70%", height: 5, borderRadius: 3, background: "rgba(16,27,45,0.45)" }} />
          <div style={{ width: "45%", height: 5, borderRadius: 3, background: "rgba(16,27,45,0.22)", marginTop: 5 }} />
        </div>
      ))}
    </div>
  </div>
);

const CODE: [number, [string, number][]][] = [
  [0, [["#C792EA", 44], ["#E6EDF7", 86]]],
  [1, [["#82AAFF", 30], ["#E6EDF7", 62], ["#C3E88D", 48]]],
  [1, [["#82AAFF", 30], ["#E6EDF7", 74]]],
  [0, []],
  [1, [["#C792EA", 36], ["#E6EDF7", 96], ["#F78C6C", 26]]],
  [2, [["#89DDFF", 54], ["#E6EDF7", 70]]],
  [2, [["#C792EA", 46], ["#C3E88D", 110]]],
  [1, [["#E6EDF7", 12]]],
  [0, []],
  [1, [["#C792EA", 36], ["#E6EDF7", 80]]],
  [2, [["#89DDFF", 40], ["#E6EDF7", 52], ["#F78C6C", 30]]],
  [1, [["#E6EDF7", 12]]],
  [0, [["#E6EDF7", 12]]],
];

const CodeContent: React.FC = () => (
  <div style={{ position: "absolute", inset: 0, background: "#131A28", padding: "16px 0", fontFamily: MONO }}>
    {CODE.map(([indent, tokens], i) => (
      <div key={i} style={{ display: "flex", alignItems: "center", height: 22, gap: 8 }}>
        <div style={{ width: 34, textAlign: "right", fontSize: 11, color: "rgba(191,211,245,0.3)" }}>{i + 1}</div>
        <div style={{ width: indent * 20 }} />
        {tokens.map(([color, wd], k) => (
          <div key={k} style={{ width: wd, height: 7, borderRadius: 3.5, background: color, opacity: 0.85 }} />
        ))}
      </div>
    ))}
  </div>
);

const TILES = ["#F6C28B", "#9CC7F2", "#B9E3C6", "#F2A7B5", "#C9B8F0", "#F3DDA4", "#8FD3CF", "#F0B39A", "#AFC4F5"];

const GalleryContent: React.FC = () => (
  <div style={{ position: "absolute", inset: 0, background: "#161C29", padding: 14, display: "grid", gridTemplateColumns: "repeat(3, 1fr)", gap: 10, alignContent: "start" }}>
    {TILES.map((c, i) => (
      <div key={i} style={{ aspectRatio: "4 / 3", borderRadius: 8, background: `linear-gradient(150deg, ${c}, rgba(20,28,44,0.35) 140%)`, boxShadow: "inset 0 0 0 1px rgba(255,255,255,0.08)" }} />
    ))}
  </div>
);

const PlayerContent: React.FC = () => (
  <div style={{ position: "absolute", inset: 0, background: "linear-gradient(180deg, #2A1B33, #151A28)", display: "flex", flexDirection: "column", alignItems: "center", padding: "30px 24px 0" }}>
    <div style={{ width: "62%", aspectRatio: "1 / 1", borderRadius: 14, background: "linear-gradient(140deg, #F06FA7, #7C4FD0 60%, #4A7DE0)", boxShadow: "0 18px 40px rgba(0,0,0,0.45)" }} />
    <div style={{ marginTop: 22, width: "58%", height: 9, borderRadius: 4.5, background: "rgba(244,247,251,0.85)" }} />
    <div style={{ marginTop: 10, width: "36%", height: 7, borderRadius: 3.5, background: "rgba(244,247,251,0.4)" }} />
    <div style={{ marginTop: 26, width: "82%", height: 4, borderRadius: 2, background: "rgba(244,247,251,0.16)" }}>
      <div style={{ width: "38%", height: 4, borderRadius: 2, background: "#F06FA7" }} />
    </div>
    <div style={{ marginTop: 22, display: "flex", gap: 26, alignItems: "center" }}>
      <div style={{ width: 16, height: 16, borderRadius: 4, background: "rgba(244,247,251,0.5)" }} />
      <div style={{ width: 40, height: 40, borderRadius: 20, background: "rgba(244,247,251,0.92)" }} />
      <div style={{ width: 16, height: 16, borderRadius: 4, background: "rgba(244,247,251,0.5)" }} />
    </div>
  </div>
);

const MapContent: React.FC = () => (
  <div style={{ position: "absolute", inset: 0, background: "#E9F3EC", overflow: "hidden" }}>
    <svg width="100%" height="100%" viewBox="0 0 400 600" preserveAspectRatio="xMidYMid slice" style={{ position: "absolute", inset: 0 }}>
      <rect width="400" height="600" fill="#E9F3EC" />
      <path d="M-20 430 C 80 380, 150 470, 240 420 S 380 360, 430 400 V 620 H -20 Z" fill="#BFE1F2" />
      <path d="M250 -10 C 300 80, 260 150, 330 210 S 420 250, 430 240 V -10 Z" fill="#D5EBCF" />
      <g stroke="#FFFFFF" strokeWidth="9" fill="none" strokeLinecap="round">
        <path d="M-10 150 H 410" />
        <path d="M120 -10 V 390" />
        <path d="M-10 290 L 410 250" />
        <path d="M250 60 L 300 380" />
      </g>
      <path d="M70 330 L 120 290 L 120 150 L 255 150 L 268 215" stroke="#2F9C7A" strokeWidth="7" fill="none" strokeLinecap="round" strokeLinejoin="round" />
      <circle cx="70" cy="330" r="9" fill="#FFFFFF" stroke="#2F9C7A" strokeWidth="5" />
      <circle cx="268" cy="215" r="11" fill="#E15A6E" stroke="#FFFFFF" strokeWidth="4" />
    </svg>
  </div>
);

const DesignContent: React.FC = () => (
  <div style={{ position: "absolute", inset: 0, background: "#232B3B", display: "flex" }}>
    <div style={{ width: 44, borderRight: "1px solid rgba(255,255,255,0.08)", display: "flex", flexDirection: "column", alignItems: "center", gap: 12, paddingTop: 14 }}>
      {[0, 1, 2, 3, 4].map((i) => (
        <div key={i} style={{ width: 20, height: 20, borderRadius: 6, background: i === 1 ? "#3E86DA" : "rgba(244,247,251,0.16)" }} />
      ))}
    </div>
    <div style={{ flex: 1, display: "flex", alignItems: "center", justifyContent: "center" }}>
      <div style={{ width: "62%", aspectRatio: "3 / 4", borderRadius: 6, background: "#F6EFE3", boxShadow: "0 16px 40px rgba(0,0,0,0.45)", position: "relative", overflow: "hidden" }}>
        <div style={{ position: "absolute", left: "12%", top: "10%", width: "46%", aspectRatio: "1 / 1", borderRadius: "50%", background: "#F2A65A" }} />
        <div style={{ position: "absolute", right: "8%", top: "30%", width: "52%", height: "38%", background: "#3E86DA", clipPath: "polygon(50% 0, 100% 100%, 0 100%)" }} />
        <div style={{ position: "absolute", left: "12%", bottom: "16%", width: "60%", height: 10, borderRadius: 5, background: "#1A2942" }} />
        <div style={{ position: "absolute", left: "12%", bottom: "9%", width: "36%", height: 7, borderRadius: 3.5, background: "rgba(26,41,66,0.45)" }} />
      </div>
    </div>
  </div>
);
