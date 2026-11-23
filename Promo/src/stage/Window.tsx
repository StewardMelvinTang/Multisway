import React from "react";
import { useCurrentFrame } from "remotion";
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
};

const TITLE_BAR = 30;

export const Window: React.FC<WinProps> = ({ kind, rect, z, focused = false, opacity = 1, squareTop = false, scale = 1 }) => {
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
        scale: String(scale),
        borderRadius: squareTop ? `0 0 ${r}px ${r}px` : r,
        background: UI.windowChrome,
        boxShadow: focused
          ? "0 24px 60px rgba(0,0,0,0.55), 0 6px 18px rgba(0,0,0,0.35), 0 0 0 0.5px rgba(0,0,0,0.7)"
          : "0 12px 32px rgba(0,0,0,0.42), 0 0 0 0.5px rgba(0,0,0,0.6)",
        overflow: "hidden",
        fontFamily: FONT,
      }}
    >
      <TitleBar kind={kind} focused={focused} />
      <div style={{ position: "absolute", left: 0, right: 0, top: TITLE_BAR, bottom: 0, overflow: "hidden" }}>
        {kind === "pdf" && <PdfContent />}
        {kind === "browser" && <BrowserContent />}
        {kind === "notes" && <NotesContent />}
        {kind === "terminal" && <TerminalContent />}
      </div>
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
  const frame = useCurrentFrame();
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
