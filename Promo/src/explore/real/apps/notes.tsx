import React from "react";
import { Img, staticFile } from "remotion";
import type { AppProps } from "../RealWindow";
import { Glass, GlassButton, Glyph, Sidebar, SideHeading, SideRow, Toolbar, TOOLBAR, usePal, type GlyphName } from "../mac";

// The note "Ideas" open in a notes app, laid out as the Mac's own: the folders in the sidebar; the folder's
// notes by date, each with its first line and its folder, the open one in the app's yellow; the toolbar with the folder's name over the list and a
// line under it all; the note itself with its date on top, a heading, a checklist, a photograph and tags. The sidebar hides below 760 pt and the
// list below 460 pt, as the app collapses its columns. The film's date is Thursday 17 December 2026, 10:24 (the menu bar's clock).

const TINT = { light: "#E2A300", dark: "#F2B72A" };
const SELECTED = { light: "#FEE08E", dark: "#6B5317" };

const FOLDERS: [string, number][] = [
  ["Notes", 18],
  ["Book", 9],
  ["Work", 11],
  ["Recipes", 4],
  ["Travel", 6],
];

type Item = { title: string; when: string; preview: string };

const LIST: [string, Item[]][] = [
  [
    "Today",
    [
      {
        title: "Ideas",
        when: "10:21",
        preview: "Chapter 3 is about keeping a reference in view",
      },
      {
        title: "Interview questions",
        when: "09:02",
        preview: "What do you keep open while you write?",
      },
    ],
  ],
  [
    "Previous 7 Days",
    [
      {
        title: "Outline",
        when: "Yesterday",
        preview: "The habit, the tools, examples",
      },
      {
        title: "Figures",
        when: "Tuesday",
        preview: "Times a reference was covered, by day",
      },
      {
        title: "Title ideas",
        when: "Monday",
        preview: "Working with Windows: A Place for Each",
      },
      {
        title: "Reading list",
        when: "Saturday",
        preview: "Two essays on attention and switching",
      },
    ],
  ],
  [
    "Previous 30 Days",
    [
      {
        title: "Workshop notes",
        when: "03/12/2026",
        preview: "Three groups, forty minutes each",
      },
      {
        title: "Glossary",
        when: "27/11/2026",
        preview: "Zone: a part of the screen a window",
      },
      {
        title: "Cover brief",
        when: "20/11/2026",
        preview: "Warm paper colour, one figure, no",
      },
    ],
  ],
];

const TODO: [string, boolean][] = [
  ["Keep the reference on the left", true],
  ["Outline the chapter", true],
  ["Collect three examples", false],
  ["Try the tab bar style", false],
  ["Draft the summary", false],
];

const SB = 216;

export const NotesApp: React.FC<AppProps> = ({ w, h, focused, t }) => {
  const pal = usePal();
  const side = w >= 760;
  const listW = w < 460 ? 0 : side ? (w >= 1000 ? 230 : 208) : w < 560 ? 196 : 212;
  const listX = side ? SB : 0;
  const editorX = listX + listW;
  const editorW = w - editorX;
  const from = side ? SB + 12 : 92;
  const tint = pal.dark ? TINT.dark : TINT.light;
  const icon = (name: GlyphName) => <Glyph name={name} size={18} color={pal.text} />;
  const pad = editorW < 380 ? 20 : 25;
  // A zone's closed pill lies over the middle of the title row, which is where the list ends: the list's own button only in a wide window, and
  // the note's buttons as a group at the right.
  const wide = w >= 1000;
  return (
    <>
      {listW > 0 && <NoteList left={listX} width={listW} focused={focused} />}
      <div style={{ position: "absolute", left: editorX, right: 0, top: TOOLBAR, bottom: 0, overflow: "hidden" }}>
        <Note tint={tint} caret={focused && Math.floor(t / 15) % 2 === 0} pad={pad} />
      </div>
      {listW > 0 && <div style={{ position: "absolute", left: editorX - 1, top: TOOLBAR, bottom: 0, width: 1, background: pal.sep }} />}
      {side && (
        <Sidebar w={SB} focused={focused} buttons={<><GlassButton glyph="folderPlus" /><GlassButton glyph="sidebar" /></>}>
          <Folders tint={tint} low={h < 520} />
        </Sidebar>
      )}
      <Toolbar
        focused={focused}
        controls={!side}
        from={from}
        solid
        left={
          <>
            {!side && listW > 0 && <GlassButton glyph="sidebar" />}
            {listW > 0 && (
              <div style={{ width: editorX - from - (side ? 0 : 44) - 6, display: "flex", alignItems: "center", flexShrink: 0 }}>
                <div style={{ marginLeft: side ? 8 : 4, flex: 1, whiteSpace: "nowrap" }}>
                  <div style={{ fontSize: 14.5, fontWeight: 700, letterSpacing: "-0.01em", color: pal.text }}>Book</div>
                  <div style={{ fontSize: 11.5, marginTop: 0.5, color: pal.text2 }}>9 notes</div>
                </div>
                {wide && <GlassButton glyph="ellipsis" />}
              </div>
            )}
            {wide && <div style={{ width: 1, height: 28, background: pal.sep }} />}
            {wide && <GlassButton glyph="compose" />}
          </>
        }
        right={
          <>
            {!wide && <GlassButton glyph="compose" />}
            <Glass pad={11} style={{ gap: editorW > 400 ? 17 : 14 }}>
              {icon("textformat")}
              {icon("checklist")}
              {editorW > 400 && icon("table")}
              {editorW > 400 && icon("attachment")}
              {wide && icon("markup")}
            </Glass>
            {wide ? (
              <Glass pad={10}>
                {icon("share")}
                {icon("ellipsis")}
              </Glass>
            ) : (
              editorW > 400 && <GlassButton glyph="share" />
            )}
            <GlassButton glyph="search" />
          </>
        }
      />
    </>
  );
};

