import React from "react";
import type { AppProps } from "../RealWindow";
import { Glass, GlassButton, GlassDivider, Glyph, Segmented, Toolbar, TOOLBAR, usePal, type Pal } from "../mac";

// A calendar's week view of 14–20 December 2026. Today is Thursday the 17th and the red line
// marks the film's "now", 10:24. Events come from four calendars, drawn as macOS draws them: a
// soft tint of the calendar's colour with a solid bar on the left. Below 760 px the week shows
// Monday to Friday only (the "days per week" setting). The hours are scrolled to start just before 09:00 and end
// at the day names, as in a calendar: title and buttons stand on plain white. (Events seen through the glass there looked like stains.)

const DAYS: [string, number][] = [
  ["Mon", 14],
  ["Tue", 15],
  ["Wed", 16],
  ["Thu", 17],
  ["Fri", 18],
  ["Sat", 19],
  ["Sun", 20],
];
const TODAY = 3;
const NOW = 10 + 24 / 60;
/** The view is scrolled to a quarter to nine, as a calendar opens near the working day. */
const SCROLL = 8.7;

type Cal = "work" | "writing" | "home" | "friends" | "dates";

const BASE: Record<Cal, string> = {
  work: "#1BADF8",
  writing: "#FF9500",
  home: "#34C759",
  friends: "#AF52DE",
  dates: "#FF2D55",
};
const TEXT: Record<Cal, { light: string; dark: string }> = {
  work: { light: "#0A659A", dark: "#86D0FF" },
  writing: { light: "#985200", dark: "#FFC56B" },
  home: { light: "#1D7432", dark: "#8EE3A4" },
  friends: { light: "#7A2A9E", dark: "#DEAAF5" },
  dates: { light: "#B0002A", dark: "#FF93AC" },
};

type Event = { day: number; from: number; to: number; title: string; cal: Cal; where?: string };

const EVENTS: Event[] = [
  { day: 0, from: 9.5, to: 10, title: "Standup", cal: "work" },
  { day: 0, from: 10.5, to: 12.5, title: "Write: chapter 3", cal: "writing" },
  { day: 0, from: 14, to: 15, title: "Figures with June", cal: "work" },
  { day: 1, from: 9.5, to: 10, title: "Standup", cal: "work" },
  { day: 1, from: 11, to: 12, title: "Design review", cal: "work", where: "Room 4" },
  { day: 1, from: 16, to: 16.75, title: "Dentist", cal: "home" },
  { day: 2, from: 9.5, to: 10, title: "Standup", cal: "work" },
  { day: 2, from: 10, to: 12, title: "Focus: chapter 3", cal: "writing" },
  { day: 2, from: 14, to: 15.5, title: "Outline review", cal: "work", where: "Room 2" },
  { day: 3, from: 9.5, to: 10, title: "Standup", cal: "work" },
  { day: 3, from: 11, to: 11.5, title: "Chapter 3 sync", cal: "work" },
  { day: 3, from: 12.5, to: 13.5, title: "Lunch with Ana", cal: "friends", where: "Café by the station" },
  { day: 3, from: 14.5, to: 16.5, title: "Edit chapter 3", cal: "writing" },
  { day: 4, from: 9.5, to: 10, title: "Standup", cal: "work" },
  { day: 4, from: 10, to: 11, title: "Weekly planning", cal: "work" },
  { day: 4, from: 17.5, to: 18, title: "Library: pick up hold", cal: "home" },
  { day: 4, from: 19, to: 21.5, title: "Team dinner", cal: "friends", where: "Harbour Kitchen" },
  { day: 5, from: 10, to: 11.5, title: "Market", cal: "home" },
  { day: 6, from: 12.5, to: 14.5, title: "Family lunch", cal: "friends" },
];

const ALL_DAY: { day: number; title: string; cal: Cal }[] = [{ day: 4, title: "Proofs due", cal: "dates" }];

const RED = "#FF3B30";
/** Wrap a two-line title evenly ("Focus: / chapter 3", not "Focus: chapter / 3"). */
const BALANCE = { textWrap: "balance" } as React.CSSProperties;
const GUTTER = 56;
const HEAD = 44;
const ALLDAY = 24;

const hhmm = (v: number) => `${String(Math.floor(v)).padStart(2, "0")}:${String(Math.round((v % 1) * 60)).padStart(2, "0")}`;

/** #rrggbb at an alpha. */
const tint = (hex: string, a: number) => {
  const n = parseInt(hex.replace("#", "").slice(0, 6), 16);
  return `rgba(${(n >> 16) & 255},${(n >> 8) & 255},${n & 255},${a})`;
};

