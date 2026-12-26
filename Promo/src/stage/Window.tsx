import React from "react";
import { useT } from "../lib/time";
import { FONT, MONO, UI, C, ACCENT } from "../theme";
import { WINDOW_RADIUS, type Rect } from "../lib/layout";
import { APPS, type Kind } from "./apps";
import { useLook } from "../explore/real/look";
import { RealWindow } from "../explore/real/RealWindow";

/**
 * Extra detail inside the stand-in apps: small, low-contrast things a real window has (a status
 * line, timestamps, a typing indicator, a slow progress bar). The launch cut turns it on; the promo
 * and the loops keep the plainer windows they were approved with.
 */
export const WindowDetail = React.createContext(false);
const useDetail = () => React.useContext(WindowDetail);

/** A slow 0…1 wave for quiet motion inside a window, driven by the film's time. */
const wave = (t: number, period: number, phase = 0) =>
  0.5 - 0.5 * Math.cos(((t / period + phase) % 1) * 2 * Math.PI);

/** A small line of muted text that never wraps. */
const Tiny: React.FC<{
  children: React.ReactNode;
  c?: string;
  size?: number;
  weight?: number;
  style?: React.CSSProperties;
}> = ({ children, c = C.slate500, size = 10.5, weight = 500, style }) => (
  <div
    style={{
      fontSize: size,
      fontWeight: weight,
      color: c,
      whiteSpace: "nowrap",
      overflow: "hidden",
      textOverflow: "ellipsis",
      ...style,
    }}
  >
    {children}
  </div>
);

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

export const Window: React.FC<WinProps> = (props) => {
  // The style exploration's realistic desktop (src/explore/real) draws its own windows.
  return useLook() ? <RealWindow {...props} /> : <StandInWindow {...props} />;
};