/** `low`: a window with room for one row of tags only, above the button. */
const Folders: React.FC<{ tint: string; low: boolean }> = ({ tint, low }) => {
  const pal = usePal();
  return (
    <>
      <div
        style={{
          position: "absolute",
          left: 0,
          right: 0,
          top: 0,
          bottom: 0,
          overflow: "hidden",
        }}
      >
        <SideRow label="Quick Notes" icon={<QuickIcon />} count={2} />
        <SideHeading>Personal</SideHeading>
        {FOLDERS.map(([name, n]) => (
          <SideRow
            key={name}
            label={name}
            glyph="folder"
            color={tint}
            count={n}
            on={name === "Book"}
          />
        ))}
        <SideRow
          label="Recently Deleted"
          glyph="trash"
          color={tint}
          count={2}
        />
        <SideHeading>Shared</SideHeading>
        <SideRow label="Workshop" glyph="folder" color={tint} count={3} />
        <SideHeading>Tags</SideHeading>
        <div
          style={{
            display: "flex",
            flexWrap: "wrap",
            gap: 6,
            padding: "4px 16px",
          }}
        >
          {["All Tags", "#chapter-3", "#draft", "#examples"].slice(0, low ? 2 : 4).map((tag) => (
            <div
              key={tag}
              style={{
                height: 23,
                padding: "0 9px",
                borderRadius: 12,
                background: pal.dark ? pal.fill : "rgba(14,24,48,0.06)",
                fontSize: 12,
                color: pal.text,
                display: "flex",
                alignItems: "center",
                whiteSpace: "nowrap",
              }}
            >
              {tag}
            </div>
          ))}
        </div>
      </div>
    </>
  );
};

/** The app's yellow tile with a pencil's line. */
const QuickIcon: React.FC = () => (
  <svg width={18} height={18} viewBox="0 0 18 18" style={{ display: "block", flexShrink: 0 }}>
    <rect x="0.5" y="0.5" width="17" height="17" rx="4.4" fill="#F4B91E" />
    <rect x="4" y="4.6" width="10" height="8.8" rx="1.6" fill="none" stroke="#FFFFFF" strokeWidth="1.2" />
    <path d="M6.2 10.6c1-2.6 1.6-2.6 1.9-.9.3 1.3.8 1.2 1.4-.1.4-.9.9-.8 1.1 0 .2.6.6.8 1.2.5" fill="none" stroke="#FFFFFF" strokeWidth="1.1" strokeLinecap="round" />
  </svg>
);