export const CalendarApp: React.FC<AppProps> = ({ w, h, focused }) => {
  const pal = usePal();
  const n = w >= 760 ? 7 : 5;
  const colW = (w - GUTTER) / n;
  const top = TOOLBAR + HEAD + ALLDAY;
  const hourH = Math.max(44, Math.min(58, (h - top) / 10.5));
  const y = (hour: number) => (hour - SCROLL) * hourH;
  const line = pal.dark ? "rgba(255,255,255,0.08)" : "rgba(0,0,0,0.075)";
  return (
    <>
      {/* The hours. */}
        <div style={{ position: "absolute", left: 0, right: 0, top, bottom: 0, overflow: "hidden" }}>
          {DAYS.slice(0, n).map(([d], i) => (
            <div key={d} style={{ position: "absolute", left: GUTTER + i * colW, width: colW, top: 0, bottom: 0, borderLeft: `1px solid ${line}`, boxSizing: "border-box", background: i >= 5 ? (pal.dark ? "rgba(255,255,255,0.025)" : "rgba(0,0,0,0.022)") : undefined }} />
          ))}
          {Array.from({ length: 16 }, (_, k) => {
            const hr = 8 + k;
            const near = Math.abs(hr - NOW) * hourH < 15;
            return (
              <React.Fragment key={hr}>
                <div style={{ position: "absolute", left: GUTTER - 6, right: 0, top: y(hr), height: 1, background: line }} />
                {!near && (
                  <div style={{ position: "absolute", left: 0, width: GUTTER - 10, top: y(hr) - 7, textAlign: "right", fontSize: 10.5, color: pal.text2, fontVariantNumeric: "tabular-nums" }}>{hhmm(hr)}</div>
                )}
              </React.Fragment>
            );
          })}
          {EVENTS.filter((e) => e.day < n).map((e, i) => (
            <EventBlock key={i} e={e} pal={pal} left={GUTTER + e.day * colW + 2} width={colW - 5} top={y(e.from) + 1} height={(e.to - e.from) * hourH - 2} />
          ))}
          {/* Now: a red line across today with a dot, and the time in the hour column. */}
          <div style={{ position: "absolute", left: GUTTER, right: 0, top: y(NOW), height: 1, background: tint(RED, 0.35), zIndex: 2 }} />
          <div style={{ position: "absolute", left: GUTTER + TODAY * colW, width: colW, top: y(NOW) - 1, height: 2, background: RED, zIndex: 3 }}>
            <div style={{ position: "absolute", left: -4, top: -3, width: 8, height: 8, borderRadius: 4, background: RED }} />
          </div>
          <div style={{ position: "absolute", left: 0, width: GUTTER - 8, top: y(NOW) - 7, textAlign: "right", fontSize: 10.5, fontWeight: 650, color: RED, fontVariantNumeric: "tabular-nums", zIndex: 3 }}>{hhmm(NOW)}</div>
        </div>
      {/* Day headings and the all-day row. */}
      <div style={{ position: "absolute", left: 0, right: 0, top: TOOLBAR, height: HEAD + ALLDAY, borderBottom: `1px solid ${pal.dark ? "rgba(255,255,255,0.14)" : "rgba(0,0,0,0.14)"}`, boxSizing: "border-box" }}>
        {DAYS.slice(0, n).map(([d, date], i) => {
          const today = i === TODAY;
          return (
            <div key={d} style={{ position: "absolute", left: GUTTER + i * colW, width: colW, top: 0, height: HEAD, display: "flex", alignItems: "center", justifyContent: "center", gap: 5, fontSize: 13, whiteSpace: "nowrap", borderLeft: `1px solid ${line}`, boxSizing: "border-box" }}>
              <span style={{ color: today ? RED : pal.text2, fontWeight: today ? 600 : 450 }}>{d}</span>
              {today ? (
                <span style={{ minWidth: 24, height: 24, borderRadius: 12, background: RED, color: "#FFFFFF", fontWeight: 650, display: "flex", alignItems: "center", justifyContent: "center", fontVariantNumeric: "tabular-nums" }}>{date}</span>
              ) : (
                <span style={{ color: i >= 5 ? pal.text2 : pal.text, fontWeight: 500, fontVariantNumeric: "tabular-nums" }}>{date}</span>
              )}
            </div>
          );
        })}
        <div style={{ position: "absolute", left: 0, width: GUTTER - 8, top: HEAD, height: ALLDAY, display: "flex", alignItems: "center", justifyContent: "flex-end", fontSize: 10.5, color: pal.text2 }}>all-day</div>
        <div style={{ position: "absolute", left: GUTTER, right: 0, top: HEAD - 1, height: 1, background: line }} />
        {ALL_DAY.filter((e) => e.day < n).map((e) => (
          <div
            key={e.title}
            style={{
              position: "absolute",
              left: GUTTER + e.day * colW + 2,
              width: colW - 5,
              top: HEAD + 2,
              height: ALLDAY - 5,
              borderRadius: 6,
              background: `linear-gradient(${tint(BASE[e.cal], pal.dark ? 0.3 : 0.2)}, ${tint(BASE[e.cal], pal.dark ? 0.3 : 0.2)}), ${pal.bg}`,
              color: TEXT[e.cal][pal.dark ? "dark" : "light"],
              fontSize: 11.5,
              fontWeight: 600,
              display: "flex",
              alignItems: "center",
              padding: "0 7px",
              boxSizing: "border-box",
              whiteSpace: "nowrap",
              overflow: "hidden",
            }}
          >
            {e.title}
          </div>
        ))}
      </div>
      <Toolbar
        focused={focused}
        solid
        title={
          <>
            December <span style={{ fontWeight: 400 }}>2026</span>
          </>
        }
        left={
          <Glass>
            <Glyph name="sidebar" size={17} color={pal.text} />
            <Glyph name="plus" size={17} color={pal.text} />
          </Glass>
        }
        right={
          <>
            {/* The views side by side only with room for them beside a closed pill, which covers the row's middle; else a pop-up. */}
            {w >= 1000 && <Segmented items={["Day", "Week", "Month", "Year"]} on={1} pad={12} />}
            {w >= 720 && w < 1000 && (
              <Glass pad={13} style={{ gap: 6 }}>
                <span style={{ fontSize: 13, color: pal.text, fontWeight: 600 }}>Week</span>
                <Glyph name="chevronDown" size={11} color={pal.text2} weight={1.8} />
              </Glass>
            )}
            <Glass pad={10} style={{ gap: 10 }}>
              <Glyph name="chevronLeft" size={14} color={pal.text} />
              <GlassDivider />
              <span style={{ fontSize: 13, color: pal.text, fontWeight: 600 }}>Today</span>
              <GlassDivider />
              <Glyph name="chevronRight" size={14} color={pal.text} />
            </Glass>
            {w >= 540 && <GlassButton glyph="search" />}
          </>
        }
      />
    </>
  );
};