const StandInWindow: React.FC<WinProps> = ({
  kind,
  rect,
  z,
  focused = false,
  opacity = 1,
  squareTop = false,
  scale = 1,
  lift = 0,
  tilt = 0,
  blur = 0,
  shade = 0,
}) => {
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
        boxShadow:
          lift > 0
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
      <div
        style={{
          position: "absolute",
          left: 0,
          right: 0,
          top: TITLE_BAR,
          bottom: 0,
          overflow: "hidden",
        }}
      >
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
      {shade > 0 && (
        <div
          style={{
            position: "absolute",
            inset: 0,
            background: `rgba(6,10,18,${shade})`,
            pointerEvents: "none",
          }}
        />
      )}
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

const TitleBar: React.FC<{ kind: Kind; focused: boolean }> = ({
  kind,
  focused,
}) => {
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
      <div
        style={{
          position: "absolute",
          left: 12,
          top: 10,
          display: "flex",
          gap: 7,
        }}
      >
        {[0, 1, 2].map((i) => (
          <div
            key={i}
            style={{ width: 10, height: 10, borderRadius: 5, background: dot }}
          />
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

const Bar: React.FC<{ w: string; c: string; h?: number; mb?: number }> = ({
  w,
  c,
  h = 6,
  mb = 8,
}) => (
  <div
    style={{
      width: w,
      height: h,
      borderRadius: h / 2,
      background: c,
      marginBottom: mb,
    }}
  />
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
      <PdfHead />
      <div
        style={{
          fontSize: 9.5,
          fontWeight: 700,
          letterSpacing: "0.14em",
          color: C.slate500,
          marginBottom: 10,
        }}
      >
        CHAPTER 3
      </div>
      <div
        style={{
          fontSize: 22,
          fontWeight: 700,
          color: C.ink900,
          letterSpacing: "-0.02em",
          marginBottom: 18,
          whiteSpace: "nowrap",
        }}
      >
        Reading beside your work
      </div>
      {["100%", "97%", "99%", "92%", "95%", "58%"].map((w, i) => (
        <PdfLine key={i} w={w} i={i} />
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
          <div
            key={i}
            style={{
              flex: 1,
              height: h,
              borderRadius: 3,
              background: i === 3 ? C.blue600 : "#9DB6E6",
            }}
          />
        ))}
      </div>
      <PdfCaption />
      {[
        "98%",
        "100%",
        "94%",
        "96%",
        "88%",
        "99%",
        "70%",
        "97%",
        "93%",
        "100%",
        "64%",
      ].map((w, i) => (
        <Bar key={i} w={w} c="#C9D2DE" />
      ))}
    </div>
  </div>
);

/** The running head of the page, and a pencil mark in the margin. */
const PdfHead: React.FC = () =>
  useDetail() ? (
    <>
      <div
        style={{
          position: "absolute",
          left: "9%",
          right: "9%",
          top: 14,
          display: "flex",
          justifyContent: "space-between",
        }}
      >
        <Tiny size={8.5} c="#A4B1C4">
          Working with windows
        </Tiny>
        <Tiny size={8.5} c="#A4B1C4">
          41
        </Tiny>
      </div>
      <div
        style={{
          position: "absolute",
          left: "3.5%",
          top: 128,
          width: 2,
          height: 36,
          borderRadius: 1,
          background: "rgba(232,169,42,0.5)",
        }}
      />
    </>
  ) : null;

/** A line of body text; one of them is highlighted, as if read earlier. */
const PdfLine: React.FC<{ w: string; i: number }> = ({ w, i }) => {
  const detail = useDetail();
  if (!detail || i !== 2) return <Bar w={w} c="#C9D2DE" />;
  return (
    <div style={{ position: "relative", width: w, marginBottom: 8 }}>
      <div
        style={{
          position: "absolute",
          left: "-1%",
          top: -3,
          width: "64%",
          height: 12,
          borderRadius: 2,
          background: "rgba(255,214,102,0.32)",
        }}
      />
      <Bar w="100%" c="#C9D2DE" mb={0} />
    </div>
  );
};

const PdfCaption: React.FC = () =>
  useDetail() ? (
    <Tiny size={9} c="#93A2B8" style={{ marginTop: -8, marginBottom: 14 }}>
      Figure 3.2 — Minutes spent looking for a window, per day
    </Tiny>
  ) : null;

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
      <div
        style={{
          color: UI.titleBlurred,
          fontSize: 17,
          fontWeight: 500,
          display: "flex",
          gap: 14,
        }}
      >
        <span>‹</span>
        <span>›</span>
      </div>
      <BrowserReload />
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
        <BrowserLock />
        example.com/docs
      </div>
      <div style={{ width: 40 }} />
    </div>
    <div style={{ padding: "0 7%" }}>
      <div
        style={{
          display: "flex",
          alignItems: "center",
          height: 50,
          gap: 22,
          borderBottom: "1px solid #E7ECF3",
        }}
      >
        <div style={{ fontSize: 15, fontWeight: 750, color: C.ink900 }}>
          Docs
        </div>
        {["Guides", "Reference", "Examples"].map((t) => (
          <div key={t} style={{ fontSize: 12, color: C.slate700 }}>
            {t}
          </div>
        ))}
      </div>
      <BrowserCrumbs />
      <div
        style={{
          fontSize: 30,
          fontWeight: 750,
          color: C.ink900,
          letterSpacing: "-0.025em",
          margin: "30px 0 14px",
          whiteSpace: "nowrap",
        }}
      >
        Getting started
      </div>
      {["86%", "92%", "60%"].map((w, i) => (
        <Bar key={i} w={w} c="#D6DEE9" h={7} mb={10} />
      ))}
      <BrowserCode />
      <div style={{ display: "flex", gap: 14, marginTop: 26 }}>
        {[0, 1, 2].map((i) => (
          <div
            key={i}
            style={{
              flex: 1,
              height: 120,
              borderRadius: 10,
              border: "1px solid #E3E9F1",
              padding: 14,
              background: "#FAFBFD",
            }}
          >
            <div
              style={{
                width: 26,
                height: 26,
                borderRadius: 7,
                background: i === 0 ? "#DCE8FD" : "#EEF2F7",
                marginBottom: 14,
              }}
            />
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

const BrowserReload: React.FC = () =>
  useDetail() ? (
    <svg
      width="13"
      height="13"
      viewBox="0 0 16 16"
      style={{ flexShrink: 0, opacity: 0.5 }}
    >
      <path
        d="M12.5 5.2A5 5 0 1 0 13 9"
        fill="none"
        stroke={UI.titleBlurred}
        strokeWidth="1.6"
        strokeLinecap="round"
      />
      <path
        d="M12.9 2.4v3.2H9.7"
        fill="none"
        stroke={UI.titleBlurred}
        strokeWidth="1.6"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  ) : null;

const BrowserLock: React.FC = () =>
  useDetail() ? (
    <svg
      width="9"
      height="10"
      viewBox="0 0 9 10"
      style={{ marginRight: 6, opacity: 0.55 }}
    >
      <rect
        x="0.5"
        y="4.2"
        width="8"
        height="5.3"
        rx="1.2"
        fill={UI.titleFocused}
      />
      <path
        d="M2.3 4.4V3a2.2 2.2 0 0 1 4.4 0v1.4"
        fill="none"
        stroke={UI.titleFocused}
        strokeWidth="1.1"
      />
    </svg>
  ) : null;

const BrowserCrumbs: React.FC = () =>
  useDetail() ? (
    <Tiny size={10.5} c="#8A9AB2" style={{ marginTop: 22, marginBottom: -18 }}>
      Docs › Guides › Getting started · 4 min read
    </Tiny>
  ) : null;

/** A small code sample on the docs page, in soft colours. */
const BrowserCode: React.FC = () =>
  useDetail() ? (
    <div
      style={{
        marginTop: 16,
        borderRadius: 8,
        background: "#F3F5F9",
        border: "1px solid #E6EBF2",
        padding: "10px 12px",
      }}
    >
      {[
        [
          ["#B48AD8", 34],
          ["#9AA8BD", 70],
          ["#7FB394", 52],
        ],
        [
          ["#9AA8BD", 22],
          ["#7EA2DA", 96],
        ],
      ].map((row, i) => (
        <div
          key={i}
          style={{ display: "flex", gap: 6, marginBottom: i ? 0 : 7 }}
        >
          {row.map(([c, w], k) => (
            <div
              key={k}
              style={{
                width: w as number,
                height: 6,
                borderRadius: 3,
                background: c as string,
                opacity: 0.75,
              }}
            />
          ))}
        </div>
      ))}
    </div>
  ) : null;

const NOTES = [
  { t: "Keep the reference on the left", done: true },
  { t: "Outline the chapter", done: true },
  { t: "Collect three examples", done: false },
  { t: "Try the tab bar style", done: false },
  { t: "Draft the summary", done: false },
];

const NotesContent: React.FC = () => (
  <div
    style={{
      position: "absolute",
      inset: 0,
      background: "#1A2130",
      padding: "26px 28px",
    }}
  >
    <div style={{ fontSize: 11, color: C.slate400, marginBottom: 6 }}>
      Today
    </div>
    <div
      style={{
        fontSize: 26,
        fontWeight: 750,
        color: C.mist50,
        letterSpacing: "-0.02em",
        marginBottom: 20,
      }}
    >
      Ideas
    </div>
    <NotesMeta />
    {NOTES.map((n) => (
      <div
        key={n.t}
        style={{
          display: "flex",
          alignItems: "center",
          gap: 11,
          marginBottom: 14,
          whiteSpace: "nowrap",
        }}
      >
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
              <path
                d="M3.5 8.5l3 3 6-7"
                fill="none"
                stroke="#1A2130"
                strokeWidth="2.4"
                strokeLinecap="round"
                strokeLinejoin="round"
              />
            </svg>
          )}
        </div>
        <div
          style={{
            fontSize: 14,
            color: n.done ? "rgba(244,247,251,0.5)" : "rgba(244,247,251,0.9)",
          }}
        >
          {n.t}
        </div>
      </div>
    ))}
    <NotesTags />
    <div style={{ marginTop: 18 }}>
      {["90%", "84%", "62%"].map((w, i) => (
        <Bar key={i} w={w} c="rgba(244,247,251,0.12)" h={7} mb={11} />
      ))}
    </div>
    <NotesQuote />
  </div>
);

const NotesMeta: React.FC = () =>
  useDetail() ? (
    <Tiny
      size={10.5}
      c="rgba(244,247,251,0.32)"
      style={{ position: "absolute", right: 28, top: 28 }}
    >
      Edited 10:21 · 214 words
    </Tiny>
  ) : null;

const NotesTags: React.FC = () =>
  useDetail() ? (
    <div style={{ display: "flex", gap: 6, marginTop: 6 }}>
      {["#chapter-3", "#draft", "#examples"].map((t) => (
        <div
          key={t}
          style={{
            padding: "3px 8px",
            borderRadius: 9,
            background: "rgba(244,247,251,0.07)",
            fontSize: 10.5,
            color: "rgba(244,247,251,0.45)",
            whiteSpace: "nowrap",
          }}
        >
          {t}
        </div>
      ))}
    </div>
  ) : null;

const NotesQuote: React.FC = () =>
  useDetail() ? (
    <div
      style={{
        marginTop: 16,
        paddingLeft: 12,
        borderLeft: "2px solid rgba(232,181,58,0.35)",
      }}
    >
      <Tiny
        size={12}
        c="rgba(244,247,251,0.42)"
        style={{ fontStyle: "italic", marginBottom: 8 }}
      >
        “Keep the thing you read next to the thing you write.”
      </Tiny>
      <Bar w="46%" c="rgba(244,247,251,0.08)" h={6} mb={0} />
    </div>
  ) : null;

const TerminalContent: React.FC = () => {
  const frame = Math.floor(useT());
  const detail = useDetail();
  const lines: [string, string][] = [
    ["$ ", "ls"],
    ["", "notes.md   outline.txt   references/"],
    ["$ ", "head -3 outline.txt"],
    ["", "1. Keep a reference in view"],
    ["", "2. Stack the working windows"],
    ["", "3. Switch with a tab"],
    ["$ ", "wc -w notes.md"],
    ["", "    1248 notes.md"],
    ...(detail
      ? ([
          ["$ ", "git status -s"],
          ["", " M notes.md"],
          ["", "?? figures/"],
        ] as [string, string][])
      : []),
  ];
  return (
    <div
      style={{
        position: "absolute",
        inset: 0,
        background: "#0D131F",
        padding: "16px 18px",
        fontFamily: MONO,
        fontSize: 13,
        lineHeight: "21px",
      }}
    >
      {detail && (
        <div
          style={{
            position: "absolute",
            left: 0,
            right: 0,
            bottom: 0,
            height: 22,
            display: "flex",
            alignItems: "center",
            justifyContent: "space-between",
            padding: "0 12px",
            background: "#121A29",
            borderTop: "1px solid rgba(255,255,255,0.04)",
            fontSize: 10.5,
            color: "rgba(191,211,245,0.38)",
            whiteSpace: "nowrap",
          }}
        >
          <span>main · ~/book</span>
          <span>zsh · 10:24</span>
        </div>
      )}
      {lines.map(([p, t], i) => (
        <div
          key={i}
          style={{
            whiteSpace: "pre",
            color: p ? "rgba(244,247,251,0.92)" : "rgba(191,211,245,0.62)",
          }}
        >
          <span style={{ color: ACCENT }}>{p}</span>
          {t}
        </div>
      ))}
      <div style={{ whiteSpace: "pre", color: "rgba(244,247,251,0.92)" }}>
        <span style={{ color: ACCENT }}>$ </span>
        <span
          style={{
            display: "inline-block",
            width: 8,
            height: 15,
            verticalAlign: -2,
            background:
              Math.floor(frame / 15) % 2 ===
              0 /* 30-frame period divides every loop length */
                ? "rgba(244,247,251,0.8)"
                : "transparent",
          }}
        />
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

const MAIL_TIMES = ["9:12", "8:40", "8:05", "Mon", "Mon", "Sun"];
const MAIL_FACES = [
  "#E9D7F7",
  "#D7E3F7",
  "#F7E2D3",
  "#D7F0E3",
  "#F7D7DE",
  "#E3E6EC",
];

const MailContent: React.FC = () => {
  const detail = useDetail();
  return (
    <div
      style={{
        position: "absolute",
        inset: 0,
        background: "#F6F8FC",
        display: "flex",
      }}
    >
      <div
        style={{
          width: "42%",
          minWidth: 190,
          borderRight: "1px solid #E1E7F0",
          background: "#FFFFFF",
        }}
      >
        {MAILS.map(([from, subject, on], i) => (
          <div
            key={i}
            style={{
              display: "flex",
              gap: 9,
              padding: "11px 14px",
              borderBottom: "1px solid #EEF2F7",
              background: on ? "#E8EDFF" : "transparent",
              whiteSpace: "nowrap",
              overflow: "hidden",
            }}
          >
            {detail && (
              <div
                style={{
                  width: 24,
                  height: 24,
                  borderRadius: 12,
                  flexShrink: 0,
                  background: MAIL_FACES[i],
                  display: "flex",
                  alignItems: "center",
                  justifyContent: "center",
                  fontSize: 10.5,
                  fontWeight: 700,
                  color: "rgba(16,27,45,0.45)",
                }}
              >
                {from[0]}
              </div>
            )}
            <div style={{ flex: 1, minWidth: 0 }}>
              <div style={{ display: "flex", alignItems: "center", gap: 7 }}>
                {i < 2 && (
                  <div
                    style={{
                      width: 7,
                      height: 7,
                      borderRadius: 4,
                      background: "#4B59D6",
                      flexShrink: 0,
                    }}
                  />
                )}
                <div
                  style={{ fontSize: 12.5, fontWeight: 700, color: C.ink900 }}
                >
                  {from}
                </div>
                {detail && (
                  <div
                    style={{
                      marginLeft: "auto",
                      fontSize: 10,
                      color: "#9AA8BC",
                    }}
                  >
                    {MAIL_TIMES[i]}
                  </div>
                )}
              </div>
              <div
                style={{
                  fontSize: 11.5,
                  color: C.slate700,
                  marginTop: 3,
                  overflow: "hidden",
                  textOverflow: "ellipsis",
                }}
              >
                {subject}
              </div>
            </div>
          </div>
        ))}
      </div>
      <div
        style={{
          flex: 1,
          padding: "20px 22px",
          overflow: "hidden",
          position: "relative",
        }}
      >
        {detail && (
          <div
            style={{
              position: "absolute",
              right: 16,
              top: 16,
              display: "flex",
              gap: 8,
            }}
          >
            {[0, 1, 2].map((k) => (
              <div
                key={k}
                style={{
                  width: 16,
                  height: 16,
                  borderRadius: 4,
                  border: "1.3px solid #C8D2E0",
                }}
              />
            ))}
          </div>
        )}
        <div
          style={{
            fontSize: 18,
            fontWeight: 750,
            color: C.ink900,
            letterSpacing: "-0.02em",
            marginBottom: 6,
            whiteSpace: "nowrap",
          }}
        >
          Notes from the review
        </div>
        <div
          style={{
            fontSize: 11,
            color: C.slate500,
            marginBottom: 18,
            whiteSpace: "nowrap",
          }}
        >
          {detail ? "Priya · to me, Marco · 9:12" : "Priya · 9:12"}
        </div>
        {["96%", "88%", "92%", "54%"].map((w, i) => (
          <Bar key={i} w={w} c="#D3DBE8" h={7} mb={10} />
        ))}
        <div style={{ height: 14 }} />
        {["90%", "97%", "70%"].map((w, i) => (
          <Bar key={i} w={w} c="#D3DBE8" h={7} mb={10} />
        ))}
        {detail && (
          <>
            <div
              style={{
                display: "inline-flex",
                alignItems: "center",
                gap: 8,
                marginTop: 10,
                padding: "7px 10px",
                borderRadius: 8,
                background: "#FFFFFF",
                border: "1px solid #E1E7F0",
                whiteSpace: "nowrap",
              }}
            >
              <div
                style={{
                  width: 18,
                  height: 22,
                  borderRadius: 3,
                  background: "#F6D2C6",
                }}
              />
              <div>
                <div
                  style={{ fontSize: 11, fontWeight: 600, color: C.slate700 }}
                >
                  review-notes.pdf
                </div>
                <div style={{ fontSize: 9.5, color: "#9AA8BC" }}>84 KB</div>
              </div>
            </div>
            <div
              style={{
                marginTop: 18,
                paddingLeft: 10,
                borderLeft: "2px solid #DCE3EE",
              }}
            >
              <Tiny size={10.5} c="#9AA8BC" style={{ marginBottom: 7 }}>
                On Mon, Marco wrote:
              </Tiny>
              <Bar w="80%" c="#E3E8F0" h={6} mb={7} />
              <Bar w="62%" c="#E3E8F0" h={6} mb={0} />
            </div>
          </>
        )}
      </div>
    </div>
  );
};

const SHEET_ROWS = [
  "Rent",
  "Tools",
  "Travel",
  "Books",
  "Hosting",
  "Coffee",
  "Printing",
  "Misc",
];

/** Plan and spent per row, for the detailed sheet. */
const SHEET_NUMBERS: [number, number][] = [
  [1200, 1200],
  [300, 184],
  [800, 512],
  [150, 96],
  [120, 120],
  [90, 71],
  [60, 22],
  [100, 43],
];
const money = (n: number) => n.toLocaleString("en-US");

const SheetContent: React.FC = () =>
  useDetail() ? <SheetDetailed /> : <SheetPlain />;

const SheetDetailed: React.FC = () => {
  const cell = (
    flex: number,
    children: React.ReactNode,
    style?: React.CSSProperties,
  ) => (
    <div
      style={{
        flex,
        padding: "0 10px",
        display: "flex",
        alignItems: "center",
        borderRight: "1px solid #EDF1F5",
        whiteSpace: "nowrap",
        overflow: "hidden",
        ...style,
      }}
    >
      {children}
    </div>
  );
  const total = SHEET_NUMBERS.reduce(
    (a, [p, s]) => [a[0] + p, a[1] + s],
    [0, 0],
  );
  return (
    <div
      style={{
        position: "absolute",
        inset: 0,
        background: "#FFFFFF",
        fontSize: 11.5,
        color: C.ink900,
        fontVariantNumeric: "tabular-nums",
      }}
    >
      <div
        style={{
          display: "flex",
          alignItems: "center",
          gap: 10,
          height: 24,
          padding: "0 10px",
          borderBottom: "1px solid #EDF1F5",
          fontSize: 10.5,
          color: "#9AA8BC",
          whiteSpace: "nowrap",
        }}
      >
        <span style={{ fontStyle: "italic", fontWeight: 600 }}>fx</span>
        <span style={{ color: C.slate500 }}>=B4-C4</span>
      </div>
      <div
        style={{
          display: "flex",
          height: 26,
          background: "#E7F6ED",
          borderBottom: "1px solid #CFE8DA",
          fontWeight: 700,
        }}
      >
        {["Item", "Plan", "Spent", "Left"].map((h, i) =>
          cell(i === 0 ? 1.6 : 1, h, {
            borderRight: "1px solid #D6EBDF",
            justifyContent: i ? "flex-end" : undefined,
          }),
        )}
      </div>
      {SHEET_ROWS.map((r, i) => {
        const [plan, spent] = SHEET_NUMBERS[i];
        return (
          <div
            key={r}
            style={{
              display: "flex",
              height: 25,
              borderBottom: "1px solid #EDF1F5",
              background: i === 2 ? "#F1FAF5" : "transparent",
            }}
          >
            {cell(1.6, r)}
            {cell(1, money(plan), {
              justifyContent: "flex-end",
              color: C.slate700,
            })}
            {cell(1, money(spent), {
              justifyContent: "flex-end",
              color: C.slate700,
            })}
            {cell(1, money(plan - spent), {
              justifyContent: "flex-end",
              color: plan - spent > 0 ? "#2C8A57" : "#9AA8BC",
            })}
          </div>
        );
      })}
      <div
        style={{
          display: "flex",
          height: 26,
          borderBottom: "1px solid #DDE5EE",
          fontWeight: 700,
          background: "#FAFBFC",
        }}
      >
        {cell(1.6, "Total")}
        {cell(1, money(total[0]), { justifyContent: "flex-end" })}
        {cell(1, money(total[1]), { justifyContent: "flex-end" })}
        {cell(1, money(total[0] - total[1]), {
          justifyContent: "flex-end",
          color: "#2C8A57",
        })}
      </div>
      <div
        style={{
          display: "flex",
          alignItems: "flex-end",
          gap: "3.5%",
          height: 96,
          margin: "18px 12px 0",
          padding: "12px 5% 10px",
          borderRadius: 8,
          background: "#F3F7FA",
        }}
      >
        {[52, 70, 44, 82, 60, 36, 74, 58].map((h, i) => (
          <div
            key={i}
            style={{
              flex: 1,
              height: `${h}%`,
              borderRadius: 3,
              background: i === 3 ? "#2C9A60" : "#9ED9B8",
            }}
          />
        ))}
      </div>
      <div
        style={{
          display: "flex",
          gap: 3,
          margin: "14px 12px 0",
          fontSize: 10.5,
          whiteSpace: "nowrap",
        }}
      >
        {["Budget", "Q1", "Q2", "Receipts"].map((n, i) => (
          <div
            key={n}
            style={{
              padding: "3px 10px",
              borderRadius: 6,
              background: i === 0 ? "#EEF3F7" : "transparent",
              color: i === 0 ? C.slate700 : "#A4B1C4",
              fontWeight: i === 0 ? 600 : 500,
            }}
          >
            {n}
          </div>
        ))}
      </div>
    </div>
  );
};

const SheetPlain: React.FC = () => (
  <div
    style={{
      position: "absolute",
      inset: 0,
      background: "#FFFFFF",
      fontSize: 11.5,
      color: C.ink900,
    }}
  >
    <div
      style={{
        display: "flex",
        height: 26,
        background: "#E7F6ED",
        borderBottom: "1px solid #CFE8DA",
        fontWeight: 700,
      }}
    >
      {["Item", "Plan", "Spent", "Left"].map((h, i) => (
        <div
          key={h}
          style={{
            flex: i === 0 ? 1.6 : 1,
            padding: "0 10px",
            display: "flex",
            alignItems: "center",
            borderRight: "1px solid #D6EBDF",
          }}
        >
          {h}
        </div>
      ))}
    </div>
    {SHEET_ROWS.map((r, i) => (
      <div
        key={r}
        style={{
          display: "flex",
          height: 25,
          borderBottom: "1px solid #EDF1F5",
          background: i === 2 ? "#F1FAF5" : "transparent",
        }}
      >
        <div
          style={{
            flex: 1.6,
            padding: "0 10px",
            display: "flex",
            alignItems: "center",
            borderRight: "1px solid #EDF1F5",
          }}
        >
          {r}
        </div>
        {[0, 1, 2].map((k) => (
          <div
            key={k}
            style={{
              flex: 1,
              padding: "0 10px",
              display: "flex",
              alignItems: "center",
              borderRight: "1px solid #EDF1F5",
            }}
          >
            <div
              style={{
                width: `${38 + ((i * 29 + k * 17) % 46)}%`,
                height: 6,
                borderRadius: 3,
                background: k === 2 ? "#8FD3AD" : "#CBD5E2",
              }}
            />
          </div>
        ))}
      </div>
    ))}
    <div
      style={{
        display: "flex",
        alignItems: "flex-end",
        gap: "3.5%",
        height: 96,
        margin: "18px 12px 0",
        padding: "12px 5% 10px",
        borderRadius: 8,
        background: "#F3F7FA",
      }}
    >
      {[52, 70, 44, 82, 60, 36, 74, 58].map((h, i) => (
        <div
          key={i}
          style={{
            flex: 1,
            height: `${h}%`,
            borderRadius: 3,
            background: i === 3 ? "#2C9A60" : "#9ED9B8",
          }}
        />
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

const ChatContent: React.FC = () => {
  const detail = useDetail();
  const t = useT();
  return (
    <div
      style={{
        position: "absolute",
        inset: 0,
        background: "#F7F5FC",
        padding: "18px 18px 0",
        display: "flex",
        flexDirection: "column",
        gap: 9,
      }}
    >
      {detail && (
        <Tiny
          size={10}
          c="#A39BB8"
          style={{ alignSelf: "center", marginBottom: 2 }}
        >
          Today 9:41
        </Tiny>
      )}
      {CHAT.map(([mine, text], i) => (
        <div
          key={i}
          style={{
            alignSelf: mine ? "flex-end" : "flex-start",
            display: "flex",
            alignItems: "flex-end",
            gap: 7,
            maxWidth: "84%",
          }}
        >
          {detail && !mine && (
            <div
              style={{
                width: 20,
                height: 20,
                borderRadius: 10,
                flexShrink: 0,
                background: i === 0 ? "#E9D7F7" : "#D7E3F7",
              }}
            />
          )}
          <div
            style={{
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
        </div>
      ))}
      {detail && (
        <>
          <Tiny
            size={9.5}
            c="#A39BB8"
            style={{ alignSelf: "flex-end", marginTop: -5 }}
          >
            Read 9:44
          </Tiny>
          {/* Someone is typing: three dots that brighten in turn, slowly. */}
          <div
            style={{
              alignSelf: "flex-start",
              display: "flex",
              gap: 4,
              marginLeft: 27,
              padding: "9px 12px",
              borderRadius: 14,
              background: "#ECE8F5",
            }}
          >
            {[0, 1, 2].map((k) => (
              <div
                key={k}
                style={{
                  width: 6,
                  height: 6,
                  borderRadius: 3,
                  background: "#7D7496",
                  opacity: 0.3 + 0.3 * wave(t, 36, k / 6),
                }}
              />
            ))}
          </div>
        </>
      )}
      <div
        style={{
          marginTop: "auto",
          marginBottom: 14,
          height: 32,
          borderRadius: 16,
          background: "#FFFFFF",
          boxShadow: "inset 0 0 0 1px #DDD6EC",
          display: "flex",
          alignItems: "center",
          padding: "0 14px",
        }}
      >
        {detail && (
          <Tiny size={11.5} c="#B4ACC8">
            Message
          </Tiny>
        )}
      </div>
    </div>
  );
};

const EVENTS: [number, number, number, string][] = [
  [0, 1, 2, "#F6B9C1"],
  [1, 3, 1.5, "#BFD0FA"],
  [2, 0.5, 1.5, "#F6B9C1"],
  [2, 4, 2, "#C9E9D6"],
  [3, 2, 2.5, "#BFD0FA"],
  [4, 1, 1, "#F3DDA4"],
  [4, 3.5, 2, "#F6B9C1"],
];

const CalendarContent: React.FC = () => {
  const detail = useDetail();
  // With detail, a column of hours on the left and a line at the current time.
  const gutter = detail ? 34 : 0;
  return (
    <div style={{ position: "absolute", inset: 0, background: "#FFFFFF" }}>
      <div
        style={{
          display: "flex",
          height: 30,
          borderBottom: "1px solid #E7ECF3",
          fontSize: 11.5,
          fontWeight: 650,
          color: C.slate700,
          paddingLeft: gutter,
        }}
      >
        {["Mon", "Tue", "Wed", "Thu", "Fri"].map((d, i) => (
          <div
            key={d}
            style={{
              flex: 1,
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              color: i === 1 ? "#D8475B" : undefined,
            }}
          >
            {d}
          </div>
        ))}
      </div>
      {detail && (
        <div
          style={{
            position: "absolute",
            left: 0,
            width: gutter,
            top: 30,
            bottom: 0,
          }}
        >
          {[9, 10, 11, 12, 1, 2, 3, 4, 5, 6, 7, 8].map((h, i) => (
            <div
              key={i}
              style={{
                position: "absolute",
                right: 6,
                top: i * 44 - 5,
                fontSize: 9,
                color: "#A4B1C4",
              }}
            >
              {i === 0 ? "" : h}
            </div>
          ))}
        </div>
      )}
      <div
        style={{
          position: "absolute",
          left: gutter,
          right: 0,
          top: 30,
          bottom: 0,
          backgroundImage: "linear-gradient(#EEF2F7 1px, transparent 1px)",
          backgroundSize: "100% 44px",
        }}
      >
        {EVENTS.map(([day, start, len, color], i) => (
          <div
            key={i}
            style={{
              position: "absolute",
              left: `${day * 20 + 1}%`,
              width: "18%",
              top: start * 44 + 4,
              height: len * 44 - 6,
              borderRadius: 6,
              background: color,
              padding: "6px 7px",
              boxSizing: "border-box",
            }}
          >
            <div
              style={{
                width: "70%",
                height: 5,
                borderRadius: 3,
                background: "rgba(16,27,45,0.45)",
              }}
            />
            <div
              style={{
                width: "45%",
                height: 5,
                borderRadius: 3,
                background: "rgba(16,27,45,0.22)",
                marginTop: 5,
              }}
            />
          </div>
        ))}
        {detail && (
          <div
            style={{
              position: "absolute",
              left: "20%",
              width: "20%",
              top: 1.6 * 44,
              height: 0,
              borderTop: "1.5px solid rgba(216,71,91,0.55)",
            }}
          >
            <div
              style={{
                position: "absolute",
                left: -4,
                top: -4.5,
                width: 7,
                height: 7,
                borderRadius: 4,
                background: "rgba(216,71,91,0.7)",
              }}
            />
          </div>
        )}
      </div>
    </div>
  );
};

const CODE: [number, [string, number][]][] = [
  [
    0,
    [
      ["#C792EA", 44],
      ["#E6EDF7", 86],
    ],
  ],
  [
    1,
    [
      ["#82AAFF", 30],
      ["#E6EDF7", 62],
      ["#C3E88D", 48],
    ],
  ],
  [
    1,
    [
      ["#82AAFF", 30],
      ["#E6EDF7", 74],
    ],
  ],
  [0, []],
  [
    1,
    [
      ["#C792EA", 36],
      ["#E6EDF7", 96],
      ["#F78C6C", 26],
    ],
  ],
  [
    2,
    [
      ["#89DDFF", 54],
      ["#E6EDF7", 70],
    ],
  ],
  [
    2,
    [
      ["#C792EA", 46],
      ["#C3E88D", 110],
    ],
  ],
  [1, [["#E6EDF7", 12]]],
  [0, []],
  [
    1,
    [
      ["#C792EA", 36],
      ["#E6EDF7", 80],
    ],
  ],
  [
    2,
    [
      ["#89DDFF", 40],
      ["#E6EDF7", 52],
      ["#F78C6C", 30],
    ],
  ],
  [1, [["#E6EDF7", 12]]],
  [0, [["#E6EDF7", 12]]],
];

/** More of the file, for the detailed editor. */
const CODE_MORE: [number, [string, number][]][] = [
  [0, []],
  [0, [["#676E95", 150]]],
  [
    0,
    [
      ["#C792EA", 44],
      ["#E6EDF7", 64],
      ["#E6EDF7", 12],
    ],
  ],
  [
    1,
    [
      ["#C792EA", 30],
      ["#E6EDF7", 52],
      ["#89DDFF", 18],
      ["#F78C6C", 22],
    ],
  ],
  [
    1,
    [
      ["#82AAFF", 40],
      ["#E6EDF7", 88],
    ],
  ],
  [
    2,
    [
      ["#C792EA", 40],
      ["#E6EDF7", 34],
      ["#C3E88D", 70],
    ],
  ],
  [1, [["#E6EDF7", 12]]],
  [0, [["#E6EDF7", 12]]],
  [0, []],
  [0, [["#676E95", 120]]],
  [
    0,
    [
      ["#C792EA", 36],
      ["#82AAFF", 60],
      ["#E6EDF7", 40],
    ],
  ],
  [
    1,
    [
      ["#82AAFF", 34],
      ["#E6EDF7", 70],
      ["#C3E88D", 58],
    ],
  ],
  [0, [["#E6EDF7", 12]]],
];
/** Lines changed since the last commit: the gutter marks them. */
const CODE_CHANGED: Record<number, string> = {
  4: "#5CC98B",
  5: "#5CC98B",
  6: "#5CC98B",
  9: "#7EA6E8",
  10: "#7EA6E8",
};
const CODE_CARET = 5;

const CodeContent: React.FC = () => {
  const detail = useDetail();
  const t = useT();
  const lines = detail ? [...CODE, ...CODE_MORE] : CODE;
  return (
    <div
      style={{
        position: "absolute",
        inset: 0,
        background: "#131A28",
        padding: "16px 0",
        fontFamily: MONO,
      }}
    >
      {lines.map(([indent, tokens], i) => (
        <div
          key={i}
          style={{
            position: "relative",
            display: "flex",
            alignItems: "center",
            height: 22,
            gap: 8,
            background:
              detail && i === CODE_CARET ? "rgba(255,255,255,0.03)" : undefined,
          }}
        >
          {detail && CODE_CHANGED[i] && (
            <div
              style={{
                position: "absolute",
                left: 3,
                top: 3,
                width: 2,
                height: 16,
                borderRadius: 1,
                background: CODE_CHANGED[i],
                opacity: 0.6,
              }}
            />
          )}
          <div
            style={{
              width: 34,
              textAlign: "right",
              fontSize: 11,
              color:
                detail && i === CODE_CARET
                  ? "rgba(191,211,245,0.6)"
                  : "rgba(191,211,245,0.3)",
            }}
          >
            {i + 1}
          </div>
          <div style={{ width: indent * 20 }} />
          {tokens.map(([color, wd], k) => (
            <div
              key={k}
              style={{
                width: wd,
                height: 7,
                borderRadius: 3.5,
                background: color,
                opacity: 0.85,
              }}
            />
          ))}
          {detail && i === CODE_CARET && (
            <div
              style={{
                width: 1.5,
                height: 15,
                background: "rgba(230,237,247,0.85)",
                opacity: Math.floor(t / 16) % 2 === 0 ? 1 : 0,
              }}
            />
          )}
        </div>
      ))}
      {detail && (
        <>
          {/* A minimap of the file down the right edge. */}
          <div
            style={{
              position: "absolute",
              right: 8,
              top: 14,
              width: 46,
              display: "flex",
              flexDirection: "column",
              gap: 2,
              opacity: 0.35,
            }}
          >
            {lines.map(([indent, tokens], i) => (
              <div
                key={i}
                style={{
                  display: "flex",
                  gap: 1.5,
                  height: 2,
                  paddingLeft: indent * 3,
                }}
              >
                {tokens.map(([color, wd], k) => (
                  <div
                    key={k}
                    style={{ width: wd / 9, height: 2, background: color }}
                  />
                ))}
              </div>
            ))}
          </div>
          <div
            style={{
              position: "absolute",
              left: 0,
              right: 0,
              bottom: 0,
              height: 22,
              display: "flex",
              alignItems: "center",
              justifyContent: "space-between",
              padding: "0 12px",
              background: "#0F1522",
              borderTop: "1px solid rgba(255,255,255,0.04)",
              fontFamily: FONT,
              fontSize: 10.5,
              color: "rgba(191,211,245,0.38)",
              whiteSpace: "nowrap",
            }}
          >
            <span>main · 2 changes</span>
            <span>Ln 6, Col 24 · Swift</span>
          </div>
        </>
      )}
    </div>
  );
};

const TILES = [
  "#F6C28B",
  "#9CC7F2",
  "#B9E3C6",
  "#F2A7B5",
  "#C9B8F0",
  "#F3DDA4",
  "#8FD3CF",
  "#F0B39A",
  "#AFC4F5",
];

const TILES_MORE = ["#B9D7F0", "#E8C5A8", "#C8E3B4"];

/** A simple scene in a photo: a horizon, a hill and sometimes a sun, in the tile's own light. */
const PhotoScene: React.FC<{ i: number }> = ({ i }) => (
  <svg
    width="100%"
    height="100%"
    viewBox="0 0 40 30"
    preserveAspectRatio="none"
    style={{ position: "absolute", inset: 0 }}
  >
    {i % 3 !== 1 && (
      <circle
        cx={8 + ((i * 11) % 24)}
        cy={8 + (i % 2) * 2}
        r="3"
        fill="rgba(255,255,255,0.32)"
      />
    )}
    <path
      d={
        i % 2
          ? "M0 22 C 10 16, 18 24, 28 18 S 38 17, 40 19 V30 H0 Z"
          : "M0 20 L 12 12 L 20 19 L 28 14 L 40 21 V30 H0 Z"
      }
      fill="rgba(16,24,40,0.2)"
    />
    <path d="M0 26 C 12 23, 26 27, 40 24 V30 H0 Z" fill="rgba(16,24,40,0.16)" />
  </svg>
);

const GalleryContent: React.FC = () => {
  const detail = useDetail();
  const tiles = detail ? [...TILES, ...TILES_MORE] : TILES;
  return (
    <div style={{ position: "absolute", inset: 0, background: "#161C29" }}>
      {detail && (
        <div
          style={{
            display: "flex",
            alignItems: "baseline",
            gap: 8,
            padding: "12px 16px 0",
            whiteSpace: "nowrap",
          }}
        >
          <div
            style={{
              fontSize: 13,
              fontWeight: 700,
              color: "rgba(244,247,251,0.75)",
            }}
          >
            Recents
          </div>
          <div style={{ fontSize: 10.5, color: "rgba(244,247,251,0.32)" }}>
            1,284 photos
          </div>
          <div
            style={{
              marginLeft: "auto",
              display: "flex",
              gap: 2,
              padding: 2,
              borderRadius: 7,
              background: "rgba(255,255,255,0.05)",
              fontSize: 10,
              color: "rgba(244,247,251,0.4)",
            }}
          >
            {["Years", "Months", "Days"].map((n, i) => (
              <div
                key={n}
                style={{
                  padding: "2px 7px",
                  borderRadius: 5,
                  background:
                    i === 2 ? "rgba(255,255,255,0.09)" : "transparent",
                  color: i === 2 ? "rgba(244,247,251,0.7)" : undefined,
                }}
              >
                {n}
              </div>
            ))}
          </div>
        </div>
      )}
      <div
        style={{
          padding: 14,
          display: "grid",
          gridTemplateColumns: "repeat(3, 1fr)",
          gap: 10,
          alignContent: "start",
        }}
      >
        {tiles.map((c, i) => (
          <div
            key={i}
            style={{
              position: "relative",
              overflow: "hidden",
              aspectRatio: "4 / 3",
              borderRadius: 8,
              background: `linear-gradient(150deg, ${c}, rgba(20,28,44,0.35) 140%)`,
              boxShadow: "inset 0 0 0 1px rgba(255,255,255,0.08)",
            }}
          >
            {detail && <PhotoScene i={i} />}
          </div>
        ))}
      </div>
    </div>
  );
};

const PlayerContent: React.FC = () => {
  const detail = useDetail();
  const t = useT();
  // With detail the song plays on: about 3:48 long, from 1:12, a second per second of film.
  const at = 72 + (detail ? t / 30 : 0);
  const clock = (sec: number) =>
    `${Math.floor(sec / 60)}:${String(Math.floor(sec % 60)).padStart(2, "0")}`;
  const share = detail ? at / 228 : 0.38;
  return (
    <div
      style={{
        position: "absolute",
        inset: 0,
        background: "linear-gradient(180deg, #2A1B33, #151A28)",
        display: "flex",
        flexDirection: "column",
        alignItems: "center",
        padding: "30px 24px 0",
      }}
    >
      <div
        style={{
          width: "62%",
          aspectRatio: "1 / 1",
          borderRadius: 14,
          background: "linear-gradient(140deg, #F06FA7, #7C4FD0 60%, #4A7DE0)",
          boxShadow: "0 18px 40px rgba(0,0,0,0.45)",
        }}
      />
      <div
        style={{
          marginTop: 22,
          width: "58%",
          height: 9,
          borderRadius: 4.5,
          background: "rgba(244,247,251,0.85)",
        }}
      />
      <div
        style={{
          marginTop: 10,
          width: "36%",
          height: 7,
          borderRadius: 3.5,
          background: "rgba(244,247,251,0.4)",
        }}
      />
      <div
        style={{
          marginTop: 26,
          width: "82%",
          height: 4,
          borderRadius: 2,
          background: "rgba(244,247,251,0.16)",
        }}
      >
        <div
          style={{
            width: `${share * 100}%`,
            height: 4,
            borderRadius: 2,
            background: "#F06FA7",
          }}
        />
      </div>
      {detail && (
        <div
          style={{
            width: "82%",
            display: "flex",
            justifyContent: "space-between",
            marginTop: 6,
            fontSize: 9.5,
            color: "rgba(244,247,251,0.38)",
            fontVariantNumeric: "tabular-nums",
          }}
        >
          <span>{clock(at)}</span>
          <span>-{clock(228 - at)}</span>
        </div>
      )}
      <div
        style={{
          marginTop: 22,
          display: "flex",
          gap: 26,
          alignItems: "center",
        }}
      >
        <div
          style={{
            width: 16,
            height: 16,
            borderRadius: 4,
            background: "rgba(244,247,251,0.5)",
          }}
        />
        <div
          style={{
            width: 40,
            height: 40,
            borderRadius: 20,
            background: "rgba(244,247,251,0.92)",
          }}
        />
        <div
          style={{
            width: 16,
            height: 16,
            borderRadius: 4,
            background: "rgba(244,247,251,0.5)",
          }}
        />
      </div>
      {detail && (
        <div style={{ width: "88%", marginTop: 28 }}>
          <Tiny
            size={10}
            weight={700}
            c="rgba(244,247,251,0.4)"
            style={{ letterSpacing: "0.08em", marginBottom: 10 }}
          >
            UP NEXT
          </Tiny>
          {[
            ["#5FB4F0", "#7C4FD0"],
            ["#F5B45A", "#E0812E"],
            ["#6FD0A8", "#2F9C7A"],
          ].map(([a, b], i) => (
            <div
              key={i}
              style={{
                display: "flex",
                alignItems: "center",
                gap: 10,
                marginBottom: 10,
              }}
            >
              <div
                style={{
                  width: 28,
                  height: 28,
                  borderRadius: 5,
                  flexShrink: 0,
                  background: `linear-gradient(140deg, ${a}, ${b})`,
                  opacity: 0.55,
                }}
              />
              <div style={{ flex: 1 }}>
                <div
                  style={{
                    width: `${62 - i * 9}%`,
                    height: 6,
                    borderRadius: 3,
                    background: "rgba(244,247,251,0.32)",
                    marginBottom: 5,
                  }}
                />
                <div
                  style={{
                    width: `${38 - i * 5}%`,
                    height: 5,
                    borderRadius: 2.5,
                    background: "rgba(244,247,251,0.14)",
                  }}
                />
              </div>
              <div style={{ fontSize: 9.5, color: "rgba(244,247,251,0.3)" }}>
                {["3:12", "4:05", "2:47"][i]}
              </div>
            </div>
          ))}
        </div>
      )}
    </div>
  );
};

const MapContent: React.FC = () => (
  <div
    style={{
      position: "absolute",
      inset: 0,
      background: "#E9F3EC",
      overflow: "hidden",
    }}
  >
    <svg
      width="100%"
      height="100%"
      viewBox="0 0 400 600"
      preserveAspectRatio="xMidYMid slice"
      style={{ position: "absolute", inset: 0 }}
    >
      <rect width="400" height="600" fill="#E9F3EC" />
      <path
        d="M-20 430 C 80 380, 150 470, 240 420 S 380 360, 430 400 V 620 H -20 Z"
        fill="#BFE1F2"
      />
      <path
        d="M250 -10 C 300 80, 260 150, 330 210 S 420 250, 430 240 V -10 Z"
        fill="#D5EBCF"
      />
      <g stroke="#FFFFFF" strokeWidth="9" fill="none" strokeLinecap="round">
        <path d="M-10 150 H 410" />
        <path d="M120 -10 V 390" />
        <path d="M-10 290 L 410 250" />
        <path d="M250 60 L 300 380" />
      </g>
      <path
        d="M70 330 L 120 290 L 120 150 L 255 150 L 268 215"
        stroke="#2F9C7A"
        strokeWidth="7"
        fill="none"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
      <circle
        cx="70"
        cy="330"
        r="9"
        fill="#FFFFFF"
        stroke="#2F9C7A"
        strokeWidth="5"
      />
      <circle
        cx="268"
        cy="215"
        r="11"
        fill="#E15A6E"
        stroke="#FFFFFF"
        strokeWidth="4"
      />
    </svg>
    <MapDetail />
  </div>
);

/** Blocks between the streets, a slow ring at the start of the route, a search field, zoom buttons and the route's card. */
const MapDetail: React.FC = () => {
  const detail = useDetail();
  const t = useT();
  if (!detail) return null;
  const ring = wave(t, 90);
  return (
    <>
      <svg
        width="100%"
        height="100%"
        viewBox="0 0 400 600"
        preserveAspectRatio="xMidYMid slice"
        style={{ position: "absolute", inset: 0 }}
      >
        <g fill="#DCEBE1">
          {[
            [20, 60, 80, 70],
            [150, 30, 80, 100],
            [150, 175, 75, 90],
            [20, 175, 80, 85],
            [280, 270, 90, 60],
            [160, 300, 70, 60],
            [20, 310, 50, 40],
          ].map(([x, y, w, h], i) => (
            <rect key={i} x={x} y={y} width={w} height={h} rx="6" />
          ))}
        </g>
        <circle
          cx="70"
          cy="330"
          r={14 + 10 * ring}
          fill="none"
          stroke="#2F9C7A"
          strokeWidth="2"
          opacity={0.35 * (1 - ring)}
        />
      </svg>
      <div
        style={{
          position: "absolute",
          left: 14,
          right: 64,
          top: 14,
          height: 30,
          borderRadius: 15,
          background: "rgba(255,255,255,0.9)",
          boxShadow: "0 2px 8px rgba(16,40,30,0.12)",
          display: "flex",
          alignItems: "center",
          gap: 8,
          padding: "0 12px",
        }}
      >
        <svg width="11" height="11" viewBox="0 0 12 12">
          <circle
            cx="5"
            cy="5"
            r="3.6"
            fill="none"
            stroke="#8AA39A"
            strokeWidth="1.5"
          />
          <path
            d="M7.8 7.8L11 11"
            stroke="#8AA39A"
            strokeWidth="1.5"
            strokeLinecap="round"
          />
        </svg>
        <Tiny size={11.5} c="#8AA39A">
          Search places
        </Tiny>
      </div>
      <div
        style={{
          position: "absolute",
          right: 14,
          top: 14,
          width: 30,
          borderRadius: 8,
          background: "rgba(255,255,255,0.9)",
          boxShadow: "0 2px 8px rgba(16,40,30,0.12)",
          display: "flex",
          flexDirection: "column",
          alignItems: "center",
          fontSize: 15,
          color: "#6F8A80",
          lineHeight: "28px",
        }}
      >
        <div>+</div>
        <div style={{ width: 18, height: 1, background: "#E2ECE6" }} />
        <div>−</div>
      </div>
      <div
        style={{
          position: "absolute",
          left: 14,
          right: 14,
          bottom: 16,
          borderRadius: 12,
          background: "rgba(255,255,255,0.94)",
          boxShadow: "0 4px 14px rgba(16,40,30,0.14)",
          padding: "10px 14px",
          display: "flex",
          alignItems: "center",
          gap: 10,
          whiteSpace: "nowrap",
        }}
      >
        <div
          style={{
            width: 26,
            height: 26,
            borderRadius: 8,
            background: "#DDF1E8",
            flexShrink: 0,
          }}
        />
        <div style={{ minWidth: 0 }}>
          <div style={{ fontSize: 13, fontWeight: 700, color: "#24443A" }}>
            12 min
          </div>
          <div
            style={{
              fontSize: 10.5,
              color: "#7E968D",
              overflow: "hidden",
              textOverflow: "ellipsis",
            }}
          >
            3.4 km · via Harbor Street
          </div>
        </div>
      </div>
    </>
  );
};

const DesignContent: React.FC = () => {
  const detail = useDetail();
  return (
    <div
      style={{
        position: "absolute",
        inset: 0,
        background: "#232B3B",
        display: "flex",
      }}
    >
      <div
        style={{
          width: 44,
          borderRight: "1px solid rgba(255,255,255,0.08)",
          display: "flex",
          flexDirection: "column",
          alignItems: "center",
          gap: 12,
          paddingTop: 14,
        }}
      >
        {[0, 1, 2, 3, 4].map((i) => (
          <div
            key={i}
            style={{
              width: 20,
              height: 20,
              borderRadius: 6,
              background: i === 1 ? "#3E86DA" : "rgba(244,247,251,0.16)",
            }}
          />
        ))}
      </div>
      <div
        style={{
          flex: 1,
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
        }}
      >
        <div
          style={{
            width: "62%",
            aspectRatio: "3 / 4",
            borderRadius: 6,
            background: "#F6EFE3",
            boxShadow: "0 16px 40px rgba(0,0,0,0.45)",
            position: "relative",
            overflow: "hidden",
          }}
        >
          <div
            style={{
              position: "absolute",
              left: "12%",
              top: "10%",
              width: "46%",
              aspectRatio: "1 / 1",
              borderRadius: "50%",
              background: "#F2A65A",
            }}
          />
          <div
            style={{
              position: "absolute",
              right: "8%",
              top: "30%",
              width: "52%",
              height: "38%",
              background: "#3E86DA",
              clipPath: "polygon(50% 0, 100% 100%, 0 100%)",
            }}
          />
          <div
            style={{
              position: "absolute",
              left: "12%",
              bottom: "16%",
              width: "60%",
              height: 10,
              borderRadius: 5,
              background: "#1A2942",
            }}
          />
          <div
            style={{
              position: "absolute",
              left: "12%",
              bottom: "9%",
              width: "36%",
              height: 7,
              borderRadius: 3.5,
              background: "rgba(26,41,66,0.45)",
            }}
          />
        </div>
        {detail && (
          <Tiny
            size={10}
            c="rgba(244,247,251,0.32)"
            style={{ position: "absolute", left: 58, bottom: 12 }}
          >
            Poster · A3 · 100%
          </Tiny>
        )}
      </div>
      {detail && (
        <div
          style={{
            width: 96,
            borderLeft: "1px solid rgba(255,255,255,0.08)",
            padding: "14px 10px",
            display: "flex",
            flexDirection: "column",
            gap: 9,
          }}
        >
          <Tiny
            size={9.5}
            weight={700}
            c="rgba(244,247,251,0.38)"
            style={{ letterSpacing: "0.06em" }}
          >
            LAYERS
          </Tiny>
          {["Title", "Triangle", "Sun", "Paper"].map((n, i) => (
            <div
              key={n}
              style={{ display: "flex", alignItems: "center", gap: 6 }}
            >
              <div
                style={{
                  width: 10,
                  height: 10,
                  borderRadius: 2,
                  flexShrink: 0,
                  background: ["#1A2942", "#3E86DA", "#F2A65A", "#F6EFE3"][i],
                  opacity: 0.7,
                }}
              />
              <Tiny size={10} c="rgba(244,247,251,0.42)">
                {n}
              </Tiny>
            </div>
          ))}
          <div
            style={{
              height: 1,
              background: "rgba(255,255,255,0.06)",
              margin: "4px 0",
            }}
          />
          <Tiny
            size={9.5}
            weight={700}
            c="rgba(244,247,251,0.38)"
            style={{ letterSpacing: "0.06em" }}
          >
            FILL
          </Tiny>
          <div style={{ display: "flex", gap: 5 }}>
            {["#F2A65A", "#3E86DA", "#F6EFE3", "#1A2942"].map((c) => (
              <div
                key={c}
                style={{
                  width: 13,
                  height: 13,
                  borderRadius: 4,
                  background: c,
                  opacity: 0.75,
                  boxShadow: "inset 0 0 0 1px rgba(255,255,255,0.12)",
                }}
              />
            ))}
          </div>
          {["72%", "54%", "64%"].map((w, i) => (
            <div
              key={i}
              style={{
                width: w,
                height: 5,
                borderRadius: 2.5,
                background: "rgba(244,247,251,0.1)",
              }}
            />
          ))}
        </div>
      )}
    </div>
  );
};