const ellipsis: React.CSSProperties = { whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" };

/** Where a note's words begin in the list. */
const TEXT_X = 28;

/** The folder's notes. */
const NoteList: React.FC<{ left: number; width: number; focused: boolean }> = ({ left, width, focused }) => {
  const pal = usePal();
  return (
    <div style={{ position: "absolute", left, width, top: TOOLBAR, bottom: 0, overflow: "hidden" }}>
      {LIST.map(([group, items], g) => (
        <React.Fragment key={group}>
          <div style={{ padding: `${g ? 24 : 10}px 16px 8px`, fontSize: 14.5, lineHeight: "20px", fontWeight: 700, letterSpacing: "-0.005em", color: pal.text, ...ellipsis }}>{group}</div>
          {items.map((it, i) => (
            <NoteRow key={it.title} it={it} focused={focused} on={it.title === "Ideas"} line={i < items.length - 1 && it.title !== "Ideas"} />
          ))}
        </React.Fragment>
      ))}
    </div>
  );
};

const NoteRow: React.FC<{ it: Item; focused: boolean; on?: boolean; line?: boolean }> = ({ it, focused, on = false, line = false }) => {
  const pal = usePal();
  const chosen = pal.dark ? SELECTED.dark : SELECTED.light;
  return (
    <div style={{ position: "relative", margin: "0 10px", height: 66, padding: `9px 10px 0 ${TEXT_X - 10}px`, boxSizing: "border-box", borderRadius: 8.5, background: on ? (focused ? chosen : pal.selSoft) : undefined, display: "flex", gap: 8 }}>
      <div style={{ flex: 1, minWidth: 0 }}>
        <div style={{ fontSize: 13, lineHeight: "17px", fontWeight: 660, color: pal.text, ...ellipsis }}>{it.title}</div>
        <div style={{ fontSize: 12.5, lineHeight: "17px", marginTop: 1, ...ellipsis }}>
          <span style={{ color: pal.text, marginRight: 7 }}>{it.when}</span>
          <span style={{ color: pal.text2 }}>{it.preview}</span>
        </div>
        <div style={{ display: "flex", alignItems: "center", gap: 5, fontSize: 12, lineHeight: "17px", marginTop: 1, color: pal.text2 }}>
          <Glyph name="folder" size={12} color={pal.text2} weight={1.3} />
          Book
        </div>
      </div>
      {on && (
        <div style={{ width: 42, height: 42, marginTop: 3, borderRadius: 4, overflow: "hidden", flexShrink: 0, boxShadow: "0 0 0 0.75px rgba(0,0,0,0.12)" }}>
          <Img src={staticFile("studio/library/note.jpg")} style={{ width: "100%", height: "100%", objectFit: "cover", objectPosition: "50% 60%", display: "block" }} />
        </div>
      )}
      {line && <div style={{ position: "absolute", left: TEXT_X - 10, right: 0, bottom: 0, height: 1, background: pal.sep }} />}
    </div>
  );
};

const Note: React.FC<{ tint: string; caret: boolean; pad: number }> = ({ tint, caret, pad }) => {
  const pal = usePal();
  return (
    <div style={{ position: "absolute", left: 0, right: 0, top: 0, padding: `9px ${pad}px 0`, fontSize: 13.5, lineHeight: "19px", color: pal.text }}>
      <div style={{ textAlign: "center", fontSize: 12, lineHeight: "16px", color: pal.dark ? pal.text3 : "rgba(0,0,0,0.42)", marginBottom: 7 }}>17 December 2026 at 10:21</div>
      <div style={{ fontSize: 24, lineHeight: "30px", fontWeight: 700, marginBottom: 8, letterSpacing: "-0.01em" }}>
        Ideas
      </div>
      <p style={{ margin: "0 0 14px" }}>
        Chapter 3 is about keeping a reference in view while you write: start
        with the habit, then show the tools
      </p>
      <div
        style={{
          fontSize: 17,
          lineHeight: "23px",
          fontWeight: 700,
          marginBottom: 6,
        }}
      >
        This week
      </div>
      {TODO.map(([text, done], i) => (
        <div
          key={text}
          style={{
            display: "flex",
            alignItems: "flex-start",
            gap: 9,
            padding: "3px 0",
          }}
        >
          <Check done={done} tint={tint} />
          <span>
            {text}
            {i === TODO.length - 1 && (
              <span
                style={{
                  display: "inline-block",
                  width: 2,
                  height: 17,
                  marginLeft: 1,
                  verticalAlign: "-3px",
                  background: tint,
                  opacity: caret ? 1 : 0,
                }}
              />
            )}
          </span>
        </div>
      ))}
      <div
        style={{
          fontSize: 17,
          lineHeight: "23px",
          fontWeight: 700,
          margin: "16px 0 6px",
        }}
      >
        Examples
      </div>
      <p style={{ margin: "0 0 12px" }}>
        Ask Priya for the screenshots from the workshop; Marco has the timings
        from Tuesday, and Ana offered her desk setup with the notes on the left
      </p>
      <div style={{ aspectRatio: "2.3", borderRadius: 7, overflow: "hidden", margin: "0 0 14px" }}>
        <Img src={staticFile("studio/library/note.jpg")} style={{ width: "100%", height: "100%", objectFit: "cover", objectPosition: "50% 34%", display: "block" }} />
      </div>
      <div style={{ display: "flex", gap: 10, margin: "0 0 14px" }}>
        <div
          style={{
            width: 3,
            borderRadius: 1.5,
            background: pal.dark
              ? "rgba(255,255,255,0.22)"
              : "rgba(0,0,0,0.16)",
            flexShrink: 0,
          }}
        />
        <div style={{ color: pal.text2 }}>
          Keep the thing you read next to the thing you write
        </div>
      </div>
      <div style={{ display: "flex", gap: 8, flexWrap: "wrap" }}>
        {["#chapter-3", "#draft"].map((tag) => (
          <span
            key={tag}
            style={{ color: pal.dark ? "#F2C14E" : "#B07F00", fontWeight: 500 }}
          >
            {tag}
          </span>
        ))}
      </div>
    </div>
  );
};

const Check: React.FC<{ done: boolean; tint: string }> = ({ done, tint }) => {
  const pal = usePal();
  return (
    <svg
      width={18}
      height={18}
      viewBox="0 0 18 18"
      style={{ display: "block", flexShrink: 0, marginTop: 0.5 }}
    >
      {done ? (
        <>
          <circle cx="9" cy="9" r="8.5" fill={tint} />
          <path
            d="M5.4 9.3l2.4 2.4 4.8-5.2"
            fill="none"
            stroke="#FFFFFF"
            strokeWidth="1.8"
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        </>
      ) : (
        <circle
          cx="9"
          cy="9"
          r="8"
          fill="none"
          stroke={pal.dark ? "rgba(255,255,255,0.35)" : "rgba(0,0,0,0.28)"}
          strokeWidth="1.2"
        />
      )}
    </svg>
  );
};