const EventBlock: React.FC<{ e: Event; pal: Pal; left: number; width: number; top: number; height: number }> = ({ e, pal, left, width, top, height }) => {
  const fg = TEXT[e.cal][pal.dark ? "dark" : "light"];
  const short = height < 34;
  // A short event shows its start time beside the title only when both fit on the line.
  const timeFits = e.title.length * 6.4 + 58 < width;
  // A taller one shows as many whole lines as it has room for: title, place, start time.
  const lines = Math.max(1, Math.floor((height - 4) / 14));
  const titleLines = Math.min(lines, Math.ceil((e.title.length * 6.4) / (width - 15)));
  const showWhere = !!e.where && lines >= titleLines + 1;
  const showTime = lines >= titleLines + (showWhere ? 2 : 1);
  return (
    <div
      style={{
        position: "absolute",
        left,
        width,
        top,
        height,
        borderRadius: 6,
        background: tint(BASE[e.cal], pal.dark ? 0.28 : 0.19),
        color: fg,
        overflow: "hidden",
        padding: short ? "0 5px 0 10px" : "4px 5px 0 10px",
        boxSizing: "border-box",
        display: short ? "flex" : undefined,
        alignItems: "center",
        gap: 5,
        zIndex: 1,
      }}
    >
      <div style={{ position: "absolute", left: 3.5, top: 4, bottom: 4, width: 3, borderRadius: 1.5, background: BASE[e.cal] }} />
      {short ? (
        <>
          <span style={{ fontSize: 11.5, fontWeight: 600, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{e.title}</span>
          {timeFits && <span style={{ fontSize: 11, opacity: 0.8, fontVariantNumeric: "tabular-nums", whiteSpace: "nowrap" }}>{hhmm(e.from)}</span>}
        </>
      ) : (
        <>
          <div style={{ fontSize: 11.5, fontWeight: 600, lineHeight: "14px", display: "-webkit-box", WebkitLineClamp: titleLines, WebkitBoxOrient: "vertical", overflow: "hidden", ...BALANCE }}>{e.title}</div>
          {showWhere && <div style={{ fontSize: 11, lineHeight: "14px", opacity: 0.85, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{e.where}</div>}
          {showTime && <div style={{ fontSize: 11, lineHeight: "14px", opacity: 0.8, fontVariantNumeric: "tabular-nums" }}>{hhmm(e.from)}</div>}
        </>
      )}
    </div>
  );
};
