import React from "react";
import type { AppProps } from "../RealWindow";
import { RealLook, useLook } from "../look";
import { TITLEBAR, TrafficLights } from "../mac";

// A terminal window in one dark piece: the profile's body runs up under the title bar, whose glass takes
// its colour from it, and lets a little of the desktop's light through at the top. In it a shell session
// that builds a small Swift package. The window's size in characters is worked out from its
// size in points, as the title bar shows it, and lines wrap at that width the way a terminal wraps
// them. When the session is taller than the window, the oldest rows scroll off the top.

const FONT = 12;
/** Menlo's advance is 1233/2048 em; its line is 1.164 em. */
const CHAR_W = FONT * 0.6021;
const LINE_H = 14;
/** Clear of the window's round corners. */
const PAD_X = 11;
const PAD_TOP = 4;
const PAD_BOTTOM = 9;

const BG = "#1C1C1E";
const FG = "#E4E4E4";
const RED = "#E6594F";
const CURSOR = "#B9B9B9";

type Seg = [text: string, color?: string];
type Line = Seg[];

const PROMPT_HOME = "dev@studio ~ % ";
const PROMPT = "dev@studio Layouts % ";

const plain = (s: string): Line => [[s]];

const SESSION: Line[] = [
  plain("Last login: Thu Dec 17 09:12:44 on ttys000"),
  plain(PROMPT_HOME + "cd ~/Projects/Layouts"),
  plain(PROMPT + "ls"),
  plain("Package.swift   README.md       Sources         Tests"),
  plain(PROMPT + "git status"),
  plain("On branch main"),
  plain("Your branch is up to date with 'origin/main'."),
  plain(""),
  plain("Changes not staged for commit:"),
  plain('  (use "git add <file>..." to update what will be committed)'),
  plain(
    '  (use "git restore <file>..." to discard changes in working directory)',
  ),
  [["        modified:   Sources/Layouts/Zone.swift", RED]],
  [["        modified:   Sources/Layouts/main.swift", RED]],
  plain(""),
  plain("Untracked files:"),
  plain('  (use "git add <file>..." to include in what will be committed)'),
  [["        Tests/LayoutsTests/SplitTests.swift", RED]],
  plain(""),
  plain('no changes added to commit (use "git add" and/or "git commit -a")'),
  plain(PROMPT + "swift build"),
  plain("Building for debugging..."),
  plain("[0/5] Write sources"),
  plain("[1/5] Write swift-version-4B1E07C9A2D3F516.txt"),
  plain("[3/7] Compiling Layouts Zone.swift"),
  plain("[4/7] Emitting module Layouts"),
  plain("[5/7] Compiling Layouts main.swift"),
  plain("[6/7] Linking Layouts"),
  plain("[7/7] Applying Layouts"),
  plain("Build complete! (3.41s)"),
];

const lengthOf = (line: Line) => line.reduce((n, [s]) => n + s.length, 0);

export const TerminalApp: React.FC<AppProps> = ({ w, h, focused, t }) => {
  const look = useLook();
  const cols = Math.max(20, Math.floor((w - PAD_X * 2) / CHAR_W));
  const rows = Math.max(4, Math.floor((h - TITLEBAR - PAD_TOP - PAD_BOTTOM) / LINE_H));
  // Rows the session takes at this width, the prompt with the cursor included.
  const used =
    SESSION.reduce(
      (n, line) => n + Math.max(1, Math.ceil(lengthOf(line) / cols)),
      0,
    ) + Math.ceil((PROMPT.length + 1) / cols);
  const scrolled = Math.max(0, used - rows);
  const blinkOn = Math.floor(t / 15) % 2 === 0;
  // The desktop behind, as the slightly clear body shows it: more at the top, almost nothing where the text is.
  const desk = look?.wallpaper ?? "#33406B";
  const clear = (k: number) => `color-mix(in srgb, color-mix(in srgb, ${desk} 55%, #8FA6D8) ${k}%, ${BG})`;
  const type: React.CSSProperties = { width: `${cols}ch`, fontFamily: "var(--mono-font)", fontSize: FONT, lineHeight: `${LINE_H}px`, color: FG, whiteSpace: "pre-wrap", wordBreak: "break-all", fontVariantLigatures: "none" };
  const session = (
    <>
      {SESSION.map((line, i) => (
        <div key={i} style={{ minHeight: LINE_H }}>
          {line.map(([s, c], k) =>
            c ? (
              <span key={k} style={{ color: c }}>
                {s}
              </span>
            ) : (
              <React.Fragment key={k}>{s}</React.Fragment>
            ),
          )}
        </div>
      ))}
      <div>
        {PROMPT}
        <span
          style={{
            display: "inline-block",
            width: "1ch",
            height: LINE_H,
            verticalAlign: "top",
            boxSizing: "border-box",
            // The key window's cursor blinks; a background window shows it hollow.
            background: focused && blinkOn ? CURSOR : "transparent",
            border: focused ? undefined : `1px solid ${CURSOR}`,
          }}
        />
      </div>
    </>
  );
  return (
    <>
      <div style={{ position: "absolute", inset: 0, background: `radial-gradient(120% 70% at 22% 0%, ${clear(26)}, ${clear(11)} 46%, ${BG} 100%)` }} />
      <div
        style={{
          position: "absolute",
          left: PAD_X,
          top: TITLEBAR + PAD_TOP,
          height: rows * LINE_H,
          width: w - PAD_X,
          overflow: "hidden",
        }}
      >
        <div style={{ ...type, marginTop: -scrolled * LINE_H }}>{session}</div>
      </div>
      {/* The title bar: a sheet of dark glass, lit along its lower edge. */}
      <div style={{ position: "absolute", left: 0, right: 0, top: 0, height: TITLEBAR, background: `linear-gradient(180deg, rgba(255,255,255,${focused ? 0.13 : 0.09}), rgba(255,255,255,${focused ? 0.09 : 0.06}))`, boxShadow: "inset 0 -0.75px 0 rgba(255,255,255,0.10), 0 1px 0 rgba(0,0,0,0.35)", zIndex: 3 }}>
        {/* The controls as they are on a dark window. */}
        <RealLook.Provider value={look && { ...look, appearance: "dark" }}>
          <TrafficLights focused={focused} cy={TITLEBAR / 2} x={13} />
        </RealLook.Provider>
        <div
          style={{
            position: "absolute",
            left: 84,
            right: 84,
            top: 0,
            height: TITLEBAR - 1,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            fontSize: 13,
            fontWeight: 600,
            color: `rgba(255,255,255,${focused ? 0.88 : 0.45})`,
            whiteSpace: "nowrap",
            overflow: "hidden",
          }}
        >
          <span style={{ overflow: "hidden", textOverflow: "ellipsis" }}>
            dev — -zsh — {cols}×{rows}
          </span>
        </div>
      </div>
    </>
  );
};
